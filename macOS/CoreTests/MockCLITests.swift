import Foundation
import Darwin
import XCTest
@testable import ResutStudioCore

final class MockCLITests: XCTestCase {
    private let legacyModels = [
        CatalogModel(model: "black-forest-labs/FLUX.2-klein-4B", revision: "e7b7dc27f91deacad38e78976d1f2b499d76a294"),
        CatalogModel(model: "Tongyi-MAI/Z-Image-Turbo", revision: "f332072aa78be7aecdf3ee76d5c247082da564a6")
    ]

    @MainActor
    func testPromptCountUsesOnlyStdinAndOnlyCurrentRefusalsBlock() async throws {
        let harness = try Harness("models-cache")
        defer { harness.remove() }
        let models = try await harness.client.models()
        let flux = try XCTUnwrap(models.first { $0.model == CatalogModel.flux3 }).catalog
        let counter = PromptCounter()
        func request(_ model: CatalogModel, _ text: String) -> PromptCounter.Request {
            .init(client: harness.client, service: nil, model: model, prompt: text)
        }

        try Data().write(to: harness.data.appending(path: "record-commands"))
        let long = String(repeating: "🌊 tide\n", count: 4500)
        let refused = request(flux, long)
        await counter.update(refused)
        XCTAssertEqual(counter.display?.tokens, 9000)
        XCTAssertNotNil(counter.blocker(for: refused))
        let log = try String(contentsOf: harness.data.appending(path: "commands"), encoding: .utf8)
        XCTAssertEqual(log, "prompt count --model \(flux.model) --revision \(flux.revision) --json\n")
        let edited = request(flux, "short")
        let ignored = request(legacyModels[0], long)
        XCTAssertEqual(counter.display(for: edited)?.tokens, 9000)
        XCTAssertNil(counter.display(for: ignored))
        XCTAssertNil(counter.blocker(for: edited))
        XCTAssertNil(counter.blocker(for: ignored))
        XCTAssertNil(counter.limit(for: ignored))
        let pending = Task { await counter.update(edited) }
        await Task.yield()
        XCTAssertEqual(counter.display?.tokens, 9000)
        pending.cancel()
        await pending.value
        await counter.update(ignored)
        XCTAssertEqual(counter.display?.overLimit, .ignored)
        XCTAssertNil(counter.blocker(for: ignored))
        XCTAssertEqual(counter.limit(for: edited)?.maxTokens, 8178)
        await counter.update(nil)
        XCTAssertNil(counter.display)
        XCTAssertNil(counter.blocker(for: refused))
    }

    @MainActor
    func testPromptCountKeepsUpWithFiveSecondsOfContinuousTyping() async throws {
        let harness = try Harness("prompt-typing")
        defer { harness.remove() }
        _ = try await harness.client.version()
        try Data().write(to: harness.data.appending(path: "record-commands"))
        let counter = PromptCounter()
        var delays: [Duration] = []
        counter.sleep = { delay in
            delays.append(delay)
            try await Task.sleep(for: delay)
        }
        var task: Task<Void, Never>?
        var updates = Set<Int>()
        let model = legacyModels[0]
        let deadline = ContinuousClock.now + .seconds(5)
        var words = 0
        while ContinuousClock.now < deadline {
            words += 1
            let request = PromptCounter.Request(client: harness.client, service: nil, model: model,
                                                prompt: String(repeating: "rain ", count: words))
            task?.cancel()
            task = Task { await counter.update(request) }
            try await Task.sleep(for: .milliseconds(50))
            if words == 1 { XCTAssertTrue(delays.isEmpty) }
            if let count = counter.display(for: request) {
                updates.insert(count.tokens)
            } else {
                XCTAssertTrue(updates.isEmpty)
            }
        }
        XCTAssertGreaterThanOrEqual(updates.count, 8)
        await task?.value
        XCTAssertEqual(counter.display?.tokens, words)
        XCTAssertLessThanOrEqual(try harness.promptCalls(), 14)
        XCTAssertFalse(FileManager.default.fileExists(atPath: harness.data.appending(path: "overlap").path))
    }

    @MainActor
    func testPromptCountDuringGenerationOnlyRunsPromptCount() async throws {
        let harness = try Harness("cancel")
        defer { harness.remove() }
        let request = try await harness.startedRequest()
        let model = CatalogModel(model: request.model, revision: request.revision)
        let counter = PromptCounter()
        let result = try await harness.client.generate(request) { event in
            guard event.event.drawingSteps?.completed == 1 else { return }
            let status = try await harness.client.status()
            XCTAssertEqual(status.activeJob, event.jobId)
            try Data().write(to: harness.data.appending(path: "record-commands"))
            await counter.update(.init(client: harness.client, service: status.engine, model: model, prompt: "next image"))
            let log = try String(contentsOf: harness.data.appending(path: "commands"), encoding: .utf8)
            XCTAssertEqual(log, "prompt count --model \(model.model) --revision \(model.revision) --json\n")
            let after = try await harness.client.status()
            XCTAssertEqual(after.activeJob, event.jobId)
            _ = try await harness.client.cancel(event.jobId)
        }
        XCTAssertEqual(result.outcome.state, .cancelled)
        XCTAssertEqual(counter.display?.tokens, 2)
    }

    @MainActor
    func testPromptCountSurvivesServiceChangesAndFailedRefresh() async throws {
        let harness = try Harness()
        defer { harness.remove() }
        let counter = PromptCounter()
        counter.sleep = { _ in }
        let model = legacyModels[0]
        let stopped = PromptCounter.Request(client: harness.client, service: nil, model: model, prompt: "one")
        await counter.update(stopped)
        let service = try await harness.client.start().engine
        let running = PromptCounter.Request(client: harness.client, service: service, model: model, prompt: "one")
        XCTAssertEqual(counter.display(for: running)?.tokens, 1)
        try harness.scenario("prompt-missing")
        await counter.update(running)
        XCTAssertEqual(counter.display(for: running)?.tokens, 1)
        try harness.scenario("default")
        await counter.update(.init(client: harness.client, service: service, model: model, prompt: "two words"))
        XCTAssertEqual(counter.display(for: stopped)?.tokens, 2)
    }

    @MainActor
    func testPromptCountRetriesOnceAndKeepsThePreviousCountUntilAnswered() async throws {
        let harness = try Harness()
        defer { harness.remove() }
        let counter = PromptCounter()
        let model = legacyModels[0]
        await counter.update(.init(client: harness.client, service: nil, model: model, prompt: "one"))
        try harness.scenario("prompt-missing")
        try Data().write(to: harness.data.appending(path: "record-commands"))
        var delays: [Duration] = []
        counter.sleep = { [weak counter] delay in
            delays.append(delay)
            XCTAssertEqual(counter?.display?.tokens, 1)
            if delay == .seconds(2) { try harness.scenario("default") }
        }
        await counter.update(.init(client: harness.client, service: nil, model: model, prompt: "two words"))
        XCTAssertEqual(delays.filter { $0 >= .seconds(1) }, [.seconds(2)])
        XCTAssertEqual(try harness.promptCalls(), 2)
        XCTAssertEqual(counter.display?.tokens, 2)
    }

    @MainActor
    func testPromptCountStopsAfterThreeFailures() async throws {
        let harness = try Harness("prompt-missing")
        defer { harness.remove() }
        try Data().write(to: harness.data.appending(path: "record-commands"))
        let counter = PromptCounter()
        var delays: [Duration] = []
        counter.sleep = { delays.append($0) }
        let request = PromptCounter.Request(client: harness.client, service: nil, model: legacyModels[0], prompt: "one")
        await counter.update(request)
        XCTAssertEqual(delays, [.seconds(2), .seconds(5)])
        XCTAssertEqual(try harness.promptCalls(), 3)
        XCTAssertNil(counter.display)
        XCTAssertTrue(counter.canCount(request))
    }

    @MainActor
    func testEditingDuringPromptRetryCountsNewTextImmediately() async throws {
        let harness = try Harness("prompt-missing")
        defer { harness.remove() }
        try Data().write(to: harness.data.appending(path: "record-commands"))
        let counter = PromptCounter()
        let model = legacyModels[0]
        counter.sleep = { [weak counter] delay in
            XCTAssertEqual(delay, .seconds(2))
            try harness.scenario("default")
            counter?.sleep = { _ in XCTFail("New text should not wait for a retry") }
            await counter?.update(.init(client: harness.client, service: nil, model: model, prompt: "two words"))
        }
        await counter.update(.init(client: harness.client, service: nil, model: model, prompt: "one"))
        XCTAssertEqual(try harness.promptCalls(), 2)
        XCTAssertEqual(counter.display?.tokens, 2)
    }

    @MainActor
    func testChangingModelWhileWaitingStopsTheOldPromptRetry() async throws {
        let harness = try Harness()
        defer { harness.remove() }
        let counter = PromptCounter()
        let first = legacyModels[0]
        await counter.update(.init(client: harness.client, service: nil, model: first, prompt: "one"))
        try harness.scenario("prompt-missing")
        try Data().write(to: harness.data.appending(path: "record-commands"))
        let next = PromptCounter.Request(client: harness.client, service: nil, model: legacyModels[1], prompt: "new model")
        counter.sleep = { [weak counter] delay in
            guard delay == .seconds(2), let counter else { return }
            counter.sleep = { [weak counter] delay in
                XCTAssertEqual(delay, .seconds(2))
                XCTAssertNil(counter?.display)
                try harness.scenario("default")
            }
            await counter.update(next)
        }
        await counter.update(.init(client: harness.client, service: nil, model: first, prompt: "edited"))
        XCTAssertEqual(try harness.promptCalls(), 3)
        XCTAssertEqual(counter.display?.tokens, 2)
        XCTAssertEqual(counter.display?.model, next.model.model)
    }

    @MainActor
    func testCancellingPromptDuringRetryDelayStopsAfterOneCall() async throws {
        let harness = try Harness("prompt-missing")
        defer { harness.remove() }
        try Data().write(to: harness.data.appending(path: "record-commands"))
        let counter = PromptCounter()
        let request = PromptCounter.Request(client: harness.client, service: nil, model: legacyModels[0], prompt: "one")
        let task = Task { await counter.update(request) }
        counter.sleep = { delay in
            if delay == .seconds(2) { task.cancel() }
        }
        await task.value
        XCTAssertTrue(task.isCancelled)
        XCTAssertEqual(try harness.promptCalls(), 1)
        XCTAssertNil(counter.display)
    }

    @MainActor
    func testStructuredUnknownPromptCommandIsCalledOnlyOnce() async throws {
        let old = try Harness("prompt-old")
        defer { old.remove() }
        try Data().write(to: old.data.appending(path: "record-commands"))
        let counter = PromptCounter()
        counter.sleep = { _ in XCTFail("An unsupported command should not wait or retry") }
        for text in ["one", "two"] {
            await counter.update(.init(client: old.client, service: nil, model: legacyModels[0], prompt: text))
        }
        XCTAssertEqual(try old.promptCalls(), 1)
    }

    @MainActor
    func testUnknownPromptCommandIsRememberedOnlyForThatExecutable() async throws {
        let old = try Harness("prompt-usage")
        defer { old.remove() }
        let current = try Harness("prompt-missing")
        defer { current.remove() }
        let counter = PromptCounter()
        counter.sleep = { _ in }
        let model = legacyModels[0]
        try Data().write(to: old.data.appending(path: "record-commands"))
        let first = PromptCounter.Request(client: old.client, service: nil, model: model, prompt: String(repeating: "🌊", count: 60000))
        XCTAssertFalse(counter.canCount(nil))
        XCTAssertTrue(counter.canCount(first))
        await counter.update(first)
        XCTAssertFalse(counter.canCount(first))
        await counter.update(.init(client: old.client, service: nil, model: legacyModels[1], prompt: "new"))
        let log = try String(contentsOf: old.data.appending(path: "commands"), encoding: .utf8)
        XCTAssertEqual(log.components(separatedBy: "prompt count").count, 2)
        XCTAssertNil(counter.display)
        let request = PromptCounter.Request(client: current.client, service: nil, model: model, prompt: "new")
        XCTAssertTrue(counter.canCount(request))
        await counter.update(request)
        XCTAssertNil(counter.display)
        XCTAssertTrue(counter.canCount(request))
        try current.scenario("prompt-wrong")
        await counter.update(request)
        XCTAssertNil(counter.display)
        try current.scenario("prompt-size")
        await counter.update(request)
        XCTAssertNil(counter.display)
        try current.scenario("prompt-invalid")
        await counter.update(request)
        XCTAssertTrue(counter.canCount(request))
        try current.scenario("default")
        await counter.update(request)
        XCTAssertEqual(counter.display?.tokens, 1)
        XCTAssertNil(counter.limit(for: .init(client: old.client, service: nil, model: model, prompt: "")))
    }

    func testPromptTimeoutWhileWritingLargeInputLeavesTheCLIUsable() async throws {
        let harness = try Harness("prompt-timeout")
        defer { harness.remove() }
        let model = legacyModels[0]
        let start = ContinuousClock.now
        do {
            _ = try await harness.client.promptCount(Data(repeating: 65, count: 196_608), model: model)
            XCTFail("Expected a timeout")
        } catch EngineFailure.timeout {}
        XCTAssertGreaterThanOrEqual(ContinuousClock.now - start, .seconds(10))
        try harness.scenario("default")
        let answer = try await harness.client.promptCount(Data("a fox".utf8), model: model)
        XCTAssertEqual(answer?.tokens, 2)
    }

    @MainActor
    func testPendingPromptAndModelPageCountsAreSerialAndStaleAnswersAreDiscarded() async throws {
        let harness = try Harness("prompt-slow")
        defer { harness.remove() }
        try Data().write(to: harness.data.appending(path: "record-commands"))
        let counter = PromptCounter()
        let first = PromptCounter.Request(client: harness.client, service: nil, model: legacyModels[0], prompt: "one")
        let page = PromptCounter.Request(client: harness.client, service: nil, model: legacyModels[1], prompt: "")
        let task = Task { await counter.update(first) }
        let deadline = ContinuousClock.now + .seconds(4)
        while !FileManager.default.fileExists(atPath: harness.data.appending(path: "counting").path) {
            guard ContinuousClock.now < deadline else { return XCTFail("No count in flight") }
            try await Task.sleep(for: .milliseconds(10))
        }
        task.cancel()
        await counter.loadLimit(page)
        await task.value
        XCTAssertEqual(try harness.promptCalls(), 2)
        XCTAssertNil(counter.display)
        XCTAssertNil(counter.limit(for: first))
        XCTAssertEqual(counter.limit(for: page)?.maxTokens, 500)
    }

    func testBuildDetailsNameTheRightBinariesAndCopyOnlyReportedValues() async throws {
        let harness = try Harness("dirty")
        defer { harness.remove() }
        let cli = try await harness.client.version()
        let stopped = EngineBuildDetails(chosen: cli, daemon: try await harness.client.status())
        let studio: [String: Any] = ["CFBundleShortVersionString": "0.7.1",
                                     "ResutGitCommit": "6cb1a5c4" + String(repeating: "0", count: 32)]
        let cliHash = String(repeating: "b", count: 64)
        let serviceHash = String(repeating: "d", count: 64)
        XCTAssertEqual(stopped.summary, "Engine 0.5.0+mock.1 · aaaaaaaa")
        XCTAssertEqual(stopped.caption, "The service's checksum appears once the Engine is on.")
        XCTAssertEqual(stopped.groups.first?.rows[1].help, "Built from source files that differ from this commit.")
        let chosen = """
            Version: 0.5.0+mock.1
            Build: aaaaaaaa · modified
            Variant: Standard
            Checksum of resut: \(cliHash)
            """
        XCTAssertEqual(stopped.copyText(studio: studio), "Resut Studio 0.7.1 (6cb1a5c4)\n" + chosen)
        XCTAssertEqual(stopped.copyText(studio: ["CFBundleShortVersionString": "0.7.1"]), "Resut Studio 0.7.1\n" + chosen)
        let running = EngineBuildDetails(chosen: cli, daemon: try await harness.client.start())
        XCTAssertNil(running.caption)
        XCTAssertEqual(running.copyText(studio: studio), stopped.copyText(studio: studio) + "\nChecksum of resutd: \(serviceHash)")
        XCTAssertEqual(running.groups.first?.rows.last?.help, serviceHash)

        try harness.scenario("other-daemon")
        let different = EngineBuildDetails(chosen: cli, daemon: try await harness.client.status())
        XCTAssertEqual(different.summary, "Engine 0.5.0+mock.1 · eeeeeeee")
        XCTAssertEqual(different.caption, "A different Engine is still running. Turn it off and on to use the chosen one.")
        XCTAssertEqual(different.copyText(studio: studio), """
            Resut Studio 0.7.1 (6cb1a5c4)
            Running now
            Version: 0.5.0+mock.1
            Build: eeeeeeee
            Variant: Standard
            Checksum of resutd: \(serviceHash)
            Chosen
            \(chosen)
            """)
        var older = try XCTUnwrap(JSONSerialization.jsonObject(with: Wire.encode(cli)) as? [String: Any])
        older.removeValue(forKey: "binary_sha256")
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        let identity = try decoder.decode(BuildIdentity.self, from: JSONSerialization.data(withJSONObject: older))
        XCTAssertFalse(EngineBuildDetails(chosen: identity, daemon: nil).copyText(studio: studio).contains("Checksum"))
    }

    func testCatalogTracksTheEngineIncludingLegacyAndUnknownModels() async throws {
        let harness = try Harness("size-qhd")
        defer { harness.remove() }
        _ = try await harness.client.start()
        for scene in ["size-qhd", "flux3-picker", "default"] {
            try harness.scenario(scene)
            let capabilities = try await harness.client.discover()
            let live = capabilities.models
            let rows = try await harness.client.models()
            let catalog = rows.map(\.catalog)
            XCTAssertEqual(catalog.map(\.id), live.map(\.id))
            XCTAssertTrue(catalog.allSatisfy { !$0.highlights.isEmpty })
            switch scene {
            case "size-qhd":
                XCTAssertEqual(catalog, legacyModels)
                XCTAssertTrue(live.allSatisfy { $0.maxPromptTokens == nil })
            case "flux3-picker":
                XCTAssertEqual(capabilities.engine.engineVersion, "0.3.0+mock.1")
                XCTAssertEqual(catalog.map(\.name), ["FLUX.2 klein", "Z-Image Turbo", "FLUX 3 Image Klein"])
                XCTAssertEqual(live.filter(\.canGenerate).count, 3)
            default:
                XCTAssertEqual(catalog.first?.name, "example/synthetic-model")
            }
        }
    }

    func testPanelCatalogHasExactPinsAndOnlyBaseQwenNeedsSetup() async throws {
        let harness = try Harness("models-qwen-turbo-panel")
        defer { harness.remove() }
        try harness.installBundles()
        let version = try await harness.client.version().engineVersion
        XCTAssertEqual(version, "0.7.0")
        let rows = try await harness.client.modelInventory().rows
        XCTAssertEqual(rows.map(\.catalog.information), [.klein, .qwenTurbo, .zImage, .flux3, .qwen])
        XCTAssertEqual(rows.map(\.availability), [.ready, .ready, .ready, .ready, .missing])
    }

    func testMemoryEstimatesSurviveStopOnlyForTheSameBuildBudgetAndRevision() async throws {
        let harness = try Harness("models-qwen-turbo-memory")
        defer { harness.remove() }
        try harness.installBundles()
        let chosen = try await harness.client.version()
        _ = try await harness.client.start()
        let inventory = try await harness.client.modelInventory()
        let live = try XCTUnwrap(inventory.capabilities)
        XCTAssertEqual(live.engine.engineVersion, "0.7.1")
        XCTAssertEqual(live.models.map(\.catalog.information), [.klein, .zImage, .flux3, .qwenTurbo, .qwen])
        XCTAssertEqual(live.models.map(\.admissibleMaxSquare), [1760, 864, 0, 0, 0])
        XCTAssertEqual(inventory.rows.map(\.ready), [false, true, true, true, false])
        XCTAssertEqual(inventory.rows.map { $0.displayBytes() },
                       [15_980_131_745, 32_848_305_533, 20_321_000_992, 32_451_624_677, 33_131_616_761])
        let plan = try await harness.client.modelDownloadPlan(source: inventory.rows[0].model)
        XCTAssertEqual(plan.transferBytes, inventory.rows[0].displayBytes())
        XCTAssertTrue(plan.hasSpace)
        let none = "Probably needs more memory than this Mac has"
        XCTAssertEqual(live.models.map { SizePreset.memoryEstimate(for: $0).warning },
                       ["Up to 1920 × 1280 on this Mac", "Up to 768 × 768 on this Mac", none, none, none])
        _ = try await harness.client.stop()
        let stopped = try await harness.client.modelInventory()
        XCTAssertNil(stopped.capabilities)
        let defaults = MemoryDefaults()
        func estimates(_ report: Capabilities? = nil, build: BuildIdentity? = nil,
                       budget: String? = nil, rows: [StoreModel]? = nil) -> [String: Int] {
            var configuration = harness.configuration
            configuration.overrides["RESUT_MEMORY_BUDGET_BYTES"] = budget
            return Preferences(defaults: defaults).memoryEstimates(for: rows ?? stopped.rows, live: report,
                                                                  chosen: build ?? chosen, configuration: configuration)
        }
        XCTAssertTrue(estimates().isEmpty)
        let saved = estimates(live)
        XCTAssertEqual(estimates(), saved)
        let offline = stopped.rows.map { ModelCapability.whileStopped($0, estimate: saved[$0.id]) }
        XCTAssertEqual(offline.map(\.admissibleMaxSquare), [1760, 864, 0, 0, 0])
        XCTAssertEqual(SizePreset.memoryEstimate(for: offline[4]).warning, none)
        var typed = ModelSettings()
        typed.width = "2560"
        typed.height = "1440"
        XCTAssertTrue(typed.exceedsMemoryEstimate(for: offline[0]))
        XCTAssertTrue(estimates(budget: "4096").isEmpty)
        XCTAssertTrue(estimates().isEmpty)
        XCTAssertEqual(estimates(live), saved)
        let preferences = Preferences(defaults: defaults)
        try preferences.save(EngineConfiguration(overrides: ["RESUT_MEMORY_BUDGET_BYTES": "4096"]))
        try preferences.save(EngineConfiguration())
        XCTAssertTrue(estimates().isEmpty)
        XCTAssertEqual(estimates(live), saved)
        var revised = stopped.rows
        let row = revised[0]
        revised[0] = StoreModel(model: row.model, revision: String(repeating: "a", count: 40), state: row.state,
                                storeBytes: 0, cacheBytes: nil, installedPrecisions: [], originalBytes: nil,
                                partialBytes: nil, license: nil)
        XCTAssertNil(revised[0].displayBytes(plan: plan))
        XCTAssertNil(estimates(rows: revised)[revised[0].id])
        XCTAssertNil(estimates()[row.id])
        XCTAssertEqual(estimates().count, 4)
        try Data().write(to: harness.data.appending(path: "different-build"))
        let changed = try await harness.client.start().engine
        XCTAssertNotEqual(changed.gitCommit, chosen.gitCommit)
        XCTAssertTrue(estimates(build: changed).isEmpty)
        XCTAssertTrue(estimates().isEmpty)
        XCTAssertTrue(estimates(live, build: changed).isEmpty)
    }

    func testSharedCatalogWorksStoppedAndLiveWithoutAcquisition() async throws {
        let harness = try Harness("models-cache")
        defer { harness.remove() }
        try Data().write(to: harness.data.appending(path: "record-commands"))
        let inventory = try await harness.client.modelInventory()
        XCTAssertNil(inventory.capabilities)
        XCTAssertTrue(inventory.reportsOwnership)
        let rows = inventory.rows
        XCTAssertEqual(rows.map(\.availability), [.ready, .ready, .ready])
        XCTAssertTrue(rows.allSatisfy { !$0.canAcquire(repair: .downloadMissing) })
        XCTAssertEqual(rows.map(\.totalBytes), [0, 0, 0])
        XCTAssertEqual(rows.map(\.cacheBytes), [32, 32, 32])
        XCTAssertEqual(rows.map { $0.displayBytes() }, [32, 32, 32])
        XCTAssertTrue(rows.allSatisfy { $0.bf16?.source == .cache && $0.bf16?.storeBytes == 0 })
        let offline = rows.map(ModelCapability.whileStopped)
        XCTAssertTrue(offline.allSatisfy(\.canGenerate))
        _ = try await harness.client.start()
        let serving = try await harness.client.modelInventory()
        let live = try XCTUnwrap(serving.capabilities).models
        XCTAssertEqual(serving.rows.map(\.cacheBytes), [32, 32, 32])
        XCTAssertEqual(live.map(\.id), offline.map(\.id))
        for model in live {
            XCTAssertTrue(model.canGenerate)
            XCTAssertEqual(model.cacheBytes, 32)
            XCTAssertEqual(model.storeBytes, 0)
            XCTAssertEqual(model.bf16?.source, .cache)
            XCTAssertEqual(model.bf16?.admissibleMaxSquare, 2000)
            let request = try GenerationRequest(model: model, prompt: "Pear", width: 256, height: 256, seed: "0000000000000001")
            XCTAssertEqual(request.profile, "reference")
            XCTAssertEqual(request.parameters.precision, "bf16")
        }
        let log = try String(contentsOf: harness.data.appending(path: "commands"), encoding: .utf8)
        XCTAssertEqual(log.components(separatedBy: "model list").count - 1, 1)
        XCTAssertFalse(log.contains("model download"))
        XCTAssertFalse(log.contains("--rehash"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: harness.root.appending(path: "store").path))
    }

    func testModelInformationScenesStartWithoutPresetEstimates() async throws {
        for scene in ["models-info", "models-info-stopped", "models-info-small", "models-info-menu"] {
            let harness = try Harness(scene)
            defer { harness.remove() }
            let stopped = try await harness.client.modelInventory()
            XCTAssertNil(stopped.capabilities)
            XCTAssertEqual(stopped.rows.map(\.catalog.information), [.klein, .zImage, .flux3])
            XCTAssertEqual(stopped.rows.map(\.cacheBytes), [15_980_131_745, 32_848_305_533, 20_321_000_992])
            XCTAssertTrue(stopped.rows.allSatisfy { $0.totalBytes == 0 && $0.ready })
            XCTAssertTrue(stopped.rows.allSatisfy { SizePreset.largestFitting(.whileStopped($0)) == nil })
            _ = try await harness.client.start()
            let serving = try await harness.client.modelInventory()
            let models = try XCTUnwrap(serving.capabilities).models
            XCTAssertEqual(models.map { SizePreset.largestFitting($0)?.id },
                           ["2560x1440", "2560x1440", scene == "models-info-small" ? "1024x1024" : "2560x1440"])
            for model in models.prefix(2) {
                let catalog = model.inventoryRow.catalog
                XCTAssertEqual(catalog.information?.licenseTitle, "Apache 2.0")
                XCTAssertEqual(catalog.information?.imageUse, "Commercial use allowed.")
            }
            XCTAssertEqual(models.last?.maxPromptTokens, 8192)
            XCTAssertEqual(models.first?.inventoryRow.catalog.information?.licenseURL.host, "huggingface.co")
            XCTAssertEqual(models[1].inventoryRow.catalog.information?.licenseURL.host, "www.apache.org")
        }
    }

    func testOlderInventoryDoesNotInventCacheOwnership() async throws {
        let harness = try Harness("models-legacy")
        defer { harness.remove() }
        let inventory = try await harness.client.modelInventory()
        let rows = inventory.rows
        XCTAssertFalse(inventory.reportsOwnership)
        XCTAssertTrue(rows.allSatisfy { $0.cacheBytes == nil })
    }

    func testQwenMissingAndIncompleteUseOnlyTheAuthorizedLocalCommand() async throws {
        for scene in ["models-qwen-missing", "models-qwen-incomplete"] {
            let harness = try Harness(scene)
            defer { harness.remove() }
            let rows = try await harness.client.models()
            let row = try XCTUnwrap(rows.first)
            XCTAssertEqual(row.availability, scene == "models-qwen-missing" ? .missing : .incomplete)
            XCTAssertFalse(row.ready)
            let catalog = row.catalog
            XCTAssertEqual(catalog.name, "Qwen-Image-2.1")
            XCTAssertEqual(catalog.information, .qwen)
            XCTAssertTrue(try XCTUnwrap(row.license).contains("Research and evaluation use only."))
            let command = try XCTUnwrap(catalog.localDownloadCommand)
            XCTAssertEqual(command.split(separator: " ").filter { $0.hasPrefix("--") }, ["--revision"])
            XCTAssertEqual(command,
                "hf download Qwen/Qwen-Image-2.1 --revision d26bb61231c349cf6b7896fa83353113880e1ba3")
            let unknown = CatalogModel(model: catalog.model, revision: String(repeating: "a", count: 40))
            XCTAssertTrue(unknown.requiresLocalSnapshot)
            XCTAssertNil(unknown.information)
            XCTAssertNil(unknown.localDownloadCommand)
            if row.availability == .incomplete {
                do {
                    _ = try await harness.client.inspectModel(catalog)
                    XCTFail("Expected a missing file diagnostic")
                } catch EngineFailure.command(let failure) {
                    let downloads = failure.message.components(separatedBy: "\n").filter { $0.hasPrefix("hf download ") }
                    XCTAssertEqual(downloads, [command])
                    let cache = HuggingFaceCache(root: harness.configuration.huggingFaceCache)
                    let repair = await cache.repair(for: catalog, failure: failure)
                    XCTAssertEqual(repair, .downloadMissing)
                }
            }
            let plan = try await harness.client.modelDownloadPlan(source: try XCTUnwrap(catalog.modelPage).absoluteString)
            XCTAssertTrue(plan.localOnly)
            XCTAssertFalse(plan.supported)
            do {
                try await harness.client.downloadModel(plan, cancellation: .init()) { _ in }
                XCTFail("Studio must never acquire Qwen")
            } catch EngineFailure.input {}
        }
    }

    func testQwenReadinessDependsOnAdvertisedPinsAndInstalledSnapshots() async throws {
        let turbo = CatalogModel.qwenTurbo
        let base = CatalogModel.qwen
        let cases: [(scene: String, version: String, listed: [String], ready: [String])] = [
            ("qwen-turbo-ready", "0.5.0", [turbo, base], [turbo, base]),
            ("qwen-turbo-only", "0.5.0", [turbo, base], [turbo]),
            ("qwen-turbo-base-only", "0.5.0", [turbo, base], [base]),
            ("qwen-turbo-neither", "0.5.0", [turbo, base], []),
            ("qwen-ready", "0.4.0", [base], [base])
        ]
        for (scene, version, listed, ready) in cases {
            let harness = try Harness(scene)
            defer { harness.remove() }
            let stopped = try await harness.client.models().map(ModelCapability.whileStopped)
            let live = try await harness.client.prepareGeneration(GenerationLaunch())
            XCTAssertEqual(live.engine.engineVersion, version, scene)
            for models in [stopped, live.models] {
                let qwen = models.filter(\.isQwen)
                XCTAssertEqual(qwen.map(\.model), listed, scene)
                XCTAssertEqual(qwen.filter(\.canGenerate).map(\.model), ready, scene)
                XCTAssertEqual(ModelSelection(previousID: nil, models: models).id, models.first { !$0.isQwen }?.id)
                for model in qwen where model.canGenerate {
                    XCTAssertEqual(ModelSelection(previousID: model.id, models: models).id, model.id)
                }
            }
        }
    }

    func testTurboPlanAndLookupUseTheAdvertisedPin() async throws {
        let harness = try Harness("models-qwen-turbo-missing")
        defer { harness.remove() }
        let rows = try await harness.client.models()
        let expected = [CatalogModel.qwenTurbo, CatalogModel.qwen]
        XCTAssertEqual(CatalogModel.qwenTurboFirst(rows, by: \.model).prefix(2).map(\.model), expected)
        let turbo = try XCTUnwrap(rows.first { $0.catalog.information == .qwenTurbo })
        XCTAssertEqual(turbo.availability, .missing)
        let plan = try await harness.client.modelDownloadPlan(source: try XCTUnwrap(turbo.catalog.modelPage).absoluteString)
        XCTAssertEqual(plan.catalog, turbo.catalog)
        XCTAssertTrue(plan.localOnly)
        XCTAssertFalse(plan.supported)
        XCTAssertEqual(plan.license, turbo.license)
        XCTAssertEqual(plan.catalog.localDownloadCommand,
            "hf download Qwen/Qwen-Image-2.1-Turbo --revision fc13ba1986fcb905854dc8de2f52eee395f49b5b --exclude 'assets/*'")
        do {
            _ = try await harness.client.modelDownloadPlan(source: "example/unsupported")
            XCTFail("Expected an unsupported model")
        } catch EngineFailure.command(let failure) {
            let advertised = try XCTUnwrap(failure.context.supportedModels)
            XCTAssertEqual(advertised.filter(\.isQwenRepository).map(\.model), expected)
        }
    }

    func testTurboGridStepsEstimateAndBaseHistoryRecall() async throws {
        let harness = try Harness("qwen-turbo-ready")
        defer { harness.remove() }
        let client = harness.client
        let stopped = try await client.models().map(ModelCapability.whileStopped)
        let live = try await client.prepareGeneration(GenerationLaunch())
        let base = try XCTUnwrap(live.models.first { $0.model == CatalogModel.qwen })
        let baseRequest = try GenerationRequest(model: base, prompt: "A still life", width: 1280, height: 736,
                                                seed: "000000000000002a", steps: 40)
        let saved = try JSONEncoder().encode(PromptHistoryEntry(request: baseRequest, lockSeed: true))
        let entry = try JSONDecoder().decode(PromptHistoryEntry.self, from: saved)
        for (models, isLive) in [(stopped, false), (live.models, true)] {
            let turbo = try XCTUnwrap(models.first { $0.model == CatalogModel.qwenTurbo })
            XCTAssertEqual(turbo.fixedSteps, 8)
            XCTAssertNil(turbo.guidance)
            XCTAssertEqual(turbo.inventoryRow.cacheBytes, 32_451_624_677)
            XCTAssertEqual(turbo.maxPromptTokens, 8_205)
            XCTAssertEqual(turbo.maxImageArea, 4_194_304)
            XCTAssertEqual([turbo.width.min, turbo.width.max, turbo.width.multipleOf], [256, 2560, 32])
            XCTAssertEqual([turbo.height.min, turbo.height.max, turbo.height.multipleOf], [256, 2560, 32])
            var previous = ModelSettings()
            (previous.width, previous.height) = ("1280", "720")
            let prefs = Preferences(defaults: MemoryDefaults())
            let corrected = prefs.selection(for: turbo, live: isLive, from: previous)
            XCTAssertEqual(corrected.notice, "Adjusted 1280 × 720 to 1280 × 736 for Qwen-Image-2.1 Turbo.")
            XCTAssertEqual(corrected.settings.steps, "8")
            let restored = try XCTUnwrap(entry.restoredSettings(in: models, live: isLive))
            XCTAssertEqual(restored.model.id, base.id)
            XCTAssertEqual(restored.settings.steps, "40")
            XCTAssertNil(entry.restoredSettings(in: [turbo], live: isLive))
        }
        let turbo = try XCTUnwrap(live.models.first { $0.model == CatalogModel.qwenTurbo })
        XCTAssertThrowsError(try GenerationRequest(model: turbo, prompt: entry.prompt, width: 1280, height: 736,
                                                   seed: entry.seed, steps: 40))
        let request = try GenerationRequest(model: turbo, prompt: entry.prompt, width: 1280, height: 736, seed: entry.seed)
        XCTAssertEqual(request.parameters.steps, 8)
        XCTAssertNil(request.parameters.guidance)
        let recorder = EventRecorder()
        let result = try await client.generate(request) { await recorder.record($0) }
        XCTAssertEqual(result.outcome.effectiveSettings?.steps, 8)
        XCTAssertEqual(result.outcome.effectiveSettings?.model, CatalogModel.qwenTurbo)
        XCTAssertEqual(result.outcome.effectiveSettings?.scheduler, "qwen_image_euler")
        let events = await recorder.events
        XCTAssertEqual(events.compactMap { $0.event.drawingSteps?.completed }, Array(0...8))
        var estimate = StepEstimate()
        for event in events {
            estimate.update(event)
            if event.event.drawingSteps?.completed == 2 { XCTAssertEqual(estimate.label, "Under a minute left") }
            if event.event.drawingSteps == nil { XCTAssertNil(estimate.label) }
        }
    }

    func testOnlyFirstReadyModelRestoresSizeAcrossInventoryGaps() async throws {
        let harness = try Harness("qwen-turbo-ready")
        defer { harness.remove() }
        let models = try await harness.client.prepareGeneration(GenerationLaunch()).models
        let flux = try XCTUnwrap(models.first { $0.catalog.information == .klein })
        let turbo = try XCTUnwrap(models.first { $0.model == CatalogModel.qwenTurbo })
        let prefs = Preferences(defaults: MemoryDefaults())
        var saved = ModelSettings()
        (saved.width, saved.height) = ("1024", "768")
        prefs.saveSettings(saved, for: flux.id)
        var startup = ModelSelection.Startup(rememberedID: flux.id)
        var current = ModelSettings()
        var id: String?
        func refresh(_ inventory: [ModelCapability]) {
            id = startup.resolve(previousID: id, models: inventory).id
            let model = inventory.first { $0.id == id }
            let choice = startup.settings(for: model, live: true, current: current, preferences: prefs)
            XCTAssertNil(choice?.notice)
            if let choice { current = choice.settings }
        }

        refresh([])
        refresh([turbo, flux])
        XCTAssertEqual(id, flux.id)
        XCTAssertEqual([current.width, current.height], ["1024", "768"])
        (current.width, current.height) = ("768", "512")
        current.lockSeed = true
        current.seed = "0123456789abcdef"
        prefs.saveSettings(current, for: flux.id)
        refresh([])
        XCTAssertNil(id)
        refresh([turbo])
        XCTAssertEqual(id, turbo.id)
        XCTAssertEqual([current.width, current.height], ["768", "512"])
        XCTAssertEqual(current.steps, "8")
        XCTAssertTrue(current.lockSeed)
        XCTAssertEqual(current.seed, "0123456789abcdef")
        (current.width, current.height) = ("0896", "608")
        current.lockSeed = false
        refresh([selectionModel(revision: "missing", state: "error")])
        XCTAssertNil(id)
        refresh([flux])
        XCTAssertEqual(id, flux.id)
        XCTAssertEqual([current.width, current.height], ["0896", "608"])
        XCTAssertFalse(current.lockSeed)
    }

    func testFallbackPreservesUnfinishedSizeAndFitsOnlyCompleteDimensions() throws {
        let original = selectionModel(revision: "first")
        let fallback = selectionModel(revision: "fallback")
        let prefs = Preferences(defaults: MemoryDefaults())
        var startup = ModelSelection.Startup(rememberedID: nil)
        var draft = ModelSettings()
        func select(_ model: ModelCapability) throws -> String? {
            let choice = try XCTUnwrap(startup.settings(for: model, live: true, current: draft, preferences: prefs))
            draft = choice.settings
            return choice.notice
        }

        XCTAssertNil(try select(original))
        (draft.width, draft.height) = ("832", "")
        draft.lockSeed = true
        draft.seed = "0123"
        XCTAssertNil(try select(fallback))
        XCTAssertEqual(draft.reconcile(with: fallback, live: true, editing: true), [])
        XCTAssertEqual([draft.width, draft.height], ["832", ""])
        XCTAssertTrue(draft.lockSeed)
        XCTAssertEqual(draft.seed, "0123")
        draft.height = "600"
        XCTAssertEqual(try select(original), "Adjusted 832 × 600 to 832 × 608 for \(original.name).")
        XCTAssertEqual([draft.width, draft.height], ["832", "608"])
    }

    func testSwitchingAllFiveModelsKeepsSizeAndEachModelsOptions() async throws {
        let harness = try Harness("qwen-turbo-ready")
        defer { harness.remove() }
        let models = try await harness.client.prepareGeneration(GenerationLaunch()).models
        XCTAssertEqual(models.count, 5)
        let prefs = Preferences(defaults: MemoryDefaults())
        for (index, model) in models.enumerated() {
            var saved = ModelSettings()
            (saved.width, saved.height) = ("1024", "1024")
            saved.steps = model.steps.map { String($0.min) } ?? ""
            saved.guidance = model.guidance.map { String($0.min) } ?? ""
            saved.seed = "000000000000000\(index)"
            saved.lockSeed = true
            prefs.saveSettings(saved, for: model.id)
        }
        let first = try XCTUnwrap(models.first)
        var current = prefs.settings(for: first, live: true)
        XCTAssertEqual([current.width, current.height], ["1024", "1024"])
        (current.width, current.height) = ("1280", "736")
        for model in models.dropFirst() + [first] {
            XCTAssertTrue(model.allowsSize(width: 1280, height: 736))
            var expected = prefs.settings(for: model, live: true)
            (expected.width, expected.height) = ("1280", "736")
            let choice = prefs.selection(for: model, live: true, from: current)
            XCTAssertEqual(choice.settings, expected, model.name)
            XCTAssertNil(choice.notice)
            current = choice.settings
            prefs.saveSettings(current, for: model.id)
        }
        XCTAssertEqual(prefs.settings(for: first, live: true), current)
    }

    func testQwenStoppedAndLiveGridsSwitchingAndSavedRecipes() async throws {
        let harness = try Harness("qwen-ready")
        defer { harness.remove() }
        let stopped = try await harness.client.models().map(ModelCapability.whileStopped)
        let qwen = try XCTUnwrap(stopped.last?.inventoryRow)
        XCTAssertEqual(try XCTUnwrap(qwen.cacheBytes), qwen.catalog.snapshotBytes)
        let capabilities = try await harness.client.prepareGeneration(GenerationLaunch())
        XCTAssertEqual(capabilities.engine.engineVersion, "0.4.0")
        XCTAssertEqual(capabilities.models.map(\.width.multipleOf), [16, 16, 16, 32])
        for (models, live) in [(stopped, false), (capabilities.models, true)] {
            let model = try XCTUnwrap(models.last)
            XCTAssertTrue(model.isQwen)
            XCTAssertEqual(model.fixedSteps, 40)
            XCTAssertNil(model.guidance)
            let sizes = SizePreset.choices(for: model)
            XCTAssertEqual(sizes.filter { $0.ratio == "16:9" }.map(\.id),
                           ["640x352", "1280x736", "1536x864", "1920x1088", "2560x1440"])
            XCTAssertEqual(SizePreset.selectingRatio("9:16", from: sizes, width: 1280, height: 736)?.id, "736x1280")
            for size in sizes {
                XCTAssertTrue(model.allowsSize(width: size.width, height: size.height))
                XCTAssertTrue(model.allowsSize(width: size.height, height: size.width))
                XCTAssertEqual(size.width % 32, 0)
                XCTAssertEqual(size.height % 32, 0)
            }
            let prefs = Preferences(defaults: MemoryDefaults())
            var previous = ModelSettings()
            previous.width = "1280"
            previous.height = "720"
            previous.guidance = "4"
            let selected = prefs.selection(for: model, live: live, from: previous)
            XCTAssertEqual([selected.settings.width, selected.settings.height], ["1280", "736"])
            XCTAssertTrue(try XCTUnwrap(selected.notice).contains("1280 × 736"))
            XCTAssertEqual(selected.settings.guidance, "")
            XCTAssertEqual(selected.settings.steps, "40")
            previous.width = "1920"
            previous.height = "1080"
            prefs.saveSettings(previous, for: model.id)
            let saved = prefs.selection(for: model, live: live)
            XCTAssertEqual([saved.settings.width, saved.settings.height], ["1920", "1088"])
            XCTAssertNotNil(saved.notice)
            prefs.saveSettings(saved.settings, for: model.id)
            let again = prefs.selection(for: model, live: live, from: selected.settings)
            XCTAssertEqual([again.settings.width, again.settings.height], ["1280", "736"])
            XCTAssertNil(again.notice)
            let request = try GenerationRequest(model: model, prompt: "A still life", width: 1280, height: 736,
                                                seed: "000000000000002a")
            let old = try request.withWireSize(width: 720, height: 1280)
            let entry = PromptHistoryEntry(request: old, lockSeed: true)
            let restored = try XCTUnwrap(entry.restoredSettings(in: models, live: live))
            XCTAssertEqual(restored.skipped, ["size"])
            XCTAssertEqual([restored.settings.width, restored.settings.height], ["736", "1280"])
            XCTAssertEqual(restored.settings.seed, request.seed)
            XCTAssertTrue(restored.settings.lockSeed)
            for pair in [(2560, 2560), (2560, 1632), (2032, 2064), (257, 259)] {
                let fitted = try XCTUnwrap(model.fittedSize(width: pair.0, height: pair.1))
                XCTAssertTrue(model.allowsSize(width: fitted.width, height: fitted.height))
            }
        }
    }

    func testQwenGenerationAndVariationRespectTheFinalGridAndFixedParameters() async throws {
        let harness = try Harness("qwen-ready")
        defer { harness.remove() }
        let client = harness.client
        let live = try await client.prepareGeneration(GenerationLaunch())
        XCTAssertEqual(live.engine.engineVersion, "0.4.0")
        let model = try XCTUnwrap(live.models.last)
        XCTAssertEqual(model.schedulers, ["qwen_image_euler"])
        XCTAssertEqual(model.bf16?.precision, "bf16")
        XCTAssertEqual(model.inventoryRow.license, model.license)
        XCTAssertNotNil(model.license)
        func make(_ width: Int, _ height: Int, steps: Int? = nil, guidance: Double? = nil) throws -> GenerationRequest {
            try GenerationRequest(model: model, prompt: "A still life", width: width, height: height,
                                  seed: "000000000000002a", steps: steps, guidance: guidance)
        }
        for pair in [(1280, 720), (1920, 1080), (272, 256), (256, 2592), (2048, 2080)] {
            XCTAssertThrowsError(try make(pair.0, pair.1))
        }
        XCTAssertThrowsError(try make(256, 256, steps: 39))
        XCTAssertThrowsError(try make(256, 256, guidance: 0))
        let request = try make(1280, 736)
        XCTAssertEqual(request.profile, "reference")
        XCTAssertEqual(request.parameters.steps, 40)
        XCTAssertEqual(request.parameters.precision, "bf16")
        XCTAssertFalse(try client.reproduction(of: request).requestJSON.contains("guidance"))
        do {
            _ = try await client.generate(request.withWireSize(width: 1280, height: 720)) { _ in XCTFail("Submitted") }
            XCTFail("Expected final grid check")
        } catch EngineFailure.input(let message) { XCTAssertTrue(message.contains("32")) }
        let recorder = EventRecorder()
        let result = try await client.generate(request) { await recorder.record($0) }
        let events = await recorder.events
        XCTAssertEqual(events.compactMap { $0.event.drawingSteps?.completed }, Array(0...40))
        let stages = events.filter { $0.event.type == .progress }
        XCTAssertEqual(stages.prefix(2).map(\.event.stage), ["model_load", "text_encoder"])
        XCTAssertTrue(stages.filter { $0.event.progress?.kind == .steps }.allSatisfy { $0.event.stage == "denoiser" })
        XCTAssertEqual(stages.last?.event.generationStage, .finishing)
        var estimate = StepEstimate()
        for event in stages {
            estimate.update(event)
            if event.event.drawingSteps?.completed == 2 { XCTAssertEqual(estimate.label, "About 19 min left") }
            if event.event.drawingSteps == nil { XCTAssertNil(estimate.label) }
        }
        XCTAssertEqual(result.outcome.effectiveSettings?.scheduler, "qwen_image_euler")
        let entry = PromptHistoryEntry(request: request, lockSeed: false, jobID: result.jobId)
        let values = try XCTUnwrap(entry.restoredSettings(in: live.models, live: true)).settings
        XCTAssertFalse(values.lockSeed)
        let variation = try GenerationRequest(model: model, prompt: entry.prompt, width: XCTUnwrap(Int(values.width)),
            height: XCTUnwrap(Int(values.height)), seed: "000000000000002b")
        XCTAssertEqual(variation.parameters.steps, 40)
        XCTAssertNil(variation.parameters.guidance)
        _ = try await client.generate(variation) { _ in }
        XCTAssertEqual(try harness.attempts(), 2)
    }

    func testRecordedModelSwitchThroughSuccessfulResult() async throws {
        let harness = try Harness("models-switch-replay")
        defer { harness.remove() }
        let live = try await harness.client.prepareGeneration(GenerationLaunch())
        let model = try XCTUnwrap(live.models.first { $0.inventoryRow.catalog.information == .zImage })
        let request = try GenerationRequest(model: model, prompt: "A pear", width: 256, height: 256,
                                            seed: "000000000000002a", steps: 9)
        let recorder = EventRecorder()
        let result = try await harness.client.generate(request) { await recorder.record($0) }
        let events = await recorder.events
        XCTAssertEqual(events.map(\.sequence), Array(0...17))
        XCTAssertEqual(events.compactMap { $0.event.transition?.to }, [.running, .succeeded])
        let stages = events.filter { $0.event.type == .progress }
        XCTAssertEqual(stages.filter { $0.event.progress?.kind == .indeterminate }.map(\.event.generationStage.rawValue),
                       ["Switching model…", "Loading model…", "Reading prompt…", "Finishing image…"])
        XCTAssertEqual(stages.compactMap { $0.event.drawingSteps?.completed }, Array(0...9))
        XCTAssertEqual(stages.last?.event.stage, "png")
        XCTAssertNil(stages.last?.event.drawingSteps)
        XCTAssertEqual(events.last?.event.result?.outcome.state, .succeeded)
        let effective = try XCTUnwrap(result.outcome.effectiveSettings)
        XCTAssertEqual(effective.model, model.model)
        XCTAssertEqual(effective.steps, 9)
        XCTAssertEqual(effective.scheduler, "z_image_euler")
        XCTAssertEqual(result.outcome.outputs?.first?.image?.width, 256)
    }

    func testMockProgressForColdStartSwitchesAndWarmReuse() async throws {
        let harness = try Harness("qwen-ready")
        defer { harness.remove() }
        let live = try await harness.client.prepareGeneration(GenerationLaunch())
        let qwen = try XCTUnwrap(live.models.last)
        for (index, model) in (live.models + [qwen]).enumerated() {
            let request = try GenerationRequest(model: model, prompt: "A pear", width: 256, height: 256,
                                                seed: "000000000000002a")
            let recorder = EventRecorder()
            _ = try await harness.client.generate(request) { await recorder.record($0) }
            let events = await recorder.events
            let stages = events.filter { $0.event.type == .progress }
            let setup = index == 0 ? ["model_load"] : index == live.models.count ? [] : ["model_unload", "model_load"]
            let total = [4, 9, 16, 40, 40][index]
            XCTAssertEqual(stages.compactMap(\.event.stage),
                           setup + ["text_encoder"] + Array(repeating: "denoiser", count: total + 1) + ["png"])
            XCTAssertEqual(stages.compactMap { $0.event.drawingSteps?.completed }, Array(0...total))
            XCTAssertTrue(stages.filter { $0.event.stage != "denoiser" }.allSatisfy { $0.event.progress?.kind == .indeterminate })
        }
    }

    func testRecordedQwenCancellationAndDrawingEstimate() async throws {
        let harness = try Harness("qwen-cancel-replay")
        defer { harness.remove() }
        let client = harness.client
        let live = try await client.prepareGeneration(GenerationLaunch())
        let model = try XCTUnwrap(live.models.last)
        let request = try GenerationRequest(model: model, prompt: "A pear", width: 1024, height: 1024, seed: "000000000000002a")
        let recorder = EventRecorder()
        let result = try await client.generate(request) { await recorder.record($0) }
        let events = await recorder.events
        XCTAssertEqual(events.map(\.sequence), Array(0...7))
        XCTAssertEqual(events.compactMap { $0.event.transition?.to }, [.running, .cancelling, .cancelled])
        XCTAssertEqual(result.outcome.state, .cancelled)
        XCTAssertEqual(result.outcome.error?.message, "job was cancelled")
        let progress = events.filter { $0.event.type == .progress }
        XCTAssertEqual(progress.map(\.event.stage), ["text_encoder", "denoiser", "denoiser"])
        XCTAssertEqual(progress.map(\.event.generationStage.rawValue), ["Reading prompt…", "Creating image…", "Creating image…"])
        XCTAssertEqual(progress.compactMap { $0.event.drawingSteps?.completed }, [0, 1])

        var estimate = StepEstimate()
        for event in progress {
            estimate.update(event)
            XCTAssertNil(estimate.label)
        }
        // The real job stopped after one step. Simulate just the next step
        // using the recorded stage and interval, without editing the replay.
        let first = try XCTUnwrap(progress.last)
        let zero = try XCTUnwrap(progress.first { $0.event.drawingSteps?.completed == 0 })
        let interval = first.timestampUnixMs - zero.timestampUnixMs
        let second = JobEvent.Event(type: .progress, transition: nil, stage: first.event.stage,
                                    progress: .init(kind: .steps, completed: 2, total: first.event.progress?.total), result: nil)
        estimate.update(JobEvent(eventRevision: 1, jobId: first.jobId, sequence: first.sequence + 1,
                                 timestampUnixMs: first.timestampUnixMs + interval, event: second))
        XCTAssertEqual(estimate.label, "About 5 min left")
        for event in events where event.sequence > first.sequence {
            estimate.update(event)
            XCTAssertNil(estimate.label)
        }
    }

    func testQwenSlowRunCanCancelDuringSteps() async throws {
        let harness = try Harness("qwen-slow")
        defer { harness.remove() }
        let client = harness.client
        let live = try await client.prepareGeneration(GenerationLaunch())
        let model = try XCTUnwrap(live.models.last)
        let request = try GenerationRequest(model: model, prompt: "A pear", width: 1024, height: 1024, seed: "000000000000002a")
        let result = try await client.generate(request) { event in
            if event.event.progress?.completed == 0 { _ = try await client.cancel(event.jobId) }
        }
        XCTAssertEqual(result.outcome.state, .cancelled)
        XCTAssertEqual(try harness.attempts(), 1)
    }

    func testFlux3RequestPreservesLongTextAndSeedAndExportsResult() async throws {
        let harness = try Harness("flux3-result")
        defer { harness.remove() }
        let client = harness.client
        let live = try await client.prepareGeneration(GenerationLaunch())
        let model = try XCTUnwrap(live.models.first { $0.model == CatalogModel.flux3 })
        XCTAssertEqual(model.fixedSteps, 16)
        XCTAssertNil(model.guidance)
        XCTAssertEqual(model.maxPromptTokens, 8_192)
        XCTAssertEqual(model.bf16?.precision, "bf16")
        let presets = SizePreset.choices(for: model)
        XCTAssertTrue(presets.contains { $0.id == "1024x1024" })
        XCTAssertTrue(presets.allSatisfy { model.allowsSize(width: $0.width, height: $0.height) })
        let prompt = "  Near the river\n" + String(repeating: "a", count: 17_000) + "  "
        let seed = "12345678ffffffff"
        let request = try GenerationRequest(model: model, prompt: prompt, width: 1024, height: 1024, seed: seed)
        XCTAssertEqual(request.profile, "reference")
        XCTAssertEqual(request.parameters.steps, 16)
        XCTAssertEqual(request.parameters.precision, "bf16")
        XCTAssertFalse(try client.reproduction(of: request).requestJSON.contains("guidance"))
        XCTAssertThrowsError(try harness.request(model))
        XCTAssertThrowsError(try GenerationRequest(model: model, prompt: prompt, width: 512, height: 512, seed: seed, guidance: 0))
        let recorder = EventRecorder()
        let result = try await client.generate(request) { await recorder.record($0) }
        let events = await recorder.events
        XCTAssertEqual(events.compactMap { $0.event.progress?.completed }, Array(0...16))
        XCTAssertEqual(result.outcome.effectiveSettings?.precision.first?.arithmetic, "f32")
        let job = try await client.jobStatus(result.jobId)
        XCTAssertEqual(job.request.prompt, prompt)
        XCTAssertEqual(job.request.seed, seed)
        let entry = PromptHistoryEntry(request: request, lockSeed: true, jobID: result.jobId)
        let history = PromptHistory(directory: harness.root)
        _ = try history.record(entry)
        let saved = try XCTUnwrap(history.load().first)
        XCTAssertEqual(saved.prompt, prompt)
        XCTAssertEqual(saved.modelName, model.name)
        let settings = try XCTUnwrap(saved.restoredSettings(in: live.models, live: true))
        XCTAssertEqual(settings.settings.steps, "16")
        XCTAssertEqual(settings.settings.guidance, "")
        XCTAssertEqual(settings.settings.seed, seed)
        XCTAssertTrue(settings.settings.lockSeed)
        let restored = try await client.historyImage(saved)
        XCTAssertNotNil(try restored?.output?.verifiedBytes())
    }

    func testFirstSizeUsesLargeSquareUntilTheUserSavesAnotherSize() async throws {
        let harness = try Harness("flux3-ready")
        defer { harness.remove() }
        let client = harness.client
        let preferences = Preferences(defaults: MemoryDefaults())
        let stopped = try await client.models().map(ModelCapability.whileStopped)
        let live = try await client.prepareGeneration(GenerationLaunch()).models
        XCTAssertEqual(stopped.map(\.id), live.map(\.id))
        for (models, isLive) in [(stopped, false), (live, true)] {
            for model in models {
                let first = preferences.settings(for: model, live: isLive)
                XCTAssertEqual([first.width, first.height], ["1024", "1024"], model.name)
            }
        }
        let flux = try XCTUnwrap(live.first { $0.model == CatalogModel.flux3 })
        var saved = preferences.settings(for: flux, live: true)
        saved.width = "512"
        saved.height = "512"
        preferences.saveSettings(saved, for: flux.id)
        XCTAssertEqual(preferences.settings(for: flux, live: true), saved)
        let offline = try XCTUnwrap(stopped.first { $0.id == flux.id })
        XCTAssertEqual(preferences.settings(for: offline, live: false), saved)
    }

    func testSwitchAndHistoryRecheckSettingsAgainstCurrentLimits() async throws {
        let harness = try Harness("flux3-ready")
        defer { harness.remove() }
        let live = try await harness.client.prepareGeneration(GenerationLaunch())
        let flux = try XCTUnwrap(live.models.first { $0.model == CatalogModel.flux3 })
        let other = try XCTUnwrap(live.models.first { $0.guidance != nil })
        let request = try GenerationRequest(model: other, prompt: "Keep me", width: 1536, height: 1024,
                                            seed: "aaaaaaaa00000001", steps: 4, guidance: 3)
        let entry = PromptHistoryEntry(request: request, lockSeed: true)
        let defaults = MemoryDefaults()
        let preferences = Preferences(defaults: defaults)
        XCTAssertNil(entry.restoredSettings(in: [flux], live: true))
        let valid = try XCTUnwrap(entry.restoredSettings(in: live.models, live: true))
        XCTAssertEqual(valid.model.id, other.id)
        XCTAssertNil(valid.notice)
        XCTAssertTrue(valid.skipped.isEmpty)
        let old = ModelSettings(entry)
        XCTAssertEqual(valid.settings, old)
        preferences.saveSettings(old, for: other.id)
        var stale = old
        XCTAssertEqual(stale.reconcile(with: flux, live: false), [])
        XCTAssertEqual(stale.reconcile(with: flux, live: true), ["steps", "guidance"])
        XCTAssertEqual([stale.width, stale.height], ["1536", "1024"])
        XCTAssertEqual(stale.guidance, "")
        XCTAssertEqual(stale.steps, "16")
        XCTAssertTrue(flux.allowsSize(width: try XCTUnwrap(Int(stale.width)), height: try XCTUnwrap(Int(stale.height))))
        stale.width = "768"
        preferences.saveSettings(stale, for: flux.id)
        XCTAssertEqual(Preferences(defaults: defaults).settings(for: other, live: true), old)
        XCTAssertEqual(preferences.settings(for: flux, live: true), stale)
        try harness.scenario("size-over-cap")
        let larger = try await harness.client.discover().models
        let bounded = try XCTUnwrap(larger.first)
        stale.width = "2560"
        stale.height = "2560"
        XCTAssertTrue(stale.reconcile(with: bounded, live: true).contains("size"))
        XCTAssertFalse(bounded.exceedsImageArea(width: try XCTUnwrap(Int(stale.width)), height: try XCTUnwrap(Int(stale.height))))
    }

    func testMissingFlux3BecomesReadyOnExternalArrivalAndNeverDownloads() async throws {
        let harness = try Harness("models-missing")
        defer { harness.remove() }
        let rows = try await harness.client.models()
        XCTAssertEqual(rows.map(\.availability), [.missing, .missing, .missing])
        XCTAssertEqual(rows.map { $0.catalog.snapshotBytes }, [15_980_131_745, 32_848_305_533, nil])
        let flux = try XCTUnwrap(rows.last?.catalog)
        let page = try XCTUnwrap(flux.modelPage)
        XCTAssertEqual(page.absoluteString, "https://huggingface.co/black-forest-labs/flux-3-image-klein")
        let plan = try await harness.client.modelDownloadPlan(source: page.absoluteString)
        XCTAssertTrue(plan.localOnly)
        XCTAssertFalse(plan.supported)
        do {
            try await harness.client.downloadModel(plan, cancellation: .init()) { _ in }
            XCTFail("No acquisition is allowed for FLUX 3.")
        } catch EngineFailure.input {}
        _ = try await harness.client.start()
        let before = try await harness.client.capabilities()
        XCTAssertFalse(before.models.contains(where: \.canGenerate))
        let file = harness.root.appending(path: "hub/models--black-forest-labs--flux-3-image-klein/snapshots/\(flux.revision)/tokenizer/tokenizer.json")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data().write(to: file)
        let after = try await harness.client.capabilities()
        XCTAssertEqual(after.models.filter(\.canGenerate).map(\.id), [flux.id])
        let ready = try await harness.client.models()
        XCTAssertTrue(plan.alreadyReady(in: ready))
        XCTAssertEqual(ready.last?.bf16?.source, .cache)
    }

    func testIncompleteAndUnreadableAreNotMissingAndKeepInspectionDetails() async throws {
        for (scenario, code, detail, action) in [
            ("models-incomplete", StructuredError.Code.integrityFailed, "model_index.json", HuggingFaceCache.Repair.downloadMissing),
            ("models-conflict", .integrityFailed, "model_index.json", .moveToTrash),
            ("models-unreadable", .permissionDenied, "Cannot open the tokenizer.", .refresh)
        ] {
            let harness = try Harness(scenario)
            defer { harness.remove() }
            let rows = try await harness.client.models()
            XCTAssertEqual(rows.map(\.availability), [.incomplete, .missing, .missing])
            XCTAssertFalse(rows.contains(where: \.ready))
            do {
                _ = try await harness.client.inspectModel(legacyModels[0])
                XCTFail("Expected file details")
            } catch EngineFailure.command(let failure) {
                XCTAssertEqual(failure.code, code)
                XCTAssertTrue(failure.cacheNotice.contains(detail))
                XCTAssertTrue(failure.cacheNotice.contains(failure.message))
                let cache = HuggingFaceCache(root: harness.configuration.huggingFaceCache)
                let repair = await cache.repair(for: legacyModels[0], failure: failure)
                XCTAssertEqual(repair, action)
                if action == .downloadMissing {
                    let plan = try await harness.client.modelDownloadPlan(source: legacyModels[0].model)
                    XCTAssertEqual(plan.transferBytes, 8)
                    XCTAssertEqual(plan.cacheBytes, 24)
                } else if action == .moveToTrash {
                    let snapshot = try await cache.scan(catalog: legacyModels)
                    let repository = try XCTUnwrap(snapshot.repositories.first)
                    try cache.trash(repository, activeModel: nil) { url in
                        try FileManager.default.moveItem(at: url, to: harness.root.appending(path: "trash"))
                    }
                    let after = try await harness.client.models()
                    XCTAssertEqual(after.first?.availability, .missing)
                }
            }
        }
    }

    func testLiveResidencyTransitionsKeepTheSelectedModelDuringCreation() async throws {
        for state in ["loading", "unloading"] {
            let harness = try Harness("models-\(state)")
            defer { harness.remove() }
            let client = harness.client
            let live = try await client.prepareGeneration(GenerationLaunch())
            let selected = try XCTUnwrap(live.models.first)
            XCTAssertEqual(selected.state, state)
            XCTAssertTrue(selected.canGenerate)
            let request = try harness.request(selected)
            let result = try await client.generate(request) { event in
                guard event.event.progress?.completed == 1 else { return }
                let inventory = try await client.modelInventory()
                XCTAssertEqual(inventory.status.activeJob, event.jobId)
                let refreshed = try XCTUnwrap(inventory.capabilities?.models.first)
                XCTAssertEqual(refreshed.bf16?.state, state)
                XCTAssertEqual(inventory.rows.first?.availability, .ready)
                let selection = ModelSelection(previousID: selected.id, models: [refreshed])
                XCTAssertEqual(selection.id, selected.id)
                        XCTAssertNil(selection.notice)
                _ = try await client.cancel(event.jobId)
            }
            XCTAssertEqual(result.outcome.state, .cancelled)
        }
    }

    func testDisappearanceAnnouncesFallbackWithoutChangingHistory() async throws {
        let harness = try Harness("disappearing")
        defer { harness.remove() }
        let before = try await harness.client.prepareGeneration(GenerationLaunch()).models
        let first = try XCTUnwrap(before.first)
        let request = try GenerationRequest(model: first, prompt: "Pear", width: 256, height: 256, seed: "0000000000000001")
        let entry = PromptHistoryEntry(request: request, lockSeed: true)
        let after = try await harness.client.capabilities().models
        let selection = ModelSelection(previousID: first.id, models: after)
        XCTAssertEqual(selection.id, legacyModels[1].id)
        XCTAssertTrue(try XCTUnwrap(selection.notice).contains("Z-Image Turbo"))
        XCTAssertNil(entry.restoredSettings(in: after, live: true))
        XCTAssertNotNil(entry.restoredSettings(in: before, live: true))
        let none = ModelSelection(previousID: first.id, models: [])
        XCTAssertNil(none.id)
        XCTAssertTrue(try XCTUnwrap(none.notice).contains(first.name))
    }

    func testFlux3UsesTheSharedSizeGridAndPixelCap() async throws {
        let harness = try Harness("flux3-ready")
        defer { harness.remove() }
        let models = try await harness.client.prepareGeneration(GenerationLaunch()).models
        let flux = try XCTUnwrap(models.first { $0.model == CatalogModel.flux3 })
        let presets = SizePreset.choices(for: flux).map(\.id)
        for model in models {
            XCTAssertEqual(SizePreset.choices(for: model).map(\.id), presets)
        }
        XCTAssertTrue(presets.contains("2560x1440"))
        XCTAssertTrue(presets.contains("1440x2560"))
        XCTAssertEqual(flux.maxImageArea, 4_194_304)
        func request(_ width: Int, _ height: Int) throws -> GenerationRequest {
            try GenerationRequest(model: flux, prompt: "A pear", width: width, height: height, seed: "000000000000002a")
        }
        for (width, height) in [(256, 256), (640, 480), (1920, 1088), (2560, 1440), (2048, 2048)] {
            let entry = PromptHistoryEntry(request: try request(width, height), lockSeed: true)
            let restored = try XCTUnwrap(entry.restoredSettings(in: models, live: true))
            XCTAssertEqual([restored.settings.width, restored.settings.height], [String(width), String(height)])
        }
        for (width, height) in [(240, 256), (257, 256), (256, 2576), (2048, 2064)] {
            XCTAssertThrowsError(try request(width, height))
        }
    }

    func testFlux3PromptRefusalPreservesEngineNumbersBeforeQueueing() async throws {
        let harness = try Harness("flux3-prompt")
        defer { harness.remove() }
        let live = try await harness.client.prepareGeneration(GenerationLaunch())
        let model = try XCTUnwrap(live.models.first { $0.model == CatalogModel.flux3 })
        let request = try GenerationRequest(model: model, prompt: String(repeating: "pear ", count: 8192),
                                            width: 640, height: 480, seed: "000000000000002a")
        do {
            _ = try await harness.client.generate(request) { _ in XCTFail("Unexpected job") }
            XCTFail("Expected refusal")
        } catch EngineFailure.command(let failure) {
            let notice = try XCTUnwrap(failure.generationNotice)
            XCTAssertTrue(notice.contains(failure.message))
            XCTAssertTrue(notice.contains("8200") && notice.contains("8192"))
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: harness.data.appending(path: "request").path))
    }

    func testFlux3SlowRunCanCancelAtFirstStep() async throws {
        let harness = try Harness("flux3-slow")
        defer { harness.remove() }
        let client = harness.client
        let live = try await client.prepareGeneration(GenerationLaunch())
        let model = try XCTUnwrap(live.models.first { $0.model == CatalogModel.flux3 })
        let request = try GenerationRequest(model: model, prompt: "A snowy clearing", width: 512, height: 512, seed: "000000000000002a")
        let result = try await client.generate(request) { event in
            if event.event.progress?.completed == 0 {
                XCTAssertEqual(event.event.progress?.total, 16)
                _ = try await client.cancel(event.jobId)
            }
        }
        XCTAssertEqual(result.outcome.state, .cancelled)
    }

    func testCreateUsesStoppedInventoryAndSubmitsOnceAfterStarting() async throws {
        let harness = try Harness()
        defer { harness.remove() }
        let client = harness.client
        let inventory = try await client.models()
        let offline = try XCTUnwrap(inventory.first.map(ModelCapability.whileStopped))
        XCTAssertTrue(offline.canGenerate)
        XCTAssertTrue(offline.width.contains(1024))
        XCTAssertFalse(offline.width.contains(2048))
        XCTAssertNil(offline.steps)
        XCTAssertNil(offline.maxImageArea)
        XCTAssertTrue(SizePreset.choices(for: offline).allSatisfy { $0.width <= 1024 && $0.height <= 1024 })
        XCTAssertFalse(SizePreset.choices(for: offline).contains { $0.id == "1024x720" })
        let launch = GenerationLaunch()
        let live = try await client.prepareGeneration(launch)
        let model = try XCTUnwrap(live.models.first { $0.id == offline.id })
        let request = try harness.request(model)
        let outcome = try await client.generate(request, launch: launch) { _ in }
        XCTAssertEqual(outcome.outcome.state, .succeeded)
        do {
            _ = try await client.generate(request, launch: launch) { _ in }
            XCTFail("The same Create action must not submit twice.")
        } catch is CancellationError {}
        XCTAssertEqual(try harness.attempts(), 1)
    }

    func testSizeScenesAndSeparateRefusalsBeforeQueueing() async throws {
        let harness = try Harness("size-over-cap")
        defer { harness.remove() }
        let client = harness.client
        _ = try await client.start()
        for scene in ["size-qhd", "size-qhd-portrait", "size-qhd-klein", "size-over-cap", "size-memory"] {
            try harness.scenario(scene)
            let models = try await client.discover().models
            XCTAssertEqual(models.map(\.id), legacyModels.map(\.id))
            XCTAssertEqual(models.compactMap(\.admissibleMaxSquare), [2048, 2000])
            for model in models {
                XCTAssertEqual(model.maxImageArea, 4_194_304)
                for axis in [model.width, model.height] {
                    XCTAssertEqual(axis.min, 256)
                    XCTAssertEqual(axis.max, 2560)
                    XCTAssertEqual(axis.multipleOf, 16)
                }
            }
        }
        let model = try await client.discover().models.last
        let zImage = try XCTUnwrap(model)
        try harness.scenario("size-over-cap")
        let overCap = try harness.request(zImage).withWireSize(width: 2560, height: 2560)
        do {
            _ = try await client.generate(overCap) { _ in XCTFail("Unexpected generation event") }
            XCTFail("Expected Studio to block this size")
        } catch EngineFailure.input {
            XCTAssertFalse(FileManager.default.fileExists(atPath: harness.data.appending(path: "attempts").path))
        }
        do {
            _ = try await runCopiedInvocation(client.reproduction(of: overCap).invocation, temporaryDirectory: harness.root)
            XCTFail("Expected a pixel-cap refusal")
        } catch EngineFailure.command(let error) {
            XCTAssertEqual(error.code, .invalidInput)
            XCTAssertEqual(error.context.field, "/height")
            XCTAssertTrue(error.message.contains("4194304"))
        }
        try harness.scenario("size-memory")
        let overMemory = try harness.request(zImage, side: 2016)
        do {
            _ = try await client.generate(overMemory) { _ in XCTFail("Unexpected generation event") }
            XCTFail("Expected a memory refusal")
        } catch EngineFailure.resourceRefused(let error) {
            XCTAssertEqual(error.code, .resourceRefused)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: harness.data.appending(path: "request").path))
        let status = try await client.status()
        XCTAssertFalse(status.hasWork)
    }

    func testCancelWhileStartingAndStartFailureSubmitNothing() async throws {
        let harness = try Harness("slow-start")
        defer { harness.remove() }
        let launch = GenerationLaunch()
        let preparing = Task { try await harness.client.prepareGeneration(launch) }
        let marker = harness.data.appending(path: "starting")
        for _ in 0..<100 {
            if FileManager.default.fileExists(atPath: marker.path) { break }
            try await Task.sleep(for: .milliseconds(5))
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: marker.path))
        XCTAssertTrue(launch.cancelBeforeSubmission())
        do {
            _ = try await preparing.value
            XCTFail("Cancelled preparation must not produce a request.")
        } catch is CancellationError {}
        _ = try await harness.client.stop()
        try harness.scenario("start-failed")
        do {
            _ = try await harness.client.prepareGeneration(GenerationLaunch())
            XCTFail("A start failure must prevent Create.")
        } catch EngineFailure.command(let error) {
            XCTAssertEqual(error.code, .unavailable)
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: harness.data.appending(path: "attempts").path))
    }

    func testReviewHistoryOpensThePreviousImageDuringAnotherJob() async throws {
        let harness = try Harness("qwen-turbo-history")
        defer { harness.remove() }
        let client = harness.client
        let live = try await client.prepareGeneration(GenerationLaunch())
        let first = try harness.request(XCTUnwrap(live.models.first))
        let result = try await client.generate(first) { _ in }
        let entry = PromptHistoryEntry(request: first, lockSeed: false, jobID: result.jobId)
        let model = try XCTUnwrap(live.models.first { $0.model == CatalogModel.qwenTurbo })
        let next = try GenerationRequest(model: model, prompt: "Another image", width: 768, height: 512,
                                         seed: "000000000000002a")
        let outcome = try await client.generate(next) { event in
            guard event.event.drawingSteps?.completed == 2 else { return }
            XCTAssertNotEqual(event.jobId, result.jobId)
            let previous = try await client.historyImage(entry)
            XCTAssertNotNil(try previous?.output?.verifiedBytes())
            _ = try await client.cancel(event.jobId)
        }
        XCTAssertEqual(outcome.outcome.state, .cancelled)
        XCTAssertEqual(try harness.attempts(), 2)
    }

    func testHistoryRestoresVerifiedImageAndHandlesPrunedJob() async throws {
        let harness = try Harness()
        defer { harness.remove() }
        let request = try await harness.startedRequest()
        let result = try await harness.client.generate(request) { _ in }
        let image = try await harness.client.exportPNG(result)
        let verified = try image.verifiedBytes()
        let preview = try XCTUnwrap(PromptHistory.preview(from: verified))
        let entry = PromptHistoryEntry(request: request, lockSeed: false, jobID: result.jobId,
                                       completedAt: .now, preview: preview)
        let restored = try await harness.client.historyImage(entry)
        XCTAssertEqual(try restored?.output?.verifiedBytes(), verified)
        XCTAssertEqual(try restored?.output.map { try Data(contentsOf: $0.sharingFile(prompt: entry.prompt)) }, verified)
        try harness.scenario("pruned")
        let pruned = try await harness.client.historyImage(entry)
        XCTAssertNil(pruned)
        XCTAssertEqual(entry.preview, preview)
    }
    func testLeavingDownloadPageRejectsPlanEvenIfCheckFinishes() async throws {
        let harness = try Harness("models")
        defer { harness.remove() }
        let rows = try await harness.client.models()
        let row = try XCTUnwrap(rows.first)
        XCTAssertTrue(row.canAcquire(repair: nil))
        let check = ModelTransferCancellation()
        do {
            _ = try await harness.client.modelDownloadPlan(source: row.model, cancellation: check) { _ in
                check.interrupt()
            }
            XCTFail("A cancelled check must not publish a plan.")
        } catch is CancellationError {}
        XCTAssertTrue(check.isRequested)
    }

    func testModelPlanCancelResumeAndDeferredPublication() async throws {
        let harness = try Harness("models")
        defer { harness.remove() }
        let client = harness.client
        let model = try XCTUnwrap(legacyModels.first)
        let plan = try await client.modelDownloadPlan(source: model.model)
        XCTAssertEqual(plan.license, "Apache-2.0")
        XCTAssertEqual(plan.precisions, ["bf16"])
        XCTAssertFalse(FileManager.default.fileExists(atPath: harness.root.appending(path: "store").path))
        do {
            _ = try await client.modelDownloadPlan(source: "example/unsupported")
            XCTFail("Expected the Engine to offer its supported model catalog.")
        } catch EngineFailure.command(let failure) {
            XCTAssertEqual(failure.context.supportedModels?.map(\.model), legacyModels.map(\.model) + [CatalogModel.flux3])
        }

        let identity = try await client.version()
        _ = try await client.start()
        let interrupt = ModelTransferCancellation()
        do {
            try await client.downloadModel(plan, cancellation: interrupt) { event in
                XCTAssertEqual(event.phase, .download)
                XCTAssertEqual(event.completedBytes, 24)
                interrupt.interrupt()
            }
            XCTFail("Expected the Engine to report cancellation.")
        } catch let failure as StructuredError {
            XCTAssertEqual(failure.code, .cancelled)
        }
        let partial = try await client.models().first
        XCTAssertEqual(partial?.ready, false)
        XCTAssertEqual(partial?.partialBytes, 16)

        try harness.scenario("models-failure")
        do {
            try await client.downloadModel(plan, cancellation: ModelTransferCancellation()) { _ in }
            XCTFail("Expected a resumable transfer failure.")
        } catch let failure as StructuredError {
            XCTAssertEqual(failure.context.resource, "download_failed")
        }
        try harness.scenario("models-deferred-download")
        do {
            try await client.downloadModel(plan, cancellation: ModelTransferCancellation()) { _ in }
            XCTFail("Expected publication to require a stopped Engine.")
        } catch let failure as StructuredError {
            XCTAssertEqual(failure.context.resource, "daemon_running")
        }
        let deferred = try await client.models().first
        XCTAssertEqual(deferred?.ready, false)
        XCTAssertEqual(deferred?.partialBytes, 32)
        XCTAssertEqual(deferred?.originalBytes, 0)
        let staged = try await client.modelDownloadPlan(source: model.model)
        XCTAssertEqual(staged.transferBytes, 0)
        XCTAssertEqual(staged.cacheBytes, 0)
        XCTAssertEqual(staged.stagedBytes, 32)
        XCTAssertFalse(staged.alreadyReady(in: [try XCTUnwrap(deferred)]))
        let queued = harness.data.appending(path: "queued")
        try Data().write(to: queued)
        do {
            _ = try await client.stopForModelChange(expectedBuild: identity)
            XCTFail("Store changes must leave queued Engine work alone.")
        } catch EngineFailure.input(let guidance) {
            XCTAssertTrue(guidance.contains("idle"))
        }
        XCTAssertTrue(FileManager.default.fileExists(atPath: harness.data.appending(path: "running").path))
        try FileManager.default.removeItem(at: queued)
        let stopped = try await client.stopForModelChange(expectedBuild: identity)
        XCTAssertEqual(stopped?.state, .stopped)
        try Data().write(to: harness.data.appending(path: "record-commands"))
        // The confirmation for a transfer also permits publishing its verified files.
        // Reuse the original transfer plan without allowing a second download.
        try await client.downloadModel(plan, offline: true, cancellation: ModelTransferCancellation()) { event in
            XCTAssertNotEqual(event.phase, .download)
        }
        let offlineCommands = try String(contentsOf: harness.data.appending(path: "commands"), encoding: .utf8)
            .split(separator: "\n").filter { $0.hasPrefix("model ") }
        XCTAssertEqual(offlineCommands.count, 1)
        XCTAssertTrue(offlineCommands.first?.contains("--offline") == true)
        let installed = try await client.models().first
        XCTAssertEqual(installed?.installedPrecisions?.map(\.precision), ["bf16"])
        XCTAssertEqual(installed?.bf16?.source, .cache)
        XCTAssertEqual(installed?.partialBytes, 0)
        XCTAssertEqual(installed?.totalBytes, 0)
    }

    func testBF16SelectionAndPrivateRemovalWithAndWithoutSharedSnapshot() async throws {
        let harness = try Harness("models-owned")
        defer { harness.remove() }
        let client = harness.client
        let model = legacyModels[0]
        let owned = try await client.models()
        XCTAssertEqual(owned.first?.bf16?.source, .store)
        XCTAssertEqual(owned.first?.privateVersions.map(\.precision), ["bf16", "u8", "u4"])
        XCTAssertEqual(owned.first?.totalBytes, 176)
        XCTAssertEqual(owned.first?.cacheBytes, 0)
        XCTAssertTrue(try XCTUnwrap(owned.first).removalNotice.contains("check whether"))
        let file = harness.root.appending(path: "hub/models--black-forest-labs--FLUX.2-klein-4B/snapshots/\(model.revision)/tokenizer/tokenizer.json")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data().write(to: file)
        try await client.removeModel(model, removal: .precision("bf16"))
        let mixed = try await client.models()
        XCTAssertEqual(mixed.first?.totalBytes, 112)
        XCTAssertEqual(mixed.first?.bf16?.source, .cache)
        XCTAssertTrue(try XCTUnwrap(mixed.first).afterRemoval.contains("shared"))
        XCTAssertTrue(try XCTUnwrap(mixed.first).removalNotice.contains("stays available"))
        let live = try await client.prepareGeneration(GenerationLaunch()).models
        let first = try XCTUnwrap(live.first)
        XCTAssertEqual(first.precision.first, "u8")
        let retained = ModelSelection(previousID: model.id, models: live)
        XCTAssertEqual(retained.id, model.id)
        XCTAssertNil(retained.notice)
        let request = try GenerationRequest(model: first, prompt: "Pear", width: 256, height: 256, seed: "000000000000002a")
        XCTAssertEqual(request.profile, "reference")
        XCTAssertEqual(request.parameters.precision, "bf16")
        XCTAssertEqual(first.admissibleMaxSquare, 2048)
        XCTAssertFalse(first.exceedsAdmissibleSquare(width: 2048, height: 2048))
        XCTAssertTrue(first.exceedsAdmissibleSquare(width: 2064, height: 2048))
        XCTAssertEqual(first.bf16?.admissibleMaxSquare, 2000)
        _ = try await client.stop()
        try await client.removeModel(model, removal: .precision("u4"))
        let shared = try await client.models().first
        XCTAssertEqual(shared?.privateVersions.map(\.precision), ["u8"])
        XCTAssertEqual(shared?.bf16?.source, .cache)
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path))
        try FileManager.default.removeItem(at: file)
        let reducedRows = try await client.models()
        let onlyReduced = try XCTUnwrap(reducedRows.first)
        XCTAssertEqual(onlyReduced.availability, .missing)
        XCTAssertEqual(onlyReduced.privateVersions.map(\.precision), ["u8"])
        XCTAssertEqual(onlyReduced.privateVersions.first?.storeBytes, 64)
        let unavailable = ModelCapability.whileStopped(onlyReduced)
        XCTAssertFalse(unavailable.canGenerate)
        let none = ModelSelection(previousID: model.id, models: [unavailable])
        XCTAssertNil(none.id)
        XCTAssertNotNil(none.notice)
        XCTAssertThrowsError(try GenerationRequest(model: unavailable, prompt: "Pear", width: 256, height: 256,
                                                   seed: "0000000000000001"))
        let plan = try await client.modelDownloadPlan(source: model.model)
        XCTAssertFalse(plan.alreadyReady(in: [onlyReduced]))
        XCTAssertGreaterThan(plan.transferBytes, 0)
        try await client.removeModel(model, removal: .precision("u8"))
        let empty = try await client.models()
        XCTAssertEqual(empty.first?.availability, .missing)
        XCTAssertEqual(empty.first?.displayBytes(plan: plan), plan.transferBytes)
        XCTAssertTrue(try XCTUnwrap(empty.first).afterRemoval.contains("set up"))
    }

    func testLocalBF16DownloadPlanRequiresRecheckOnCacheLoss() async throws {
        let harness = try Harness("models-cache")
        defer { harness.remove() }
        let client = harness.client
        _ = try await client.models()
        let model = legacyModels[0]
        let plan = try await client.modelDownloadPlan(source: model.model)
        XCTAssertEqual(plan.transferBytes, 0)
        let file = harness.root.appending(path: "hub/models--black-forest-labs--FLUX.2-klein-4B/snapshots/\(model.revision)/tokenizer/tokenizer.json")
        try FileManager.default.removeItem(at: file)
        do {
            try await client.downloadModel(plan, cancellation: .init()) { _ in }
            XCTFail("A local plan must never turn into an implicit download.")
        } catch EngineFailure.modelFilesChanged {}
    }

    func testErrorStateLeftoversStayRemovableInStoppedAndLiveInventory() async throws {
        let harness = try Harness("models-leftovers")
        defer { harness.remove() }
        let client = harness.client
        let klein = legacyModels[0]
        let zImage = legacyModels[1]

        func check(_ row: StoreModel, precision: String, availability: StoreModel.Availability) throws {
            XCTAssertEqual(row.availability, availability)
            XCTAssertEqual(row.totalBytes, 128)
            XCTAssertEqual(row.privateVersions.count, 1)
            let leftover = try XCTUnwrap(row.privateVersions.first)
            XCTAssertEqual(leftover.source, .store)
            XCTAssertEqual(leftover.profile, "optimized")
            XCTAssertEqual(leftover.precision, precision)
            XCTAssertEqual(leftover.state, "error")
            XCTAssertEqual(leftover.storeBytes, 128)
            XCTAssertFalse(leftover.usable)
        }

        for running in [false, true] {
            if running { _ = try await client.start() }
            let inventory = try await client.modelInventory()
            XCTAssertEqual(inventory.status.state, running ? .ready : .stopped)
            let missing = try XCTUnwrap(inventory.rows.first { $0.catalog == klein })
            let ready = try XCTUnwrap(inventory.rows.first { $0.catalog == zImage })
            XCTAssertEqual(missing.state, "error")
            try check(missing, precision: "u8", availability: .missing)
            try check(ready, precision: "u4", availability: .ready)
            XCTAssertEqual(ready.bf16?.source, .cache)
            XCTAssertFalse(inventory.rows.contains { $0.availability == .incomplete })
            let models = inventory.capabilities?.models ?? inventory.rows.map(ModelCapability.whileStopped)
            XCTAssertEqual(models.filter(\.canGenerate).map(\.id), [zImage.id])
            try check(await client.inspectModel(klein), precision: "u8", availability: .missing)
            try check(await client.inspectModel(zImage), precision: "u4", availability: .ready)
        }

        _ = try await client.stop()
        try await client.removeModel(klein, removal: .precision("u8"))
        try await client.removeModel(zImage, removal: .precision("u4"))
        let cleaned = try await client.models()
        XCTAssertEqual(cleaned.first { $0.catalog == klein }?.availability, .missing)
        XCTAssertEqual(cleaned.first { $0.catalog == zImage }?.bf16?.source, .cache)
        XCTAssertTrue(cleaned.allSatisfy { $0.privateVersions.isEmpty && $0.totalBytes == 0 })
    }

    func testSavedU8PreferenceKeepsTheModelWithBF16AndFallsBackWithoutIt() async throws {
        let harness = try Harness("models-mixed")
        defer { harness.remove() }
        let client = harness.client
        let model = legacyModels[0]
        let defaults = MemoryDefaults()
        defaults.set(try JSONEncoder().encode([model.id: "u8"]), forKey: "modelPrecisions")
        let preferences = Preferences(defaults: defaults)
        var saved = ModelSettings()
        saved.width = "768"
        saved.height = "512"
        preferences.saveSettings(saved, for: model.id)

        let live = try await client.prepareGeneration(GenerationLaunch()).models
        let selection = ModelSelection(previousID: model.id, models: live)
        let selected = try XCTUnwrap(live.first { $0.id == selection.id })
        XCTAssertEqual(selected.id, model.id)
        XCTAssertEqual(preferences.settings(for: selected, live: true), saved)
        XCTAssertEqual(selected.precision.first, "u8")
        let request = try harness.request(selected)
        XCTAssertEqual(request.parameters.precision, "bf16")
        let result = try await client.generate(request) { _ in }
        XCTAssertEqual(result.outcome.state, .succeeded)

        let file = harness.configuration.huggingFaceCache
            .appending(path: "models--black-forest-labs--FLUX.2-klein-4B/snapshots/\(model.revision)/tokenizer/tokenizer.json")
        try FileManager.default.removeItem(at: file)
        let remaining = try await client.capabilities().models
        XCTAssertEqual(remaining.first?.precision, ["u8"])
        XCTAssertEqual(remaining.first?.inventoryRow.availability, .missing)
        XCTAssertEqual(ModelSelection(previousID: model.id, models: remaining).id, legacyModels[1].id)
    }

    func testCancellingLiveVerificationDoesNotStopDaemonOrPublishAnEmptyInventory() async throws {
        let harness = try Harness("models-live-check")
        defer { harness.remove() }
        let client = harness.client
        _ = try await client.start()
        let log = harness.data.appending(path: "commands")
        try Data().write(to: harness.data.appending(path: "record-commands"))
        let check = Task { try await client.modelInventory() }
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while (try? String(contentsOf: log, encoding: .utf8).contains("capabilities --json")) != true {
            guard ContinuousClock.now < deadline else {
                check.cancel()
                return XCTFail("Live check did not reach capabilities")
            }
            try await Task.sleep(for: .milliseconds(20))
        }
        check.cancel()
        do {
            _ = try await check.value
            XCTFail("Cancelled checks must not return an inventory")
        } catch is CancellationError {}
        try harness.scenario("models-cache")
        let retry = try await client.modelInventory()
        XCTAssertEqual(retry.status.state, .ready)
        XCTAssertEqual(retry.rows.filter(\.ready).count, 3)
    }

    func testModelInventoryReportsRehashAndCanBeCancelled() async throws {
        let harness = try Harness("models-list-wait")
        defer { harness.remove() }
        let cancellation = ModelTransferCancellation()
        do {
            _ = try await harness.client.models(cancellation: cancellation) { event in
                XCTAssertEqual(event.phase, .rehash)
                cancellation.interrupt()
            }
            XCTFail("Expected cancellation while checking model files.")
        } catch is CancellationError {}
    }

    func testCompanionsFollowReportedEngineVersion() async throws {
        let harness = try Harness()
        defer { harness.remove() }
        let bin = URL(fileURLWithPath: harness.configuration.cliPath).deletingLastPathComponent()
        let session = harness.client.session
        let manager = FileManager.default
        try harness.scenario("engine-07")
        for name in ["Resut_ResutMetal.bundle", "Resut_ResutModels.bundle",
                     "Resut_ResutEngine.bundle", "Resut_ResutContracts.bundle"] {
            try await assertSelectionProblem(harness.configuration, session: session, contains: name)
            try manager.createDirectory(at: bin.appending(path: name), withIntermediateDirectories: false)
        }
        try manager.removeItem(at: bin.appending(path: "mlx.metallib"))
        let selection = try await EngineSelection.inspect(harness.configuration, session: session)
        XCTAssertNotNil(selection.client)
        XCTAssertEqual(selection.identity?.engineVersion, "0.7.0")
        XCTAssertFalse(selection.shouldRecheck(isBusy: false))

        try harness.scenario("engine-06")
        try await assertSelectionProblem(harness.configuration, session: session, contains: "mlx.metallib")
        try manager.removeItem(at: bin.appending(path: "Resut_ResutModels.bundle"))
        XCTAssertTrue(selection.shouldRecheck(isBusy: false))
    }

    func testSourceEngineFirstRunAndUnusableSelections() async throws {
        let harness = try Harness()
        defer { harness.remove() }
        let session = harness.client.session
        let selection = try await EngineSelection.inspect(.init(), session: session)
        guard case .firstRun = selection else { return XCTFail("Expected first-run guidance.") }
        XCTAssertTrue(EngineSelection.buildInstructions.contains("Engine README"))
        XCTAssertTrue(EngineSelection.selectionInstructions.contains("build/target/release"))

        let executable = URL(fileURLWithPath: harness.configuration.cliPath)
        let bin = executable.deletingLastPathComponent()
        let nonExecutable = bin.appending(path: "non-executable")
        try Data().write(to: nonExecutable)
        let missing = "Studio can’t find the Engine. It was moved or deleted. Choose it again, or build it anew."
        for (url, message) in [(bin, "isn’t an executable"), (nonExecutable, "isn’t an executable"),
                               (bin.appending(path: "missing"), missing),
                               (bin.appending(path: "resutd"), "isn’t the Resut Engine")] {
            var configuration = harness.configuration
            configuration.cliPath = url.path
            try await assertSelectionProblem(configuration, session: session, contains: message)
        }

        for (scenario, reason) in [("invalid-version", "invalid version information"),
                                   ("large-version", "invalid version information"),
                                   ("hang-version", "didn’t respond"),
                                   ("version", "Found Engine 0.2.0. Studio works with Engine 0.3.x, 0.4.x, 0.5.x, 0.6.x, or 0.7.x")] {
            try harness.scenario(scenario)
            try await assertSelectionProblem(harness.configuration, session: session, contains: reason)
        }
        try harness.scenario("default")
        try FileManager.default.removeItem(at: bin.appending(path: "mlx.metallib"))
        try await assertSelectionProblem(harness.configuration, session: session, contains: "mlx.metallib")
        try FileManager.default.removeItem(at: bin.appending(path: "resutd"))
        try await assertSelectionProblem(harness.configuration, session: session, contains: "resutd")
        try FileManager.default.removeItem(at: executable)
        try await assertSelectionProblem(harness.configuration, session: session, contains: missing)
    }

    func testUnrelatedProgramReceivesOnlyVersionQueries() async throws {
        let harness = try Harness("wrong")
        defer { harness.remove() }
        try Data().write(to: harness.data.appending(path: "record-commands"))
        try await assertSelectionProblem(harness.configuration, session: harness.client.session,
                                         contains: "isn’t the Resut Engine")
        for command in [harness.client.status, harness.client.start, harness.client.stop] {
            do {
                _ = try await command()
                XCTFail("An unrelated program must receive no Engine commands.")
            } catch EngineFailure.wrongCLI {}
        }
        let commands = try String(contentsOf: harness.data.appending(path: "commands"), encoding: .utf8)
        XCTAssertEqual(commands.split(separator: "\n"), Array(repeating: "--version --json", count: 3))
    }

    func testRebuildInPlaceAndPathSwitchPreservePreferencesAndSession() async throws {
        let harness = try Harness()
        defer { harness.remove() }
        let session = harness.client.session
        let preferences = Preferences(defaults: MemoryDefaults())
        try preferences.save(harness.configuration)
        let request = try await harness.startedRequest()
        let result = try await harness.client.generate(request) { _ in }
        let preview = try await harness.client.exportPNG(result)
        let bytes = try preview.verifiedBytes()
        let initialIdentity = try await harness.client.version()
        XCTAssertEqual(initialIdentity.displayName, "0.5.0+mock.1 · Standard · aaaaaaaa")
        XCTAssertFalse(harness.client.buildChanged)

        let next = harness.root.appending(path: "next build")
        try FileManager.default.createDirectory(at: next, withIntermediateDirectories: false)
        try Harness.installMock(at: next)
        let replacement = next.appending(path: "resut")
        XCTAssertEqual(rename(replacement.path, harness.configuration.cliPath), 0)
        try harness.scenario("rebuilt")
        XCTAssertTrue(harness.client.buildChanged)
        do {
            _ = try await harness.client.status()
            XCTFail("The checked client must reject the replaced file.")
        } catch EngineFailure.buildChanged {}
        do {
            _ = try await harness.client.generate(request) { _ in XCTFail("Stale submission must not run.") }
            XCTFail("The stale selection must fail before submission.")
        } catch EngineFailure.buildChanged {}
        let inspected = try await EngineSelection.inspect(preferences.load(), session: session)
        guard case .selected(let rebuilt, let identity) = inspected else {
            return XCTFail("Expected to reconnect after rebuilding at the same path.")
        }
        XCTAssertEqual(identity.displayName, "0.5.0+mock.1 · Standard · cccccccc · Dirty build")
        let refreshed = try await rebuilt.discover()
        XCTAssertEqual(refreshed.engine.gitCommit, identity.gitCommit)

        try FileManager.default.linkItem(at: next.appending(path: "resutd"), to: replacement)
        var switched = try preferences.load()
        switched.cliPath = replacement.path
        try preferences.save(switched)
        guard case .selected(let second, _) = try await EngineSelection.inspect(preferences.load(), session: session) else {
            return XCTFail("Expected to connect at the second build path.")
        }
        let status = try await second.status()
        XCTAssertEqual(status.state, .ready)
        XCTAssertEqual(try preferences.load().overrides, harness.configuration.overrides)
        XCTAssertEqual(try preview.verifiedBytes(), bytes)
        XCTAssertTrue(FileManager.default.isExecutableFile(atPath: harness.configuration.cliPath))
        XCTAssertTrue(FileManager.default.isExecutableFile(atPath: replacement.path))
    }

    func testCompatibleDaemonFromAnotherBuildCanGenerateAndNeedsExplicitSwitch() async throws {
        let harness = try Harness()
        defer { harness.remove() }
        let client = harness.client
        let identity = try await client.version()
        let selection = EngineSelection.selected(client, identity)
        let started = try await client.start()
        XCTAssertNotEqual(started.engine.binarySha256, identity.binarySha256)
        let matching = selection.presentation(daemon: started)
        XCTAssertEqual(matching.status, "Ready · \(identity.displayName)")
        XCTAssertNil(matching.selectedBuild)
        XCTAssertNil(matching.hint)

        try harness.scenario("other-daemon")
        try Data().write(to: harness.data.appending(path: "queued"))
        let other = try await client.status()
        XCTAssertTrue(other.hasWork)
        let differing = selection.presentation(daemon: other)
        XCTAssertEqual(differing.status, "Running build · Ready · 0.5.0+mock.1 · Standard · eeeeeeee")
        XCTAssertEqual(differing.selectedBuild, identity.displayName)
        XCTAssertTrue(differing.hint?.contains("stop the Engine, then start it again") == true)
        let capabilities = try await client.discover()
        let request = try harness.request(XCTUnwrap(capabilities.models.first))
        let result = try await client.generate(request) { _ in }
        XCTAssertEqual(result.outcome.state, .succeeded)
        XCTAssertEqual(result.engine.gitCommit, other.engine.gitCommit)
        let stillRunning = try await client.status()
        XCTAssertEqual(stillRunning.engine.gitCommit, other.engine.gitCommit)

        let stopped = try await client.stop()
        XCTAssertEqual(stopped.state, .stopped)
        XCTAssertNil(selection.presentation(daemon: stopped).hint)
        let restarted = try await client.start()
        XCTAssertNil(selection.presentation(daemon: restarted).hint)
    }

    func testRecheckBeforeStartAcceptsRebuiltCLIAndRejectsUnsupportedReplacement() async throws {
        let harness = try Harness()
        defer { harness.remove() }
        let session = harness.client.session
        let selection = try await EngineSelection.inspect(harness.configuration, session: session)
        let stopped = try await harness.client.status()
        XCTAssertEqual(stopped.state, .stopped)
        XCTAssertFalse(selection.shouldRecheck(isBusy: false))

        let replacement = harness.root.appending(path: "replacement")
        try FileManager.default.createDirectory(at: replacement, withIntermediateDirectories: false)
        try Harness.installMock(at: replacement)
        XCTAssertEqual(rename(replacement.appending(path: "resut").path, harness.configuration.cliPath), 0)
        try harness.scenario("rebuilt")
        XCTAssertFalse(selection.shouldRecheck(isBusy: true))
        XCTAssertTrue(selection.shouldRecheck(isBusy: false))
        let checked = try await EngineSelection.inspect(harness.configuration, session: session)
        let client = try XCTUnwrap(checked.client)
        let freshStatus = try await client.status()
        XCTAssertEqual(freshStatus.state, .stopped)
        let started = try await client.start()
        XCTAssertEqual(started.state, .ready)
        XCTAssertEqual(started.engine.gitCommit, String(repeating: "c", count: 40))
        _ = try await client.stop()

        try FileManager.default.copyItem(at: replacement.appending(path: "resutd"),
                                         to: replacement.appending(path: "resut"))
        XCTAssertEqual(rename(replacement.appending(path: "resut").path, harness.configuration.cliPath), 0)
        try harness.scenario("version")
        try Data().write(to: harness.data.appending(path: "record-commands"))
        XCTAssertTrue(checked.shouldRecheck(isBusy: false))
        let rejected = try await EngineSelection.inspect(harness.configuration, session: session)
        XCTAssertNil(rejected.client)
        XCTAssertTrue(rejected.failure?.localizedDescription.contains("Engine 0.3.x, 0.4.x, 0.5.x, 0.6.x, or 0.7.x") == true)
        XCTAssertFalse(FileManager.default.fileExists(atPath: harness.data.appending(path: "running").path))
        let commands = try String(contentsOf: harness.data.appending(path: "commands"), encoding: .utf8)
        XCTAssertEqual(commands, "--version --json\n")
    }

    func testSelectionPresentationOffersReplacementOnlyAfterFailedCheck() async throws {
        let harness = try Harness()
        defer { harness.remove() }
        let session = harness.client.session
        XCTAssertFalse(EngineSelection.firstRun.shouldRecheck(isBusy: false))
        XCTAssertFalse(EngineSelection.firstRun.presentation(daemon: nil).offersReplacement)
        let checking = EngineSelection.checking
        XCTAssertFalse(checking.shouldRecheck(isBusy: false))
        XCTAssertEqual(checking.presentation(daemon: nil).status, "Checking…")
        XCTAssertFalse(checking.presentation(daemon: nil).offersReplacement)

        let selected = try await EngineSelection.inspect(harness.configuration, session: session)
        XCTAssertFalse(selected.presentation(daemon: nil).offersReplacement)
        try harness.scenario("version")
        let unavailable = try await EngineSelection.inspect(harness.configuration, session: session)
        XCTAssertFalse(unavailable.shouldRecheck(isBusy: true))
        XCTAssertTrue(unavailable.shouldRecheck(isBusy: false))
        XCTAssertTrue(unavailable.presentation(daemon: nil).offersReplacement)
    }

    private func assertSelectionProblem(_ configuration: EngineConfiguration, session: Session,
                                        contains expected: String, file: StaticString = #filePath,
                                        line: UInt = #line) async throws {
        let selection = try await EngineSelection.inspect(configuration, session: session)
        guard case .unavailable(let problem, _) = selection else {
            return XCTFail("Expected a selection problem containing \(expected).", file: file, line: line)
        }
        XCTAssertTrue(problem.localizedDescription.contains(expected), problem.localizedDescription, file: file, line: line)
    }

    func testDiscoveryLifecycleAndLiteralExecutablePath() async throws {
        let harness = try Harness("dirty")
        defer { harness.remove() }
        let client = harness.client
        let version = try await client.version()
        XCTAssertEqual(version.engineVersion, "0.5.0+mock.1")
        XCTAssertTrue(version.dirty)
        let idle = try await client.status()
        XCTAssertEqual(idle.state, .stopped)
        do {
            _ = try await client.discover()
            XCTFail("Expected an unavailable daemon before start.")
        } catch EngineFailure.command(let error) {
            XCTAssertEqual(error.code, .unavailable)
        }
        let started = try await client.start()
        XCTAssertEqual(started.state, .ready)
        let capabilities = try await client.discover()
        XCTAssertEqual(capabilities.interfaces.cli, [1])
        XCTAssertEqual(capabilities.models.map(\.model), ["example/synthetic-model", "example/second-model"])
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
            XCTAssertThrowsError(try EngineClient(configuration: .init(cliPath: path), session: harness.client.session))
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
            XCTAssertEqual(events.map(\.sequence), Array(0..<UInt64(events.count)))
            XCTAssertEqual(events.prefix(2).map(\.event.type), [.queued, .transition])
            XCTAssertEqual(events.suffix(2).map(\.event.type), [.transition, .result])
            XCTAssertEqual(events[1].event.transition?.to, .running)
            XCTAssertEqual(events.compactMap { $0.event.drawingSteps?.completed }, Array(0...4))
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

    func testTruncatedPromptStillExportsAndShowsANotice() async throws {
        let harness = try Harness("long-prompt")
        defer { harness.remove() }
        _ = try await harness.client.start()
        let models = try await harness.client.discover().models
        let request = try GenerationRequest(model: XCTUnwrap(models.first), prompt: "A fox in the snow",
                                            width: 768, height: 512, seed: "000000000000002a")
        let result = try await harness.client.generate(request) { _ in }
        XCTAssertEqual(result.outcome.state, .succeeded)
        XCTAssertNil(result.outcome.reportableError)
        let image = try await harness.client.exportPNG(result)
        XCTAssertFalse(try image.verifiedBytes().isEmpty)
        var selection = ImageSelection()
        let warnings = try XCTUnwrap(result.outcome.warnings)
        XCTAssertEqual(warnings, ["prompt_truncated: This model reads only the first 512 tokens of a description. The rest was ignored."])
        selection.select(PromptHistoryEntry(request: request, lockSeed: false), warnings: warnings)
        XCTAssertEqual(selection.promptNotice,
                       "This model read only the beginning of your description. Shorten it, or put the most important things first.")
    }

    func testConfirmedStopCancelsStudioGeneration() async throws {
        let harness = try Harness("cancel")
        defer { harness.remove() }
        let client = harness.client
        let request = try await harness.startedRequest()
        let result = try await client.generate(request) { event in
            if event.event.progress?.completed == 1 {
                let stopped = try await client.stop(cancelling: event.jobId)
                XCTAssertEqual(stopped.state, .stopped)
            }
        }
        XCTAssertEqual(result.outcome.state, .cancelled)
        XCTAssertNil(result.outcome.reportableError)
        let status = try await client.status()
        XCTAssertEqual(status.state, .stopped)
        XCTAssertFalse(status.hasWork)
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
        XCTAssertEqual(events.map(\.sequence), [0, 1, 2, 3, 4, 6])
        XCTAssertEqual(Set(events.map(\.jobId)), [result.jobId])
    }

    func testLostSubmissionWithoutJobIDAvoidsRetry() async throws {
        let harness = try Harness("lost-submit")
        defer { harness.remove() }
        let request = try await harness.startedRequest()
        do {
            _ = try await harness.client.generate(request) { _ in XCTFail("Unexpected job event.") }
            XCTFail("Expected disconnected submission.")
        } catch let failure as EngineFailure {
            guard case .streamLost(nil) = failure else { return XCTFail("Unexpected failure: \(failure)") }
            XCTAssertFalse(failure.retryable)
        }
        XCTAssertEqual(try harness.attempts(), 1)
    }

    func testEveryStructuredErrorHasActionableGuidanceAndWireRetryability() async throws {
        let file = ContractTests.directory.appending(path: "structured-error.json")
        let rows = try JSONDecoder().decode([ContractTests.Fixture].self, from: Data(contentsOf: file))
        var tested: Set<StructuredError.Code> = []
        var guidance: Set<String> = []
        for row in rows where row.valid {
            let expected = try Wire.decode(StructuredError.self, from: JSONEncoder().encode(row.instance))
            let harness = try Harness("error:\(row.label)")
            defer { harness.remove() }
            let request = try await harness.startedRequest()
            do {
                _ = try await harness.client.generate(request) { _ in XCTFail("Unexpected event for \(row.label)") }
                XCTFail("Expected \(row.label)")
            } catch let failure as EngineFailure {
                switch failure {
                case .command(let actual), .resourceRefused(let actual):
                    XCTAssertEqual(actual.code, expected.code)
                    XCTAssertEqual(failure.retryable, expected.retryable)
                    let message = try XCTUnwrap(failure.errorDescription)
                    XCTAssertTrue(guidance.insert(message).inserted, row.label)
                    XCTAssertTrue(message.contains(". "), "Expected a message with an action for \(row.label)")
                    tested.insert(actual.code)
                default:
                    XCTFail("Unexpected error for \(row.label): \(failure)")
                }
            }
            XCTAssertEqual(try harness.attempts(), 1)
        }
        XCTAssertEqual(tested, Set(StructuredError.Code.allCases))
    }

    func testBareExitStatusFallbackCannotRetryUnconfirmedSubmission() async throws {
        let actions = [2: "file paths", 3: "compatibility", 4: "access", 5: "diagnostic log",
                       6: "interrupted", 7: "queue space", 70: "configured CLI"]
        for (code, action) in actions {
            let harness = try Harness("exit:\(code)")
            defer { harness.remove() }
            let request = try await harness.startedRequest()
            do {
                _ = try await harness.client.generate(request) { _ in XCTFail("Unexpected event") }
                XCTFail("Expected an unconfirmed exit")
            } catch let failure as EngineFailure {
                guard case .exitStatus(let actual, true) = failure else { return XCTFail("Unexpected \(failure)") }
                XCTAssertEqual(actual, Int32(code))
                XCTAssertTrue(failure.localizedDescription.contains(action))
                XCTAssertTrue(failure.localizedDescription.contains("No job ID"))
                XCTAssertFalse(failure.retryable)
            }
            XCTAssertEqual(try harness.attempts(), 1)
        }
    }

    func testOutOfOrderStreamDropsRegressiveEventAndResumesWithoutReplaying() async throws {
        let harness = try Harness("out-of-order")
        defer { harness.remove() }
        let request = try await harness.startedRequest()
        let events = EventRecorder()
        let result = try await harness.client.generate(request) { await events.record($0) }
        let sequences = await events.events.map(\.sequence)
        XCTAssertEqual(sequences, [0, 1, 2, 3, 4, 6])
        XCTAssertEqual(result.outcome.state, .succeeded)
        XCTAssertEqual(try harness.attempts(), 1)
    }

    func testDurableInterruptedOutcomeAfterRestartWithoutResubmitting() async throws {
        let harness = try Harness("interrupted")
        defer { harness.remove() }
        let request = try await harness.startedRequest()
        let client = harness.client
        async let result = client.generate(request) { _ in }
        // The mock drops its endpoint after emitting the running event.
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while try await client.status().state != .stopped {
            if ContinuousClock.now >= deadline { throw EngineFailure.timeout }
            try await Task.sleep(for: .milliseconds(50))
        }
        _ = try await client.start()
        let interrupted = try await result
        XCTAssertEqual(interrupted.outcome.state, .interrupted)
        XCTAssertEqual(interrupted.outcome.error?.code, .interrupted)
        XCTAssertEqual(try harness.attempts(), 1)
    }

    func testDetailsReviewResultsUseTheSelectedModel() async throws {
        let harness = try Harness("qwen-details")
        defer { harness.remove() }
        let live = try await harness.client.prepareGeneration(GenerationLaunch())
        for (name, count) in [(legacyModels[0].model, 4), (CatalogModel.qwen, 40)] {
            let model = try XCTUnwrap(live.models.first { $0.model == name })
            let request = try GenerationRequest(model: model, prompt: "An owl", width: 768, height: 512,
                                                seed: "000000000000002a", steps: count, guidance: nil)
            let result = try await harness.client.generate(request) { _ in }
            let details = TechnicalDetails(result, locale: Locale(identifier: "en_US"))
            XCTAssertEqual(details.time.first { $0.label == "Drawing" }?.secondary, "\(count) steps, 3.4 s each")
            XCTAssertEqual(details.memory.count, 8)
            XCTAssertEqual(details.parts.count, 5)
            XCTAssertEqual(details.calculation.contains { $0.label == "Guidance" }, count == 4)
        }
    }

    func testMinimalResultStagesPNGWithMissingMeasurements() async throws {
        let harness = try Harness("minimal")
        defer { harness.remove() }
        let request = try await harness.startedRequest()
        let result = try await harness.client.generate(request) { _ in }
        XCTAssertEqual(result.engine.variant, "minimal")
        XCTAssertTrue(result.engine.features.isEmpty)
        XCTAssertNil(result.outcome.measurements)
        let png = try await harness.client.exportPNG(result)
        XCTAssertFalse(try png.verifiedBytes().isEmpty)
    }

    @MainActor
    func testLongCLIJobLeavesMainActorResponsiveAndStreamsProgress() async throws {
        let harness = try Harness("long")
        defer { harness.remove() }
        let request = try await harness.startedRequest()
        let client = harness.client
        let events = EventRecorder()
        let heartbeat = expectation(description: "Main actor responded during the mock job")
        async let result = client.generate(request) { event in
            XCTAssertFalse(Thread.isMainThread)
            await events.record(event)
            if event.event.drawingSteps?.completed == 1 {
                await MainActor.run { heartbeat.fulfill() }
            }
        }
        await fulfillment(of: [heartbeat], timeout: 5)
        let live = try await client.status()
        XCTAssertEqual(live.state, .ready)
        XCTAssertNotNil(live.activeJob)
        let liveEvents = await events.events
        XCTAssertGreaterThanOrEqual(liveEvents.count, 5)
        XCTAssertFalse(liveEvents.contains { $0.event.type == .result })

        let complete = try await result
        let progress = await events.events.compactMap { $0.event.drawingSteps?.completed }
        XCTAssertEqual(progress, [0, 1, 2, 3, 4])
        let observations = try XCTUnwrap(complete.outcome.measurements?.map(\.observation))
        XCTAssertEqual(observations.map(\.availability), [.estimated, .unavailable])
        XCTAssertEqual(observations.first?.value, 4096)
        XCTAssertNil(observations.last?.value)
    }

    func testBoundedStagingAndSimulatedDiskFullKeepPublishedFiles() async throws {
        let harness = try Harness()
        defer { harness.remove() }
        let client = harness.client
        let request = try await harness.startedRequest()
        let result = try await client.generate(request) { _ in }
        var images: [VerifiedImage] = []
        for _ in 0..<4 { images.append(try await client.exportPNG(result)) }
        XCTAssertFalse(FileManager.default.fileExists(atPath: images[0].url.path))
        let latest = try XCTUnwrap(images.last)
        XCTAssertEqual(latest.suggestedFilename(for: "../🖼️"), "Resut-03387165.png")
        XCTAssertEqual(latest.suggestedFilename(for: "Été 東京"), "Été-東京-03387165.png")
        let name = latest.suggestedFilename(for: "../A pear: beside / a window at night")
        XCTAssertEqual(name, "A-pear-beside-a-window-03387165.png")
        XCTAssertEqual(latest.suggestedFilename(for: String(repeating: "A", count: 100)).count, 61)
        let path = harness.root.appending(path: name)
        try latest.save(to: path)
        let saved = try Data(contentsOf: path)
        XCTAssertThrowsError(try latest.save(to: path) { _, _ in
            throw NSError(domain: NSCocoaErrorDomain, code: NSFileWriteOutOfSpaceError)
        }) { error in
            guard case EngineFailure.storageFull("save the PNG") = error else {
                return XCTFail("Unexpected save error: \(error)")
            }
        }
        XCTAssertEqual(try Data(contentsOf: path), saved)
        try harness.scenario("export-full")
        do {
            _ = try await client.exportPNG(result)
            XCTFail("Expected simulated destination I/O error")
        } catch let failure as EngineFailure {
            guard case .exportRefused(let error) = failure else { return XCTFail("Unexpected \(failure)") }
            XCTAssertEqual(error.context.resource, "export_destination_io")
            XCTAssertTrue(failure.localizedDescription.contains("disk space"))
        }
        let remaining = try FileManager.default.contentsOfDirectory(atPath: client.session.directory.path)
        XCTAssertEqual(remaining.count, 3)
        XCTAssertTrue(remaining.allSatisfy { $0.hasPrefix("image-") })
        XCTAssertEqual(try latest.verifiedBytes(), saved)
        XCTAssertEqual(try Data(contentsOf: path), saved)
    }

    func testCopiedInvocationPreservesLiteralPathsAndMultilinePrompt() async throws {
        let harness = try Harness()
        defer { harness.remove() }
        let client = harness.client
        _ = try await client.start()
        let models = try await client.discover().models
      let model = try XCTUnwrap(models.first)
        let prompt = "A pear's shadow\n$(exit 99) `false` $HOME"
        let request = try GenerationRequest(model: model, prompt: prompt, width: 256, height: 256, seed: "ffffffffffffffff")
        let copy = try client.reproduction(of: request)
        XCTAssertEqual(try Wire.decode(GenerationRequest.self, from: Data(copy.requestJSON.utf8)).prompt, prompt)
        let replay = try await runCopiedInvocation(copy.invocation, temporaryDirectory: harness.root)
        XCTAssertEqual(replay.outcome.effectiveSettings?.seed, request.seed)
        let requestOnDisk = try Data(contentsOf: harness.data.appending(path: "request"))
        XCTAssertEqual(requestOnDisk, Data(copy.requestJSON.utf8))
        XCTAssertFalse(try FileManager.default.contentsOfDirectory(atPath: harness.root.path).contains {
            $0.hasPrefix("resut-request.")
        })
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
        let newDestination = harness.root.appending(path: "new.png")
        XCTAssertThrowsError(try image.save(to: newDestination))
        XCTAssertFalse(FileManager.default.fileExists(atPath: newDestination.path))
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
        defaults.bytes = Data(#"{"revision":1,"engine":{"cliPath":"","overrides":{"RESUT_DATA_ROOT":"","RESUT_MEMORY_BUDGET_BYTES":"4096"}}}"#.utf8)
        XCTAssertEqual(try preferences.load(), EngineConfiguration(overrides: ["RESUT_MEMORY_BUDGET_BYTES": "4096"]))
        let migrated = try XCTUnwrap(defaults.bytes)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: migrated) as? [String: Any])
        XCTAssertEqual(object["revision"] as? Int, 2)
        XCTAssertEqual(try preferences.load().overrides, ["RESUT_MEMORY_BUDGET_BYTES": "4096"])
        XCTAssertEqual(defaults.bytes, migrated)

        let future = Data(#"{"revision":999,"engine":{"cliPath":"","overrides":{}}}"#.utf8)
        defaults.bytes = future
        XCTAssertThrowsError(try preferences.load())
        XCTAssertThrowsError(try preferences.save(harness.configuration))
        XCTAssertEqual(defaults.bytes, future)
    }

    func testReopeningPreferencesAfterReplacingTheAppKeepsTheSameConfiguration() throws {
        let harness = try Harness()
        defer { harness.remove() }
        let oldProcess = MemoryDefaults()
        let cli = URL(fileURLWithPath: harness.configuration.cliPath)
        let originalCLI = try Data(contentsOf: cli)
        try Preferences(defaults: oldProcess).save(harness.configuration)

        let newProcess = MemoryDefaults()
        newProcess.bytes = try XCTUnwrap(oldProcess.bytes)
        XCTAssertEqual(try Preferences(defaults: newProcess).load(), harness.configuration)
        XCTAssertEqual(newProcess.bytes, oldProcess.bytes)
        XCTAssertEqual(try Data(contentsOf: cli), originalCLI)
    }

    func testStartupRestoresExactSavedModelAfterEmptyInventory() {
        let defaults = MemoryDefaults()
        let first = selectionModel(revision: "first")
        let chosen = selectionModel(revision: "chosen")
        Preferences(defaults: defaults).saveModelChoice(chosen.id)
        let reopened = Preferences(defaults: defaults)
        var startup = ModelSelection.Startup(rememberedID: reopened.lastChosenModelID)

        XCTAssertEqual(reopened.lastChosenModelID, "example/model@chosen")
        XCTAssertNil(startup.resolve(previousID: nil, models: []).id)
        XCTAssertEqual(reopened.lastChosenModelID, chosen.id)
        XCTAssertEqual(startup.resolve(previousID: nil, models: [first, chosen]).id, chosen.id)
    }

    func testUnavailableSavedModelFallsBackAndStaysSavedForNextLaunch() {
        let preferences = Preferences(defaults: MemoryDefaults())
        let first = selectionModel(revision: "first")
        let chosen = selectionModel(revision: "chosen")
        let incomplete = selectionModel(revision: "chosen", state: "error")
        preferences.saveModelChoice(chosen.id)

        for inventory in [[first], [incomplete, first]] {
            var startup = ModelSelection.Startup(rememberedID: preferences.lastChosenModelID)
            let fallback = startup.resolve(previousID: nil, models: inventory)
            XCTAssertEqual(fallback.id, first.id)
            XCTAssertEqual(startup.resolve(previousID: fallback.id, models: [chosen, first]).id, first.id)
            // Even another empty inventory does not reopen startup restoration.
            XCTAssertNil(startup.resolve(previousID: fallback.id, models: []).id)
            XCTAssertEqual(startup.resolve(previousID: nil, models: [first, chosen]).id, first.id)
            XCTAssertEqual(preferences.lastChosenModelID, chosen.id)
        }

        var nextLaunch = ModelSelection.Startup(rememberedID: preferences.lastChosenModelID)
        XCTAssertEqual(nextLaunch.resolve(previousID: nil, models: [first, chosen]).id, chosen.id)
    }

    func testExplicitChoiceReplacesSavedModelEvenWhenItIsAlreadyTheFallback() {
        let defaults = MemoryDefaults()
        let preferences = Preferences(defaults: defaults)
        let first = selectionModel(revision: "first")
        let chosen = selectionModel(revision: "chosen")
        preferences.saveModelChoice(chosen.id)
        var startup = ModelSelection.Startup(rememberedID: preferences.lastChosenModelID)
        XCTAssertEqual(startup.resolve(previousID: nil, models: [first]).id, first.id)

        preferences.saveModelChoice(first.id)
        let reopened = Preferences(defaults: defaults)
        XCTAssertEqual(reopened.lastChosenModelID, first.id)
        var nextLaunch = ModelSelection.Startup(rememberedID: reopened.lastChosenModelID)
        XCTAssertEqual(nextLaunch.resolve(previousID: nil, models: [chosen, first]).id, first.id)
    }

    func testUnknownSavedModelUsesTheFirstReadyModelWithoutANotice() {
        let preferences = Preferences(defaults: MemoryDefaults())
        let first = selectionModel(revision: "first")
        let unknown = "example/model@unknown"
        preferences.saveModelChoice(unknown)
        var startup = ModelSelection.Startup(rememberedID: preferences.lastChosenModelID)

        let selection = startup.resolve(previousID: nil, models: [first])
        XCTAssertEqual(selection.id, first.id)
        XCTAssertNil(selection.notice)
        XCTAssertEqual(preferences.lastChosenModelID, unknown)
    }

    func testFirstLaunchUsesTheFirstReadyModelWithoutSavingIt() {
        let preferences = Preferences(defaults: MemoryDefaults())
        let incomplete = selectionModel(revision: "incomplete", state: "error")
        let first = selectionModel(revision: "first")
        var startup = ModelSelection.Startup(rememberedID: preferences.lastChosenModelID)

        XCTAssertNil(startup.resolve(previousID: nil, models: [incomplete]).id)
        XCTAssertEqual(startup.resolve(previousID: nil, models: [incomplete, first]).id, first.id)
        XCTAssertNil(preferences.lastChosenModelID)
    }

    func testDraftingBeforeInventoryEndsStartupRestorationWithoutForgettingChoice() {
        let preferences = Preferences(defaults: MemoryDefaults())
        let first = selectionModel(revision: "first")
        let chosen = selectionModel(revision: "chosen")
        preferences.saveModelChoice(chosen.id)
        var startup = ModelSelection.Startup(rememberedID: preferences.lastChosenModelID)
        XCTAssertNil(startup.resolve(previousID: nil, models: []).id)

        startup.cancel()
        XCTAssertEqual(startup.resolve(previousID: nil, models: [first, chosen]).id, first.id)
        XCTAssertEqual(preferences.lastChosenModelID, chosen.id)
    }

    private func selectionModel(revision: String, state: String = "available") -> ModelCapability {
        let version = InstalledPrecision(source: .cache, precision: "bf16", profile: "reference",
                                         state: state, storeBytes: 0, admissibleMaxSquare: nil)
        let row = StoreModel(model: "example/model", revision: revision, state: state, storeBytes: 0,
                             cacheBytes: 32, installedPrecisions: [version], originalBytes: nil, partialBytes: nil,
                             license: nil)
        return ModelCapability.whileStopped(row)
    }

    func testExportUsesPhysicalPathWithSymlinkedSessionParent() async throws {
        let harness = try Harness()
        defer { harness.remove() }
        let parent = harness.root.appending(path: "session-link", directoryHint: .isDirectory)
        try FileManager.default.createSymbolicLink(at: parent, withDestinationURL: harness.root)
        let session = try Session(directory: parent.appending(path: "session"))
        let client = try EngineClient(configuration: harness.configuration, session: session)
        let request = try await harness.startedRequest()
        let result = try await client.generate(request) { _ in }
        let image = try await client.exportPNG(result)
        XCTAssertEqual(try image.verifiedBytes().count, 69)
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
    let data: URL
    let configuration: EngineConfiguration
    let client: EngineClient

    init(_ scenario: String = "default") throws {
        let manager = FileManager.default
        let products = Bundle(for: MockCLITests.self).bundleURL.deletingLastPathComponent()
        root = products.appending(path: "MockCLI-\(UUID().uuidString)", directoryHint: .isDirectory)
        data = root.appending(path: "data ; apostrophe \u{27}", directoryHint: .isDirectory)
        let binaryDirectory = root.appending(path: "mock build ; literal")
        let executable = binaryDirectory.appending(path: "resut")
        do {
            try manager.createDirectory(at: data, withIntermediateDirectories: true)
            try manager.copyItem(at: ContractTests.directory, to: data.appending(path: "fixtures"))
            try scenario.write(to: data.appending(path: "scenario"), atomically: true, encoding: .utf8)
            try manager.createDirectory(at: binaryDirectory, withIntermediateDirectories: true)
            try Self.installMock(at: binaryDirectory)
            configuration = EngineConfiguration(cliPath: executable.path, overrides: [
                "RESUT_DATA_ROOT": data.path,
                "RESUT_MODEL_STORE_ROOT": root.appending(path: "store").path,
                "HF_HUB_CACHE": root.appending(path: "hub").path
            ])
            let session = try Session(directory: root.appending(path: "session ; literal"))
            client = try EngineClient(configuration: configuration, session: session)
        } catch {
            try? manager.removeItem(at: root)
            throw error
        }
    }

    func installBundles() throws {
        let bin = URL(fileURLWithPath: configuration.cliPath).deletingLastPathComponent()
        for component in ["Metal", "Models", "Engine", "Contracts"] {
            try FileManager.default.createDirectory(at: bin.appending(path: "Resut_Resut\(component).bundle"),
                                                    withIntermediateDirectories: false)
        }
    }

    static func installMock(at directory: URL) throws {
        let manager = FileManager.default
        let products = Bundle(for: MockCLITests.self).bundleURL.deletingLastPathComponent()
        let cli = directory.appending(path: "resut")
        let daemon = directory.appending(path: "resutd")
        try manager.copyItem(at: products.appending(path: "ResutStudioMockCLI"), to: cli)
        try manager.linkItem(at: cli, to: daemon)
        try Data().write(to: directory.appending(path: "mlx.metallib"))
    }

    func attempts() throws -> Int {
        try XCTUnwrap(Int(String(contentsOf: data.appending(path: "attempts"), encoding: .utf8)))
    }

    func promptCalls() throws -> Int {
        let log = try String(contentsOf: data.appending(path: "commands"), encoding: .utf8)
        return log.split(separator: "\n").filter { $0.hasPrefix("prompt count ") }.count
    }

    func scenario(_ value: String) throws {
        try value.write(to: data.appending(path: "scenario"), atomically: true, encoding: .utf8)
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
    private var values: [String: Data] = [:]
    var bytes: Data? {
        get { values["studioPreferences"] }
        set { values["studioPreferences"] = newValue }
    }

    override func data(forKey defaultName: String) -> Data? {
        values[defaultName]
    }

    override func set(_ value: Any?, forKey defaultName: String) {
        values[defaultName] = value as? Data
    }
}
