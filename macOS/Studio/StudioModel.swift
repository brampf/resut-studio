import AppKit
import Observation
import ResutStudioCore
import SwiftUI
import UniformTypeIdentifiers

@Observable @MainActor
final class StudioModel {
    private let preferences: Preferences
    let models = ModelManager()
    private var reviewRoot: URL?
    private var preferredPrecisions: [String: String] = [:]
    private var modelMaintenance = false
    private var session: Session?
    private var historyStore: PromptHistory?
    private(set) var history: [PromptHistoryEntry] = []
    private(set) var historyError: String?
    private(set) var historyRestoreNotice: String?
    private var outputPrompt = ""
    var outputFilename: String? { output?.suggestedFilename(for: outputPrompt) }
    private(set) var configuration = EngineConfiguration()
    private(set) var selection = EngineSelection.firstRun
    var client: EngineClient? { selection.client }
    var identity: BuildIdentity? { selection.identity }
    private(set) var capabilities: Capabilities?
    private(set) var daemon: DaemonStatus?
    private var connectionError: String?
    var selectionError: String? { selection.failure?.localizedDescription ?? connectionError }
    private(set) var connecting = false
    private(set) var generating = false
    private(set) var cancelling = false
    private(set) var jobID: String?
    private(set) var message: String?
    private(set) var error: String?
    private(set) var progress: JobEvent.Progress?
    private(set) var jobState: JobState?
    private(set) var startedAt: ContinuousClock.Instant?
    private(set) var finishedAfter: Duration?
    private(set) var measurements: [JobMeasurement]?
    private(set) var externalJob: JobSnapshot?
    private(set) var result: GenerationResult?
    private(set) var reproduction: EngineClient.Reproduction?
    private(set) var retryAction: (@MainActor () async -> Void)?
    private var externalJobID: String?
    private var connectionRevision = 0
    private(set) var image: NSImage?
    private(set) var output: VerifiedImage?
    var effective: EffectiveSettings? { result?.outcome.effectiveSettings }
    var confirmStop = false

    var modelID: String? {
        didSet {
            guard oldValue != modelID else { return }
            steps = ""
            guidance = ""
            if let model = selectedModel {
                if !model.width.contains(Int(width) ?? 0), let fallback = model.width.nearest(to: model.width.min) {
                    width = String(fallback)
                }
                if !model.height.contains(Int(height) ?? 0), let fallback = model.height.nearest(to: model.height.min) {
                    height = String(fallback)
                }
            }
        }
    }

    var prompt = ""
    var width = "512"
    var height = "512"
    var steps = ""
    var guidance = ""
    var seed = GenerationRequest.randomSeed()
    var lockSeed = false

    var selectedModel: ModelCapability? { capabilities?.models.first { $0.id == modelID } }
    var busy: Bool { connecting || generating || cancelling || modelMaintenance }
    var needsEngine: Bool { configuration.cliPath.isEmpty }
    var needsModel: Bool {
        if let capabilities { return !capabilities.models.contains(where: \.canGenerate) }
        return models.installed.map { !$0.contains(where: \.ready) } ?? false
    }

    var selectedPrecision: String? {
        get {
            guard let model = selectedModel else { return nil }
            return (model.conversion(precision: preferredPrecisions[model.id]) ?? model.conversion())?.precision
        }
        set {
            guard let model = selectedModel, let newValue,
                  model.selectablePrecisions.contains(where: { $0.precision == newValue }) else { return }
            preferredPrecisions[model.id] = newValue
            preferences.saveModelPrecisions(preferredPrecisions)
        }
    }
    var canGenerate: Bool {
        !busy && daemon?.state == .ready && daemon?.maintenanceLocked == false &&
        selectedModel?.canGenerate == true && !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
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
        do {
            preferredPrecisions = preferences.modelPrecisions()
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
        externalJob = nil
        externalJobID = nil
        daemon = nil
        capabilities = nil
        selection = needsEngine ? .firstRun : .checking
        do {
            let checked = try await EngineSelection.inspect(configuration, session: session)
            if let client = checked.client {
                do {
                    daemon = try await client.status()
                    if daemon?.state == .ready { updateCapabilities(try await client.capabilities()) }
                } catch {
                    if !Task.isCancelled { connectionError = error.localizedDescription }
                }
            }
            selection = checked
            if let client = checked.client { models.checkStore(client) }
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

    func refreshServingModels() async {
        guard let client, !connecting, !generating else { return }
        let revision = connectionRevision
        guard let status = try? await client.status(), revision == connectionRevision else { return }
        daemon = status
        if status.state == .ready, let latest = try? await client.capabilities(), revision == connectionRevision {
            updateCapabilities(latest)
        } else if status.state == .stopped {
            capabilities = nil
        }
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
                capabilities = nil
            }
            return
        }
        guard revision == connectionRevision, !connecting, !Task.isCancelled else { return }
        let refreshCapabilities = status.state == .ready &&
            (capabilities == nil || status.activeJob != daemon?.activeJob || status.waitingJobs != daemon?.waitingJobs)
        daemon = status
        if status.state == .stopped { capabilities = nil }
        if let active = status.activeJob, active != jobID, !generating { externalJobID = active }
        if !generating, let tracked = externalJobID, externalJob?.state.isTerminal != true || externalJob?.jobId != tracked {
            let job = try? await client.jobStatus(tracked)
            if revision == connectionRevision, !connecting, !generating { externalJob = job ?? externalJob }
        }
        if refreshCapabilities {
            do {
                let latest = try await client.capabilities()
                if revision == connectionRevision, !connecting {
                    updateCapabilities(latest)
                    connectionError = nil
                }
            } catch {
                if revision == connectionRevision, !connecting, !Task.isCancelled {
                    capabilities = nil
                    connectionError = error.localizedDescription
                }
            }
        }
    }

    func start() async {
        await refreshSelectionIfNeeded()
        guard !busy, let client, daemon?.state == .stopped else { return }
        await lifecycle(retry: { [weak self] in await self?.start() }) {
            daemon = try await client.start()
            updateCapabilities(try await client.capabilities())
        }
    }

    func requestStop() async {
        await refreshSelectionIfNeeded()
        guard !busy, let client else { return }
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
        guard !busy, let client else { return }
        if selection.shouldRecheck(isBusy: false) {
            // A rebuild can happen while the confirmation is on screen.
            await requestStop()
            return
        }
        await lifecycle(retry: { [weak self] in await self?.requestStop() }) { daemon = try await client.stop() }
    }

    private func lifecycle(retry: @escaping @MainActor () async -> Void, _ operation: () async throws -> Void) async {
        connecting = true
        connectionRevision += 1
        clearError()
        defer { connecting = false }
        do {
            try await operation()
        } catch {
            report(error, retry: retry)
        }
    }

    func generate() async {
        guard !busy else { return }
        await refreshSelectionIfNeeded()
        guard canGenerate, let model = selectedModel else { return }
        do {
            let seed = lockSeed ? self.seed.lowercased() : GenerationRequest.randomSeed()
            let request = try GenerationRequest(
                model: model, prompt: prompt, width: integer(width, label: "width"),
                height: integer(height, label: "height"), seed: seed,
                steps: steps.isEmpty ? nil : integer(steps, label: "step count"),
                guidance: guidance.isEmpty ? nil : decimal(guidance), precision: selectedPrecision
            )
            self.seed = seed
            await run(request, lockSeed: lockSeed)
        } catch {
            report(error)
        }
    }

    private func run(_ request: GenerationRequest, lockSeed: Bool) async {
        guard !busy else { return }
        await refreshSelectionIfNeeded()
        guard !busy, let client else { return }
        generating = true
        defer {
            generating = false
            jobID = nil
            progress = nil
        }
        clearError()
        startedAt = nil
        finishedAfter = nil
        measurements = nil
        jobState = nil
        message = "Submitting…"
        do {
            let reproduction = try client.reproduction(of: request)
            let result = try await client.generate(request, onReconnect: {
                await self.reconnecting()
            }) { event in
                await self.receive(event, request: request, lockSeed: lockSeed)
            }
            finish(result)
            if result.outcome.state == .succeeded {
                await stage(result, prompt: request.prompt, reproduction: reproduction, client: client)
            } else if let failure = result.outcome.error {
                report(failure, retry: { [weak self] in await self?.run(request, lockSeed: lockSeed) })
            }
        } catch {
            if let startedAt { finishedAfter = startedAt.duration(to: .now) }
            report(error, retry: { [weak self] in await self?.run(request, lockSeed: lockSeed) })
            message = jobState == nil ? "Generation request failed" : "Generation outcome unavailable"
            jobState = nil
        }
        if let latest = try? await client.capabilities() { updateCapabilities(latest) }
        else { capabilities = nil }
        daemon = try? await client.status()
    }

    private func reconnecting() {
        message = "Reconnecting to job…"
        progress = nil
    }

    private func finish(_ result: GenerationResult) {
        jobState = result.outcome.state
        message = nil
        progress = nil
        jobID = nil
        measurements = result.outcome.measurements ?? []
        if let startedAt, finishedAfter == nil { finishedAfter = startedAt.duration(to: .now) }
    }

    private func stage(_ result: GenerationResult, prompt: String, reproduction: EngineClient.Reproduction, client: EngineClient) async {
        message = "Exporting PNG…"
        defer { message = nil }
        do {
            let output = try await client.exportPNG(result, preserving: output)
            let bytes = try await Task.detached { try output.verifiedBytes() }.value
            guard let image = NSImage(data: bytes) else {
                throw EngineFailure.protocolError("The verified output could not be opened as an image.")
            }
            self.outputPrompt = prompt
            self.output = output
            self.image = image
            self.result = result
            self.reproduction = reproduction
        } catch {
            report(error, retry: { [weak self] in
                guard let self, !self.busy else { return }
                self.generating = true
                self.clearError()
                await self.stage(result, prompt: prompt, reproduction: reproduction, client: client)
                self.generating = false
            })
        }
    }

    func clearError() {
        error = nil
        retryAction = nil
    }

    private func report(_ error: any Error, retry: (@MainActor () async -> Void)? = nil) {
        if let failure = error as? StructuredError {
            report(EngineFailure(engine: failure), retry: retry)
            return
        }
        self.error = error.localizedDescription
        retryAction = (error as? EngineFailure)?.retryable == true ? retry : nil
    }

    func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    func cancel() async {
        guard generating, !cancelling, let client, let jobID else { return }
        cancelling = true
        defer { cancelling = false }
        do {
            let job = try await client.cancel(jobID)
            if self.jobID == jobID && [.cancelling, .cancelled].contains(job.state) { message = "Cancelling…" }
        } catch {
            if generating { report(error) }
        }
    }

    func save() async {
        guard let output, let outputFilename else { return }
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
        var skipped: [String] = []
        if capabilities?.models.contains(where: { $0.id == entry.modelID && $0.canGenerate }) == true {
            modelID = entry.modelID
        } else {
            skipped.append("model")
        }
        let model = selectedModel
        if let precision = entry.precision {
            if model?.selectablePrecisions.contains(where: { $0.precision == precision }) == true {
                selectedPrecision = precision
            } else {
                skipped.append("precision")
            }
        }
        if model?.width.contains(entry.width) == true { width = String(entry.width) }
        else { skipped.append("width") }
        if model?.height.contains(entry.height) == true { height = String(entry.height) }
        else { skipped.append("height") }

        if let savedSteps = entry.steps {
            if let range = model?.steps, savedSteps >= range.min, savedSteps <= range.max {
                steps = String(savedSteps)
            } else {
                skipped.append("steps")
            }
        } else {
            steps = ""
        }
        if let savedGuidance = entry.guidance {
            if let range = model?.guidance, savedGuidance >= range.min, savedGuidance <= range.max {
                guidance = String(savedGuidance)
            } else {
                skipped.append("guidance")
            }
        } else {
            guidance = ""
        }
        if GenerationRequest.isValidSeed(entry.seed) {
            seed = entry.seed
            lockSeed = entry.lockSeed
        } else {
            skipped.append("seed")
        }
        historyRestoreNotice = skipped.isEmpty ? nil : "Could not restore: \(skipped.joined(separator: ", "))."
    }

    func deleteHistoryEntry(_ id: PromptHistoryEntry.ID) {
        updateHistory { try $0.delete(id) }
    }

    func clearHistory() {
        updateHistory { try $0.clear() }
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

    private func updateCapabilities(_ new: Capabilities) {
        capabilities = new
        if let modelID, new.models.contains(where: { $0.id == modelID }) { return }
        modelID = new.models.first(where: \.canGenerate)?.id ?? new.models.first?.id
    }

    private func receive(_ event: JobEvent, request: GenerationRequest, lockSeed: Bool) {
        jobID = event.jobId
        switch event.event.type {
        case .queued:
            updateHistory { try $0.record(PromptHistoryEntry(request: request, lockSeed: lockSeed)) }
            startedAt = .now
            jobState = .queued
            message = nil
        case .transition:
            jobState = event.event.transition?.to
            message = nil
            progress = nil
        case .progress:
            if let stage = event.event.stage {
                message = stage.replacingOccurrences(of: "_", with: " ").capitalized
            }
            progress = event.event.progress
        case .result:
            if let result = event.event.result { finish(result) }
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
