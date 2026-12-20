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
    private(set) var precision = "bf16"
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
    private(set) var inventory: [StoreModel]?
    private(set) var cache: HuggingFaceCache.Snapshot?
    struct Diagnostic {
        let repair: HuggingFaceCache.Repair
        let message: String
    }
    private(set) var diagnostics: [String: Diagnostic] = [:]
    static let legacyMessage = "This Engine build can’t report shared models. Rebuild the Engine with direct cache support, select it in Settings and restart the Engine."
    var legacyEngine: Bool {
        guard let inventory else { return false }
        return !inventory.contains(where: \.reportsOwnership)
    }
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

    var windowVisible = false
    func waitForInventory() async { await inventoryTask?.value }

    var busy: Bool { planning || operation != nil || trashing }
    var locksConfiguration: Bool { busy || awaitingStop != nil }
    var storeBytes: UInt64? {
        guard let inventory, !legacyEngine else { return nil }
        return inventory.reduce(0) { $0 + min($1.totalBytes, UInt64.max - $0) }
    }

    var catalog: [CatalogModel] { (inventory ?? []).map(\.catalog) }

    // A link to the same pin must not offer a download that cannot repair it.
    func blockingDiagnostic(for plan: ModelDownloadPlan) -> Diagnostic? {
        guard let issue = diagnostics[plan.catalog.id], issue.repair != .downloadMissing else { return nil }
        return issue
    }

    func choose(_ model: CatalogModel?, precision: String = "bf16") {
        source = model?.model ?? ""
        self.precision = precision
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
        inventory = nil
        inventoryCheck = .idle
        cache = nil
        diagnostics = [:]
        storeSpace = nil
        cacheSpace = nil
        inventoryError = nil
        cacheError = nil
        refreshing = false
        invalidatePlan()
    }

    func checkStore(using studio: StudioModel) {
        guard inventoryTask == nil, let client = studio.client else { return }
        inventoryRevision += 1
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
                let inventory = try await client.modelInventory { [weak self] event in
                    await self?.receiveInventory(event, revision: current)
                }
                guard let self, current == inventoryRevision, !Task.isCancelled else { return }
                inventoryProgress = nil
                studio.applyInventory(inventory)
                finishStoreCheck(succeeded: true)
            } catch {
                guard let self, current == inventoryRevision, !Task.isCancelled else { return }
                inventoryError = Self.description(error)
                finishStoreCheck(succeeded: false)
            }
        }
    }

    func receive(_ rows: [StoreModel]) {
        inventory = rows
        let errors = Set(rows.filter { $0.availability == .incomplete }.map(\.id))
        diagnostics = diagnostics.filter { errors.contains($0.key) }
    }

    func supersedeStoreCheck() {
        cancelStoreCheck()
        inventoryCheck = .idle
        inventoryError = nil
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

    // Activation only needs Engine inventory. Recount repositories when
    // shared availability changes or the user explicitly refreshes Models.
    func recheck(using studio: StudioModel) async {
        let before = inventory?.map(\.availability)
        let sources = inventory?.map { $0.fullQuality?.source }
        checkStore(using: studio)
        await waitForInventory()
        guard windowVisible, inventoryCheck == .idle,
              before != inventory?.map(\.availability) || sources != inventory?.map({ $0.fullQuality?.source }) else { return }
        await refresh(using: studio, check: false)
    }

    func refresh(using studio: StudioModel, check: Bool = true) async {
        revision += 1
        let current = revision
        let cacheRoot = studio.configuration.huggingFaceCache
        refreshing = true
        defer { if current == revision { refreshing = false } }
        if check { checkStore(using: studio) }
        await refreshSpace(using: studio)
        await waitForInventory()
        guard current == revision, !Task.isCancelled, inventoryCheck != .failed else { return }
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
        guard inventoryCheck == .idle, let client = studio.client, windowVisible else { return }
        for row in inventory ?? [] where row.availability == .incomplete {
            diagnostics[row.id] = nil
            let diagnostic: Diagnostic
            do {
                _ = try await client.inspectModel(row.catalog)
                diagnostic = Diagnostic(repair: .refresh, message: "Check the Engine’s cache location, then refresh Models.")
            } catch {
                if let failure = Self.structured(error) {
                    let repair = await HuggingFaceCache(root: cacheRoot).repair(for: row.catalog, failure: failure)
                    diagnostic = Diagnostic(repair: repair, message: failure.cacheNotice)
                } else {
                    diagnostic = Diagnostic(repair: .refresh, message: error.localizedDescription)
                }
            }
            guard current == revision, !Task.isCancelled,
                  inventory?.contains(where: { $0.id == row.id && $0.availability == .incomplete }) == true else { return }
            diagnostics[row.id] = diagnostic
        }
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
        let requested = [precision]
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
            guard !cancellation.isRequested else { throw CancellationError() }
            // Files may have arrived after the window opened. Recheck a local
            // BF16 plan before offering to finish an interrupted download.
            if !prepared.createsSmallerVersion, prepared.transferBytes == 0,
               !prepared.alreadyReady(in: inventory ?? []) {
                await recheck(using: studio)
            }
            guard !cancellation.isRequested else { throw CancellationError() }
            plan = prepared
        } catch {
            errorDetail = Self.structured(error)?.message ?? error.localizedDescription
            if cancellation.isRequested {
                message = "Link check cancelled."
            } else if let failure = Self.structured(error), failure.code == .unsupportedCapability {
                unsupported = failure.context.supportedModels ?? catalog
                self.error = "Check the model and revision. Choose a supported model below."
            } else {
                self.error = Self.description(error)
            }
        }
        await refreshSpace(using: studio)
    }

    func cancelPlanCheck() {
        checkCancellation?.interrupt()
        if planning && checkingStore { cancelStoreCheck() }
    }

    private func receivePlan(_ event: ModelOperationEvent.Event) { planProgress = Self.fraction(event) }

    private static func fraction(_ event: ModelOperationEvent.Event) -> Double? {
        guard let done = event.completedBytes, let total = event.totalBytes, total > 0 else { return nil }
        return Double(done) / Double(total)
    }

    func begin(_ change: Change, using studio: StudioModel, consent: Bool = false, resolvingStop: Bool = false) {
        guard !busy, !checkingStore, !legacyEngine, resolvingStop == (awaitingStop != nil),
              let client = studio.client else { return }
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
        if case .download(let plan) = change {
            transferProgress = ModelTransferProgress(plan: plan)
        }
        // Owned by the app so closing the window only hides the progress.
        Task { await perform(change, client: client, studio: studio, consent: consent, resolvingStop: resolvingStop) }
    }

    func dismissStop() {
        if case .download = awaitingStop {
            message = "Download paused. Local files are kept."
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
        var removedFiles = false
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

        func download(_ plan: ModelDownloadPlan, offline: Bool = false) async throws {
            guard let cancellation, !cancellation.isRequested else { throw CancellationError() }
            activity = plan.createsSmallerVersion ? "Preparing smaller version…" : "Preparing download…"
            try await client.downloadModel(plan, offline: offline, cancellation: cancellation) { [weak self] event in
                await self?.receive(event)
            }
        }

        do {
            switch change {
            case .download(let plan):
                if consent && (resolvingStop || plan.transferBytes == 0) { try await stopIfNeeded() }
                do {
                    try await download(plan, offline: resolvingStop)
                } catch where consent && !maintenance && Self.structured(error)?.context.resource == "daemon_running" {
                    // A transfer can run while the Engine serves images. Publish the verified
                    // download offline once the user-authorized stop is safe.
                    try await stopIfNeeded()
                    try await download(plan, offline: true)
                }
                resumePlan = nil
                self.plan = nil
                message = plan.createsSmallerVersion ? "Smaller version created." : "Download completed."
            case .remove(let model, let removal):
                if consent { try await stopIfNeeded() }
                activity = "Removing model files…"
                try await client.removeModel(model.catalog, removal: removal, cancellation: cancellation) { [weak self] event in
                    await self?.receive(event)
                }
                removedFiles = true
                message = "Resut files removed. Checking available versions…"
            }
        } catch {
            errorDetail = Self.structured(error)?.message ?? error.localizedDescription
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
                message = change.isDownload ? "Model change cancelled." : "Removal cancelled."
            } else {
                self.error = Self.description(error)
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
        await refresh(using: studio)
        if case .remove(let removed, _) = change, removedFiles {
            let verified = inventoryCheck == .idle ? inventory?.first { $0.id == removed.id } : nil
            message = "Resut files removed. " + (verified?.afterRemoval ?? "Refresh Models to check availability.")
        }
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
        guard !locksConfiguration, !checkingStore, !studio.generating else {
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
        if [.integrityFailed, .permissionDenied, .unsafePath].contains(failure.code) { return failure.cacheNotice }
        switch failure.context.resource {
        case "disk_space": return "There is too little free space for the model. Check the download plan."
        case "download_failed": return "The download stopped. Resume to continue from the files already downloaded."
        case "store_in_use": return "Another Engine is using this model store. Close that Engine’s store access and try again."
        case "originals_required": return "This conversion needs its original model files. Check the link to download them again."
        default:
            if failure.context.field == "/source" { return "Enter an HTTPS Hugging Face model link or owner/name." }
            return "The Engine couldn’t finish the model change. Check its status and try again."
        }
    }
}
