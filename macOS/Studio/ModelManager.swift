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
    private(set) var storeFreeBytes: UInt64?
    private(set) var inventoryError: String?
    private(set) var cacheError: String?
    private(set) var refreshing = false
    private var revision = 0
    private var operationFinished: (() -> Void)?

    var busy: Bool { planning || operation != nil || trashing }
    var locksConfiguration: Bool { busy || awaitingStop != nil }
    var storeBytes: UInt64 { (installed ?? []).reduce(0) { $0 + min($1.totalBytes, UInt64.max - $0) } }

    var catalog: [CatalogModel] {
        let models = installed?.map(\.catalog) ?? []
        let knownNames = Set(models.map(\.model))
        return models + CatalogModel.supported.filter { !knownNames.contains($0.model) }
    }

    func choose(_ model: CatalogModel) {
        source = model.model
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
        revision += 1
        installed = nil
        cache = nil
        cacheReady = []
        storeFreeBytes = nil
        inventoryError = nil
        cacheError = nil
        refreshing = false
        invalidatePlan()
    }

    func readStore(_ client: EngineClient) async {
        let current = revision
        do {
            let rows = try await client.models()
            guard current == revision, !Task.isCancelled else { return }
            installed = rows
            inventoryError = nil
        } catch {
            guard current == revision, !Task.isCancelled else { return }
            inventoryError = error.localizedDescription
        }
    }

    func refresh(using studio: StudioModel) async {
        revision += 1
        let current = revision
        let client = studio.client
        let cacheRoot = studio.configuration.huggingFaceCache
        refreshing = true
        defer { if current == revision { refreshing = false } }
        if let client { await readStore(client) }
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
        if let client { await refreshPlans(client, revision: current) }
    }

    private func refreshPlans(_ client: EngineClient, revision current: Int) async {
        let cachedNames = Set((cache?.repositories ?? []).map { $0.model.lowercased() })
        let readyNames = Set((installed ?? []).filter(\.ready).map(\.model))
        let candidates = catalog.filter { cachedNames.contains($0.model.lowercased()) && !readyNames.contains($0.model) }
        let probe = candidates.isEmpty ? Array(catalog.prefix(1)) : candidates
        var cached = Set<String>()
        var free: UInt64?
        for model in probe {
            guard current == revision, !Task.isCancelled else { return }
            if let plan = try? await client.modelDownloadPlan(source: model.model, precisions: ["bf16"]) {
                free = plan.freeBytes
                if plan.canInstallFromCache { cached.insert(model.id) }
            }
        }
        guard current == revision, !Task.isCancelled else { return }
        cacheReady = cached
        storeFreeBytes = free
    }

    func prepare(using studio: StudioModel) async {
        guard !locksConfiguration, let client = studio.client else { return }
        let requested = InstalledPrecision.choices.filter(precisions.contains)
        let input = source.trimmingCharacters(in: .whitespacesAndNewlines)
        invalidatePlan()
        planning = true
        defer { planning = false }
        do {
            let prepared = try await client.modelDownloadPlan(source: input, precisions: requested)
            storeFreeBytes = prepared.freeBytes
            plan = prepared
        } catch {
            if let failure = Self.structured(error), failure.code == .unsupportedCapability {
                unsupported = failure.context.supportedModels ?? CatalogModel.supported
                self.error = "Resut supports FLUX.2 Klein 4B and Z-Image-Turbo at their pinned revisions. Choose a supported model below."
            } else {
                self.error = Self.description(error)
            }
        }
    }

    func begin(_ change: Change, using studio: StudioModel, consent: Bool = false) {
        guard !busy, consent == (awaitingStop != nil), let client = studio.client else { return }
        revision += 1
        refreshing = false
        operation = change
        awaitingStop = nil
        message = nil
        error = nil
        progress = nil
        activity = "Preparing…"
        if case .download(let plan) = change {
            cancellation = ModelTransferCancellation()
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
        cancel()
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
                try await client.removeModel(model.catalog, removal: removal)
                message = "Model files removed."
            }
        } catch {
            if case .download(let plan) = change { resumePlan = plan }
            if Self.structured(error)?.context.resource == "daemon_running" {
                awaitingStop = change
                self.error = nil
            } else if checkingIdle, !restart, !(error is CancellationError) {
                awaitingStop = change
                self.error = Self.description(error)
            } else if error is CancellationError || Self.structured(error)?.code == .cancelled {
                message = "Download cancelled. You can resume from the staged files."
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
        await readStore(client)
        await refreshPlans(client, revision: revision)
        await studio.refreshServingModels()
    }

    private var transferProgress: ModelTransferProgress?

    private func receive(_ event: ModelOperationEvent.Event) {
        guard cancellation?.isRequested == false else { return }
        activity = event.phase?.label ?? "Working…"
        if event.phase == .download, let transferred = transferProgress?.total, transferred > 0 {
            let bytes = transferProgress?.update(event) ?? 0
            progress = Double(bytes) / Double(transferred)
        } else {
            progress = nil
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
            message = "Moved up to \(size) from \(repository.model) to the Trash. Space is freed after emptying the Trash." + shared
            error = nil
            await refresh(using: studio)
        } catch {
            self.error = error.localizedDescription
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
