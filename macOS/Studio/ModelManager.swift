import AppKit
import Observation
import ResutStudioCore

@Observable @MainActor
final class ModelManager {
    enum Change {
        case download(ModelDownloadPlan, directory: URL? = nil)
        case remove(StoreModel, ModelRemoval)

        var model: String {
            switch self {
            case .download(let plan, _): plan.model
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
    private(set) var errorDetail: String?
    private(set) var unsupported: [CatalogModel] = []
    private(set) var installed: [StoreModel]?
    private(set) var cache: HuggingFaceCache.Snapshot?
    private(set) var cacheReady = Set<String>()
    private(set) var storeSpace: ModelVolumeSpace?
    private(set) var cacheSpace: ModelVolumeSpace?
    private(set) var inventoryCheck = ModelInventoryCheck.idle
    var checkingStore: Bool { inventoryCheck.isRunning }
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

    private var advertised: [ModelCapability] = []
    private var planned: [CatalogModel] = []
    var catalog: [CatalogModel] {
        CatalogModel.catalog(inventory: installed, capabilities: advertised, planned: planned)
    }

    var sourcePrecisions: [String] {
        CatalogModel.isFlux3Source(source) ? ["bf16"] : InstalledPrecision.choices
    }

    func choose(_ model: CatalogModel?, precision: String = "bf16") {
        source = model?.model ?? ""
        precisions = [precision]
        invalidatePlan()
    }

    private func invalidatePlan() {
        plan = nil
        resumePlan = nil
        unsupported = []
        message = nil
        error = nil
        errorDetail = nil
    }

    func reset() {
        cancelStoreCheck()
        revision += 1
        installed = nil
        advertised = []
        planned = []
        inventoryCheck = .idle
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
        inventoryCheck.begin()
        inventoryProgress = nil
        inventoryError = nil
        let reveal = Task { [weak self] in
            do { try await Task.sleep(for: ModelInventoryCheck.revealDelay) }
            catch { return }
            guard let self, current == inventoryRevision else { return }
            inventoryCheck.reveal()
        }
        inventoryTask = Task { [weak self] in
            defer { reveal.cancel() }
            do {
                let rows = try await client.models { [weak self] event in
                    await self?.receiveInventory(event, revision: current)
                }
                guard let self, current == inventoryRevision, !Task.isCancelled else { return }
                installed = rows
                finishStoreCheck(succeeded: true)
            } catch {
                guard let self, current == inventoryRevision, !Task.isCancelled else { return }
                inventoryError = Self.description(error)
                finishStoreCheck(succeeded: false)
            }
        }
    }

    func cancelStoreCheck() {
        inventoryRevision += 1
        inventoryTask?.cancel()
        finishStoreCheck(succeeded: false)
    }

    private func finishStoreCheck(succeeded: Bool) {
        inventoryTask = nil
        inventoryCheck.finish(succeeded: succeeded)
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
        await inventoryTask?.value
        guard current == revision, !Task.isCancelled else { return }
        advertised = studio.capabilities?.models ?? []
        if let client, installed != nil, let additions = try? await client.catalogAdditions(to: catalog) {
            guard current == revision, !Task.isCancelled else { return }
            planned.append(contentsOf: additions)
        }
        guard current == revision, !Task.isCancelled else { return }
        do {
            let snapshot = try await HuggingFaceCache(root: cacheRoot).scan(catalog: catalog)
            guard current == revision, !Task.isCancelled else { return }
            cache = snapshot
            cacheError = nil
        } catch {
            guard current == revision, !Task.isCancelled else { return }
            cache = nil
            cacheError = error.localizedDescription
        }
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
                if plan.catalog == model, plan.canInstallFromCache { cached.insert(model.id) }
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
        let requested = sourcePrecisions.count == 1 ? sourcePrecisions : sourcePrecisions.filter(precisions.contains)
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
            if !catalog.contains(prepared.catalog) { planned.append(prepared.catalog) }
            plan = prepared
        } catch {
            errorDetail = Self.structured(error)?.message ?? error.localizedDescription
            if cancellation.isRequested {
                message = "Link check cancelled."
            } else if let failure = Self.structured(error), failure.code == .unsupportedCapability {
                if let supported = failure.context.supportedModels { planned = supported }
                unsupported = failure.context.supportedModels ?? catalog
                self.error = "Check the model and revision. Choose a supported model below."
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

    func begin(_ change: Change, using studio: StudioModel, consent: Bool = false, resolvingStop: Bool = false) {
        guard !busy, resolvingStop == (awaitingStop != nil), let client = studio.client else { return }
        revision += 1
        refreshing = false
        cancelStoreCheck()
        operation = change
        awaitingStop = nil
        message = nil
        error = nil
        errorDetail = nil
        progress = nil
        activity = "Preparing…"
        cancellation = ModelTransferCancellation()
        if case .download(let plan, _) = change {
            transferProgress = ModelTransferProgress(plan: plan)
        }
        // Owned by the app so closing the window only hides the progress.
        Task { await perform(change, client: client, studio: studio, consent: consent, resolvingStop: resolvingStop) }
    }

    func dismissStop() {
        if case .download = awaitingStop {
            message = "Installation paused. Local files are kept."
        } else {
            message = "Removal cancelled."
        }
        awaitingStop = nil
        activity = nil
        error = nil
        errorDetail = nil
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

    private func perform(_ change: Change, client: EngineClient, studio: StudioModel,
                         consent: Bool, resolvingStop: Bool) async {
        var maintenance = false
        var restart = false
        var checkingIdle = false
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

        func stopIfNeeded() async throws {
            checkingIdle = true
            maintenance = studio.beginModelMaintenance()
            guard maintenance else { throw EngineFailure.input("Wait for the current image to finish or cancel it first.") }
            activity = "Stopping the Engine…"
            if let stopped = try await client.stopForModelChange(expectedBuild: studio.identity, cancellation: cancellation) {
                studio.setMaintenanceStatus(stopped)
                restart = true
            }
            checkingIdle = false
        }

        func install(_ plan: ModelDownloadPlan, directory: URL?, offline: Bool = false) async throws {
            guard let cancellation, !cancellation.isRequested else { throw CancellationError() }
            activity = offline || plan.transferBytes == 0 ? "Preparing installation…" : "Preparing download…"
            if let directory {
                try await client.importModel(plan, directory: directory, cancellation: cancellation) { [weak self] event in
                    await self?.receive(event)
                }
                return
            }
            try await client.downloadModel(plan, offline: offline, cancellation: cancellation) { [weak self] event in
                await self?.receive(event)
            }
        }

        do {
            switch change {
            case .download(let plan, let directory):
                if consent && (resolvingStop || plan.transferBytes == 0) { try await stopIfNeeded() }
                do {
                    try await install(plan, directory: directory, offline: resolvingStop)
                } catch where consent && !maintenance && Self.structured(error)?.context.resource == "daemon_running" {
                    // A transfer can run while the Engine serves images. Publish the verified
                    // download offline once the user-authorized stop is safe.
                    try await stopIfNeeded()
                    try await install(plan, directory: directory, offline: true)
                }
                resumePlan = nil
                self.plan = nil
                message = "Model installation completed."
            case .remove(let model, let removal):
                if consent { try await stopIfNeeded() }
                activity = "Removing model files…"
                try await client.removeModel(model.catalog, removal: removal, cancellation: cancellation) { [weak self] event in
                    await self?.receive(event)
                }
                message = "Model files removed."
            }
        } catch {
            errorDetail = Self.structured(error)?.message ?? error.localizedDescription
            if case .download(let plan, _) = change, plan.transferBytes > 0 { resumePlan = plan }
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
                if case .download(let plan, _) = change, plan.localOnly {
                    self.error = Self.structured(error)?.importNotice ?? Self.structured(error)?.message ?? error.localizedDescription
                } else {
                    self.error = Self.description(error)
                }
            }
        }

        if restart {
            activity = "Restarting the Engine…"
            do { studio.setMaintenanceStatus(try await client.start()) }
            catch {
                let previous = self.error.map { $0 + " " } ?? ""
                self.error = previous + "Studio couldn’t restart the Engine. Check its status in Settings."
                errorDetail = error.localizedDescription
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
            errorDetail = nil
            await refresh(using: studio)
        } catch {
            self.error = error.localizedDescription
            await refreshSpace(using: studio)
        }
    }

    private static func structured(_ error: any Error) -> StructuredError? {
        if let failure = error as? StructuredError { return failure }
        switch error as? EngineFailure {
        case .command(let failure), .resourceRefused(let failure), .failed(let failure): return failure
        default: return nil
        }
    }

    private static func description(_ error: any Error) -> String {
        guard let failure = structured(error) else {
            switch error as? EngineFailure {
            case .protocolError, .timeout, .exitStatus, .unavailable:
                return "Studio couldn’t get a response from the Engine. Check its status and try again."
            default: return error.localizedDescription
            }
        }
        switch failure.context.resource {
        case "disk_space": return "There is too little free space on the model store volume. Check the download plan."
        case "download_failed": return "The download stopped. Resume to continue from the files already downloaded."
        case "store_in_use": return "Another Engine is using this model store. Close that Engine’s store access and try again."
        case "originals_required": return "This conversion needs its original model files. Check the link to download them again."
        default:
            if failure.context.field == "/source" { return "Enter an HTTPS Hugging Face model link or owner/name." }
            return "The Engine couldn’t finish the model change. Check its status and try again."
        }
    }
}
