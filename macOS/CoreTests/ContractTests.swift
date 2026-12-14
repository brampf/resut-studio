import Foundation
import XCTest
@testable import ResutStudioCore

final class ContractTests: XCTestCase {
    struct Fixture: Decodable {
        let label: String
        let valid: Bool
        let instance: ContractJSON
    }

    static var directory: URL {
        Bundle(for: ContractTests.self).resourceURL!.appending(path: "fixtures")
    }

    func testEveryPinnedFixtureMatchesItsLabel() throws {
        let files = try FileManager.default.contentsOfDirectory(at: Self.directory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }
        XCTAssertEqual(files.count, 20)
        let types: [String: any ContractDocument.Type] = [
            ReleaseManifest.schemaName: ReleaseManifest.self,
            ReleasePin.schemaName: ReleasePin.self,
            BuildIdentity.schemaName: BuildIdentity.self,
            Capabilities.schemaName: Capabilities.self,
            DaemonStatus.schemaName: DaemonStatus.self,
            GenerationRequest.schemaName: GenerationRequest.self,
            GenerationResult.schemaName: GenerationResult.self,
            IPCResponse.schemaName: IPCResponse.self,
            JobEvent.schemaName: JobEvent.self,
            JobSnapshot.schemaName: JobSnapshot.self,
            JobSubmission.schemaName: JobSubmission.self,
            JobEvent.Transition.schemaName: JobEvent.Transition.self,
            StructuredError.schemaName: StructuredError.self
        ]
        for file in files.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            let name = file.deletingPathExtension().lastPathComponent
            let rows = try JSONDecoder().decode([Fixture].self, from: Data(contentsOf: file))
            XCTAssertFalse(rows.isEmpty, name)
            for row in rows {
                let testCase = "\(name)/\(row.label)"
                let bytes = try JSONEncoder().encode(row.instance)
                let decode = {
                    _ = try ContractSchema.decodeDocument(name, from: bytes)
                    if let type = types[name] { _ = try Wire.decode(type, from: bytes) }
                }
                if row.valid {
                    XCTAssertNoThrow(try decode(), testCase)
                } else {
                    XCTAssertThrowsError(try decode(), testCase)
                }
            }
        }
    }

    func testNonObjectsAndUnknownRevisionsAreRejected() throws {
        for bytes in ["[]", "\"text\"", "null", "42"] {
            XCTAssertThrowsError(try Wire.decode(DaemonStatus.self, from: Data(bytes.utf8)))
        }
        let unknown = Data(#"{"event_revision":2,"job_id":"job","sequence":0,"timestamp_unix_ms":0,"event":{"type":"queued"}}"#.utf8)
        XCTAssertThrowsError(try Wire.decode(JobEvent.self, from: unknown))
    }

    func testRepeatedJSONMemberNamesAreRejectedAfterUnescaping() throws {
        let repeated = Data(#"{"event_revision":1,"event_\u0072evision":1,"job_id":"job","sequence":0,"timestamp_unix_ms":0,"event":{"type":"queued"}}"#.utf8)
        XCTAssertThrowsError(try Wire.decode(JobEvent.self, from: repeated))
    }

    func testBuildIdentitySyntaxAndVersionRange() throws {
        let bytes = try fixtureData("build-identity", "version-with-build-metadata")
        let identity = try Wire.decode(BuildIdentity.self, from: bytes)
        XCTAssertThrowsError(try identity.checkCompatibility())

        let cases = ["0.0.9": false, "0.1.0": true, "0.1.0+local": true,
                     "0.1.7-alpha.1": true, "0.1.99": true,
                     "0.2.0-rc.1": false, "0.2.0": false, "1.0.0": false]
        for (version, supported) in cases {
            let data = Data(String(decoding: bytes, as: UTF8.self)
                .replacingOccurrences(of: identity.engineVersion, with: version).utf8)
            let candidate = try Wire.decode(BuildIdentity.self, from: data)
            if supported { XCTAssertNoThrow(try candidate.checkCompatibility(), version) }
            else { XCTAssertThrowsError(try candidate.checkCompatibility(), version) }
        }
    }

    func testAdvertisedGeometryAndParameterRules() throws {
        let data = try fixtureData("capabilities", "minimal")
        let model = try XCTUnwrap(Wire.decode(Capabilities.self, from: data).models.first)
        XCTAssertTrue(model.width.contains(256))
        XCTAssertTrue(model.width.contains(2048))
        XCTAssertFalse(model.width.contains(257))
        XCTAssertFalse(model.width.contains(2064))
        XCTAssertFalse(model.exceedsAdmissibleSquare(width: 2048, height: 2048))

        let seed = "ffffffffffffffff"
        let request = try GenerationRequest(model: model, prompt: "Pear", width: 2048, height: 256, seed: seed, steps: 4)
        let encoded = try Wire.encode(request)
        let roundTrip = try Wire.decode(GenerationRequest.self, from: encoded)
        XCTAssertEqual(roundTrip.seed, seed)
        XCTAssertEqual(roundTrip.profile, "reference")
        XCTAssertEqual(roundTrip.parameters.precision, "bf16")
        XCTAssertEqual(roundTrip.parameters.steps, 4)
        XCTAssertNil(roundTrip.parameters.guidance)

        XCTAssertThrowsError(try GenerationRequest(model: model, prompt: " ", width: 256, height: 256, seed: seed))
        XCTAssertThrowsError(try GenerationRequest(model: model, prompt: "Pear", width: 255, height: 256, seed: seed))
        XCTAssertThrowsError(try GenerationRequest(model: model, prompt: "Pear", width: 256, height: 256, seed: "100"))
        XCTAssertThrowsError(try GenerationRequest(model: model, prompt: "Pear", width: 256, height: 256, seed: seed, guidance: 1))
        XCTAssertThrowsError(try GenerationRequest(model: model, prompt: "Pear", width: 256, height: 256, seed: seed, steps: 51))
    }

    private func fixtureData(_ schema: String, _ label: String) throws -> Data {
        let file = Self.directory.appending(path: "\(schema).json")
        let fixtures = try JSONDecoder().decode([Fixture].self, from: Data(contentsOf: file))
        return try JSONEncoder().encode(XCTUnwrap(fixtures.first { $0.label == label }).instance)
    }
}
