import CryptoKit
import Foundation
import XCTest
@testable import ResutStudioCore

final class EngineReleaseTests: XCTestCase {
    private struct TestCase: Decodable {
        let label: String
        let expected: String
        let openssl: Bool?
        let pin: String
        let manifest: String
        let signature: String?
        let archive: String
        let nowUnix: TimeInterval
        let production: Bool
        let policy: ReleasePolicy
    }

    private static let host = ReleaseHost(architecture: "arm64", os: "27.0.0")
    private static let clock = Date(timeIntervalSince1970: 1_800_000_001)
    private static let policy = ReleasePolicy.studio(variant: .standard, highWater: nil)

    private static var files: URL { ContractTests.directory.appending(component: "release") }

    private static func bytes(_ path: String) throws -> Data {
        try Data(contentsOf: files.appending(path: path))
    }

    func testEveryPublishedVerificationCaseMatchesItsLabel() throws {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let cases = try decoder.decode([TestCase].self, from: Self.bytes("cases.json"))
        XCTAssertEqual(cases.count, 26)
        for row in cases {
            let pinBytes = try Self.bytes(row.pin)
            let manifest = try Self.bytes(row.manifest)
            let signature = try row.signature.map(Self.bytes)

            // Cross-check the independent OpenSSL expectation without invoking OpenSSL.
            let pin = try Wire.decode(ReleasePin.self, from: pinBytes)
            let keyBytes = try XCTUnwrap(Data(base64Encoded: pin.publicKeyBase64))
            let key = try Curve25519.Signing.PublicKey(rawRepresentation: keyBytes)
            XCTAssertEqual(signature.map { key.isValidSignature($0, for: manifest) }, row.openssl, row.label)

            let verifier = EngineReleaseVerifier.testing(pins: [pinBytes], production: row.production)
            let outcome: String
            do {
                let metadata = try verifier.verifyMetadata(manifest, signature: signature,
                                                           policy: row.policy, host: Self.host,
                                                           now: Date(timeIntervalSince1970: row.nowUnix))
                try metadata.verifyArchive(at: Self.files.appending(path: row.archive))
                outcome = "ok"
            } catch let error as ReleaseVerificationError {
                outcome = error.rawValue
            }
            XCTAssertEqual(outcome, row.expected, row.label)
        }
    }

    func testProductionFailsClosedWithoutPinsAndDeniesBothFixtureKeys() throws {
        let manifest = try Self.bytes("documents/valid-stable.json")
        let signature = try Self.bytes("documents/valid-stable.sig")
        assertError(.noTrustedPin) {
            _ = try EngineReleaseVerifier.release.verifyMetadata(manifest, signature: signature, policy: Self.policy)
        }

        for path in ["untrusted-primary.json", "untrusted-alternate.json"] {
            let pin = try Self.bytes(path)
            let relabeled = String(decoding: pin, as: UTF8.self)
                .replacingOccurrences(of: #""fixture""#, with: #""release""#)
                .replacingOccurrences(of: #"untrusted-e2-(primary|alternate)"#,
                                      with: "relabeled", options: .regularExpression)
            let verifier = EngineReleaseVerifier.testing(pins: [Data(relabeled.utf8)], production: true)
            assertError(.invalidKey, path) {
                _ = try verifier.verifyMetadata(manifest, signature: signature, policy: Self.policy)
            }
        }
    }

    func testExactBytesAndSizeBeforeDecodingManifest() throws {
        let verifier = try fixtureVerifier()
        let manifest = try Self.bytes("documents/valid-stable.json")
        let signature = try Self.bytes("documents/valid-stable.sig")
        for changed in [manifest + Data([10]), Data("{".utf8)] {
            assertError(.invalidSignature) {
                _ = try verifier.verifyMetadata(changed, signature: signature, policy: Self.policy)
            }
        }
        assertError(.invalidManifest) {
            _ = try verifier.verifyMetadata(Data(repeating: 32, count: 65_537), signature: signature,
                                            policy: Self.policy)
        }
        assertError(.invalidKey) {
            let oversized = EngineReleaseVerifier.testing(pins: [Data(repeating: 32, count: 65_537)],
                                                         production: false)
            _ = try oversized.verifyMetadata(manifest, signature: signature, policy: Self.policy)
        }
        assertError(.invalidSignature) {
            _ = try verifier.verifyMetadata(manifest, signature: signature.dropLast(), policy: Self.policy)
        }
    }

    func testReleaseDecodingRejectsRoundedNumbersAndTrailingCommas() throws {
        let pin = String(decoding: try Self.bytes("untrusted-primary.json"), as: UTF8.self)
        for token in ["1.000000000000000000000001", "1,", "10e-2", "1e-2000"] {
            let changed = pin.replacingOccurrences(of: #""first_sequence": 1"#,
                                                   with: #""first_sequence": "# + token)
            XCTAssertThrowsError(try Wire.decode(ReleasePin.self, from: Data(changed.utf8)), token)
        }
        let exact = pin.replacingOccurrences(of: #""first_sequence": 1"#,
                                             with: #""first_sequence": 10e-1"#)
        XCTAssertEqual(try Wire.decode(ReleasePin.self, from: Data(exact.utf8)).firstSequence, 1)
    }

    func testPinWindowIncludesTheCompleteManifestAndAllowsItsExactBounds() throws {
        let pin = String(decoding: try Self.bytes("untrusted-primary.json"), as: UTF8.self)
        let manifest = try Self.bytes("documents/valid-stable.json")
        let signature = try Self.bytes("documents/valid-stable.sig")
        for (start, end, fits) in [(1_800_000_000, 1_801_000_000, true),
                                   (1_800_000_001, 1_801_000_000, false),
                                   (1_800_000_000, 1_800_999_999, false)] {
            let amended = pin.replacingOccurrences(of: "1798000000", with: String(start))
                .replacingOccurrences(of: "1815000000", with: String(end))
            let verifier = EngineReleaseVerifier.testing(pins: [Data(amended.utf8)], production: false)
            let verify = {
                try verifier.verifyMetadata(manifest, signature: signature, policy: Self.policy,
                                            host: Self.host, now: Self.clock)
            }
            if fits { XCTAssertNoThrow(try verify()) }
            else { assertError(.invalidKey) { _ = try verify() } }
        }
    }

    func testFreshnessIncludesIssueExcludesExpiryAndCapsLifetimeAtThirtyDays() throws {
        let fixture = String(decoding: try Self.bytes("documents/valid-stable.json"), as: UTF8.self)
        // These unsigned mutations exercise the time rule after decoding, independent of signing.
        let thirtyDays = fixture.replacingOccurrences(of: "1801000000", with: "1802592000")
        let thirtyDaysAndOneSecond = fixture.replacingOccurrences(of: "1801000000", with: "1802592001")
        let valid = try Wire.decode(ReleaseManifest.self, from: Data(thirtyDays.utf8))
        let tooLong = try Wire.decode(ReleaseManifest.self, from: Data(thirtyDaysAndOneSecond.utf8))
        XCTAssertFalse(valid.isFresh(at: Date(timeIntervalSince1970: 1_799_999_999)))
        XCTAssertTrue(valid.isFresh(at: Date(timeIntervalSince1970: 1_800_000_000)))
        XCTAssertTrue(valid.isFresh(at: Date(timeIntervalSince1970: 1_802_591_999.5)))
        XCTAssertFalse(valid.isFresh(at: Date(timeIntervalSince1970: 1_802_592_000)))
        XCTAssertFalse(tooLong.isFresh(at: Self.clock))
    }

    func testRotatedPinAndSignedIDAndTagBinding() throws {
        let verifier = EngineReleaseVerifier.testing(
            pins: try ["untrusted-primary.json", "untrusted-alternate.json"].map(Self.bytes),
            production: false
        )
        let rotated = try verified("valid-rotated-pin", with: verifier, expectedTag: "v0.1.2")
        XCTAssertEqual(rotated.manifest.keyId, "untrusted-e2-alternate")
        XCTAssertEqual(rotated.checkpoint, .init(version: "0.1.2", sequence: 10))
        assertError(.invalidManifest) {
            _ = try verified("valid-rotated-pin", with: verifier, expectedTag: "v0.1.3")
        }

        let pin = String(decoding: try Self.bytes("untrusted-alternate.json"), as: UTF8.self)
        let renamed = pin.replacingOccurrences(of: "untrusted-e2-alternate", with: "other")
        let wrongID = EngineReleaseVerifier.testing(pins: [Data(renamed.utf8)], production: false)
        assertError(.invalidKey) { _ = try verified("valid-rotated-pin", with: wrongID) }
    }

    func testVersionAndSequenceMustBothAdvanceAndArchiveNameMustMatch() throws {
        let verifier = try fixtureVerifier()
        let sameVersion = ReleasePolicy.studio(variant: .standard,
                                              highWater: .init(version: "0.1.2", sequence: 9))
        assertError(.replay) { _ = try verified("valid-stable", with: verifier, policy: sameVersion) }
        let older = ReleasePolicy.studio(variant: .standard, highWater: .init(version: "0.1.1", sequence: 9))
        let metadata = try verified("valid-stable", with: verifier, policy: older)
        assertError(.wrongFilename) {
            try metadata.verifyArchive(
                at: Self.files.appending(path: "archives/resut-engine-0.1.1-macos-arm64-standard.tar.gz")
            )
        }
    }

    func testSemVerPrecedenceAndStudioMinorBoundary() throws {
        let ascending = ["0.1.2-rc.2", "0.1.2-rc.10", "0.1.2-rc.zz", "0.1.2",
                         "0.1.999999999999999999999999999", "0.2.0-0", "0.2.0-rc.1", "0.2.0"]
        let versions = try ascending.map { try XCTUnwrap(ReleaseVersion($0)) }
        XCTAssertEqual(versions.reversed().sorted().map(\.text), ascending)
        XCTAssertEqual(Self.policy.versionBefore, "0.2.0-0")
        for invalid in ["0.1.2-rc.01", "0.01.2", "0.1.2+local", "0.1.2\n"] {
            XCTAssertNil(ReleaseVersion(invalid))
        }
    }

    func testRecordedDiscoveryFiltersAndUsesOnlyOfficialAssetLocations() async throws {
        let resources = try XCTUnwrap(Bundle(for: Self.self).resourceURL)
        let recording = try Data(contentsOf: resources.appending(path: "release-discovery/releases.json"))
        let client = ReleaseDiscovery { request in
            let url = try XCTUnwrap(request.url)
            XCTAssertEqual(url.absoluteString, "https://api.github.com/repos/brampf/resut-engine/releases?per_page=100&page=1")
            return (recording, try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200,
                                                           httpVersion: nil, headerFields: nil)))
        }
        let stable = try await client.candidates()
        XCTAssertEqual(stable.map(\.tag), ["v0.1.2", "v0.1.1"])
        let optedIn = try await client.candidates(allowPrerelease: true)
        XCTAssertEqual(optedIn.map(\.tag), ["v0.1.3-rc.1", "v0.1.2", "v0.1.1"])

        let candidate = try XCTUnwrap(stable.first)
        let releasePath = "https://github.com/brampf/resut-engine/releases/download/v0.1.2/"
        XCTAssertEqual(candidate.manifestURL.absoluteString, releasePath + "release-manifest.json")
        XCTAssertEqual(candidate.signatureURL.absoluteString, releasePath + "release-manifest.sig")
        let verifier = try fixtureVerifier()
        let stableMetadata = try verified("valid-stable", with: verifier, expectedTag: candidate.tag)
        XCTAssertEqual(candidate.archiveURL(for: stableMetadata)?.absoluteString,
                       releasePath + "resut-engine-0.1.2-macos-arm64-standard.tar.gz")
        let downgrade = try verified("downgrade", with: verifier)
        XCTAssertNil(candidate.archiveURL(for: downgrade))
        let older = try XCTUnwrap(stable.last)
        XCTAssertNil(older.archiveURL(for: downgrade))
    }

    func testDiscoveryRejectsNonOfficialResponseAndHTTPFailure() async throws {
        let redirected = ReleaseDiscovery { _ in
            let url = try XCTUnwrap(URL(string: "https://example.invalid/releases"))
            return (Data("[]".utf8), try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200,
                                                                  httpVersion: nil, headerFields: nil)))
        }
        let throttled = ReleaseDiscovery { request in
            let url = try XCTUnwrap(request.url)
            return (Data(), try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 429,
                                                         httpVersion: nil, headerFields: nil)))
        }
        for (client, expected) in [(redirected, ReleaseDiscovery.DiscoveryError.unexpectedResponse),
                                   (throttled, ReleaseDiscovery.DiscoveryError.httpStatus(429))] {
            do {
                _ = try await client.candidates()
                XCTFail("Unexpectedly accepted a failed discovery response")
            } catch let error as ReleaseDiscovery.DiscoveryError {
                XCTAssertEqual(error, expected)
            }
        }
    }

    func testDiscoveryBuildsItsOwnPaginationRequests() async throws {
        let resources = try XCTUnwrap(Bundle(for: Self.self).resourceURL)
        let recording = try Data(contentsOf: resources.appending(path: "release-discovery/releases.json"))
        let rows = try XCTUnwrap(JSONSerialization.jsonObject(with: recording) as? [[String: Any]])
        let draft = try XCTUnwrap(rows.first { $0["draft"] as? Bool == true })
        let fullPage = try JSONSerialization.data(withJSONObject: Array(repeating: draft, count: 100))
        let client = ReleaseDiscovery { request in
            let url = try XCTUnwrap(request.url)
            let base = "https://api.github.com/repos/brampf/resut-engine/releases?per_page=100&page="
            guard [base + "1", base + "2"].contains(url.absoluteString) else {
                throw ReleaseDiscovery.DiscoveryError.unexpectedResponse
            }
            let response = try XCTUnwrap(HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil,
                                                       headerFields: ["Link": "<https://example.invalid>; rel=\"next\""]))
            return (url.absoluteString == base + "1" ? fullPage : recording, response)
        }
        let offers = try await client.candidates()
        XCTAssertEqual(offers.map(\.tag), ["v0.1.2", "v0.1.1"])
    }

    private func fixtureVerifier() throws -> EngineReleaseVerifier {
        try .testing(pins: [Self.bytes("untrusted-primary.json")], production: false)
    }

    private func verified(_ name: String, with verifier: EngineReleaseVerifier,
                          policy: ReleasePolicy = EngineReleaseTests.policy,
                          expectedTag: String? = nil) throws -> EngineReleaseVerifier.VerifiedMetadata {
        try verifier.verifyMetadata(Self.bytes("documents/\(name).json"),
                                    signature: Self.bytes("documents/\(name).sig"),
                                    policy: policy, host: Self.host, now: Self.clock, expectedTag: expectedTag)
    }

    private func assertError(_ expected: ReleaseVerificationError, _ detail: String = "",
                             _ body: () throws -> Void) {
        XCTAssertThrowsError(try body(), detail) { XCTAssertEqual($0 as? ReleaseVerificationError, expected, detail) }
    }
}
