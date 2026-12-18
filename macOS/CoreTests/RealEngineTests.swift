import Darwin
import Foundation
import XCTest
@testable import ResutStudioCore

final class RealEngineTests: XCTestCase {
    func testRealEngineJourney() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard environment["RESUT_STUDIO_REAL_ENGINE"] == "1" else {
            throw XCTSkip("Set RESUT_STUDIO_REAL_ENGINE=1 under the shared GPU lock.")
        }
        let root = URL(fileURLWithPath: try XCTUnwrap(environment["RESUT_STUDIO_TEST_ROOT"]))
            .resolvingSymlinksInPath()
        let store = try XCTUnwrap(environment["RESUT_STUDIO_TEST_STORE"])
        let executable = try XCTUnwrap(environment["RESUT_STUDIO_TEST_CLI"])
        let manager = FileManager.default
        for name in ["d", "r"] {
            try manager.createDirectory(at: root.appending(path: name), withIntermediateDirectories: false,
                                        attributes: [.posixPermissions: 0o700])
        }
        let session = try Session(directory: root.appending(path: "session"))
        let client = try EngineClient(configuration: EngineConfiguration(cliPath: executable, overrides: [
            "RESUT_MODEL_STORE_ROOT": store,
            "RESUT_DATA_ROOT": root.appending(path: "d").path,
            "RESUT_RUNTIME_ROOT": root.appending(path: "r").path
        ]), session: session)

        let before = try await client.version()
        print("S2 discovery \(String(decoding: try Wire.encode(before), as: UTF8.self))")
        let initialStatus = try await client.status()
        XCTAssertEqual(initialStatus.state, .stopped)
        let started = try await client.start()
        do {
            XCTAssertEqual(started.state, .ready)
            let capabilities = try await client.discover()
            print("S2 daemon \(String(decoding: try Wire.encode(capabilities.engine), as: UTF8.self))")
            try await exercise(client, capabilities: capabilities, root: root)
        } catch {
            do {
                let stopped = try await client.stop()
                print("S2 cleanup stop \(stopped.state.rawValue)")
            } catch {
                XCTFail("Isolated Engine cleanup failed: \(error.localizedDescription)")
            }
            throw error
        }
        let stopped = try await client.stop()
        XCTAssertEqual(stopped.state, .stopped)
        let finalStatus = try await client.status()
        XCTAssertEqual(finalStatus.state, .stopped)
        print("S2 stop confirmed")
    }

    private func exercise(_ client: EngineClient, capabilities: Capabilities, root: URL) async throws {
        let requestedModels = ["black-forest-labs/FLUX.2-klein-4B", "Tongyi-MAI/Z-Image-Turbo"]
        let models = try requestedModels.map { id in
            try XCTUnwrap(capabilities.models.first(where: { $0.model == id && $0.canGenerate }))
        }
        let prompt = "A ripe green pear on a white ceramic plate, soft window light, still life photograph."
        func request(_ model: ModelCapability, side: Int, steps: Int? = nil) throws -> GenerationRequest {
            try GenerationRequest(model: model, prompt: prompt, width: side, height: side,
                                  seed: "000000000000002a", steps: steps)
        }

        for model in models {
            XCTAssertTrue(model.width.contains(256))
            XCTAssertTrue(model.height.contains(2048))
            let admitted = try XCTUnwrap(model.admissibleMaxSquare)
            XCTAssertTrue((256..<2048).contains(admitted))
            XCTAssertFalse(model.exceedsAdmissibleSquare(width: 256, height: 256))
            XCTAssertTrue(model.exceedsAdmissibleSquare(width: 2048, height: 2048))
            let events = EventRecorder()
            let request = try request(model, side: 256)
            let result = try await client.generate(request) { await events.record($0) }
            let recorded = await events.events
            XCTAssertEqual(recorded.first?.event.type, .queued)
            XCTAssertTrue(recorded.contains { $0.event.transition?.to == .running })
            XCTAssertTrue(recorded.contains { $0.event.type == .progress })
            XCTAssertEqual(recorded.last?.event.type, .result)
            XCTAssertEqual(result.outcome.state, .succeeded)
            XCTAssertEqual(result.outcome.effectiveSettings?.model, model.model)
            let image = try await client.exportPNG(result)
            let reproduction = try client.reproduction(of: request)
            let copy = try await runCopiedInvocation(reproduction.invocation, temporaryDirectory: root)
            XCTAssertNotEqual(copy.jobId, result.jobId)
            XCTAssertEqual(copy.engine.binarySha256, result.engine.binarySha256)
            XCTAssertEqual(copy.outcome.effectiveSettings?.seed, result.outcome.effectiveSettings?.seed)
            let replayed = try await client.exportPNG(copy)
            XCTAssertEqual(replayed.artifact.sha256, image.artifact.sha256)
            XCTAssertEqual(try replayed.verifiedBytes(), try image.verifiedBytes())
            XCTAssertEqual(image.artifact.image, Artifact.Image(width: 256, height: 256))
            let saved = client.session.directory.deletingLastPathComponent().appending(path: "saved.png")
            try image.save(to: saved)
            XCTAssertEqual(try Data(contentsOf: saved), try image.verifiedBytes())
            try FileManager.default.removeItem(at: saved)
            print("S2 verified \(model.model) 256x256, \(recorded.count) events, \(result.outcome.measurements?.count ?? 0) measurements, copied invocation matched, admissible square \(admitted), \(image.artifact.sizeBytes) bytes, SHA-256 \(image.artifact.sha256)")
        }

        let model = models[0]
        do {
            _ = try await client.generate(request(model, side: 2048)) { _ in
                XCTFail("A budget refusal should occur before queueing.")
            }
            XCTFail("Expected a resource refusal")
        } catch EngineFailure.resourceRefused(let error) {
            XCTAssertEqual(error.code, .resourceRefused)
            print("S2 2048x2048: resource_refused")
        }

        let pid = try await daemonPID(runtimeRoot: root.appending(path: "r"))
        let events = EventRecorder()
        let interrupted = try await client.generate(request(model, side: 1024, steps: model.steps?.max)) { event in
            await events.record(event)
            if event.event.transition?.to == .running {
                guard kill(pid, SIGKILL) == 0 else {
                    throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
                }
                try await Self.restartAfterCrash(client)
            }
        }
        let recorded = await events.events
        XCTAssertTrue(recorded.contains { $0.event.transition?.to == .running })
        XCTAssertEqual(interrupted.outcome.state, .interrupted)
        XCTAssertEqual(interrupted.outcome.error?.code, .interrupted)
        let durable = try await client.jobStatus(interrupted.jobId)
        XCTAssertEqual(durable.state, .interrupted)
        print("S2 acknowledged running job interrupted after daemon restart")
    }
    private static func restartAfterCrash(_ client: EngineClient) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(10))
        while ContinuousClock.now < deadline {
            // A status RPC can race the exiting daemon and lose its response.
            if let status = try? await client.status(), status.state == .stopped {
                let restarted = try await client.start()
                XCTAssertEqual(restarted.state, .ready)
                return
            }
            try await Task.sleep(for: .milliseconds(50))
        }
        throw EngineFailure.protocolError("The isolated daemon did not reach stopped after interruption.")
    }

    private func daemonPID(runtimeRoot: URL) async throws -> pid_t {
        // Identify only the daemon listening on this test's private endpoint.
        let lsof = try CLIProcess(executable: URL(fileURLWithPath: "/usr/sbin/lsof"), environment: [:])
        let endpoint = runtimeRoot.appending(path: "s").path
        var matches: Set<pid_t> = []
        for try await output in lsof.run(["-nP", "-a", "-c", "resutd", "-U", "-Fpn"], limit: 1_048_576, timeout: 10) {
            guard case .data(let data) = output else { continue }
            var pid: pid_t?
            for line in String(decoding: data, as: UTF8.self).split(separator: "\n") {
                if line.first == "p" { pid = pid_t(line.dropFirst()) }
                if line == "n" + endpoint, let pid, pid > 1 { matches.insert(pid) }
            }
        }
        XCTAssertEqual(matches.count, 1, "Expected one daemon for the isolated endpoint.")
        return try XCTUnwrap(matches.first)
    }

}

func runCopiedInvocation(_ invocation: String, temporaryDirectory: URL) async throws -> GenerationResult {
    let shell = try CLIProcess(executable: URL(fileURLWithPath: "/bin/sh"),
                               environment: ["TMPDIR": temporaryDirectory.path])
    var bytes = Data()
    var exit: Int32?
    for try await output in shell.run(["-c", invocation], limit: 1_048_576, timeout: 180) {
        switch output {
        case .data(let data): bytes = data
        case .exit(let code): exit = code
        }
    }
    guard exit == 0 else { throw EngineFailure.exitStatus(exit ?? -1, submissionUnconfirmed: false) }
    let result = try Wire.decode(GenerationResult.self, from: bytes)
    try result.outcome.validate()
    return result
}

actor EventRecorder {
    private(set) var events: [JobEvent] = []
    func record(_ event: JobEvent) { events.append(event) }
}
