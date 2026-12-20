import ResutStudioCore
import SwiftUI

struct ModelsView: View {
    @Bindable var studio: StudioModel
    @State private var installSheet: Installation?
    @State private var otherModels = false
    @State private var removal: Removal?
    #if DEBUG
    @State private var presentedReview = false
    #endif

    private enum Installation: Identifiable {
        case link
        case catalog(CatalogModel)

        var id: String {
            switch self {
            case .link: "link"
            case .catalog(let model): model.id
            }
        }

        var title: String {
            switch self {
            case .link: "Add from Link"
            case .catalog(let model): "Install \(model.name)"
            }
        }

        var isLink: Bool {
            if case .link = self { return true }
            return false
        }
    }

    private enum Removal {
        case store(StoreModel, ModelRemoval, String, UInt64, String, restart: Bool)
        case cache(HuggingFaceCache.Repository)

        var title: String {
            switch self {
            case .store(let model, _, let part, _, _, _): "Remove \(part) from \(model.catalog.name)?"
            case .cache(let repository): "Move \(repository.model) to the Trash?"
            }
        }

        var detail: String {
            switch self {
            case .store(_, _, _, let size, let consequence, let restart):
                "Up to \(ModelStorageText.bytes(size)). \(consequence)" +
                    (restart ? " Studio will stop the idle Engine and restart it afterward." : "")
            case .cache(let repository):
                "Up to \(ModelStorageText.bytes(repository.removableBytes)) will move to the Trash. Other apps such as LM Studio or Python tools may use these files and may need to download them again. Space is freed after emptying the Trash." +
                    (repository.sharedBytes > 0 ? " Shared files remain in the cache." : "")
            }
        }

        var isStore: Bool {
            if case .store = self { return true }
            return false
        }

        var needsRestart: Bool {
            if case .store(_, _, _, _, _, let restart) = self { return restart }
            return false
        }
    }

    private var manager: ModelManager { studio.models }
    private var needsRestart: Bool { studio.daemon.map { $0.state != .stopped } ?? false }
    private var blocksRestart: Bool { studio.busy || studio.daemon?.hasWork == true || studio.daemon?.maintenanceLocked == true }

    var body: some View {
        Form {
            Section("For Resut") {
                if manager.installed == nil && manager.catalog.isEmpty {
                    LabeledContent("Installed models", value: manager.checkingStore ? "Checking…" : "Unknown")
                }
                if manager.checkingStore {
                    HStack {
                        ProgressView(value: manager.inventoryProgress) { Text("Checking installed models…") }
                        Button("Cancel Model Check") { manager.cancelStoreCheck() }
                    }
                } else if manager.installed == nil {
                    Button("Refresh") { if let client = studio.client { manager.checkStore(client) } }
                        .accessibilityLabel("Refresh Installed Models")
                        .disabled(studio.client == nil || manager.locksConfiguration)
                }
                if let change = manager.awaitingStop { stopRow(change) }
                if case .remove = manager.operation, let activity = manager.activity {
                    ProgressView(value: manager.progress) { Text(activity) }
                }
                if let error = manager.error, installSheet == nil, manager.awaitingStop == nil {
                    Text(error).foregroundStyle(.secondary).help(manager.errorDetail ?? error)
                }
                if let message = manager.message, installSheet == nil { Text(message).foregroundStyle(.secondary) }
                if let error = manager.inventoryError { Text(error).font(.caption).foregroundStyle(.secondary) }
            }
            ForEach(manager.catalog) { model in modelSection(model) }
            Section("Other models on this Mac") {
                DisclosureGroup(isExpanded: $otherModels) {
                    if otherRepositories.isEmpty {
                        Text(manager.refreshing ? "Checking the cache…" : "No other models found.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(otherRepositories) { repository in cacheRow(repository) }
                } label: {
                    LabeledContent("Hugging Face cache", value: ModelStorageText.bytes(otherBytes))
                        .help(cacheStorageHelp)
                }
                .disclosureGroupStyle(DisclosureRowStyle(
                    spokenLabel: "Hugging Face cache, \(ModelStorageText.bytes(otherBytes))"
                ))
                if manager.cache?.truncated == true {
                    Text("The cache scan reached its limit. Cache sizes are incomplete.").font(.caption)
                }
                if let error = manager.cacheError { Text(error).font(.caption).foregroundStyle(.secondary) }
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 620, minHeight: 470)
        .navigationSubtitle(subtitle)
        .focusedSceneValue(\.modelsWindow, true)
        .toolbar {
            Button("Add from Link", systemImage: "plus") {
                manager.choose(nil)
                installSheet = .link
            }
            .help("Add from Link")
            .accessibilityLabel("Add from Link")
            .disabled(studio.client == nil || manager.locksConfiguration)
        }
        .task(id: studio.configuration) { await manager.refresh(using: studio) }
        #if DEBUG
        // A restored window can finish its refresh before connect supplies
        // the inventory. The configuration itself does not change then.
        .onChange(of: studio.reviewImportModel, initial: true) { _, model in
            guard !presentedReview, let model else { return }
            presentedReview = true
            showPlan(model, precision: "bf16", importForReview: studio.reviewScene == "models-flux3-import")
        }
        .onAppear { otherModels = studio.reviewScene == "models-other" }
        #endif
        .sheet(item: $installSheet) { installation($0) }
        .alert(removal?.title ?? "Remove model files?", isPresented: Binding(
            get: { removal != nil },
            set: { if !$0 { removal = nil } }
        ), presenting: removal) { item in
            Button("Cancel", role: .cancel) {}
            Button(item.isStore ? "Remove" : "Move to Trash", role: .destructive) {
                switch item {
                case .store(let model, let target, _, _, _, let restart):
                    manager.begin(.remove(model, target), using: studio, consent: restart)
                case .cache(let repository):
                    Task { await manager.trash(repository, using: studio) }
                }
            }
            .disabled(item.needsRestart && blocksRestart)
        } message: { item in
            Text(item.detail +
                 (item.needsRestart && blocksRestart ? " Wait for the running and waiting images to finish." : ""))
        }
    }

    private var cacheStorageHelp: String {
        var help = "Sizes show up to the disk space used. Files in the store and cache can share space."
        if let cache = manager.cacheSpace, cache.volume != manager.storeSpace?.volume {
            help += " \(ModelStorageText.bytes(cache.freeBytes)) free on the cache drive."
        }
        return help
    }

    private var subtitle: String {
        let used = manager.installed == nil ? nil : "\(ModelStorageText.bytes(manager.storeBytes)) used"
        let free = (manager.storeSpace ?? manager.cacheSpace).map { "\(ModelStorageText.bytes($0.freeBytes)) free" }
        return [used, free].compactMap { $0 }.joined(separator: " · ")
    }

    private var otherRepositories: [HuggingFaceCache.Repository] {
        let supported = Set(manager.catalog.map { $0.model.lowercased() })
        return (manager.cache?.repositories ?? []).filter { !supported.contains($0.model.lowercased()) }
    }

    private var otherBytes: UInt64 { manager.cache?.otherModelBytes ?? 0 }

    private func modelSection(_ model: CatalogModel) -> some View {
        let stored = manager.installed?.first { $0.id == model.id }
        let cached = manager.cache?.repositories.first { $0.model.caseInsensitiveCompare(model.model) == .orderedSame }
        return Section {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(model.name).font(.headline)
                    Text(model.summary).foregroundStyle(.secondary)
                    if model.isFlux3 {
                        Text("Local import only. Accept the publisher’s terms on Hugging Face.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if manager.cacheReady.contains(model.id) {
                        Text("Available in the cache. Nothing needs to be downloaded.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if let stored {
                        let originals = (stored.originalBytes ?? 0) > 0 ? stored.originalBytes.map { "Originals \(ModelStorageText.bytes($0))" } : nil
                        let partial = (stored.partialBytes ?? 0) > 0 ? stored.partialBytes.map { "Partial download \(ModelStorageText.bytes($0))" } : nil
                        let parts = [originals, partial].compactMap { $0 }
                        if !parts.isEmpty {
                            Text(parts.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                Spacer()
                if stored != nil || cached != nil { fileMenu(model, stored: stored, cached: cached) }
            }
            ForEach(model.installPrecisions, id: \.self) { precision in
                precisionRow(model, stored: stored, precision: precision)
            }
        }
    }

    // Rounded sizes from the reference runs recorded in the S10 review notes.
    private static let reviewSizes: [String: [String: Double]] = [
        "black-forest-labs/FLUX.2-klein-4B@e7b7dc27f91deacad38e78976d1f2b499d76a294":
            ["bf16": 14.1, "u8": 10.6, "u4": 8.8],
        "Tongyi-MAI/Z-Image-Turbo@f332072aa78be7aecdf3ee76d5c247082da564a6":
            ["bf16": 20.3]
    ]

    private func precisionRow(_ model: CatalogModel, stored: StoreModel?, precision: String) -> some View {
        let installed = stored?.installedPrecisions?.first { $0.precision == precision }
        let active = matches(manager.operation, model: model, precision: precision)
        let resume = (manager.resumePlan?.model == model.model && manager.resumePlan?.precisions.contains(precision) == true)
            || (manager.resumePlan == nil && precision == "bf16" && (stored?.partialBytes ?? 0) > 0 && installed?.usable != true)
        return HStack {
            Text(InstalledPrecision.label(precision))
            Spacer()
            if let installed {
                Text(ModelStorageText.bytes(installed.storeBytes)).foregroundStyle(.secondary)
            } else if let size = Self.reviewSizes[model.id]?[precision] {
                Text("About \(size.formatted()) GB").foregroundStyle(.secondary)
            }
            if active, let activity = manager.activity {
                ProgressView(value: manager.progress) { Text(activity).lineLimit(1) }
                    .frame(maxWidth: 180)
                Button("Cancel") { manager.cancel() }.accessibilityLabel("Cancel Installation")
                    .disabled(manager.cancellation?.isRequested != false)
            } else if let installed, installed.usable, let stored {
                Label("Installed", systemImage: "checkmark").foregroundStyle(.secondary)
                Button("Remove…") {
                    removal = .store(stored, .precision(precision), InstalledPrecision.label(precision), installed.storeBytes,
                                     "Images can no longer be created with this precision.", restart: needsRestart)
                }
                .accessibilityLabel("Remove \(model.name) \(InstalledPrecision.label(precision))")
                .disabled(manager.locksConfiguration)
            } else if manager.installed == nil {
                Text(manager.checkingStore ? "Checking…" : "Unknown").foregroundStyle(.secondary)
            } else {
                Button(model.isFlux3 ? "Import…" : resume ? "Resume…" : "Install…") { showPlan(model, precision: precision) }
                    .accessibilityLabel(model.isFlux3 ? "Import \(model.name)" : resume ? "Resume \(model.name) \(InstalledPrecision.label(precision))" :
                        "Install \(model.name) \(InstalledPrecision.label(precision))")
                    .disabled(studio.client == nil || manager.locksConfiguration)
            }
        }
    }

    private func matches(_ change: ModelManager.Change?, model: CatalogModel, precision: String) -> Bool {
        guard case .download(let plan, _) = change else { return false }
        return plan.catalog == model && plan.precisions.contains(precision)
    }

    private func fileMenu(_ model: CatalogModel, stored: StoreModel?, cached: HuggingFaceCache.Repository?) -> some View {
        let title = "Manage \(model.name) files"
        return Menu {
            if let stored, let size = stored.originalBytes, size > 0 {
                Button("Remove Originals…") {
                    removal = .store(stored, .originals, "originals", size,
                                     model.isFlux3 ? "To reinstall, supply the local snapshot again." :
                                     "A different precision needs these files. If they’re gone from the cache, they’ll be downloaded again.", restart: needsRestart)
                }
            }
            if let stored, let size = stored.partialBytes, size > 0 {
                Button("Remove Partial Downloads…") {
                    removal = .store(stored, .partial, "partial downloads", size,
                                     "You’ll need to download missing files again.", restart: needsRestart)
                }
            }
            if let stored, stored.totalBytes > 0 {
                Button("Remove Entire Model…") {
                    removal = .store(stored, .everything, "all files", stored.totalBytes,
                                     "All installed precisions, originals and partial downloads will be removed.", restart: needsRestart)
                }
            }
            if let cached { Button("Move Cached Files to Trash…") { removal = .cache(cached) } }
        } label: {
            Label(title, systemImage: "ellipsis.circle").labelStyle(.iconOnly)
        }
        .menuStyle(.borderlessButton)
        .accessibilityLabel(title)
        .disabled(manager.locksConfiguration)
    }

    private func cacheRow(_ repository: HuggingFaceCache.Repository) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(repository.model)
                Text(cacheReason(repository)).foregroundStyle(.secondary)
                let detail = [repository.format, repository.precision, repository.license].compactMap { $0 }
                if !detail.isEmpty { Text(detail.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary) }
            }
            Spacer()
            Text(ModelStorageText.bytes(repository.bytes)).foregroundStyle(.secondary)
            Button("Move to Trash…") { removal = .cache(repository) }
                .accessibilityLabel("Move \(repository.model) to Trash")
                .disabled(manager.locksConfiguration)
        }
    }

    private func cacheReason(_ repository: HuggingFaceCache.Repository) -> String {
        guard repository.hasModelFiles else { return "Incomplete, no model files" }
        switch repository.type {
        case "Image model": return "Image model that Resut doesn’t support yet."
        case "Unknown type": return "Unknown type. Resut doesn’t recognize this model."
        default: return "\(repository.type). Resut only generates images."
        }
    }

    private func showPlan(_ model: CatalogModel, precision: String, importForReview: Bool = false) {
        manager.choose(model, precision: precision)
        installSheet = .catalog(model)
        Task {
            await manager.prepare(using: studio)
            #if DEBUG
            if importForReview, installSheet?.id == model.id, let plan = manager.plan,
               plan.catalog == model, plan.canInstallFromCache, plan.hasSpace {
                installSheet = nil
                manager.begin(.download(plan), using: studio)
            }
            #endif
        }
    }

    private func installation(_ item: Installation) -> some View {
        @Bindable var manager = manager
        let restart = needsRestart
        return VStack(alignment: .leading, spacing: 14) {
            Text(item.title)
                .font(.headline)
            if item.isLink {
                HStack {
                    TextField("Hugging Face link or owner/name", text: $manager.source)
                        .accessibilityLabel("Hugging Face link or owner/name")
                        .disabled(manager.planning)
                    Button("Check Link") { Task { await manager.prepare(using: studio) } }
                        .disabled(manager.locksConfiguration || (manager.sourcePrecisions.count > 1 && manager.precisions.isEmpty) ||
                                  manager.source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                if manager.sourcePrecisions.count > 1 {
                    HStack {
                        ForEach(manager.sourcePrecisions, id: \.self) { precision in
                            Toggle(InstalledPrecision.label(precision), isOn: Binding(
                                get: { manager.precisions.contains(precision) },
                                set: { if $0 { manager.precisions.insert(precision) } else { manager.precisions.remove(precision) } }
                            ))
                            .toggleStyle(.checkbox)
                        }
                    }
                    .disabled(manager.planning)
                }
            }
            if manager.sourcePrecisions.count > 1 && (item.isLink || manager.precisions.contains(where: { $0 != "bf16" })) {
                Text("Lower precision uses less space and may reduce image quality.").foregroundStyle(.secondary)
            }
            if let error = manager.error { Text(error).foregroundStyle(.secondary).help(manager.errorDetail ?? error) }
            if let message = manager.message { Text(message).foregroundStyle(.secondary) }
            ForEach(manager.unsupported) { model in
                Button(model.name) {
                    manager.choose(model)
                    Task { await manager.prepare(using: studio) }
                }
            }
            if manager.planning {
                HStack {
                    ProgressView(value: manager.planProgress) { Text("Checking files…") }
                    Button("Cancel Check") { manager.cancelPlanCheck() }
                }
            }
            if let plan = manager.plan {
                if plan.localOnly { localInstructions(plan) }
                planSummary(plan, showModel: item.isLink, restart: restart)
            }
            HStack {
                Spacer()
                Button("Close") { manager.cancelPlanCheck(); installSheet = nil }
                    .keyboardShortcut(.cancelAction)
                if let plan = manager.plan, !plan.alreadyInstalled {
                    Group {
                        if plan.localOnly {
                            Button("Choose Folder…") {
                                let panel = NSOpenPanel()
                                panel.canChooseFiles = false
                                panel.canChooseDirectories = true
                                panel.prompt = "Import"
                                if panel.runModal() == .OK, let url = panel.url {
                                    installSheet = nil
                                    manager.begin(.download(plan, directory: url), using: studio, consent: restart)
                                }
                            }
                        }
                        Button(plan.localOnly ? "Import from Hugging Face cache" :
                               plan.transferBytes > 0 ? "Download and Install" : "Install") {
                            installSheet = nil
                            manager.begin(.download(plan), using: studio, consent: restart)
                        }
                        .keyboardShortcut(.defaultAction)
                    }
                    .disabled(manager.locksConfiguration || !plan.hasSpace ||
                              (restart && blocksRestart && plan.transferBytes == 0))
                }
            }
        }
        .padding(22)
        .frame(width: manager.plan?.localOnly == true ? 535 : 455)
    }

    private func localInstructions(_ plan: ModelDownloadPlan) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            if plan.catalog.isFlux3 {
                Text("Accept the FLUX Kommunity License v1.0 on Hugging Face and obtain access. Separate terms apply to the language assets. Allow 36 GiB for a full copy and conversion.")
            }
            if let page = plan.modelPage { Link("Review terms on Hugging Face", destination: page) }
            Text("The Engine can’t download this model. Supply the complete snapshot in your cache or choose its folder.")
            Text("Required revision \(plan.revision)").font(.caption.monospaced()).textSelection(.enabled)
            if !plan.supported {
                Text("The required files weren’t all found locally.").foregroundStyle(.secondary)
            }
        }
    }

    private func planSummary(_ plan: ModelDownloadPlan, showModel: Bool, restart: Bool) -> some View {
        var rows: [(String, String)] = []
        if showModel { rows.append(("Model", CatalogModel.displayName(of: plan.model))) }
        rows.append(("License", plan.licenseLabel))
        if !plan.alreadyInstalled {
            let additions = plan.precisionsToAdd(inventory: manager.installed ?? [])
            rows.append(("Adds", additions.map(InstalledPrecision.label).joined(separator: ", ")))
            if !plan.localOnly {
                rows.append(("Download", plan.transferBytes > 0 ? ModelStorageText.bytes(plan.transferBytes) : "None"))
            }
            if plan.cacheBytes > 0 { rows.append(("From cache", ModelStorageText.bytes(plan.cacheBytes))) }
            if plan.localOnly && plan.originalBytesNeeded > 0 {
                rows.append(("Originals", ModelStorageText.bytes(plan.originalBytesNeeded)))
            }
            if plan.conversionBytesNeeded > 0 {
                rows.append((plan.localOnly ? "Conversion" : "Installed size", ModelStorageText.bytes(plan.conversionBytesNeeded)))
            }
            rows.append(("Space needed", ModelStorageText.bytes(plan.requiredFreeBytes)))
            rows.append(("Free space", ModelStorageText.bytes(plan.freeBytes)))
        }

        return VStack(alignment: .leading, spacing: 7) {
            VStack(spacing: 0) {
                ForEach(rows, id: \.0) { label, value in
                    if label != rows.first?.0 { Divider().opacity(0.55) }
                    HStack {
                        Text(label)
                        Spacer(minLength: 16)
                        Text(value).foregroundStyle(.secondary).multilineTextAlignment(.trailing)
                    }
                    .padding(.vertical, 5)
                }
            }
            if !plan.localOnly, let page = plan.modelPage {
                Link("Review terms on Hugging Face", destination: page)
            }
            if plan.alreadyInstalled {
                Text("Already installed").foregroundStyle(.secondary)
            } else {
                if !plan.hasSpace {
                    Text("Free more space on the model store drive and check again.").foregroundStyle(.orange)
                } else if plan.transferBytes == 0 && !plan.localOnly {
                    Text("Nothing needs to be downloaded.").foregroundStyle(.secondary)
                }
                if restart {
                    Text(blocksRestart && plan.transferBytes == 0 ? "Wait for the Engine to finish before installing." :
                         "Studio will stop the Engine when it’s idle and restart it after installing.")
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func stopRow(_ change: ModelManager.Change) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("To finish changing \(CatalogModel.displayName(of: change.model)), Studio needs to stop the idle Engine and restart it afterward.")
            if let error = manager.error { Text(error).foregroundStyle(.secondary).help(manager.errorDetail ?? error) }
            if blocksRestart { Text("Wait for the running and waiting images to finish.").foregroundStyle(.secondary) }
            HStack {
                Button("Stop and Continue") { manager.begin(change, using: studio, consent: true, resolvingStop: true) }
                    .disabled(blocksRestart)
                if studio.canCancel { Button("Cancel Current Image") { Task { await studio.cancel() } } }
                Button("Keep Engine Running") { manager.dismissStop() }
            }
        }
    }
}

enum ModelStorageText {
    static func bytes(_ count: UInt64) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(clamping: count), countStyle: .file)
    }
}
