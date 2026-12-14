import Foundation
import XCTest
@testable import ResutStudioCore

final class MockCLITests: XCTestCase {
    func testDiscoveryLifecycleAndLiteralExecutablePath() async throws {
        let harness = try Harness("dirty")
        defer { harness.remove() }
        let client = harness.client
        let version = try await client.version()
        XCTAssertEqual(version.engineVersion, "0.1.3+mock.1")
        XCTAssertTrue(version.dirty)
        let idle = try await client.status()
        XCTAssertEqual(idle.state, .stopped)
        do {
            _ = try await client.discover()
            XCTFail("Expected an unavailable daemon before start.")
        } catch EngineFailure.unavailable(let message) {
            XCTAssertFalse(message.isEmpty)
        }
        let started = try await client.start()
        XCTAssertEqual(started.state, .ready)
        let capabilities = try await client.discover()
        XCTAssertEqual(capabilities.interfaces.cli, [1])
        XCTAssertEqual(capabilities.models.map(\.model), ["example/synthetic-model", "example/optimized-model"])
        XCTAssertFalse(started.hasWork)
        let stopped = try await client.stop()
        XCTAssertEqual(stopped.state, .stopped)
        let status = try await client.status()
        XCTAssertEqual(status.state, .stopped)
    }

    func testIncompatibleVersionAndDiscoveryAndCLIRevisions() async throws {
        for (scenario, reason) in [("version", "0.2.0"), ("discovery", "discovery revision 2"), ("cli", "CLI [2]")] {
            let harness = try Harness(scenario)
            defer { harness.remove() }
            do {
                _ = try await harness.client.start()
                _ = try await harness.client.discover()
                XCTFail("Expected incompatible Engine for \(scenario).")
            } catch EngineFailure.incompatible(let message) {
                XCTAssertTrue(message.contains(reason), message)
                XCTAssertTrue(message.contains("Studio"), message)
            }
        }
    }

    func testMissingCLIAndEnvironmentValidation() throws {
        let harness = try Harness()
        defer { harness.remove() }
        XCTAssertThrowsError(try EngineClient(configuration: .init(), session: harness.client.session)) { error in
            guard case EngineFailure.missingCLI = error else { return XCTFail("Unexpected error: \(error)") }
        }
        for path in ["resut", harness.root.appending(path: "missing").path, harness.root.path] {
            XCTAssertThrowsError(try EngineConfiguration(cliPath: path).resolve())
        }
        for environment in [["RESUT_UNSUPPORTED": "1"], ["PATH": "/bin"], ["RESUT_MODEL_STORE_ROOT": "relative"],
                            ["RESUT_MEMORY_BUDGET_BYTES": "-1"], ["RESUT_MEMORY_BUDGET_BYTES": "0"]] {
            XCTAssertThrowsError(try EngineConfiguration(cliPath: harness.configuration.cliPath, overrides: environment).resolve())
        }
        let valid = EngineConfiguration(cliPath: harness.configuration.cliPath, overrides: [
            "RESUT_RUNTIME_ROOT": harness.root.path, "RESUT_MEMORY_BUDGET_BYTES": "4096"
        ])
        let (_, environment) = try valid.resolve()
        XCTAssertEqual(environment["RESUT_RUNTIME_ROOT"], harness.root.path)
        XCTAssertEqual(environment["RESUT_MEMORY_BUDGET_BYTES"], "4096")
    }

    func testGenerateBothModesAndExportAndSaveVerifiedPNG() async throws {
        let harness = try Harness()
        defer { harness.remove() }
        let client = harness.client
        _ = try await client.start()
        let models = try await client.discover().models
        for model in models {
            let request = try harness.request(model, guidance: model.guidance == nil ? nil : 2.5)
            let recorder = EventRecorder()
            let result = try await client.generate(request) { await recorder.record($0) }
            let events = await recorder.events
            XCTAssertEqual(events.map(\.sequence), [0, 1, 2, 3, 4, 5])
            XCTAssertEqual(events.map(\.event.type), [.queued, .transition, .progress, .progress, .transition, .result])
            XCTAssertEqual(events[1].event.transition?.to, .running)
            XCTAssertEqual(events[3].event.progress?.total, 4)
            XCTAssertEqual(result.outcome.state, .succeeded)
            let status = try await client.jobStatus(result.jobId)
            XCTAssertEqual(status.state, .succeeded)
            XCTAssertEqual(status.request.prompt, request.prompt)
            XCTAssertEqual(result.outcome.effectiveSettings?.profile, model.profiles.first)
            XCTAssertEqual(result.outcome.effectiveSettings?.precision.first?.weights, model.precision.first)
            XCTAssertEqual(result.outcome.effectiveSettings?.guidance, request.parameters.guidance ?? 0)

            let image = try await client.exportPNG(result)
            XCTAssertTrue(image.url.path.hasPrefix(client.session.directory.path + "/"))
            XCTAssertEqual(image.artifact.sha256, "03387165ffd909039b63abd8deecb012b8881296a019fd4dfdcf26e47814ff4b")
            XCTAssertEqual(image.artifact.sizeBytes, 69)
            let bytes = try image.verifiedBytes()
            XCTAssertEqual(bytes.count, 69)
            XCTAssertEqual(Array(bytes.prefix(8)), [137, 80, 78, 71, 13, 10, 26, 10])
            let saved = harness.root.appending(path: "saved.png")
            try image.save(to: saved)
            XCTAssertThrowsError(try image.save(to: client.session.directory.appending(path: "user.png")))
            XCTAssertEqual(try Data(contentsOf: saved), bytes)
            XCTAssertTrue(FileManager.default.fileExists(atPath: image.url.path))
        }
        let leftoverRequests = try FileManager.default.contentsOfDirectory(atPath: client.session.directory.path)
            .filter { $0.hasPrefix("request-") }
        XCTAssertTrue(leftoverRequests.isEmpty)
    }

    func testCancelAJobWithLiveProgress() async throws {
        let harness = try Harness("cancel")
        defer { harness.remove() }
        let client = harness.client
        let request = try await harness.startedRequest()
        let events = EventRecorder()
        let result = try await client.generate(request) { event in
            await events.record(event)
            if event.event.progress?.completed == 1 {
                let status = try await client.status()
                XCTAssertEqual(status.activeJob, event.jobId)
                XCTAssertTrue(status.hasWork)
                let cancellation = try await client.cancel(event.jobId)
                XCTAssertEqual(cancellation.state, .cancelling)
            }
        }
        let recorded = await events.events
        XCTAssertTrue(recorded.contains { $0.event.transition?.to == .running })
        XCTAssertTrue(recorded.contains { $0.event.transition?.to == .cancelling })
        XCTAssertEqual(result.outcome.state, .cancelled)
        XCTAssertEqual(result.outcome.error?.code, .cancelled)
        do {
            _ = try await client.exportPNG(result)
            XCTFail("A cancelled job should have no export.")
        } catch EngineFailure.cancelled {}
    }

    func testBudgetWarningIsAdvisoryAndRefusalIsDistinct() async throws {
        let harness = try Harness()
        defer { harness.remove() }
        _ = try await harness.client.start()
        let capabilities = try await harness.client.discover()
        let model = try XCTUnwrap(capabilities.models.last)
        XCTAssertEqual(model.admissibleMaxSquare, 1536)
        XCTAssertTrue(model.width.contains(2048))
        XCTAssertTrue(model.height.contains(2048))
        XCTAssertFalse(model.exceedsAdmissibleSquare(width: 2048, height: 1024))
        XCTAssertTrue(model.exceedsAdmissibleSquare(width: 2048, height: 2048))
        do {
            _ = try await harness.client.generate(harness.request(model, side: 2048)) { _ in
                XCTFail("The Engine should refuse before queueing.")
            }
            XCTFail("Expected budget refusal.")
        } catch EngineFailure.resourceRefused(let error) {
            XCTAssertEqual(error.code, .resourceRefused)
        }
    }

    func testFailedTerminalResultSurfacesExecutionError() async throws {
        let harness = try Harness("failed")
        defer { harness.remove() }
        let request = try await harness.startedRequest()
        let result = try await harness.client.generate(request) { _ in }
        XCTAssertEqual(result.outcome.state, .failed)
        do {
            _ = try await harness.client.exportPNG(result)
            XCTFail("A failed job should have no export.")
        } catch EngineFailure.failed(let error) {
            XCTAssertEqual(error.code, .executionFailed)
        }
    }

    func testBrokenWatcherResumesKnownJob() async throws {
        let harness = try Harness("reconnect")
        defer { harness.remove() }
        let request = try await harness.startedRequest()
        let recorder = EventRecorder()
        let result = try await harness.client.generate(request) { await recorder.record($0) }
        XCTAssertEqual(result.outcome.state, .succeeded)
        let events = await recorder.events
        XCTAssertEqual(events.map(\.sequence), [0, 1, 2, 3, 5])
        XCTAssertEqual(Set(events.map(\.jobId)), [result.jobId])
    }

    func testLostSubmissionWithoutJobIDAvoidsRetry() async throws {
        let harness = try Harness("lost-submit")
        defer { harness.remove() }
        let request = try await harness.startedRequest()
        do {
            _ = try await harness.client.generate(request) { _ in XCTFail("Unexpected job event.") }
            XCTFail("Expected disconnected submission.")
        } catch EngineFailure.streamLost(let id) {
            XCTAssertNil(id)
        }
    }

    func testSaveRechecksBytesAndNewSessionPreservesExternalExport() async throws {
        let harness = try Harness()
        defer { harness.remove() }
        let request = try await harness.startedRequest()
        let result = try await harness.client.generate(request) { _ in }
        let image = try await harness.client.exportPNG(result)
        let saved = harness.root.appending(path: "saved.png")
        try image.save(to: saved)
        let original = try Data(contentsOf: saved)
        var changed = original
        changed[changed.startIndex] = 0
        try changed.write(to: image.url)
        XCTAssertThrowsError(try image.save(to: saved))
        XCTAssertEqual(try Data(contentsOf: saved), original)
        let session = try Session(directory: harness.client.session.directory, clearPrevious: true)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: session.directory.path), [])
        XCTAssertEqual(try Data(contentsOf: saved), original)
    }

    func testPreferencesRoundTripAndRespectUnsupportedRevision() throws {
        let harness = try Harness()
        defer { harness.remove() }
        let defaults = MemoryDefaults()
        let preferences = Preferences(defaults: defaults)
        XCTAssertEqual(try preferences.load(), EngineConfiguration())
        try preferences.save(harness.configuration)
        XCTAssertEqual(try preferences.load(), harness.configuration)
        defaults.bytes = Data(#"{"revision":2,"engine":{"cliPath":"","overrides":{}}}"#.utf8)
        XCTAssertThrowsError(try preferences.load())
    }

    func testUnverifiedExportsAreRejectedAndRemoved() async throws {
        for scenario in ["bad-size", "bad-digest", "symlink", "unsafe-export-path", "export-denied"] {
            let harness = try Harness(scenario)
            defer { harness.remove() }
            let request = try await harness.startedRequest()
            let result = try await harness.client.generate(request) { _ in }
            do {
                _ = try await harness.client.exportPNG(result)
                XCTFail("Unexpected usable export for \(scenario).")
            } catch EngineFailure.exportRefused(let error) {
                XCTAssertEqual(scenario, "export-denied")
                XCTAssertEqual(error.code, .permissionDenied)
            } catch EngineFailure.protocolError {
                XCTAssertEqual(scenario, "unsafe-export-path")
            } catch EngineFailure.artifactIntegrity {
                XCTAssertTrue(["bad-size", "bad-digest", "symlink"].contains(scenario))
            }
            XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: harness.client.session.directory.path), [])
        }
    }
}

private struct Harness {
    let root: URL
    let configuration: EngineConfiguration
    let client: EngineClient

    init(_ scenario: String = "default") throws {
        let manager = FileManager.default
        let products = Bundle(for: MockCLITests.self).bundleURL.deletingLastPathComponent()
        root = products.appending(path: "MockCLI-\(UUID().uuidString)", directoryHint: .isDirectory)
        let data = root.appending(path: "data ; literal", directoryHint: .isDirectory)
        let executable = root.appending(path: "mock resut ; literal")
        do {
            try manager.createDirectory(at: data, withIntermediateDirectories: true)
            try manager.copyItem(at: ContractTests.directory, to: data.appending(path: "fixtures"))
            try scenario.write(to: data.appending(path: "scenario"), atomically: true, encoding: .utf8)
            try manager.createSymbolicLink(at: executable, withDestinationURL: products.appending(path: "ResutStudioMockCLI"))
            configuration = EngineConfiguration(cliPath: executable.path, overrides: ["RESUT_DATA_ROOT": data.path])
            let session = try Session(directory: root.appending(path: "session ; literal"))
            client = try EngineClient(configuration: configuration, session: session)
        } catch {
            try? manager.removeItem(at: root)
            throw error
        }
    }

    func remove() { try? FileManager.default.removeItem(at: root) }

    func request(_ model: ModelCapability, side: Int = 256, guidance: Double? = nil) throws -> GenerationRequest {
        try GenerationRequest(model: model, prompt: "Pear; $(literal)", width: side, height: side,
                              seed: "ffffffffffffffff", steps: 4, guidance: guidance)
    }

    func startedRequest() async throws -> GenerationRequest {
        _ = try await client.start()
        let capabilities = try await client.discover()
        return try request(XCTUnwrap(capabilities.models.last))
    }
}

private final class MemoryDefaults: UserDefaults {
    var bytes: Data?

    override func data(forKey defaultName: String) -> Data? {
        bytes
    }

    override func set(_ value: Any?, forKey defaultName: String) {
        bytes = value as? Data
    }
}
