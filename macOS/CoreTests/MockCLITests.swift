import Foundation
import Darwin
import XCTest
@testable import ResutStudioCore

final class MockCLITests: XCTestCase {
    private let legacyModels = [
        CatalogModel(model: "black-forest-labs/FLUX.2-klein-4B", revision: "e7b7dc27f91deacad38e78976d1f2b499d76a294"),
        CatalogModel(model: "Tongyi-MAI/Z-Image-Turbo", revision: "f332072aa78be7aecdf3ee76d5c247082da564a6")
    ]

    func testCatalogTracksTheEngineIncludingLegacyAndUnknownModels() async throws {
        let harness = try Harness("size-qhd")
        defer { harness.remove() }
        _ = try await harness.client.start()
        for scene in ["size-qhd", "flux3-picker", "default"] {
            try harness.scenario(scene)
            let live = try await harness.client.discover().models
            let rows = try await harness.client.models()
            let catalog = CatalogModel.catalog(inventory: rows, capabilities: live)
            XCTAssertEqual(catalog.map(\.id), live.map(\.id))
            XCTAssertEqual(CatalogModel.catalog(inventory: [], capabilities: live), catalog)
            XCTAssertTrue(catalog.allSatisfy { !$0.summary.isEmpty })
            switch scene {
            case "size-qhd":
                XCTAssertEqual(catalog, legacyModels)
                XCTAssertTrue(live.allSatisfy { $0.maxPromptTokens == nil })
            case "flux3-picker":
                XCTAssertEqual(catalog.map(\.name), ["FLUX.2 klein", "Z-Image Turbo", "FLUX 3 Image Klein"])
                XCTAssertEqual(live.filter(\.canGenerate).count, 3)
                XCTAssertEqual(catalog.last?.installPrecisions, ["bf16"])
            default:
                XCTAssertEqual(catalog.first?.name, "example/synthetic-model")
                XCTAssertNil(live.first?.promptHint)
            }
        }
    }

    func testOfflineCatalogCanRecoverAbsentPinsWithoutAddingFluxToOldEngines() async throws {
        let harness = try Harness("models")
        defer { harness.remove() }
        let client = harness.client
        let old = try await client.catalogAdditions(to: [])
        XCTAssertEqual(old, legacyModels)
        try harness.scenario("models-flux3")
        let current = try await client.catalogAdditions(to: old)
        XCTAssertEqual(current.map(\.model), [CatalogModel.flux3])
        XCTAssertFalse(FileManager.default.fileExists(atPath: harness.root.appending(path: "store").path))
        let all = CatalogModel.catalog(inventory: [], capabilities: [], planned: old + current)
        let remaining = try await client.catalogAdditions(to: all)
        XCTAssertTrue(remaining.isEmpty)
    }

    func testFlux3RequestPreservesLongTextAndSeedAndExportsResult() async throws {
        let harness = try Harness("flux3-result")
        defer { harness.remove() }
        let client = harness.client
        let live = try await client.prepareGeneration(GenerationLaunch())
        let model = try XCTUnwrap(live.models.first { $0.model == CatalogModel.flux3 })
        XCTAssertEqual(model.fixedSteps, 16)
        XCTAssertNil(model.guidance)
        XCTAssertNotNil(model.promptHint)
        XCTAssertEqual(model.maxPromptTokens, 8_192)
        XCTAssertEqual(model.selectablePrecisions.map(\.precision), ["bf16"])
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
        XCTAssertThrowsError(try GenerationRequest(model: model, prompt: prompt, width: 512, height: 512, seed: seed, precision: "u4"))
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
        XCTAssertEqual(valid.precision, "bf16")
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

    func testFlux3LocalOnlyPlanMissingSnapshotAndCacheInstall() async throws {
        let harness = try Harness("models-flux3")
        defer { harness.remove() }
        let client = harness.client
        try Data().write(to: harness.data.appending(path: "record-commands"))
        let rows = try await client.models()
        XCTAssertEqual(rows.count, 3)
        XCTAssertFalse(try XCTUnwrap(rows.first { $0.catalog.isFlux3 }).ready)
        let plan = try await client.modelDownloadPlan(source: CatalogModel.flux3, precisions: ["bf16"])
        XCTAssertFalse(plan.supported)
        XCTAssertTrue(plan.localOnly)
        XCTAssertFalse(plan.canInstallFromCache)
        XCTAssertFalse(plan.alreadyInstalled)
        XCTAssertTrue(plan.license.contains("Kommunity"))
        XCTAssertEqual(plan.transferBytes, 0)
        XCTAssertEqual(plan.requiredFreeBytes, 36_000_000_000)
        let page = try XCTUnwrap(plan.modelPage?.absoluteString)
        XCTAssertTrue(CatalogModel.isFlux3Source(page + "/tree/main"))
        do {
            try await client.downloadModel(plan, cancellation: .init()) { _ in }
            XCTFail("Missing snapshot must not trigger a transfer.")
        } catch let error as StructuredError {
            XCTAssertTrue(try XCTUnwrap(error.importNotice).contains("tokenizer/tokenizer.json"))
        }
        try Data().write(to: harness.data.appending(path: "flux-cache"))
        let cached = try await client.modelDownloadPlan(source: page, precisions: ["bf16"])
        XCTAssertTrue(cached.canInstallFromCache)
        XCTAssertTrue(cached.localOnly)
        let phases = PhaseRecorder()
        try await client.downloadModel(cached, cancellation: .init()) { await phases.append($0) }
        let recorded = await phases.phases
        XCTAssertEqual(recorded, [.rehash, .import, .convert])
        let commands = try String(contentsOf: harness.data.appending(path: "commands"), encoding: .utf8)
        let imports = commands.split(separator: "\n").filter { $0.hasPrefix("model download") && !$0.contains("--plan") }
        XCTAssertEqual(imports.count, 2)
        XCTAssertTrue(imports.allSatisfy { $0.contains("--precision bf16 --offline") && $0.contains(plan.revision) })
        let live = try await client.prepareGeneration(GenerationLaunch())
        XCTAssertTrue(live.models.contains { $0.id == plan.catalog.id && $0.canGenerate })
    }

    func testFlux3FolderImportVerifiesBeforeConversionAndHandlesSpace() async throws {
        let harness = try Harness("models-flux3-revision")
        defer { harness.remove() }
        let client = harness.client
        let folder = harness.root.appending(path: "snapshot ; literal")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        try Data().write(to: harness.data.appending(path: "record-commands"))
        for scenario in ["models-flux3-revision", "models-flux3-space", "models-flux3"] {
            try harness.scenario(scenario)
            let plan = try await client.modelDownloadPlan(source: CatalogModel.flux3, precisions: ["bf16"])
            XCTAssertEqual(plan.hasSpace, scenario != "models-flux3-space")
            do {
                try await client.importModel(plan, directory: folder, cancellation: .init()) { _ in }
                XCTAssertEqual(scenario, "models-flux3")
            } catch EngineFailure.command(let error) {
                XCTAssertEqual(scenario, "models-flux3-revision")
                XCTAssertTrue(try XCTUnwrap(error.importNotice).contains("revision"))
            } catch EngineFailure.resourceRefused(let error) {
                XCTAssertEqual(scenario, "models-flux3-space")
                XCTAssertTrue(try XCTUnwrap(error.importNotice).contains("space"))
            }
        }
        let commands = try String(contentsOf: harness.data.appending(path: "commands"), encoding: .utf8)
        XCTAssertTrue(commands.contains("--directory \(folder.path) --events jsonl"))
        XCTAssertEqual(commands.components(separatedBy: "model convert ").count - 1, 1)
        let rows = try await client.models()
        XCTAssertTrue(rows.contains { $0.catalog.isFlux3 && $0.ready })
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
    func testModelPlanCancelResumeFailureStagedOfflineInstallAndTargetedRemoval() async throws {
        let harness = try Harness("models")
        defer { harness.remove() }
        let client = harness.client
        let model = try XCTUnwrap(legacyModels.first)
        let plan = try await client.modelDownloadPlan(source: model.model, precisions: ["bf16", "u8"])
        XCTAssertEqual(plan.license, "Apache-2.0")
        XCTAssertEqual(plan.precisions, ["bf16", "u8"])
        XCTAssertFalse(FileManager.default.fileExists(atPath: harness.root.appending(path: "store").path))
        do {
            _ = try await client.modelDownloadPlan(source: "example/unsupported", precisions: ["bf16"])
            XCTFail("Expected the Engine to offer its supported model catalog.")
        } catch EngineFailure.command(let failure) {
            XCTAssertEqual(failure.context.supportedModels, legacyModels)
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
        try harness.scenario("models")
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
        let staged = try await client.modelDownloadPlan(source: model.model, precisions: plan.precisions)
        XCTAssertEqual(staged.transferBytes, 0)
        XCTAssertEqual(staged.cacheBytes, 0)
        XCTAssertEqual(staged.stagedBytes, 32)
        XCTAssertFalse(staged.alreadyInstalled)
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
        XCTAssertEqual(installed?.installedPrecisions?.map(\.precision), ["bf16", "u8"])
        XCTAssertEqual(installed?.partialBytes, 0)
        try await client.removeModel(model, removal: .precision("u8"))
        try await client.removeModel(model, removal: .originals)
        let remaining = try await client.models().first
        XCTAssertEqual(remaining?.installedPrecisions?.map(\.precision), ["bf16"])
        XCTAssertEqual(remaining?.originalBytes, 0)
        try await client.removeModel(model, removal: .everything)
        let removed = try await client.models().first
        XCTAssertEqual(removed?.ready, false)
        XCTAssertEqual(removed?.totalBytes, 0)
    }

    func testOfflineInstallationChecksAgainAndNeverStartsDownload() async throws {
        let harness = try Harness("models")
        defer { harness.remove() }
        let model = try XCTUnwrap(legacyModels.first)
        let client = harness.client
        let files = FileManager.default
        let snapshot = harness.root.appending(path: "hub/models--black-forest-labs--FLUX.2-klein-4B/snapshots/\(model.revision)")
        let asset = snapshot.appending(path: "tokenizer/tokenizer.json")
        try files.createDirectory(at: asset.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data().write(to: asset)
        try Data().write(to: harness.data.appending(path: "record-commands"))
        let plan = try await client.modelDownloadPlan(source: model.model, precisions: ["bf16"])
        XCTAssertTrue(plan.canInstallFromCache)
        try files.removeItem(at: asset)
        do {
            try await client.downloadModel(plan, cancellation: ModelTransferCancellation()) { _ in }
            XCTFail("An offline installation requires another check if a cached file disappears.")
        } catch EngineFailure.modelFilesChanged {}
        XCTAssertFalse(files.fileExists(atPath: harness.root.appending(path: "store").path))

        try Data().write(to: asset)
        try await client.downloadModel(plan, cancellation: ModelTransferCancellation()) { _ in }
        let installed = try await client.models()
        let repeatPlan = try await client.modelDownloadPlan(source: model.model, precisions: ["bf16"])
        XCTAssertTrue(repeatPlan.alreadyInstalled)
        let mixed = try await client.modelDownloadPlan(source: model.model, precisions: ["bf16", "u8"])
        XCTAssertEqual(mixed.precisionsToAdd(inventory: installed), ["u8"])
        let log = try String(contentsOf: harness.data.appending(path: "commands"), encoding: .utf8)
        let installCommands = log.split(separator: "\n").filter { $0.hasPrefix("model download") && !$0.contains("--plan") }
        XCTAssertEqual(installCommands.count, 2)
        XCTAssertTrue(installCommands.allSatisfy { $0.contains("--offline") })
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
        for (url, message) in [(bin, "isn’t an executable"), (nonExecutable, "isn’t an executable"),
                               (bin.appending(path: "missing"), "selected file is missing"),
                               (bin.appending(path: "resutd"), "isn’t the Resut Engine")] {
            var configuration = harness.configuration
            configuration.cliPath = url.path
            try await assertSelectionProblem(configuration, session: session, contains: message)
        }

        for (scenario, reason) in [("invalid-version", "invalid version information"),
                                   ("large-version", "invalid version information"),
                                   ("hang-version", "didn’t respond"),
                                   ("version", "Found Engine 0.2.0. Studio works with Engine 0.3.x")] {
            try harness.scenario(scenario)
            try await assertSelectionProblem(harness.configuration, session: session, contains: reason)
        }
        try harness.scenario("default")
        try FileManager.default.removeItem(at: bin.appending(path: "mlx.metallib"))
        try await assertSelectionProblem(harness.configuration, session: session, contains: "mlx.metallib")
        try FileManager.default.removeItem(at: bin.appending(path: "resutd"))
        try await assertSelectionProblem(harness.configuration, session: session, contains: "resutd")
        try FileManager.default.removeItem(at: executable)
        try await assertSelectionProblem(harness.configuration, session: session, contains: "selected file is missing")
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
        XCTAssertEqual(initialIdentity.displayName, "0.3.0+mock.1 · Standard · aaaaaaaa")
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
        XCTAssertEqual(identity.displayName, "0.3.0+mock.1 · Standard · cccccccc · Dirty build")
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
        XCTAssertEqual(differing.status, "Running build · Ready · 0.3.0+mock.1 · Standard · eeeeeeee")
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
        XCTAssertTrue(rejected.failure?.localizedDescription.contains("Engine 0.3.x") == true)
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
        XCTAssertEqual(version.engineVersion, "0.3.0+mock.1")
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
        XCTAssertEqual(sequences, [0, 1, 2, 3, 5])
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
            if event.sequence == 4 {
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
        let progress = await events.events.filter { $0.sequence >= 4 }.compactMap { $0.event.progress?.completed }
        XCTAssertEqual(progress, [1, 2, 3, 4])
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

private actor PhaseRecorder {
    var phases: [ModelOperationEvent.Phase] = []
    func append(_ event: ModelOperationEvent.Event) {
        if let phase = event.phase { phases.append(phase) }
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
