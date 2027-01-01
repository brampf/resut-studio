import Darwin
import Foundation
import XCTest
@testable import ResutStudioCore

final class RealEngineTests: XCTestCase {
    func testAllSupportedModelsFromSharedCache() async throws {
        let environment = ProcessInfo.processInfo.environment
        guard environment["RESUT_STUDIO_REAL_ENGINE"] == "1", environment["RESUT_STUDIO_CACHE_CHECK"] == "1" else {
            throw XCTSkip("Requires authorized cached snapshots, separate approval and the shared GPU lock.")
        }
        let root = URL(fileURLWithPath: try XCTUnwrap(environment["RESUT_STUDIO_TEST_ROOT"]))
            .resolvingSymlinksInPath().appending(path: "cache-check")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        let configuration = EngineConfiguration(cliPath: try XCTUnwrap(environment["RESUT_STUDIO_TEST_CLI"]), overrides: [
            "RESUT_MODEL_STORE_ROOT": root.appending(path: "store").path,
            "RESUT_DATA_ROOT": root.appending(path: "d").path,
            "RESUT_RUNTIME_ROOT": root.appending(path: "r").path,
            "HF_HUB_CACHE": try XCTUnwrap(environment["HF_HUB_CACHE"])
        ])
        let client = try EngineClient(configuration: configuration, session: Session(directory: root.appending(path: "session")))
        let initial = try await client.status()
        guard initial.state == .stopped else { return XCTFail("Expected a fresh private Engine.") }
        let version = try await client.version()
        var required: Set<ModelInformation> = [.klein, .zImage, .flux3]
        if ["0.5.", "0.6.", "0.7."].contains(where: version.engineVersion.hasPrefix) {
            required.formUnion([.qwen, .qwenTurbo])
        } else if version.engineVersion.hasPrefix("0.4.") {
            required.insert(.qwen)
        }
        let rows = try await client.models()
        let missing = required.subtracting(rows.compactMap(\.catalog.information))
        guard missing.isEmpty else { return XCTFail("Missing required Engine models: \(missing)") }
        for row in rows {
            guard row.bf16?.source == .cache, row.totalBytes == 0, (row.cacheBytes ?? 0) > 0 else {
                return XCTFail("Expected a complete shared snapshot and no private model bytes for \(row.id).")
            }
        }
        _ = try await client.start()
        do {
            let models = try await client.discover().models
            XCTAssertEqual(Set(models.map(\.id)), Set(rows.map(\.id)))
            for model in models {
                try await checkCachedImage(model, client: client)
            }
        } catch {
            _ = try await client.stop()
            throw error
        }
        let stopped = try await client.stop()
        XCTAssertEqual(stopped.state, .stopped)
        let final = try await client.models()
        XCTAssertEqual(Set(final.map(\.id)), Set(rows.map(\.id)))
        XCTAssertTrue(final.allSatisfy { $0.totalBytes == 0 })
    }

    private func checkCachedImage(_ model: ModelCapability, client: EngineClient) async throws {
        XCTAssertEqual(model.bf16?.source, .cache, model.id)
        XCTAssertEqual(model.storeBytes, 0, model.id)
        let request = try GenerationRequest(model: model, prompt: "A green pear on an oak table.",
            width: 256, height: 256, seed: "000000000000002a")
        if model.isQwen {
            XCTAssertTrue(try XCTUnwrap(model.license).contains("Research and evaluation use only."))
            XCTAssertNil(model.guidance)
            XCTAssertNil(request.parameters.guidance)
            let fitted = try XCTUnwrap(model.fittedSize(width: 1280, height: 720))
            XCTAssertEqual(fitted.width, 1280)
            XCTAssertEqual(fitted.height, 736)
        }

        let recorder = EventRecorder()
        let result = try await client.generate(request) { await recorder.record($0) }
        let events = await recorder.events
        XCTAssertTrue(events.contains { $0.event.type == .progress }, model.id)
        XCTAssertEqual(events.last?.event.type, .result, model.id)
        var estimate = StepEstimate()
        var sawEstimate = false
        for event in events {
            if event.event.type == .progress {
                XCTAssertNotEqual(event.event.generationStage, .other, "\(model.id): \(event.event.stage ?? "missing stage")")
            }
            estimate.update(event)
            if estimate.label != nil { sawEstimate = true }
        }
        let settings = try XCTUnwrap(result.outcome.effectiveSettings, model.id)
        XCTAssertEqual(settings.model, model.model)
        XCTAssertEqual(settings.profile, "reference")
        if model.isQwen {
            XCTAssertTrue(sawEstimate, "Expected a remaining-time estimate during Qwen drawing steps.")
            XCTAssertEqual(settings.steps, model.model == CatalogModel.qwenTurbo ? 8 : 40)
            XCTAssertEqual(settings.guidance, 0) // The result schema requires a number even without guidance.
        }
        let image = try await client.exportPNG(result)
        XCTAssertEqual(image.artifact.image?.width, 256)
        XCTAssertEqual(image.artifact.image?.height, 256)
        XCTAssertFalse(try image.verifiedBytes().isEmpty)
    }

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

        var areaProbe: (ModelCapability, Int, Int)?
        var memoryProbe: (ModelCapability, Int)?
        for model in models {
            let admitted = try XCTUnwrap(model.admissibleMaxSquare)
            XCTAssertTrue(model.allowsSize(width: 256, height: 256))
            guard model.allowsSize(width: admitted, height: admitted) else {
                XCTFail("The advertised square must fit the model’s dimensions and pixel cap.")
                return
            }
            XCTAssertFalse(model.exceedsAdmissibleSquare(width: 256, height: 256))
            XCTAssertFalse(model.exceedsAdmissibleSquare(width: admitted, height: admitted))

            let widest = model.width.max - model.width.max % model.width.multipleOf
            let tallest = model.height.max - model.height.max % model.height.multipleOf
            if areaProbe == nil, model.exceedsImageArea(width: widest, height: tallest) {
                areaProbe = (model, widest, tallest)
            }
            if memoryProbe == nil {
                let upper = min(widest, tallest)
                // Look for an aligned square above the estimate so grid rounding does not
                // turn a rectangle just above the estimate into an admissible probe.
                let candidates = stride(from: admitted, through: upper, by: model.width.multipleOf)
                if let side = candidates.dropFirst().first(where: {
                    model.allowsSize(width: $0, height: $0) &&
                    model.exceedsAdmissibleSquare(width: $0, height: $0)
                }) {
                    memoryProbe = (model, side)
                }
            }
        }

        // Check refusals on the fresh isolated daemon before a generation can change residency.
        if let (model, width, height) = areaProbe {
            let probe = try request(model, side: 256).withWireSize(width: width, height: height)
            do {
                // Send the deliberate out-of-range probe outside Studio's submission guard.
                _ = try await runCopiedInvocation(client.reproduction(of: probe).invocation, temporaryDirectory: root)
                XCTFail("Expected a pixel-cap refusal")
            } catch EngineFailure.command(let error) {
                XCTAssertEqual(error.code, .invalidInput)
                XCTAssertEqual(error.context.field, "/height")
                print("S11 \(model.model) \(width)x\(height): invalid_input on /height")
            }
        } else {
            print("S11 pixel-cap refusal not covered: no model advertises a cap below its largest rectangle.")
        }
        if let (model, side) = memoryProbe {
            do {
                _ = try await client.generate(request(model, side: side)) { _ in
                    XCTFail("A budget refusal should occur before queueing.")
                }
                XCTFail("Expected a resource refusal")
            } catch EngineFailure.resourceRefused(let error) {
                XCTAssertEqual(error.code, .resourceRefused)
                print("S11 \(model.model) \(side)x\(side): resource_refused")
            }
        } else {
            print("S11 memory refusal not covered: no aligned square fits the geometry above the advertised estimate.")
        }

        for model in models {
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
            print("S2 verified \(model.model) 256x256, \(recorded.count) events, \(result.outcome.measurements?.count ?? 0) measurements, copied invocation matched, \(image.artifact.sizeBytes) bytes, SHA-256 \(image.artifact.sha256)")
        }

        let model = models[0]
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

extension GenerationRequest {
    // Exercise Engine validation independently of the client's checked initializer.
    func withWireSize(width: Int, height: Int) throws -> GenerationRequest {
        var wire = try XCTUnwrap(JSONSerialization.jsonObject(with: Wire.encode(self)) as? [String: Any])
        wire["width"] = width
        wire["height"] = height
        return try Wire.decode(GenerationRequest.self, from: JSONSerialization.data(withJSONObject: wire))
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
    if let failure = try? Wire.decode(StructuredError.self, from: bytes) { throw EngineFailure(engine: failure) }
    if let failure = try? Wire.decode(IPCResponse.self, from: bytes).reply.error { throw EngineFailure(engine: failure) }
    guard exit == 0 else { throw EngineFailure.exitStatus(exit ?? -1, submissionUnconfirmed: false) }
    let result = try Wire.decode(GenerationResult.self, from: bytes)
    try result.outcome.validate()
    return result
}

actor EventRecorder {
    private(set) var events: [JobEvent] = []
    func record(_ event: JobEvent) { events.append(event) }
}
