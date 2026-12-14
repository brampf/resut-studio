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
        let session = try Session(directory: root.appending(path: "session"))
        let client = try EngineClient(configuration: EngineConfiguration(cliPath: executable, overrides: [
            "RESUT_MODEL_STORE_ROOT": store,
            "RESUT_DATA_ROOT": root.appending(path: "d").path,
            "RESUT_RUNTIME_ROOT": root.appending(path: "r").path
        ]), session: session)

        let before = try await client.version()
        print("S1 discovery \(String(decoding: try Wire.encode(before), as: UTF8.self))")
        let initialStatus = try await client.status()
        XCTAssertEqual(initialStatus.state, .stopped)
        let started = try await client.start()
        do {
            XCTAssertEqual(started.state, .ready)
            let capabilities = try await client.discover()
            print("S1 daemon \(String(decoding: try Wire.encode(capabilities.engine), as: UTF8.self))")
            try await exercise(client, capabilities: capabilities)
        } catch {
            do {
                let stopped = try await client.stop()
                print("S1 cleanup stop \(stopped.state.rawValue)")
            } catch {
                XCTFail("Isolated Engine cleanup failed: \(error.localizedDescription)")
            }
            throw error
        }
        let stopped = try await client.stop()
        XCTAssertEqual(stopped.state, .stopped)
        let finalStatus = try await client.status()
        XCTAssertEqual(finalStatus.state, .stopped)
        print("S1 stop confirmed")
    }

    private func exercise(_ client: EngineClient, capabilities: Capabilities) async throws {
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
            let result = try await client.generate(request(model, side: 256)) { await events.record($0) }
            let recorded = await events.events
            XCTAssertEqual(recorded.first?.event.type, .queued)
            XCTAssertTrue(recorded.contains { $0.event.transition?.to == .running })
            XCTAssertTrue(recorded.contains { $0.event.type == .progress })
            XCTAssertEqual(recorded.last?.event.type, .result)
            XCTAssertEqual(result.outcome.state, .succeeded)
            XCTAssertEqual(result.outcome.effectiveSettings?.model, model.model)
            let image = try await client.exportPNG(result)
            XCTAssertEqual(image.artifact.image, Artifact.Image(width: 256, height: 256))
            let saved = client.session.directory.deletingLastPathComponent().appending(path: "saved.png")
            try image.save(to: saved)
            XCTAssertEqual(try Data(contentsOf: saved), try image.verifiedBytes())
            try FileManager.default.removeItem(at: saved)
            print("S1 verified \(model.model) 256x256, \(recorded.count) events, admissible square \(admitted), \(image.artifact.sizeBytes) bytes, SHA-256 \(image.artifact.sha256)")
        }

        let model = models[0]
        do {
            _ = try await client.generate(request(model, side: 2048)) { _ in
                XCTFail("A budget refusal should occur before queueing.")
            }
            XCTFail("Expected a resource refusal")
        } catch EngineFailure.resourceRefused(let error) {
            XCTAssertEqual(error.code, .resourceRefused)
            print("S1 2048x2048: resource_refused")
        }

        let events = EventRecorder()
        let cancelResult = try await client.generate(request(model, side: 256, steps: model.steps?.max)) { event in
            await events.record(event)
            if event.event.transition?.to == .running {
                let snapshot = try await client.cancel(event.jobId)
                XCTAssertTrue([.cancelling, .cancelled].contains(snapshot.state))
            }
        }
        let cancelledEvents = await events.events
        XCTAssertTrue(cancelledEvents.contains { $0.event.transition?.to == .running })
        XCTAssertEqual(cancelResult.outcome.state, .cancelled)
        XCTAssertEqual(cancelResult.outcome.error?.code, .cancelled)
        print("S1 running job cancelled")
    }
}

actor EventRecorder {
    private(set) var events: [JobEvent] = []
    func record(_ event: JobEvent) { events.append(event) }
}
