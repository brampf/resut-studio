import ResutStudioCore
import SwiftUI

struct ModelsView: View {
    @Bindable var studio: StudioModel
    @State private var removal: Removal?

    private enum Removal {
        case store(StoreModel, ModelRemoval, String, UInt64, String)
        case cache(HuggingFaceCache.Repository)

        var isCache: Bool {
            if case .cache = self { return true }
            return false
        }

        var title: String {
            switch self {
            case .store(let model, _, let name, _, _): "Remove \(name) from \(model.catalog.name)?"
            case .cache(let repository): "Move \(repository.model) to the Trash?"
            }
        }

        var detail: String {
            switch self {
            case .store(_, _, _, let size, let consequence):
                "Up to \(ModelsView.bytes(size)). \(consequence)"
            case .cache(let repository):
                "Up to \(ModelsView.bytes(repository.removableBytes)) will move to the Trash. Other apps such as LM Studio or Python tools may use this repository and may need to download it again. Space is freed after emptying the Trash." +
                    (repository.sharedBytes > 0 ? " Shared files remain in the cache." : "")
            }
        }
    }

    private var manager: ModelManager { studio.models }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            downloadPanel.padding(16)
            Divider()
            List {
                Section("Resut models") {
                    if manager.checkingStore {
                        HStack {
                            if let progress = manager.inventoryProgress { ProgressView("Checking installed models…", value: progress) }
                            else { ProgressView("Checking installed models…").controlSize(.small) }
                            Button("Cancel Model Check") { manager.cancelStoreCheck() }
                        }
                    } else if manager.installed == nil {
                        Button("Refresh") {
                            if let client = studio.client { manager.checkStore(client) }
                        }
                        .accessibilityLabel("Refresh Installed Models")
                        .disabled(studio.client == nil || manager.locksConfiguration)
                    }
                    ForEach(sortedCatalog) { model in storeRow(model) }
                }
                Section("Also in your Hugging Face cache") {
                    if otherRepositories.isEmpty {
                        Text(manager.refreshing ? "Scanning the cache…" : "No other cached model repositories found.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(otherRepositories) { repository in cacheRow(repository) }
                }
            }
            Divider()
            storageSummary.padding(12)
        }
        .frame(minWidth: 620, minHeight: 470)
        .task(id: refreshKey) { await manager.refresh(using: studio) }
        .alert(removal?.title ?? "Remove model files?", isPresented: Binding(
            get: { removal != nil },
            set: { if !$0 { removal = nil } }
        ), presenting: removal) { item in
            Button("Cancel", role: .cancel) {}
            Button(item.isCache ? "Move to Trash" : "Remove", role: .destructive) {
                switch item {
                case .store(let model, let target, _, _, _):
                    manager.begin(.remove(model, target), using: studio)
                case .cache(let repository):
                    Task { await manager.trash(repository, using: studio) }
                }
            }
        } message: { item in Text(item.detail) }
    }

    private var refreshKey: [String] {
        [studio.configuration.cliPath, String(studio.client != nil)] +
            studio.configuration.overrides.sorted(by: { $0.key < $1.key }).map { "\($0.key)=\($0.value)" }
    }

    private var otherRepositories: [HuggingFaceCache.Repository] {
        let supported = Set(manager.catalog.map { $0.model.lowercased() })
        return (manager.cache?.repositories ?? []).filter { !supported.contains($0.model.lowercased()) }
    }

    private var sortedCatalog: [CatalogModel] {
        let installed = Dictionary((manager.installed ?? []).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let cached = Dictionary((manager.cache?.repositories ?? []).map { ($0.model.lowercased(), $0.bytes) },
                                uniquingKeysWith: max)
        func priority(_ model: CatalogModel) -> Int {
            if installed[model.id]?.ready == true { return 2 }
            return manager.cacheReady.contains(model.id) ? 1 : 0
        }
        return manager.catalog.sorted {
            let first = priority($0)
            let second = priority($1)
            if first != second { return first > second }
            let left = max(installed[$0.id]?.totalBytes ?? 0, cached[$0.model.lowercased()] ?? 0)
            let right = max(installed[$1.id]?.totalBytes ?? 0, cached[$1.model.lowercased()] ?? 0)
            return left == right ? $0.model < $1.model : left > right
        }
    }

    private var downloadPanel: some View {
        @Bindable var manager = manager
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                TextField("Hugging Face link or owner/name", text: $manager.source)
                    .accessibilityLabel("Hugging Face link or owner/name")
                    .disabled(manager.locksConfiguration)
                Button("Check Link") { Task { await manager.prepare(using: studio) } }
                    .disabled(studio.client == nil || manager.locksConfiguration || manager.precisions.isEmpty ||
                              manager.source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            HStack(spacing: 16) {
                ForEach(InstalledPrecision.choices, id: \.self) { precision in
                    Toggle(InstalledPrecision.label(precision), isOn: Binding(
                        get: { manager.precisions.contains(precision) },
                        set: { if $0 { manager.precisions.insert(precision) } else { manager.precisions.remove(precision) } }
                    ))
                    .toggleStyle(.checkbox)
                }
                Text("Lower precision uses less space and may reduce image quality.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .disabled(manager.locksConfiguration)
            if let error = manager.error { Text(error).font(.callout).foregroundStyle(.red) }
            if let message = manager.message { Text(message).font(.callout) }
            if !manager.unsupported.isEmpty {
                HStack {
                    ForEach(manager.unsupported) { model in
                        Button(model.name) { choose(model) }
                    }
                }
            }
            if let change = manager.awaitingStop {
                Text("The Engine must be stopped to change \(change.model). Studio can stop it once idle and restart it after the change.")
                if case .download(let plan) = change, plan.transferBytes == 0 {
                    Text("Studio will install from local files. If those files change, check the link again.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                if studio.daemon?.hasWork == true || studio.generating {
                    Text("Wait for the running and queued jobs to finish, or cancel the current job.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                HStack {
                    Button("Stop, Change, and Restart") { manager.begin(change, using: studio, consent: true) }
                        .disabled(studio.busy || studio.daemon?.hasWork == true)
                    if studio.jobID != nil {
                        Button("Cancel Current Job") { Task { await studio.cancel() } }.disabled(studio.cancelling)
                    }
                    Button("Keep Engine Running") { manager.dismissStop() }
                }
            } else if let activity = manager.activity {
                HStack {
                    if let progress = manager.progress { ProgressView(activity, value: progress) }
                    else { ProgressView(activity).controlSize(.small) }
                    Spacer()
                    if let cancellation = manager.cancellation {
                        Button(manager.operation?.isDownload == true ? "Cancel Installation" : "Cancel Removal") { manager.cancel() }
                            .disabled(cancellation.isRequested)
                    }
                }
            } else if manager.planning {
                HStack {
                    if let progress = manager.planProgress { ProgressView("Checking link…", value: progress) }
                    else { ProgressView("Checking link…").controlSize(.small) }
                    Button("Cancel Link Check") { manager.cancelPlanCheck() }
                }
            } else if let resume = manager.resumePlan {
                Button("Resume Download and Install") { manager.begin(.download(resume), using: studio) }
                    .disabled(studio.client == nil || manager.busy)
            } else if let plan = manager.plan {
                planSummary(plan)
            }
        }
    }

    private func planSummary(_ plan: ModelDownloadPlan) -> some View {
        let additions = plan.precisionsToAdd(inventory: manager.installed ?? [])
        return VStack(alignment: .leading, spacing: 5) {
            Text("\(plan.model) · License \(plan.license)")
            if plan.alreadyInstalled {
                Text("Already installed")
            } else {
                Text("Will add \(additions.map(InstalledPrecision.label).joined(separator: ", ")).")
                Text((Self.storageDetails(cache: plan.cacheBytes, staged: plan.stagedBytes, download: plan.transferBytes) +
                      ["Space needed \(Self.bytes(plan.requiredFreeBytes))", "Free \(Self.bytes(plan.freeBytes))"]).joined(separator: " · "))
                planFiles(plan)
                if plan.transferBytes == 0 {
                    Text("Nothing needs to be downloaded.").foregroundStyle(.secondary)
                }
                HStack {
                    Button(plan.transferBytes == 0 ? "Install" : "Download and Install (\(Self.bytes(plan.transferBytes)))") {
                        manager.begin(.download(plan), using: studio)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(studio.client == nil || plan.requiredFreeBytes > plan.freeBytes)
                    if plan.requiredFreeBytes > plan.freeBytes { Text("Free more space on the model store volume.") }
                }
            }
        }
        .font(.callout)
    }

    private func planFiles(_ plan: ModelDownloadPlan) -> some View {
        DisclosureGroup("Files") {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 5) {
                    ForEach(plan.files.indices, id: \.self) { index in
                        let file = plan.files[index]
                        Text(file.file).lineLimit(1)
                        let details = Self.storageDetails(cache: file.cacheBytes, staged: file.stagedBytes, download: file.transferBytes)
                        if !details.isEmpty { Text(details.joined(separator: " · ")).foregroundStyle(.secondary) }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(maxHeight: 94)
        }
    }

    private func storeRow(_ model: CatalogModel) -> some View {
        let stored = manager.installed?.first { $0.id == model.id }
        let cached = manager.cache?.repositories.first { $0.model.caseInsensitiveCompare(model.model) == .orderedSame }
        let ready = stored?.ready == true
        let partial = (stored?.partialBytes ?? 0) > 0
        let fromCache = manager.cacheReady.contains(model.id)
        let state = manager.installed == nil ? (manager.checkingStore ? "Checking…" : "Unknown") :
            ready ? (partial ? "Ready · Partial download" : "Ready") :
            partial ? "Partly downloaded" : fromCache ? "Available in cache" :
            stored?.state == "error" ? "Unavailable" : "Not installed"
        return VStack(alignment: .leading, spacing: 5) {
            HStack {
                Label(model.name, systemImage: ready ? "checkmark.circle.fill" : fromCache ? "internaldrive" : "circle")
                    .font(.headline)
                    .foregroundStyle(ready ? Color.accentColor : Color.primary)
                Spacer()
                Text(state)
                    .foregroundStyle(.secondary)
            }
            if manager.installed != nil {
                let sizes = [Self.size("Originals", stored?.originalBytes), Self.size("Partial", stored?.partialBytes),
                             Self.size("Total", stored?.totalBytes)].compactMap { $0 }
                if !sizes.isEmpty { Text(sizes.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary) }
            }
            ForEach(stored?.installedPrecisions ?? []) { precision in
                Text("\(InstalledPrecision.label(precision.precision)) · \(Self.bytes(precision.storeBytes))" +
                     (precision.usable ? "" : " · Unavailable"))
                    .font(.caption)
            }
            if manager.installed != nil {
                HStack {
                    let available = (stored?.installedPrecisions ?? []).filter(\.usable).map(\.precision)
                    if !ready || !Set(InstalledPrecision.choices).isSubset(of: available) {
                        Button(ready ? "Add Precision…" : "Install…") { choose(model, preselectMissing: ready) }
                            .disabled(studio.client == nil || manager.locksConfiguration)
                    }
                    if fromCache { Text("Nothing needs to be downloaded.").font(.caption).foregroundStyle(.secondary) }
                    Spacer()
                    if stored?.totalBytes ?? 0 > 0 || cached != nil {
                        Menu("Manage") {
                            if let stored, stored.totalBytes > 0 {
                                ForEach(stored.installedPrecisions ?? []) { precision in
                                    let label = InstalledPrecision.label(precision.precision)
                                    Button("Remove \(label)…") {
                                        removal = .store(stored, .precision(precision.precision), label, precision.storeBytes,
                                                         "Studio will no longer be able to generate with this precision.")
                                    }
                                }
                                if let bytes = stored.originalBytes, bytes > 0 {
                                    Button("Remove Originals…") {
                                        removal = .store(stored, .originals, "originals", bytes,
                                                         "A new precision needs these files. The Engine will download them again if they are no longer cached.")
                                    }
                                }
                                if let bytes = stored.partialBytes, bytes > 0 {
                                    Button("Remove Partial Downloads…") {
                                        removal = .store(stored, .partial, "partial downloads", bytes,
                                                         "A later download will have to fetch the staged files again if they are no longer cached.")
                                    }
                                }
                                Button("Remove Entire Model…") {
                                    removal = .store(stored, .everything, "all files", stored.totalBytes,
                                                     "All installed precisions, originals and partial downloads for this model will be removed from the Engine store.")
                                }
                            }
                            if let cached {
                                Button("Remove from Hugging Face Cache…") { removal = .cache(cached) }
                            }
                        }
                        .accessibilityLabel("Manage \(model.name)")
                        .disabled(manager.locksConfiguration)
                    }
                }
                .buttonStyle(.borderless)
            }
        }
        .padding(.vertical, 4)
    }

    private func cacheRow(_ repository: HuggingFaceCache.Repository) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(repository.model).font(.headline)
                Text([repository.format, repository.precision, repository.license,
                      Self.bytes(repository.bytes)].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption)
                Text(cacheReason(repository))
                    .font(.caption)
            }
            .foregroundStyle(.secondary)
            Spacer()
            Button("Move to Trash…") { removal = .cache(repository) }
                .accessibilityLabel("Move \(repository.model) to Trash")
                .disabled(manager.locksConfiguration)
        }
        .buttonStyle(.borderless)
        .padding(.vertical, 4)
    }

    private func cacheReason(_ repository: HuggingFaceCache.Repository) -> String {
        guard repository.hasModelFiles else { return "Incomplete, no model files" }
        switch repository.type {
        case "Image model": return "Image model that Resut doesn’t support yet."
        case "Unknown type": return "Unknown type. Resut doesn’t recognize this model."
        default: return "\(repository.type). Resut only generates images."
        }
    }

    private var storageSummary: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Engine store \(manager.installed == nil ? "—" : Self.bytes(manager.storeBytes))")
                if let store = manager.storeSpace, store.volume != manager.cacheSpace?.volume {
                    Text("· \(Self.bytes(store.freeBytes)) free")
                }
                Spacer()
                if let cache = manager.cache {
                    Text("Cache \(Self.bytes(cache.bytes))")
                }
                if let disk = manager.cacheSpace {
                    Text("· \(Self.bytes(disk.freeBytes)) free")
                }
                Button("Refresh") { Task { await manager.refresh(using: studio) } }
                    .disabled(manager.busy || manager.refreshing)
            }
            .help("Sizes show up to the amount of disk space used. APFS clones and shared cache files can use the same disk space.")
            if manager.cache?.truncated == true { Text("The cache scan reached its limit. Cache sizes are incomplete.") }
            if let error = manager.inventoryError ?? manager.cacheError { Text(error).foregroundStyle(.red) }
        }
        .font(.caption)
    }

    private func choose(_ model: CatalogModel, preselectMissing: Bool = false) {
        manager.choose(model, preselectMissing: preselectMissing)
        Task { await manager.prepare(using: studio) }
    }

    nonisolated private static func bytes(_ count: UInt64) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(clamping: count), countStyle: .file)
    }

    private static func size(_ label: String, _ count: UInt64?) -> String? {
        guard let count, count > 0 else { return nil }
        return "\(label) \(bytes(count))"
    }

    private static func storageDetails(cache: UInt64, staged: UInt64, download: UInt64) -> [String] {
        [size("From cache", cache), size("Staged", staged), size("Download", download)].compactMap { $0 }
    }
}
