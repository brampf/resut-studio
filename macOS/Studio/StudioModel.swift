import AppKit
import Observation
import ResutStudioCore
import SwiftUI
import UniformTypeIdentifiers

@Observable @MainActor
final class StudioModel {
    enum PromptControls { case size, options }
    var promptControls: PromptControls?
    private let preferences: Preferences
    let models = ModelManager()
    private var reviewRoot: URL?
    private var modelMaintenance = false
    private var session: Session?
    private var historyStore: PromptHistory?
    private(set) var history: [PromptHistoryEntry] = []
    private(set) var historyError: String?
    private(set) var modelNotice: String?
    private(set) var sizeNotice: String?
    private(set) var historyRestoreNotice: String?
    private(set) var imageSelection = ImageSelection()
    private(set) var openingHistory = false
    enum HistoryImageState {
        case engineStopped, pruned, failed

        var notice: String {
            switch self {
            case .engineStopped: "Start the Engine to open the full image."
            case .pruned: "The full image is no longer available. Create it again."
            case .failed: "Studio couldn’t open the full image. Try again or create it again."
            }
        }
    }

    private(set) var historyImageState: HistoryImageState?
    private(set) var creationCancelled = false
    private(set) var startingForCreation = false
    enum IssueAction { case smallerImage(width: String, height: String), engineSettings }
    private(set) var issueAction: IssueAction?
    private(set) var issueDetail: String?
    private var generationLaunch: GenerationLaunch?
    private var cancelOnAcknowledgement = false
    private var queuedAtMilliseconds: UInt64?
    private var reportedDuration: Duration?
    private(set) var outputPrompt = ""
    var selectedHistory: PromptHistoryEntry? { history.first { $0.id == imageSelection.historyID } }
    var displayedPrompt: String { selectedHistory?.prompt ?? (image == nil ? prompt : outputPrompt) }
    var displayedPrecision: String? { selectedHistory?.precision ?? imagePrecision }
    var showingCreation: Bool { generating && imageSelection.historyID == nil }
    var canExport: Bool { output != nil && !showingCreation }
    var creationStatus: CreationStatus {
        CreationStatus(generating: generating, jobID: jobID, state: jobState, cancelling: cancelling)
    }
    var canCancel: Bool { creationStatus.canCancel }
    private var imagePrecision: String?
    private(set) var displayedDuration: Duration?
    var showTechnicalDetails = false
    var reviewWindowSize: CGSize? {
        #if DEBUG
        guard reviewRoot != nil else { return nil }
        return reviewSmallWindow ? CGSize(width: 780, height: 560) : CGSize(width: 1180, height: 760)
        #else
        return nil
        #endif
    }

    var reviewSmallWindow: Bool {
        #if DEBUG
        reviewRoot != nil && ProcessInfo.processInfo.environment["RESUT_STUDIO_REVIEW_FRAME"] == "small"
        #else
        false
        #endif
    }

    var reviewAppearance: ColorScheme? {
        #if DEBUG
        guard reviewRoot != nil else { return nil }
        return switch ProcessInfo.processInfo.environment["RESUT_STUDIO_REVIEW_APPEARANCE"] {
        case "light": .light
        case "dark": .dark
        default: nil
        }
        #else
        nil
        #endif
    }

    #if DEBUG
    var reviewModelPicker = false
    var reviewScene: String? {
        reviewRoot == nil ? nil : ProcessInfo.processInfo.environment["RESUT_STUDIO_REVIEW_SCENE"]
    }

    func populateReviewScene() async {
        if reviewScene == "full-model-picker" || reviewScene == "history-reduced" || reviewScene == "qwen-history" {
            await models.waitForInventory()
            if reviewScene == "full-model-picker" {
                prompt = "A red fox sitting in fresh snow at sunrise, soft light"
                reviewModelPicker = true
            } else if let entry = history.first {
                await selectHistory(entry.id)
            }
            return
        }
        if let scene = reviewScene, scene.hasPrefix("prompt-") {
            await models.waitForInventory()
            let chosen: ModelInformation = scene == "prompt-refused" ? .flux3 : .klein
            modelID = availableModels.first { $0.catalog.information == chosen }?.id
            prompt = "A red fox in fresh morning snow"
            if scene == "prompt-ignored" || scene == "prompt-refused" {
                let sentence = "A red fox in fresh morning snow under pine trees. "
                prompt = String(repeating: sentence, count: scene == "prompt-ignored" ? 62 : 900)
            }
            return
        }
        if reviewScene == "models-checking" {
            prompt = "A red fox sitting in fresh snow at sunrise, soft light"
            return
        }
        if reviewScene == "disappearing" {
            await models.waitForInventory()
            prompt = "A red fox sitting in fresh snow at sunrise, soft light"
            try? await Task.sleep(for: .seconds(2))
            models.checkStore(using: self)
            return
        }
        let sizeScenes = [
            "size-qhd": ("2560", "1440"),
            "size-qhd-portrait": ("1440", "2560"),
            "size-qhd-klein": ("2560", "1440"),
            "size-over-cap": ("2560", "2560"),
            "size-memory": ("2016", "2016")
        ]
        guard let scene = reviewScene, !needsEngine,
              sizeScenes[scene] != nil || scene.hasPrefix("qwen-") || scene.hasPrefix("flux3-") ||
              ["result", "flux-details", "long-prompt", "generating", "error", "models-downloading"].contains(scene) else { return }
        let deadline = ContinuousClock.now.advanced(by: .seconds(5))
        while client == nil || connecting {
            guard !Task.isCancelled, ContinuousClock.now < deadline else { return }
            try? await Task.sleep(for: .milliseconds(50))
        }
        await models.waitForInventory()
        if scene == "models-downloading" {
            models.choose(nil)
            models.source = "black-forest-labs/FLUX.2-klein-4B"
            await models.prepare(using: self)
            if let plan = models.plan { models.begin(.download(plan), using: self) }
            return
        }
        await start()
        await models.waitForInventory()
        guard selectedModel != nil else { return }
        prompt = "A red fox sitting in fresh snow at sunrise, soft light"
        if scene == "long-prompt" {
            prompt += ", frost on the tips of its whiskers, a trail of paw prints winding through the clearing, tall pines in the distance and a pale pink sky reflected in the snow."
        }
        if scene.hasPrefix("qwen-") {
            let repository = scene.hasPrefix("qwen-turbo-") ? CatalogModel.qwenTurbo : CatalogModel.qwen
            guard let qwen = availableModels.first(where: { $0.model == repository && $0.canGenerate }) else { return }
            (settings.width, settings.height) = ("1280", "720")
            modelID = qwen.id
            if scene.hasSuffix("-size") { promptControls = .size }
            if scene.hasSuffix("-invalid") { settings.height = "720"; promptControls = .size }
            if scene.hasSuffix("-options") { promptControls = .options }
            if scene.hasSuffix("-picker") { reviewModelPicker = true }
            if scene == "qwen-details" || scene.hasSuffix("-slow") || scene.hasSuffix("-result") { await generate() }
            return
        }
        if scene == "flux-details" {
            modelID = availableModels.first { $0.model == "black-forest-labs/FLUX.2-klein-4B" }?.id
        }
        if scene.hasPrefix("flux3-") {
            guard let flux = availableModels.first(where: { $0.model == CatalogModel.flux3 && $0.canGenerate }) else { return }
            modelID = flux.id
            prompt = "A red fox sits on the left of a snowy clearing. First light catches the frost on the pines behind it. The snow reflects a soft blue sky."
            if scene == "flux3-picker" { reviewModelPicker = true; return }
            if scene == "flux3-ready" { promptControls = .options; return }
            if scene == "flux3-prompt" { prompt = String(repeating: prompt + " ", count: 250) }
            await generate()
            return
        }
        if let size = sizeScenes[scene] {
            let name = scene == "size-qhd-klein" ? "black-forest-labs/FLUX.2-klein-4B" : "Tongyi-MAI/Z-Image-Turbo"
            modelID = availableModels.first { $0.model == name }?.id
            (settings.width, settings.height) = size
            promptControls = .size
            return
        }
        settings.width = scene == "error" ? "1536" : "768"
        settings.height = scene == "error" ? "1024" : "512"
        await generate()
    }
    #endif
    var outputFilename: String? { output?.suggestedFilename(for: outputPrompt) }
    private(set) var configuration = EngineConfiguration()
    private(set) var selection = EngineSelection.firstRun
    var client: EngineClient? { selection.client }
    var identity: BuildIdentity? { selection.identity }
    var buildDetails: EngineBuildDetails? {
        identity.map { EngineBuildDetails(chosen: $0, daemon: daemon) }
    }
    let promptCounter = PromptCounter()
    func countRequest(for model: CatalogModel, text: String = "") -> PromptCounter.Request? {
        guard let client else { return nil }
        return .init(client: client, service: daemon?.state == .stopped ? nil : daemon?.engine,
                     model: model, prompt: text)
    }

    var promptRequest: PromptCounter.Request? {
        guard !generating, hasPrompt, let model = selectedModel else { return nil }
        return countRequest(for: model.catalog, text: prompt)
    }
    private(set) var capabilities: Capabilities?
    private(set) var daemon: DaemonStatus?
    private var connectionError: String?
    var selectionError: String? { selection.failure?.localizedDescription ?? connectionError }
    private(set) var connecting = false
    private var inventoryUpdates = ModelInventoryUpdates()
    var generating: Bool { inventoryUpdates.generating }
    private(set) var cancelling = false
    private(set) var jobID: String?
    private(set) var message: String?
    private(set) var error: String?
    private(set) var progress: JobEvent.Progress?
    private var stepEstimate = StepEstimate()
    var remainingTime: String? { cancelling || progress == nil ? nil : stepEstimate.label }
    var stepLabel: String? {
        guard !cancelling, let count = progress?.completed, let total = progress?.total else { return nil }
        return "\(count) of \(total) steps complete"
    }
    var stageLabel: String {
        if cancelling && jobState?.isTerminal != true { return "Cancelling…" }
        return message ?? "Creating image…"
    }
    private(set) var jobState: JobState?
    private(set) var startedAt: ContinuousClock.Instant?
    private(set) var measurements: [JobMeasurement]?
    private(set) var result: GenerationResult?
    private(set) var reproduction: EngineClient.Reproduction?
    private(set) var retryAction: (@MainActor () async -> Void)?
    private var connectionRevision = 0
    private(set) var image: NSImage?
    private(set) var output: VerifiedImage?
    var effective: EffectiveSettings? { result?.outcome.effectiveSettings }
    var panelOpen = false
    var panelModelID: String?
    var addingModel = false

    func addFromLink() {
        models.choose(nil)
        panelOpen = false
        addingModel = true
    }

    var confirmStop = false
    private(set) var starting = false
    private(set) var stopping = false
    var confirmClearHistory = false

    private var startupModelSelection: ModelSelection.Startup
    private(set) var modelID: String? {
        didSet {
            guard oldValue != modelID, let model = selectedModel, model.id == modelID else { return }
            modelNotice = nil
            let previous = availableModels.first { $0.id == oldValue }
            let crossesGrid = previous.map {
                $0.width.multipleOf != model.width.multipleOf || $0.height.multipleOf != model.height.multipleOf
            } ?? false
            let choice = preferences.selection(for: model, live: capabilities != nil, from: crossesGrid ? settings : nil)
            settings = choice.settings
            sizeNotice = choice.notice
            historyRestoreNotice = nil
        }
    }

    func chooseModel(_ id: String) {
        guard availableModels.contains(where: { $0.id == id && $0.canGenerate }) else { return }
        startupModelSelection.cancel()
        modelID = id
        preferences.saveModelChoice(id)
    }

    var prompt = "" {
        didSet {
            if !prompt.isEmpty { startupModelSelection.cancel() }
        }
    }
    var settings = ModelSettings() {
        didSet {
            if settings.width != oldValue.width || settings.height != oldValue.height { sizeNotice = nil }
            if let modelID { preferences.saveSettings(settings, for: modelID) }
        }
    }

    var availableModels: [ModelCapability] {
        capabilities?.models ?? (models.inventory ?? []).map(ModelCapability.whileStopped)
    }
    var selectedModel: ModelCapability? {
        availableModels.first { $0.id == modelID && $0.canGenerate }
    }
    var busy: Bool { connecting || generating || cancelling || modelMaintenance }
    var needsEngine: Bool { configuration.cliPath.isEmpty }
    var needsModel: Bool {
        guard models.inventoryCheck != .checking, !connecting, initialModelCheck != .failed else { return false }
        if let capabilities { return !capabilities.models.contains(where: \.canGenerate) }
        return models.inventory.map { !$0.contains(where: \.ready) } ?? false
    }

    var initialModelCheck: ModelInventoryCheck {
        guard client != nil, !connecting else { return .idle }
        return models.inventoryCheck.initialStatus(hasInventory: selectedModel != nil)
    }

    func retryModelCheck() {
        models.checkStore(using: self)
    }

    private var hasPrompt: Bool { !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var canGenerate: Bool {
        !busy && client != nil && selectedModel != nil && daemon?.maintenanceLocked != true && hasPrompt &&
            promptCounter.blocker(for: promptRequest) == nil
    }

    var canCreate: Bool { canGenerate && validationMessage == nil }

    var createBlocker: String? {
        guard hasPrompt, !generating else { return nil }
        if connecting { return "Wait for Studio to check the Engine." }
        if client == nil { return "Connect an Engine in Settings to create an image." }
        if modelMaintenance || daemon?.maintenanceLocked == true {
            return "Wait for Engine maintenance to finish before creating."
        }
        if selectedModel == nil, initialModelCheck == .idle {
            return "Choose a ready model to create an image."
        }
        return promptCounter.blocker(for: promptRequest)
    }

    init() {
        #if DEBUG
        let reviewProfile = ProcessInfo.processInfo.environment["RESUT_STUDIO_REVIEW_PROFILE"]
        #if STUDIO_UI_TESTING
        guard let profile = reviewProfile, profile.hasPrefix("/"),
              (try? URL(fileURLWithPath: profile).resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
        else { fatalError("UI tests require an isolated Studio review profile.") }
        #endif
        preferences = reviewProfile == nil ? Preferences() : Preferences(defaults: ReviewDefaults())
        #else
        let reviewProfile: String? = nil
        preferences = Preferences()
        #endif
        startupModelSelection = ModelSelection.Startup(rememberedID: preferences.lastChosenModelID)
        do {
            let root: URL
            if let reviewProfile {
                root = URL(fileURLWithPath: reviewProfile, isDirectory: true)
                reviewRoot = root
            } else {
                let support = try FileManager.default.url(
                    for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
                )
                guard let bundleID = Bundle.main.bundleIdentifier else {
                    throw EngineFailure.input("Studio could not identify its Application Support folder.")
                }
                root = support.appending(path: bundleID, directoryHint: .isDirectory)
            }
            configuration = isolated(try preferences.load())
            #if DEBUG
            if let reviewRoot, let reviewScene, reviewScene != "firstrun" {
                configuration.cliPath = reviewRoot.appending(path: "mock-engine/resut").path
                configuration.overrides[EngineConfiguration.Override.dataRoot.rawValue] = reviewRoot.appending(path: "data").path
                configuration.overrides[EngineConfiguration.Override.runtimeRoot.rawValue] = reviewRoot.appending(path: "runtime").path
            }
            #endif
            #if STUDIO_UI_TESTING
            if let reviewRoot, let executable = ProcessInfo.processInfo.environment["RESUT_STUDIO_UI_MOCK_CLI"] {
                configuration.cliPath = executable
                configuration.overrides[EngineConfiguration.Override.dataRoot.rawValue] = reviewRoot.appending(path: "data").path
            }
            #endif
            if !needsEngine { selection = .checking }
            let store = PromptHistory(directory: root)
            historyStore = store
            updateHistory { try $0.load() }
            let directory = root.appending(path: "session", directoryHint: .isDirectory)
            session = try Session(directory: directory, clearPrevious: true)
            #if STUDIO_UI_TESTING
            try Data().write(to: directory.appending(path: "ui-test-ready"))
            #endif
        } catch {
            #if STUDIO_UI_TESTING
            fatalError("UI tests could not initialize the isolated Studio review profile.")
            #else
            self.error = error.localizedDescription
            #endif
        }
    }

    func apply(_ value: EngineConfiguration) async throws {
        guard !busy, !models.locksConfiguration else { return }
        try preferences.save(isolated(value))
        configuration = isolated(try preferences.load())
        panelModelID = nil
        models.reset()
        await connect()
    }

    func connect() async {
        guard !busy, let session else { return }
        connecting = true
        defer { connecting = false }
        clearError()
        confirmStop = false
        connectionError = nil
        connectionRevision += 1
        models.cancelStoreCheck()
        daemon = nil
        capabilities = nil
        selection = needsEngine ? .firstRun : .checking
        do {
            let checked = try await EngineSelection.inspect(configuration, session: session)
            if let client = checked.client {
                do {
                    daemon = try await client.status()
                } catch {
                    if !Task.isCancelled { connectionError = error.localizedDescription }
                }
            }
            selection = checked
            if checked.client != nil { models.checkStore(using: self) }
        } catch {
            if !Task.isCancelled {
                selection = .unavailable(.unavailable(error.localizedDescription))
            }
        }
    }

    func refreshSelectionIfNeeded() async {
        guard selection.shouldRecheck(isBusy: busy) else { return }
        await connect()
    }

    func chooseEngine() async {
        guard !busy, let path = await Self.chooseExecutable() else { return }
        var value = configuration
        value.cliPath = path
        do {
            try await apply(value)
        } catch {
            report(error)
        }
    }

    static func chooseExecutable() async -> String? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Choose resut"
        return await panel.begin() == .OK ? panel.url?.path : nil
    }

    private func isolated(_ value: EngineConfiguration) -> EngineConfiguration {
        guard let reviewRoot else { return value }
        var configuration = value
        configuration.overrides[EngineConfiguration.Override.huggingFaceCache.rawValue] = reviewRoot.appending(path: "hub").path
        configuration.overrides[EngineConfiguration.Override.modelStore.rawValue] = reviewRoot.appending(path: "store").path
        return configuration
    }

    var cacheTrash: @Sendable (URL) throws -> Void {
        if let reviewRoot {
            return { url in
                let trash = reviewRoot.appending(path: "trash", directoryHint: .isDirectory)
                try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
                try FileManager.default.moveItem(at: url, to: trash.appending(path: UUID().uuidString))
            }
        }
        return { url in try FileManager.default.trashItem(at: url, resultingItemURL: nil) }
    }

    func beginModelMaintenance() -> Bool {
        guard !busy else { return false }
        modelMaintenance = true
        connectionRevision += 1
        return true
    }

    func endModelMaintenance() { modelMaintenance = false }

    func setMaintenanceStatus(_ status: DaemonStatus) {
        daemon = status
        if status.state == .stopped { capabilities = nil }
    }

    func becameActive() async {
        await refreshSelectionIfNeeded()
        guard !connecting, !models.locksConfiguration, !models.checkingStore else { return }
        await models.recheck(using: self)
    }

    func applyInventory(_ inventory: ModelInventory) {
        daemon = inventory.status
        connectionError = nil
        updateModels(inventory.capabilities, rows: inventory.rows)
    }

    func monitorEngine() async {
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(2))
            if Task.isCancelled { return }
            await observeEngine()
        }
    }

    private func observeEngine() async {
        guard !connecting, !modelMaintenance, let client else { return }
        let revision = connectionRevision
        let status: DaemonStatus
        do {
            status = try await client.status()
        } catch EngineFailure.buildChanged {
            return
        } catch EngineFailure.missingExecutable {
            return
        } catch EngineFailure.notExecutable {
            return
        } catch {
            if revision == connectionRevision, !connecting, !Task.isCancelled {
                daemon = nil
                if !generating { capabilities = nil }
            }
            return
        }
        guard revision == connectionRevision, !connecting, !Task.isCancelled else { return }
        let changed = status.state != daemon?.state || status.activeJob != daemon?.activeJob ||
            status.waitingJobs != daemon?.waitingJobs
        daemon = status
        if changed, !generating, !models.locksConfiguration {
            models.checkStore(using: self)
        }
    }

    func start() async {
        await refreshSelectionIfNeeded()
        guard !busy, let client, daemon?.state == .stopped else { return }
        starting = true
        defer { starting = false }
        await lifecycle(retry: { [weak self] in await self?.start() }) {
            daemon = try await client.start()
        }
    }

    var canRequestStop: Bool {
        !connecting && !modelMaintenance && (!generating || jobID != nil) && daemon?.state == .ready
    }

    func requestStop() async {
        if generating && canRequestStop {
            confirmStop = true
            return
        }
        await refreshSelectionIfNeeded()
        guard !busy, let client else { return }
        stopping = true
        defer { stopping = false }
        await lifecycle(retry: { [weak self] in await self?.requestStop() }) {
            let status = try await client.status()
            daemon = status
            guard status.state != .stopped else { return }
            if status.hasWork {
                confirmStop = true
            } else {
                daemon = try await client.stop()
            }
        }
    }

    func stop() async {
        guard !connecting, !modelMaintenance, let client else { return }
        if selection.shouldRecheck(isBusy: false) {
            // A rebuild can happen while the confirmation is on screen.
            await requestStop()
            return
        }
        stopping = true
        defer { stopping = false }
        await lifecycle(retry: { [weak self] in await self?.requestStop() }) {
            if let jobID = creationStatus.jobToCancelOnStop { daemon = try await client.stop(cancelling: jobID) }
            else { daemon = try await client.stop() }
        }
    }

    private func lifecycle(retry: @escaping @MainActor () async -> Void, _ operation: () async throws -> Void) async {
        connecting = true
        connectionRevision += 1
        models.cancelStoreCheck()
        clearError()
        defer {
            connecting = false
            if !models.checkingStore { models.checkStore(using: self) }
        }
        do {
            try await operation()
        } catch {
            report(error, retry: retry)
        }
    }

    var imageAreaValidationMessage: String? {
        guard let model = selectedModel, let width = Int(settings.width), let height = Int(settings.height),
              model.exceedsImageArea(width: width, height: height) else { return nil }
        return model.imageAreaLimitMessage
    }

    var validationMessage: String? {
        guard let model = selectedModel else { return nil }
        guard let width = Int(settings.width), width > 0, let height = Int(settings.height), height > 0 else {
            return "Enter a positive width and height."
        }
        if let imageAreaValidationMessage { return imageAreaValidationMessage }
        if capabilities != nil || model.isQwen {
            if !model.allowsSize(width: width, height: height) { return model.dimensionHint }
        } else if !width.isMultiple(of: model.width.multipleOf) || !height.isMultiple(of: model.height.multipleOf) {
            return "Use multiples of \(model.width.multipleOf) pixels on each side."
        }
        if let range = model.steps, !settings.steps.isEmpty, Int(settings.steps).map({ $0 >= range.min && $0 <= range.max }) != true {
            return "Enter between \(range.min) and \(range.max) steps."
        }
        if let range = model.guidance, !settings.guidance.isEmpty,
           Double(settings.guidance).map({ $0.isFinite && $0 >= range.min && $0 <= range.max }) != true {
            return "Enter guidance between \(range.min.formatted()) and \(range.max.formatted())."
        }
        if settings.lockSeed, !GenerationRequest.isValidSeed(settings.seed.lowercased()) { return "Enter a seed with 16 hexadecimal digits." }
        return nil
    }

    func generate() async {
        guard !busy else { return }
        await refreshSelectionIfNeeded()
        guard canGenerate, let model = selectedModel, let client else { return }
        guard validationMessage == nil else { return }

        let inputPrompt = prompt
        let inputWidth = settings.width
        let inputHeight = settings.height
        let inputSteps = settings.steps
        let inputGuidance = settings.guidance
        let locked = settings.lockSeed
        let inputSeed = locked ? settings.seed.lowercased() : GenerationRequest.randomSeed()
        let launch = GenerationLaunch()
        modelNotice = nil
        sizeNotice = nil
        generationLaunch = launch
        cancelOnAcknowledgement = false
        inventoryUpdates.beginGeneration()
        settings.seed = inputSeed
        imageSelection.select(nil)
        let revision = imageSelection.revision
        openingHistory = false
        historyImageState = nil
        creationCancelled = false
        historyRestoreNotice = nil
        clearError()
        stepEstimate = StepEstimate()
        startedAt = .now
        queuedAtMilliseconds = nil
        reportedDuration = nil
        jobState = nil
        message = "Getting ready…"
        defer {
            if let latest = inventoryUpdates.endGeneration() {
                publishModels(latest)
            }
            if !models.locksConfiguration { models.checkStore(using: self) }
            startingForCreation = false
            cancelling = false
            generationLaunch = nil
            jobID = nil
            progress = nil
            message = nil
        }

        do {
            let live = try await client.prepareGeneration(launch) { [weak self] in await self?.showStarting() }
            startingForCreation = false
            models.supersedeStoreCheck()
            updateModels(live, rows: live.models.map(\.inventoryRow))
            guard let serving = live.models.first(where: { $0.id == model.id && $0.canGenerate }) else {
                throw EngineFailure.input("This model is no longer available. Check the selection before creating another image.")
            }
            let request = try GenerationRequest(
                model: serving, prompt: inputPrompt, width: integer(inputWidth, label: "width"),
                height: integer(inputHeight, label: "height"), seed: inputSeed,
                steps: serving.steps == nil || serving.fixedSteps != nil || inputSteps.isEmpty ? nil : integer(inputSteps, label: "step count"),
                guidance: serving.guidance == nil || inputGuidance.isEmpty ? nil : decimal(inputGuidance)
            )
            let reproduction = try client.reproduction(of: request)
            if !cancelling { message = "Submitting…" }
            let result = try await client.generate(request, launch: launch, onReconnect: {
                await self.reconnecting()
            }) { event in await self.receive(event) }
            jobState = result.outcome.state
            progress = nil
            jobID = nil
            if result.outcome.state == .succeeded {
                message = "Finishing image…"
                await stage(result, request: request, locked: locked, reproduction: reproduction, client: client, revision: revision)
            } else if let failure = result.outcome.reportableError {
                report(failure, requestedSize: (inputWidth, inputHeight))
            }
        } catch is CancellationError {
            jobState = .cancelled
        } catch {
            if cancelling && jobID == nil { jobState = .cancelled }
            else if startingForCreation, (error as? EngineFailure).map({ failure in
                if case .buildChanged = failure { return false }
                if case .unavailable = failure { return false }
                return true
            }) ?? true {
                self.error = "The Engine couldn’t start. Check Engine Settings and try again."
                issueAction = .engineSettings
                issueDetail = error.localizedDescription
            } else {
                report(error, requestedSize: (inputWidth, inputHeight))
            }
        }
        if jobState == .cancelled, imageSelection.showsNewImage(createdAt: revision) {
            creationCancelled = true
        }
        daemon = (try? await client.status()) ?? daemon
    }

    private func showStarting() {
        startingForCreation = true
        if !cancelling { message = "Starting the Engine…" }
    }

    private func reconnecting() {
        stepEstimate = StepEstimate()
        message = "Reconnecting…"
        progress = nil
    }

    private func stage(_ result: GenerationResult, request: GenerationRequest, locked: Bool,
                       reproduction: EngineClient.Reproduction, client: EngineClient, revision: Int) async {
        let completedAt = Date()
        let duration = reportedDuration
        var full: VerifiedImage?
        var bitmap: NSImage?
        var thumbnail: Data?
        do {
            let exported = try await client.exportPNG(result, preserving: output)
            let (bytes, preview) = try await Task.detached {
                let bytes = try exported.verifiedBytes()
                return (bytes, PromptHistory.preview(from: bytes))
            }.value
            guard let decoded = NSImage(data: bytes) else {
                throw EngineFailure.protocolError("Studio couldn’t open the finished image.")
            }
            full = exported
            bitmap = decoded
            thumbnail = preview
        } catch {
            if imageSelection.showsNewImage(createdAt: revision) { report(error) }
        }

        let entry = PromptHistoryEntry(request: request, lockSeed: locked, jobID: result.jobId,
                                       completedAt: completedAt, preview: thumbnail)
        updateHistory { try $0.record(entry) }
        guard imageSelection.showsNewImage(createdAt: revision) else { return }
        if full == nil && output != nil { return }
        let historyID = history.first { $0.id == entry.id }?.id
        imageSelection.select(historyID, warnings: bitmap == nil ? [] : result.outcome.warnings ?? [])
        self.result = result
        self.measurements = result.outcome.measurements
        self.reproduction = reproduction
        self.outputPrompt = request.prompt
        self.imagePrecision = request.parameters.precision
        self.displayedDuration = duration
        self.output = full
        self.image = bitmap
    }

    func dismissPromptNotice() {
        imageSelection.dismissPromptNotice()
    }

    func newImage() {
        imageSelection.select(nil)
        prompt = ""
        clearOutput()
        clearError()
    }

    private func clearOutput() {
        openingHistory = false
        historyImageState = nil
        creationCancelled = false
        historyRestoreNotice = nil
        output = nil
        image = nil
        result = nil
        reproduction = nil
        measurements = nil
        displayedDuration = nil
        outputPrompt = ""
        imagePrecision = nil
    }

    enum HistoryAction { case select, openFullImage, reloadImage }

    func selectHistory(_ id: UUID?, action: HistoryAction = .select) async {
        guard let id else { if selectedHistory != nil { newImage() }; return }
        guard let entry = history.first(where: { $0.id == id }),
              action != .select || entry.id != imageSelection.historyID,
              action != .reloadImage || (entry.id == imageSelection.historyID && !openingHistory) else { return }
        let previous = output
        let previousNotice = historyRestoreNotice
        imageSelection.select(id)
        let revision = imageSelection.revision
        clearOutput()
        clearError()
        if action == .reloadImage {
            historyRestoreNotice = previousNotice
        } else {
            restore(entry)
        }
        guard entry.jobID != nil else { return }
        guard let client, daemon?.state == .ready else {
            historyImageState = .engineStopped
            return
        }
        openingHistory = true
        defer { if imageSelection.revision == revision { openingHistory = false } }
        do {
            let restored = try await client.historyImage(entry, preserving: previous)
            guard imageSelection.revision == revision else { return }
            if let job = restored?.job {
                result = job.result
                measurements = job.outcome?.measurements
                if job.request.parameters.precision == "bf16" {
                    reproduction = try client.reproduction(of: job.request)
                }
            }
            guard let restoredOutput = restored?.output else {
                historyImageState = .pruned
                return
            }
            let bytes = try await Task.detached { try restoredOutput.verifiedBytes() }.value
            guard imageSelection.revision == revision else { return }
            guard let bitmap = NSImage(data: bytes) else {
                throw EngineFailure.protocolError("Studio couldn’t open the full image.")
            }
            outputPrompt = entry.prompt
            output = restoredOutput
            image = bitmap
        } catch {
            if imageSelection.revision == revision {
                historyImageState = .failed
            }
        }
    }

    func openFullHistoryImage() async {
        guard let id = imageSelection.historyID, !openingHistory else { return }
        let revision = imageSelection.revision
        if daemon?.state == .stopped {
            openingHistory = true
            await start()
            guard imageSelection.revision == revision else { return }
            openingHistory = false
        }
        guard daemon?.state == .ready else { return }
        await selectHistory(id, action: .openFullImage)
    }

    func useDisplayedSettings() {
        if let selectedHistory {
            restore(selectedHistory)
            if let precision = selectedHistory.precision, precision != "bf16" { return }
        }
        guard let effective else { return }
        prompt = displayedPrompt
        let id = "\(effective.model)@\(effective.revision)"
        guard let model = availableModels.first(where: { $0.id == id && $0.canGenerate }) else {
            historyRestoreNotice = "This model is unavailable. Only the prompt was restored."
            return
        }
        chooseModel(id)
        var values = settings
        values.width = String(effective.width)
        values.height = String(effective.height)
        values.steps = String(effective.steps)
        values.guidance = model.guidance == nil ? "" : String(effective.guidance)
        values.seed = effective.seed
        values.lockSeed = true
        let skipped = values.reconcile(with: model, live: capabilities != nil)
        settings = values
        showRestorationChanges(skipped, model: model)
    }

    func copyImage() async {
        guard let output, canExport else { return }
        do {
            let bytes = try await Task.detached { try output.verifiedBytes() }.value
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setData(bytes, forType: .png)
        } catch { report(error) }
    }

    func clearError() {
        error = nil
        issueAction = nil
        issueDetail = nil
        retryAction = nil
    }

    private func report(_ error: any Error, requestedSize: (String, String)? = nil, retry: (@MainActor () async -> Void)? = nil) {
        if let failure = error as? StructuredError {
            report(EngineFailure(engine: failure), requestedSize: requestedSize, retry: retry)
            return
        }
        issueAction = nil
        issueDetail = error.localizedDescription
        switch error as? EngineFailure {
        case .resourceRefused(let failure) where failure.generationNotice == nil && requestedSize != nil && failure.context.resource != "disk_space":
            if let (width, height) = requestedSize {
                self.error = "This image is too large right now."
                issueAction = .smallerImage(width: width, height: height)
                issueDetail = failure.message
            }
        case .failed(let failure), .command(let failure), .resourceRefused(let failure):
            issueDetail = failure.message
            if let notice = failure.generationNotice { self.error = notice; return }
            switch failure.code {
            case .queueFull: self.error = "The Engine is busy. Wait for the other images to finish and try again."
            case .permissionDenied, .unsafePath: self.error = "The Engine couldn’t access a file. Check its location in Settings."
            case .cancelled, .interrupted: self.error = "Creation stopped. Try again when ready."
            case .deadlineExceeded: self.error = "The Engine took too long to reply. Check its status and try again."
            default: self.error = "The Engine couldn’t finish the request. Check its status and try again."
            }
        case .protocolError, .timeout, .exitStatus:
            self.error = "Studio couldn’t get a response from the Engine. Check its status and try again."
        case .artifactIntegrity, .exportRefused:
            self.error = "Studio couldn’t verify the image. Try creating it again."
        case .streamLost:
            self.error = "Studio lost contact with the Engine. Check its status before trying again."
        default:
            self.error = error.localizedDescription
        }
        retryAction = (error as? EngineFailure)?.retryable == true ? retry : nil
    }

    func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    func cancel() async {
        guard canCancel else { return }
        cancelling = true
        stepEstimate = StepEstimate()
        if generationLaunch?.cancelBeforeSubmission() == true { return }
        if let jobID { await cancelJob(jobID) }
        else { cancelOnAcknowledgement = true }
    }

    private func cancelJob(_ id: String) async {
        guard let client else { return }
        do { _ = try await client.cancel(id) }
        catch {
            if generating, jobID == id { report(error); cancelling = false }
        }
    }

    func save() async {
        guard let output, let outputFilename, canExport else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.allowsOtherFileTypes = false
        panel.isExtensionHidden = false
        panel.nameFieldStringValue = outputFilename
        #if STUDIO_UI_TESTING
        // Open the native panel in the isolated profile, outside its session cache.
        panel.directoryURL = session?.directory.deletingLastPathComponent()
        #endif
        guard await panel.begin() == .OK, let url = panel.url else { return }
        do {
            try await Task.detached { try output.save(to: url) }.value
        } catch {
            report(error)
        }
    }

    func restore(_ entry: PromptHistoryEntry) {
        prompt = entry.prompt
        guard let restored = entry.restoredSettings(in: availableModels, live: capabilities != nil) else {
            historyRestoreNotice = "This model is unavailable. Only the prompt was restored."
            return
        }
        chooseModel(restored.model.id)
        settings = restored.settings
        showRestorationChanges(restored.skipped, model: restored.model, notice: restored.notice)
    }

    private func showRestorationChanges(_ changed: [String], model: ModelCapability, notice: String? = nil) {
        sizeNotice = changed.contains("size") ? "Adjusted the size to \(settings.width) × \(settings.height) for \(model.name)." : nil
        let skipped = changed.filter { $0 != "size" }
        let changes = skipped.isEmpty ? nil : "Could not restore \(skipped.joined(separator: ", "))."
        let messages = [notice, changes].compactMap { $0 }
        historyRestoreNotice = messages.isEmpty ? nil : messages.joined(separator: " ")
    }

    func deleteHistoryEntry(_ id: PromptHistoryEntry.ID) {
        updateHistory { try $0.delete(id) }
        if imageSelection.historyID == id, !history.contains(where: { $0.id == id }) { newImage() }
    }

    func clearHistory() {
        updateHistory { try $0.clear() }
        if history.isEmpty, imageSelection.historyID != nil { newImage() }
    }

    private func updateHistory(_ change: (PromptHistory) throws -> [PromptHistoryEntry]) {
        guard let historyStore else { return }
        do {
            history = try change(historyStore)
            historyError = nil
        } catch {
            historyError = error.localizedDescription
        }
    }

    private func updateModels(_ live: Capabilities?, rows: [StoreModel]) {
        if let latest = inventoryUpdates.receive(live, rows: rows) {
            publishModels(latest)
        }
    }

    private func publishModels(_ latest: ModelInventoryUpdates.Snapshot) {
        let (live, rows) = latest
        let wasStopped = capabilities == nil
        capabilities = live
        models.receive(rows)
        let selection = startupModelSelection.resolve(previousID: modelID, models: availableModels)
        if let model = selectedModel, wasStopped, live != nil {
            var values = settings
            let changed = values.reconcile(with: model, live: true)
            settings = values
            if !changed.isEmpty { showRestorationChanges(changed, model: model) }
        }
        modelID = selection.id
        if let notice = selection.notice { modelNotice = notice }
    }

    private func receive(_ event: JobEvent) async {
        jobID = event.jobId
        if !cancelling { stepEstimate.update(event) }
        switch event.event.type {
        case .queued:
            queuedAtMilliseconds = event.timestampUnixMs
            jobState = .queued
            if cancelOnAcknowledgement {
                cancelOnAcknowledgement = false
                await cancelJob(event.jobId)
            } else if !cancelling { message = "Waiting in line…" }
        case .transition:
            jobState = event.event.transition?.to
            if jobState == .cancelling { cancelling = true }
            if !cancelling { message = jobState == .running ? "Creating image…" : message }
            progress = nil
        case .progress:
            if !cancelling { message = event.event.generationStage.rawValue }
            progress = cancelling ? nil : event.event.drawingSteps
        case .result:
            if let queuedAtMilliseconds, event.timestampUnixMs > queuedAtMilliseconds {
                reportedDuration = .milliseconds(Int64(clamping: event.timestampUnixMs - queuedAtMilliseconds))
            }
            jobState = event.event.result?.outcome.state
        }
    }

    private func integer(_ value: String, label: String) throws -> Int {
        guard let number = Int(value) else {
            throw EngineFailure.input("Enter a whole number for \(label).")
        }
        return number
    }

    private func decimal(_ value: String) throws -> Double {
        guard let number = Double(value), number.isFinite else {
            throw EngineFailure.input("Enter a number for guidance.")
        }
        return number
    }
}

#if DEBUG
private final class ReviewDefaults: UserDefaults {
    private var preferences: [String: Data] = [:]

    override func data(forKey defaultName: String) -> Data? { preferences[defaultName] }

    override func set(_ value: Any?, forKey defaultName: String) {
        preferences[defaultName] = value as? Data
    }
}
#endif
