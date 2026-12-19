import AppKit
import Observation
import ResutStudioCore

@Observable @MainActor
final class ModelManager {
    enum Change {
        case download(ModelDownloadPlan)
        case remove(StoreModel, ModelRemoval)

        var model: String {
            switch self {
            case .download(let plan): plan.model
            case .remove(let model, _): model.model
            }
        }

        var isDownload: Bool {
            if case .download = self { return true }
            return false
        }
    }

    var source = "" {
        didSet { if source != oldValue { invalidatePlan() } }
    }
    var precisions: Set<String> = ["bf16"] {
        didSet { if precisions != oldValue { invalidatePlan() } }
    }
    private(set) var plan: ModelDownloadPlan?
    private(set) var resumePlan: ModelDownloadPlan?
    private(set) var awaitingStop: Change?
    private(set) var operation: Change?
    private(set) var planning = false
    private(set) var trashing = false
    private(set) var cancellation: ModelTransferCancellation?
    private(set) var activity: String?
    private(set) var progress: Double?
    private(set) var message: String?
    private(set) var error: String?
    private(set) var unsupported: [CatalogModel] = []
    private(set) var installed: [StoreModel]?
    private(set) var cache: HuggingFaceCache.Snapshot?
    private(set) var cacheReady = Set<String>()
    private(set) var storeSpace: ModelVolumeSpace?
    private(set) var cacheSpace: ModelVolumeSpace?
    private(set) var checkingStore = false
    private(set) var inventoryProgress: Double?
    private(set) var planProgress: Double?
    private(set) var inventoryError: String?
    private(set) var cacheError: String?
    private(set) var refreshing = false
    private var revision = 0
    private var inventoryRevision = 0
    @ObservationIgnored private var inventoryTask: Task<Void, Never>?
    private var checkCancellation: ModelTransferCancellation?
    private var operationFinished: (() -> Void)?

    var busy: Bool { planning || operation != nil || trashing }
    var locksConfiguration: Bool { busy || awaitingStop != nil }
    var storeBytes: UInt64 { (installed ?? []).reduce(0) { $0 + min($1.totalBytes, UInt64.max - $0) } }

    var catalog: [CatalogModel] {
        let models = installed?.map(\.catalog) ?? []
        let knownNames = Set(models.map(\.model))
        return models + CatalogModel.supported.filter { !knownNames.contains($0.model) }
    }

    func choose(_ model: CatalogModel, preselectMissing: Bool = false) {
        source = model.model
        if preselectMissing {
            let existing = installed?.first { $0.id == model.id }?.installedPrecisions ?? []
            precisions = Set(InstalledPrecision.choices).subtracting(existing.filter(\.usable).map(\.precision))
        }
        invalidatePlan()
    }

    private func invalidatePlan() {
        plan = nil
        resumePlan = nil
        unsupported = []
        message = nil
        error = nil
    }

    func reset() {
        cancelStoreCheck()
        revision += 1
        installed = nil
        cache = nil
        cacheReady = []
        storeSpace = nil
        cacheSpace = nil
        inventoryError = nil
        cacheError = nil
        refreshing = false
        invalidatePlan()
    }

    func checkStore(_ client: EngineClient) {
        guard inventoryTask == nil else { return }
        let current = inventoryRevision
        checkingStore = true
        inventoryProgress = nil
        inventoryError = nil
        inventoryTask = Task { [weak self] in
            do {
                let rows = try await client.models { [weak self] event in
                    await self?.receiveInventory(event, revision: current)
                }
                guard let self, current == inventoryRevision, !Task.isCancelled else { return }
                installed = rows
                finishStoreCheck()
            } catch {
                guard let self, current == inventoryRevision, !Task.isCancelled else { return }
                inventoryError = error.localizedDescription
                finishStoreCheck()
            }
        }
    }

    func cancelStoreCheck() {
        inventoryRevision += 1
        inventoryTask?.cancel()
        finishStoreCheck()
    }

    private func finishStoreCheck() {
        inventoryTask = nil
        checkingStore = false
        inventoryProgress = nil
    }

    private func receiveInventory(_ event: ModelOperationEvent.Event, revision: Int) {
        if revision == inventoryRevision { inventoryProgress = Self.fraction(event) }
    }

    func refresh(using studio: StudioModel) async {
        revision += 1
        let current = revision
        let client = studio.client
        let cacheRoot = studio.configuration.huggingFaceCache
        refreshing = true
        defer { if current == revision { refreshing = false } }
        if let client { checkStore(client) }
        await refreshSpace(using: studio)
        guard current == revision, !Task.isCancelled else { return }
        do {
            let snapshot = try await HuggingFaceCache(root: cacheRoot).scan()
            guard current == revision, !Task.isCancelled else { return }
            cache = snapshot
            cacheError = nil
        } catch {
            guard current == revision, !Task.isCancelled else { return }
            cache = nil
            cacheError = error.localizedDescription
        }
        await inventoryTask?.value
        if let client { await refreshCacheAvailability(client, revision: current) }
    }

    private func refreshCacheAvailability(_ client: EngineClient, revision current: Int) async {
        let cachedNames = Set((cache?.repositories ?? []).map { $0.model.lowercased() })
        let readyNames = Set((installed ?? []).filter(\.ready).map(\.model))
        let candidates = catalog.filter { cachedNames.contains($0.model.lowercased()) && !readyNames.contains($0.model) }
        var cached = Set<String>()
        for model in candidates {
            guard current == revision, !Task.isCancelled else { return }
            if let plan = try? await client.modelDownloadPlan(source: model.model, precisions: ["bf16"]) {
                if plan.canInstallFromCache { cached.insert(model.id) }
            }
        }
        guard current == revision, !Task.isCancelled else { return }
        cacheReady = cached
    }

    private func refreshSpace(using studio: StudioModel) async {
        let configuration = studio.configuration
        let measurements = await Task.detached(priority: .utility) {
            (ModelVolumeSpace.read(at: configuration.modelStoreVolumeLocation),
             ModelVolumeSpace.read(at: configuration.huggingFaceCache))
        }.value
        guard configuration == studio.configuration, !Task.isCancelled else { return }
        storeSpace = measurements.0
        cacheSpace = measurements.1
    }

    func prepare(using studio: StudioModel) async {
        guard !locksConfiguration, let client = studio.client else { return }
        let requested = InstalledPrecision.choices.filter(precisions.contains)
        let input = source.trimmingCharacters(in: .whitespacesAndNewlines)
        invalidatePlan()
        planning = true
        planProgress = nil
        let cancellation = ModelTransferCancellation()
        checkCancellation = cancellation
        defer { planning = false; checkCancellation = nil; planProgress = nil }
        do {
            let prepared = try await client.modelDownloadPlan(source: input, precisions: requested, cancellation: cancellation) { [weak self] event in
                await self?.receivePlan(event)
            }
            if !prepared.alreadyInstalled, installed == nil {
                installed = try await client.models(cancellation: cancellation)
            }
            plan = prepared
        } catch {
            if cancellation.isRequested {
                message = "Link check cancelled."
            } else if let failure = Self.structured(error), failure.code == .unsupportedCapability {
                unsupported = failure.context.supportedModels ?? CatalogModel.supported
                self.error = "Resut supports FLUX.2 Klein 4B and Z-Image-Turbo at their pinned revisions. Choose a supported model below."
            } else {
                self.error = Self.description(error)
            }
        }
        await refreshSpace(using: studio)
    }

    func cancelPlanCheck() { checkCancellation?.interrupt() }

    private func receivePlan(_ event: ModelOperationEvent.Event) { planProgress = Self.fraction(event) }

    private static func fraction(_ event: ModelOperationEvent.Event) -> Double? {
        guard let done = event.completedBytes, let total = event.totalBytes, total > 0 else { return nil }
        return Double(done) / Double(total)
    }

    func begin(_ change: Change, using studio: StudioModel, consent: Bool = false) {
        guard !busy, consent == (awaitingStop != nil), let client = studio.client else { return }
        revision += 1
        refreshing = false
        cancelStoreCheck()
        operation = change
        awaitingStop = nil
        message = nil
        error = nil
        progress = nil
        activity = "Preparing…"
        cancellation = ModelTransferCancellation()
        if case .download(let plan) = change {
            transferProgress = ModelTransferProgress(plan: plan)
        }
        // Owned by the app so closing the window only hides the progress.
        Task { await perform(change, client: client, studio: studio, consent: consent) }
    }

    func dismissStop() {
        if case .download = awaitingStop {
            message = "Store change paused. Downloaded files remain staged."
        } else {
            message = "Removal cancelled."
        }
        awaitingStop = nil
        activity = nil
        error = nil
    }

    func cancel() {
        guard let cancellation else { return }
        activity = "Cancelling…"
        cancellation.interrupt()
    }

    func finishBeforeQuitting(_ reply: @escaping () -> Void) {
        operationFinished = reply
        if operation?.isDownload == true { cancel() }
    }

    private func perform(_ change: Change, client: EngineClient, studio: StudioModel, consent: Bool) async {
        let maintenance = consent && studio.beginModelMaintenance()
        defer {
            if maintenance { studio.endModelMaintenance() }
            cancellation = nil
            transferProgress = nil
            operation = nil
            activity = nil
            progress = nil
            let reply = operationFinished
            operationFinished = nil
            reply?()
        }
        var restart = false
        var checkingIdle = consent
        do {
            if consent {
                guard maintenance else { throw EngineFailure.input("Wait for the current Studio job to finish or cancel it first.") }
                activity = "Stopping the Engine…"
                if let stopped = try await client.stopForModelChange(expectedBuild: studio.identity, cancellation: cancellation) {
                    studio.setMaintenanceStatus(stopped)
                    restart = true
                }
            }
            checkingIdle = false
            switch change {
            case .download(let plan):
                guard let cancellation, !cancellation.isRequested else { throw CancellationError() }
                activity = "Preparing download…"
                try await client.downloadModel(plan, cancellation: cancellation) { [weak self] event in
                    await self?.receive(event)
                }
                resumePlan = nil
                self.plan = nil
                message = "Model installation completed."
            case .remove(let model, let removal):
                activity = "Removing model files…"
                try await client.removeModel(model.catalog, removal: removal, cancellation: cancellation) { [weak self] event in
                    await self?.receive(event)
                }
                message = "Model files removed."
            }
        } catch {
            if case .download(let plan) = change, plan.transferBytes > 0 { resumePlan = plan }
            if case EngineFailure.modelFilesChanged = error {
                invalidatePlan()
                self.error = error.localizedDescription
            } else if Self.structured(error)?.context.resource == "daemon_running" {
                awaitingStop = change
                self.error = nil
            } else if checkingIdle, !restart, !(error is CancellationError) {
                awaitingStop = change
                self.error = Self.description(error)
            } else if error is CancellationError || Self.structured(error)?.code == .cancelled {
                message = change.isDownload ? "Installation cancelled." : "Removal cancelled."
            } else {
                self.error = Self.description(error)
            }
        }

        if restart {
            activity = "Restarting the Engine…"
            do { studio.setMaintenanceStatus(try await client.start()) }
            catch {
                let previous = self.error.map { $0 + " " } ?? ""
                self.error = previous + "Studio could not restart the Engine. " + error.localizedDescription
            }
        }
        await studio.refreshServingModels()
        await refreshSpace(using: studio)
        checkStore(client)
    }

    private var transferProgress: ModelTransferProgress?

    private func receive(_ event: ModelOperationEvent.Event) {
        guard cancellation?.isRequested == false else { return }
        activity = event.phase?.label ?? "Working…"
        if event.phase == .download, let transferred = transferProgress?.total, transferred > 0 {
            let bytes = transferProgress?.update(event) ?? 0
            progress = Double(bytes) / Double(transferred)
        } else {
            progress = Self.fraction(event)
        }
    }

    func trash(_ repository: HuggingFaceCache.Repository, using studio: StudioModel) async {
        guard !busy else {
            error = "Wait for the current model operation to finish."
            return
        }
        trashing = true
        defer { trashing = false }
        let cache = HuggingFaceCache(root: studio.configuration.huggingFaceCache)
        let move = studio.cacheTrash
        let active = operation?.model
        do {
            try await Task.detached(priority: .utility) { try cache.trash(repository, activeModel: active, move: move) }.value
            let size = ByteCountFormatter.string(fromByteCount: Int64(clamping: repository.removableBytes), countStyle: .file)
            let shared = repository.sharedBytes > 0 ? " Shared files remain in the cache." : ""
            message = "Moved \(size) from \(repository.model) to the Trash. Space is freed after emptying the Trash." + shared
            error = nil
            await refresh(using: studio)
        } catch {
            self.error = error.localizedDescription
            await refreshSpace(using: studio)
        }
    }

    private static func structured(_ error: any Error) -> StructuredError? {
        if let failure = error as? StructuredError { return failure }
        switch error as? EngineFailure {
        case .command(let failure), .resourceRefused(let failure): return failure
        default: return nil
        }
    }

    private static func description(_ error: any Error) -> String {
        guard let failure = structured(error) else { return error.localizedDescription }
        switch failure.context.resource {
        case "disk_space": return "There is too little free space on the model store volume. Check the download plan."
        case "download_failed": return "The download stopped. Resume to continue from the staged files."
        case "store_in_use": return "Another Engine is using this model store. Close that Engine’s store access and try again."
        case "originals_required": return "This conversion needs its original model files. Plan a download to restore them."
        default:
            if failure.context.field == "/source" { return "Enter an HTTPS Hugging Face model link or owner/name." }
            return failure.message
        }
    }
}
