import ResutStudioCore
import SwiftUI

private struct ModelTile: View {
    var body: some View {
        ZStack {
            Image(systemName: "photo").font(.title2).offset(x: -2, y: 2)
            Circle().fill(.black).frame(width: 15, height: 15)
                .blendMode(.destinationOut).offset(x: 9, y: -7)
            Image(systemName: "sparkles").font(.caption).offset(x: 9, y: -7)
        }
        .compositingGroup()
        .foregroundStyle(.secondary)
        .frame(width: 44, height: 44)
        .background(.quaternary, in: .rect(cornerRadius: 10))
        .accessibilityHidden(true)
    }
}

struct ModelProgress: View {
    var value: Double?

    var body: some View {
        ProgressView(value: value).progressViewStyle(.circular).controlSize(.small)
            .frame(width: 16, height: 16)
            .accessibilityHidden(true)
    }
}

struct EnginePanel: View {
    @Bindable var studio: StudioModel
    let compact: Bool
    @Environment(\.controlActiveState) private var activeState
    @Environment(\.displayScale) private var scale
    @Environment(\.openSettings) private var openSettings
    @State private var removal: Removal?
    @State private var expanded = false
    @FocusState private var focus: String?
    #if DEBUG
    @State private var presentedReview = false
    #endif

    private enum Removal {
        case store(StoreModel, ModelRemoval, String, UInt64, String, restart: Bool)
        case cache(HuggingFaceCache.Repository)

        var title: String {
            switch self {
            case .store(let model, .precision("bf16"), _, _, _, _):
                "Remove \(model.catalog.name) from the Resut store?"
            case .store(let model, .precision(let precision), _, _, _, _):
                "Remove the \(InstalledPrecision.label(precision)) version of \(model.catalog.name)?"
            case .store(let model, _, let part, _, _, _): "Remove \(part) from \(model.catalog.name)?"
            case .cache(let repository): "Move \(CatalogModel.displayName(of: repository.model)) to the Trash?"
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

    private var starting: Bool { studio.starting || studio.startingForCreation || studio.daemon?.state == .starting }
    private var stopping: Bool { studio.stopping || studio.daemon?.state == .stopping || studio.daemon?.state == .draining }
    private var running: Bool { studio.daemon?.state == .ready && !attention }
    private var attention: Bool {
        #if DEBUG
        if studio.reviewScene == "panel-attention" { return true }
        #endif
        return studio.needsEngine || studio.selectionError != nil || (!studio.connecting && studio.daemon == nil)
    }

    private var status: String {
        if let progress = manager.progress { return "Downloading \(Int((progress * 100).rounded())) %" }
        if let activity = manager.activity { return activity }
        if starting { return "Starting…" }
        if stopping { return "Stopping…" }
        if attention || manager.inventoryCheck == .failed || manager.awaitingStop != nil || manager.error != nil { return "Needs attention" }
        if manager.planning { return "Checking files…" }
        if studio.connecting || manager.inventoryCheck == .checking { return "Checking models…" }
        if studio.needsModel { return "Add a model" }
        return running ? "Engine on" : "Engine off"
    }

    private var eye: some View {
        PaperEye(opening: starting ? 0.45 : running ? 1 : 0, small: true).accessibilityHidden(true)
    }

    var body: some View {
        Button {
            studio.panelOpen.toggle()
        } label: {
            HStack(spacing: 5) {
                if manager.activity != nil || manager.planning || manager.inventoryCheck == .checking {
                    ModelProgress(value: manager.progress)
                } else { eye.frame(width: 29, height: 20) }
                ZStack(alignment: .leading) {
                    if manager.operation?.isDownload == true { Text("Downloading 100 %").hidden() }
                    Text(status)
                }
                .font(.callout.weight(.medium)).monospacedDigit().fixedSize()
                .foregroundStyle(status == "Needs attention" && activeState != .inactive ? Color.orange : .primary)
            }
        }
        .help("Engine and Models")
        .accessibilityLabel("Engine and Models")
        .accessibilityValue(status)
        .focused($focus, equals: "toolbar")
        .popover(isPresented: $studio.panelOpen, arrowEdge: .bottom) {
            panel
        }
        .onChange(of: studio.panelOpen) { _, open in
            if !open { focus = "toolbar" }
        }
        .sheet(isPresented: $studio.addingModel, onDismiss: { studio.panelOpen = true }) { confirmation }
        .onChange(of: removal != nil) { _, asking in studio.panelOpen = !asking }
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
            .disabled((item.isStore && changesBlocked) || (item.needsRestart && blocksRestart) ||
                      (!item.isStore && (studio.generating || manager.locksConfiguration || manager.checkingStore)))
        } message: { item in
            Text(item.detail +
                 (item.needsRestart && blocksRestart ? " Wait for the running and waiting images to finish." : ""))
        }
    }

    private var panel: some View {
        VStack(spacing: 0) {
            if let row = manager.inventory?.first(where: { $0.id == studio.panelModelID }) {
                detail(row)
                    .id(row.id)
            } else {
                header
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        VStack(alignment: .leading, spacing: 6) { notices }.padding(.horizontal, 10)
                        let rows = manager.inventory ?? []
                        let here = rows.filter { $0.ready || downloading($0) }
                        group("On this Mac", here)
                        group(here.isEmpty ? "Choose your first model" : "More models",
                              rows.filter { !$0.ready && !downloading($0) })
                    }
                    .padding([.horizontal, .bottom], 8)
                }
                Color(nsColor: .separatorColor).frame(height: 1 / scale).padding(.horizontal, 18)
                footer
            }
        }
        .frame(width: 380)
        .frame(maxHeight: compact ? 466 : 620)
        .fixedSize(horizontal: false, vertical: true)
        .scrollBounceBehavior(.basedOnSize)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("EnginePanel")
        .background(EnginePanelEscape {
            if manager.inventory?.contains(where: { $0.id == studio.panelModelID }) == true {
                back()
            } else {
                studio.panelOpen = false
            }
        })
        .onAppear {
            if let id = studio.panelModelID, manager.inventory?.contains(where: { $0.id == id }) == false {
                studio.panelModelID = nil
            }
        }
        .task(id: studio.configuration) {
            if studio.client != nil && !manager.locksConfiguration && !manager.refreshing {
                await manager.refresh(using: studio)
            }
        }
        .onChange(of: manager.operation?.isDownload, initial: true) { _, downloading in
            if downloading == true, case .download(let plan) = manager.operation, studio.panelModelID == nil {
                studio.panelModelID = plan.catalog.id
            }
        }
        .onChange(of: studio.client != nil) { _, connected in
            if connected { Task { await manager.refresh(using: studio) } }
        }
        #if DEBUG
        .onChange(of: manager.cache?.repositories.map(\.id), initial: true) { _, snapshot in
            guard !presentedReview, snapshot != nil, let row = manager.inventory?.first else { return }
            presentedReview = true
            let scene = studio.reviewScene ?? ""
            if scene == "memory-page" {
                studio.panelModelID = manager.inventory?.first { $0.catalog.information == .klein }?.id
            } else if scene == "panel-detail" {
                studio.panelModelID = manager.inventory?.first { $0.catalog.information == .qwenTurbo }?.id
            } else if scene.hasPrefix("models-") && !["models-cache", "models-missing", "models-legacy", "models-verifying"].contains(scene) {
                studio.panelModelID = row.id
            }
            switch scene {
            case "models-link", "models-qwen-link", "models-qwen-turbo-link":
                studio.panelModelID = nil
                studio.addFromLink()
                manager.source = "https://huggingface.co/\(row.model)"
            case "models-trash":
                if let repository = manager.cache?.repositories.first(where: { $0.model == row.model }) {
                    removal = .cache(repository)
                }
            case "models-remove":
                if let version = row.privateVersions.first { confirmRemoval(row, version) }
            default: break
            }
        }
        #endif
    }

    private var header: some View {
        HStack(spacing: 8) {
            eye.frame(width: 44, height: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(studio.needsEngine ? "Choose an Engine" : attention ? "The Engine didn’t answer" : starting ? "Starting the Engine…" :
                     stopping ? "Stopping the Engine…" : running ? "The Engine is on" : "The Engine is off")
                    .font(.title3.weight(.semibold))
                Text(studio.needsEngine ? "Select the resut executable in Settings" : attention ? "Try again, or check Settings" : starting || stopping ? "This takes a moment" :
                     running ? "Ready to create images on this Mac" : "Turns on when you create an image")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: true, vertical: true)
            }
            Spacer(minLength: 0)
            if attention {
                Button(studio.needsEngine ? "Settings" : "Try Again") {
                    if studio.needsEngine { showSettings() }
                    else { Task { await studio.connect() } }
                }.controlSize(.small)
            } else {
                Toggle("Engine", isOn: Binding(get: { running || starting }, set: { on in
                    Task {
                        if on { await studio.start() }
                        else { await studio.requestStop() }
                    }
                }))
                .toggleStyle(.switch).labelsHidden()
                .disabled(starting || stopping || (running ? !studio.canRequestStop : studio.busy) || manager.locksConfiguration)
            }
        }
        .padding(.horizontal, 18).padding(.vertical, 14)
    }

    private var notices: some View {
        Group {
            if manager.inventoryCheck == .checking {
                HStack {
                    ModelProgress()
                    Text("Checking your models…").foregroundStyle(.secondary)
                }
                .padding(.leading, 44 + 8) // Header eye and spacing
                .frame(maxWidth: .infinity, alignment: .leading)
            } else if manager.inventoryCheck == .failed {
                Text("Model check interrupted. Refresh to check again.")
            } else if manager.legacyEngine {
                Text(ModelManager.legacyMessage)
            } else if studio.client == nil && !attention {
                Text("Checking Engine…")
            }
            if manager.planning && studio.panelModelID == nil {
                HStack {
                    checkingFiles
                    Button("Cancel Check") { manager.cancelPlanCheck() }
                }
            }
            if studio.canCancel { Button("Cancel Current Image") { Task { await studio.cancel() } } }
            if let change = manager.awaitingStop { stopRow(change) }
            if case .remove = manager.operation, let activity = manager.activity {
                HStack { ModelProgress(); Text(activity) }
            }
            if let error = studio.selectionError { Text(error).foregroundStyle(.secondary) }
            if let error = manager.error, manager.awaitingStop == nil {
                Text(error).foregroundStyle(.secondary).help(manager.errorDetail ?? error)
            }
            if let message = manager.message { Text(message).foregroundStyle(.secondary) }
            if let error = manager.inventoryError { Text(error).font(.caption).foregroundStyle(.secondary) }
            if manager.cache?.truncated == true {
                Text("The cache scan reached its limit. Cache sizes are incomplete.").font(.caption)
            }
            if let error = manager.cacheError { Text(error).font(.caption).foregroundStyle(.secondary) }
            if manager.inventoryCheck == .failed {
                Button("Refresh Models") { Task { await manager.refresh(using: studio) } }
            }
        }
        .font(.callout).controlSize(.small)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var checkingFiles: some View {
        HStack { ModelProgress(); Text("Checking files…") }
    }

    private func downloading(_ row: StoreModel) -> Bool {
        if case .download(let plan) = manager.operation { return manager.activity != nil && plan.catalog == row.catalog }
        return false
    }

    @ViewBuilder private func group(_ title: String, _ rows: [StoreModel]) -> some View {
        if !rows.isEmpty {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                .padding(.horizontal, 10).padding(.top, 8).padding(.bottom, 4)
            ForEach(rows) { row in
                let model = row.catalog
                let selected = studio.selectedModel?.id == row.id
                Button {
                    studio.panelModelID = row.id
                } label: {
                    HStack(spacing: 12) {
                        ModelTile()
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(alignment: .firstTextBaseline, spacing: 4) {
                                Text(model.name).fontWeight(.medium)
                                Spacer(minLength: 0)
                                if let bytes = row.displayBytes(plan: manager.plan) {
                                    Text(ModelStorageText.bytes(bytes)).font(.caption).foregroundStyle(.secondary).fixedSize()
                                }
                            }
                            Text(downloading(row) ? manager.activity ?? "Preparing…" : model.information?.summary ?? model.highlights)
                                .font(.caption).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                            memoryWarning(estimate(for: row)?.warning)
                        }
                        if downloading(row) {
                            ModelProgress(value: manager.progress)
                        } else if row.ready {
                            if selected { Image(systemName: "checkmark").foregroundStyle(.tint).accessibilityLabel("In use") }
                        } else {
                            Text(row.availability == .missing ? "Get" : "Check")
                                .font(.callout.weight(.medium)).foregroundStyle(.tint)
                                .padding(.horizontal, 11).padding(.vertical, 3)
                                .background(.tint.opacity(0.12), in: Capsule())
                        }
                    }
                    .padding(.horizontal, 10).padding(.vertical, 7).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .focused($focus, equals: row.id)
                .accessibilityValue(downloading(row) ? status : row.ready ? (selected ? "In use" : "Ready") : "Not ready")
                .accessibilityIdentifier("Show \(model.name)")
            }
        }
    }

    private let estimateHelp = "Estimated for the longest possible description. The Engine checks each image."

    private func estimate(for row: StoreModel) -> (largest: SizePreset?, warning: String?)? {
        studio.availableModels.first { $0.id == row.id }.map(SizePreset.memoryEstimate)
    }

    @ViewBuilder private func memoryWarning(_ warning: String?) -> some View {
        if let warning {
            HStack(spacing: 4) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).accessibilityHidden(true)
                Text(warning).lineLimit(1).minimumScaleFactor(0.85)
            }
            .font(.caption)
            .help(estimateHelp)
            .accessibilityHint(estimateHelp)
        }
    }

    private func showSettings() {
        studio.panelOpen = false
        openSettings()
    }

    private var footer: some View {
        HStack(spacing: 12) {
            let used = StoreModel.usedBytes(in: manager.inventory ?? [])
            let free = manager.cacheSpace ?? manager.storeSpace
            let available = free.map { "\(ModelStorageText.bytes($0.freeBytes)) free" }
            ViewThatFits(in: .horizontal) {
                Text([used > 0 ? "\(ModelStorageText.bytes(used)) used" : nil, available]
                    .compactMap { $0 }.joined(separator: " · ")).fixedSize()
                if let available { Text(available) }
            }
            .font(.caption).monospacedDigit()
            .help("Used space includes only the listed models in the shared Hugging Face cache and Resut store. Free space is for the download folder.")
            Spacer(minLength: 0)
            if let details = studio.buildDetails {
                Button(details.summary, action: showSettings)
                    .font(.caption).lineLimit(1).layoutPriority(1).help("Settings")
            }
            Button("Add from Link", systemImage: "plus", action: studio.addFromLink)
                .help("Add from Link").disabled(changesBlocked || manager.inventory == nil)
            Button("Settings", systemImage: "gearshape", action: showSettings).help("Settings")
        }
        .foregroundStyle(.secondary).buttonStyle(.plain).labelStyle(.iconOnly)
        .padding(.horizontal, 18).padding(.vertical, 12)
    }

    private func back() {
        let id = studio.panelModelID
        studio.panelModelID = nil
        expanded = false
        Task { @MainActor in focus = id }
    }

    private var changesBlocked: Bool {
        studio.client == nil || manager.locksConfiguration || manager.checkingStore ||
            manager.inventoryCheck == .failed || manager.legacyEngine
    }

    private func detail(_ row: StoreModel) -> some View {
        let model = row.catalog
        let estimate = estimate(for: row)
        let cached = manager.cache?.repositories.first { $0.model.caseInsensitiveCompare(model.model) == .orderedSame }
        let data = studio.history.first { $0.modelID == row.id && $0.preview != nil }?.preview
        let image = data.flatMap(NSImage.init(data:))
        let title = HStack {
            if image == nil { ModelTile() }
            Text(model.name).font(.title2.weight(.semibold))
            Spacer()
            if row.totalBytes > 0 || cached != nil { modelMenu(row, cached: cached) }
        }
        return VStack(spacing: 0) {
            ZStack(alignment: .topLeading) {
                if let image {
                    Image(nsImage: image).resizable().scaledToFill()
                        .frame(width: 364, height: 172)
                        .clipShape(.rect(cornerRadius: 15))
                        .accessibilityHidden(true)
                        .overlay(alignment: .bottomLeading) {
                            Text("Your latest image").font(.caption.weight(.medium))
                                .padding(.horizontal, 8).padding(.vertical, 4)
                                .background(.regularMaterial, in: .capsule)
                                .padding(8)
                        }
                } else {
                    title.padding(.leading, 48).padding(.trailing, 10)
                }
                Button(action: back) {
                    Image(systemName: "chevron.left").font(.body.bold()).foregroundStyle(.primary)
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.plain).glassEffect(.regular.interactive(), in: .circle)
                .accessibilityLabel("Back to all models")
                .padding(8)
            }
            .padding(8)
            ScrollView {
                VStack(alignment: .leading, spacing: 9) {
                    if image != nil { title }
                    modelInformation(row, preset: estimate?.largest)
                    if !manager.legacyEngine && (row.totalBytes > 0 || row.ready || (row.cacheBytes ?? 0) > 0) { storage(row) }
                    notices
                    if !row.ready && !manager.legacyEngine && !downloading(row) && manager.inventoryCheck == .idle {
                        availability(row).foregroundStyle(.secondary)
                        if let diagnostic = manager.diagnostics[row.id] {
                            if diagnostic.repair == .moveToTrash {
                                Text("A file doesn’t match this version. Move the model to the Trash, then download it again.")
                                Text(diagnostic.message).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                            } else if model.information?.isQwen == true && diagnostic.repair == .downloadMissing {
                                DisclosureRow(isExpanded: $expanded, label: Text("Missing files in the shared cache"))
                                if expanded { Text(diagnostic.message).textSelection(.enabled) }
                            } else { Text(diagnostic.message).textSelection(.enabled) }
                        }
                        if canAcquire(row) {
                            if model.requiresLocalSnapshot { publisherSteps(model) }
                            else if manager.planning {
                                checkingFiles
                            } else if let plan = manager.plan, plan.catalog == model {
                                if plan.localOnly { Text("This Engine can’t download the requested model.") }
                                else { planSummary(plan, showModel: false) }
                            }
                        }
                    }
                }
                .font(.callout).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 18).padding(.vertical, 5)
            }
            memoryWarning(estimate?.warning).padding(.top, 6)
            action(row, cached: cached)
                .buttonStyle(.borderedProminent).controlSize(.large)
                .padding(.horizontal, 18).padding(.top, 6).padding(.bottom, 16)
        }
        .onDisappear {
            if manager.planning && manager.source == model.model {
                manager.cancelPlanCheck()
                manager.choose(nil)
            }
        }
        .onChange(of: canAcquire(row) && !model.requiresLocalSnapshot && !changesBlocked && !manager.refreshing,
                  initial: true) { _, available in
            if available && manager.plan?.catalog != model && manager.source != model.model && manager.error == nil {
                prepare(model)
            }
        }
    }

    private func canAcquire(_ row: StoreModel) -> Bool {
        row.canAcquire(repair: manager.diagnostics[row.id]?.repair)
    }

    private func prepare(_ model: CatalogModel) {
        manager.choose(model)
        Task {
            guard studio.panelOpen, studio.panelModelID == model.id,
                  let row = manager.inventory?.first(where: { $0.id == model.id }), canAcquire(row) else { return }
            await manager.prepare(using: studio)
        }
    }

    @ViewBuilder private func action(_ row: StoreModel, cached: HuggingFaceCache.Repository?) -> some View {
        let model = row.catalog
        if downloading(row), let activity = manager.activity {
            VStack(spacing: 5) {
                ProgressView(value: manager.progress ?? 0)
                    .progressViewStyle(.linear)
                    .accessibilityLabel(activity)
                    .opacity(manager.progress == nil ? 0 : 1)
                    .accessibilityHidden(manager.progress == nil)
                HStack {
                    if manager.progress == nil { ModelProgress() }
                    Text(activity).monospacedDigit().frame(maxWidth: .infinity, alignment: .leading)
                    Button("Cancel") { manager.cancel() }.accessibilityLabel("Cancel Model Change")
                        .disabled(manager.cancellation?.isRequested != false)
                }
            }.controlSize(.regular)
        } else if !manager.legacyEngine && manager.inventoryCheck == .idle && manager.awaitingStop == nil {
            if row.ready {
                let active = studio.selectedModel?.id == row.id
                Button {
                    studio.chooseModel(row.id)
                    studio.panelOpen = false
                    studio.panelModelID = nil
                } label: { Text(active ? "In Use" : "Use This Model").frame(maxWidth: .infinity) }
                .disabled(active || !studio.availableModels.contains { $0.id == row.id && $0.canGenerate })
            } else if manager.diagnostics[row.id]?.repair == .moveToTrash, let cached {
                Button(role: .destructive) { removal = .cache(cached) } label: {
                    Text("Move to Trash…").frame(maxWidth: .infinity)
                }.buttonStyle(.bordered)
                    .accessibilityLabel("Move \(model.name) to Trash").disabled(changesBlocked || studio.generating)
            } else if !canAcquire(row) {
                refreshButton(model)
            } else if model.requiresLocalSnapshot {
                copyCommand(model)
            } else if manager.planning {
                Button { manager.cancelPlanCheck() } label: { Text("Cancel Check").frame(maxWidth: .infinity) }
            } else if let plan = manager.plan, plan.catalog == model, !plan.localOnly, plan.hasSpace,
                      manager.blockingDiagnostic(for: plan) == nil, !plan.alreadyReady(in: manager.inventory ?? []) {
                let resume = (row.partialBytes ?? 0) > 0 || manager.resumePlan?.catalog == model
                let repair = row.availability == .incomplete
                let title = repair ? "Download Missing Files" : resume ? "Resume" : plan.transferBytes == 0 ? "Finish Download" : "Download"
                Button { manager.begin(.download(plan), using: studio) } label: {
                    Text("\(title) · \(ModelStorageText.bytes(plan.transferBytes))").frame(maxWidth: .infinity)
                }
                .accessibilityLabel(repair ? "Download missing files for \(model.name)" : "\(title) \(model.name)")
                .accessibilityValue(ModelStorageText.bytes(plan.transferBytes))
                .disabled(changesBlocked)
            } else if !manager.refreshing {
                Button { prepare(model) } label: {
                    Text(manager.resumePlan?.catalog == model ? "Check Remaining Files" : "Check Again").frame(maxWidth: .infinity)
                }.disabled(changesBlocked)
            }
        }
    }

    private func modelInformation(_ row: StoreModel, preset: SizePreset?) -> some View {
        let model = row.catalog
        let info = model.information
        let request = studio.countRequest(for: model)
        let limit = studio.promptCounter.limit(for: request)?.fact()
        let tip = info?.isQwen == true ? "If Qwen gets a direction or placement wrong, try a different seed." : ""
        return VStack(alignment: .leading, spacing: 10) {
            Text(model.highlights).foregroundStyle(.secondary).help(tip).accessibilityHint(tip)
            if preset != nil || limit != nil {
                HStack(spacing: 10) {
                    if let preset {
                        fact(preset.name, "largest here", "Up to \(preset.name) (\(preset.width) × \(preset.height)). \(estimateHelp)")
                    }
                    if let limit {
                        if preset != nil { Divider() }
                        fact(limit.value, limit.label, limit.help)
                    }
                }.fixedSize(horizontal: false, vertical: true)
            }
            if let info {
                imageUse(info, name: model.name, notice: row.license, revision: model.revision)
            } else if let notice = row.license ?? (manager.plan?.catalog == model ? manager.plan?.licenseLabel : nil) {
                Text(notice).font(.caption).textSelection(.enabled)
            }
        }
        .task(id: request) { await studio.promptCounter.loadLimit(request) }
    }

    private func fact(_ value: String, _ label: String, _ help: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.title3.weight(.semibold))
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .help(help)
        .accessibilityRepresentation { Text(verbatim: help) }
    }

    @ViewBuilder
    private func imageUse(_ info: ModelInformation, name: String, notice: String?, revision: String) -> some View {
        let help = [notice, "Revision \(revision)"].compactMap { $0 }.joined(separator: "\n")
        let link = Link(info.isQwen ? "Read terms" : info == .flux3 ? "Read license" : info.licenseTitle, destination: info.licenseURL)
            .tint(.accentColor).foregroundStyle(Color.accentColor).help(help).accessibilityHint(help)
            .accessibilityLabel("\(name) license, \(info.licenseTitle)")
        if info == .flux3 || info.isQwen {
            let hint = info.isQwen
                ? "Review the agreement before using this model."
                : "\(info.imageUse) Count gross annualized revenue, including affiliates. Read the license for all conditions."
            let summary = Text(info == .flux3 ? "Mostly non-commercial use." : info.imageUse).help(hint).accessibilityHint(hint)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 5) {
                    summary
                    link
                }
                .fixedSize()
                VStack(alignment: .leading, spacing: 2) {
                    summary
                    link
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        } else {
            HStack(spacing: 5) {
                Text(info.imageUse)
                link
            }
        }
    }

    @ViewBuilder
    private func availability(_ row: StoreModel) -> some View {
        switch row.availability {
        case .ready: Label("Ready", systemImage: "checkmark").accessibilityLabel("\(row.catalog.name) ready")
        case .incomplete:
            if let diagnostic = manager.diagnostics[row.id] {
                Text(diagnostic.repair == .refresh ? "Can’t be read" : "Incomplete")
            } else {
                Text(manager.refreshing ? "Checking…" : "Refresh to check")
            }
        case .missing: EmptyView()
        case .unknown: Text("Refresh to check")
        }
    }

    @ViewBuilder
    private func storage(_ row: StoreModel) -> some View {
        let cache = row.bf16?.source == .cache || (row.cacheBytes ?? 0) > 0
        let originals = row.originalBytes ?? 0
        let partial = row.partialBytes ?? 0
        VStack(alignment: .leading, spacing: 2) {
            ForEach(row.privateVersions) { version in
                let label = InstalledPrecision.label(version.precision)
                Text("\(label) · Resut store · \(ModelStorageText.bytes(version.storeBytes))")
                if version.precision != "bf16" { Text("Studio no longer uses this version.") }
            }
            if cache {
                Text("Shared Hugging Face cache" + (row.cacheBytes.map { " · \(ModelStorageText.bytes($0))" } ?? ""))
            }
            if row.storeBytes > 0 && (row.privateVersions.count != 1 || originals > 0) { Text("Resut store · \(ModelStorageText.bytes(row.storeBytes)) total") }
            if originals > 0 { Text("Includes \(ModelStorageText.bytes(originals)) of originals") }
            if partial > 0 { Text("Partial download in Resut · \(ModelStorageText.bytes(partial))") }
        }
        .font(.caption).foregroundStyle(.secondary)
    }

    private func refreshButton(_ model: CatalogModel) -> some View {
        Button { Task { await manager.refresh(using: studio) } } label: { Text("Refresh").frame(maxWidth: .infinity) }
            .accessibilityLabel("Refresh \(model.name)")
            .disabled(changesBlocked || manager.refreshing)
    }

    private func publisherSteps(_ model: CatalogModel) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if model.information?.isQwen == true, let bytes = model.snapshotBytes {
                Text("1. Read the model’s terms and check that they fit your use.")
                Text("2. If the terms allow your use, run the Hugging Face command in Terminal. It needs \(ModelStorageText.bytes(bytes)).")
            } else if model.localDownloadCommand != nil, let page = model.modelPage {
                Link("1. Accept the terms on the Hugging Face model page.", destination: page).tint(.accentColor).foregroundStyle(Color.accentColor)
                Text("2. Run the Hugging Face command in Terminal to download the files.")
            } else {
                Text("Supply the authorized snapshot for this revision in the shared Hugging Face cache.")
            }
            if let command = model.localDownloadCommand {
                DisclosureGroup("Show command") { Text(command).font(.caption.monospaced()).textSelection(.enabled) }
            }
            Text("Resut finds the model automatically.").foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private func copyCommand(_ model: CatalogModel) -> some View {
        if let command = model.localDownloadCommand {
            Button { studio.copy(command) } label: { Text("Copy Command").frame(maxWidth: .infinity) }
                .help(command).accessibilityHint("Copies the \(model.name) download command for Terminal.")
        }
    }

    private func confirmRemoval(_ row: StoreModel, _ version: InstalledPrecision) {
        removal = .store(row, .precision(version.precision), version.precision == "bf16" ? "the model" : InstalledPrecision.label(version.precision),
                         version.storeBytes, row.removalNotice, restart: needsRestart)
    }

    private func modelMenu(_ row: StoreModel, cached: HuggingFaceCache.Repository?) -> some View {
        let title = "More actions for \(row.catalog.name)"
        return Menu {
            modelActions(row, cached: cached)
        } label: {
            Label { Text(title) } icon: {
                Image(menuSymbol: "ellipsis.circle", title: title).accessibilityHidden(true)
            }
            .labelStyle(.iconOnly)
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel(title)
        .help(title)
        .disabled(changesBlocked)
        #if DEBUG
        .background {
            if studio.reviewScene == "models-info-menu", row.id == manager.inventory?.first?.id,
               cached != nil, !manager.refreshing, !changesBlocked {
                ReviewModelMenu(items: modelActions(row, cached: cached))
            }
        }
        #endif
    }

    @ViewBuilder
    private func modelActions(_ stored: StoreModel, cached: HuggingFaceCache.Repository?) -> some View {
        Group {
            ForEach(stored.privateVersions) { version in
                let label = InstalledPrecision.label(version.precision)
                Button("Remove \(label)…") { confirmRemoval(stored, version) }
                    .accessibilityLabel(version.precision == "bf16" ? "Remove \(stored.catalog.name) from Resut" : "Remove \(stored.catalog.name) \(label)")
            }
            if let size = stored.originalBytes, size > 0 {
                Button("Remove Originals…") {
                    removal = .store(stored, .originals, "originals", size,
                                     "Only the originals in the Resut store will be removed.", restart: needsRestart)
                }
            }
            if let size = stored.partialBytes, size > 0 {
                Button("Remove Partial Downloads…") {
                    removal = .store(stored, .partial, "partial downloads", size,
                                     "You’ll need to download missing files again.", restart: needsRestart)
                }
            }
            if stored.totalBytes > 0 {
                Button("Remove All Resut Files…") {
                    removal = .store(stored, .everything, "all Resut files", stored.totalBytes,
                                     "This removes Resut versions, originals and partial downloads. " + stored.removalNotice, restart: needsRestart)
                }
            }
            if let cached { Button("Move to Trash…") { removal = .cache(cached) } }
        }
        .disabled(studio.generating)
    }

    private var confirmation: some View {
        @Bindable var manager = manager
        return VStack(alignment: .leading, spacing: 14) {
            Text("Add from Link").font(.headline)
            HStack {
                TextField("Hugging Face link or owner/name", text: $manager.source)
                    .accessibilityLabel("Hugging Face link or owner/name")
                    .disabled(manager.planning)
                Button("Check Link") { Task { await manager.prepare(using: studio) } }
                    .disabled(changesBlocked || manager.source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            if let error = manager.error { Text(error).foregroundStyle(.secondary).help(manager.errorDetail ?? error) }
            if let message = manager.message { Text(message).foregroundStyle(.secondary) }
            ForEach(manager.unsupported) { model in
                Button(model.name) {
                    manager.choose(model)
                    Task { await manager.prepare(using: studio) }
                }
                .disabled(manager.planning)
            }
            if manager.planning {
                HStack {
                    checkingFiles
                    Button("Cancel Check") { manager.cancelPlanCheck() }
                }
            }
            if let plan = manager.plan {
                if let issue = manager.blockingDiagnostic(for: plan) {
                    Text(issue.message)
                    Text("Close this sheet and open the model for repair options.")
                } else if plan.alreadyReady(in: manager.inventory ?? []) {
                    Text("\(plan.catalog.name) is ready.")
                } else if plan.localOnly {
                    if plan.catalog.requiresLocalSnapshot {
                        if let info = plan.catalog.information, info.isQwen {
                            Text(plan.catalog.name).font(.headline)
                            imageUse(info, name: plan.catalog.name, notice: plan.licenseLabel, revision: plan.revision)
                        }
                        publisherSteps(plan.catalog)
                        copyCommand(plan.catalog)
                    } else { Text("This Engine can’t download the requested model.") }
                } else {
                    planSummary(plan, showModel: true)
                }
            }
            HStack {
                Spacer()
                Button("Close") { manager.cancelPlanCheck(); studio.addingModel = false }
                    .keyboardShortcut(.cancelAction)
                if let plan = manager.plan, manager.blockingDiagnostic(for: plan) == nil,
                   !plan.localOnly, !plan.alreadyReady(in: manager.inventory ?? []) {
                    Button(plan.transferBytes > 0 ? "Download" : "Finish Download") {
                        studio.panelModelID = plan.catalog.id
                        studio.addingModel = false
                        manager.begin(.download(plan), using: studio)
                    }
                    .keyboardShortcut(.defaultAction)
                    .disabled(changesBlocked || !plan.hasSpace)
                }
            }
        }
        .padding(22)
        .frame(width: 510)
    }

    private func planSummary(_ plan: ModelDownloadPlan, showModel: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if showModel { LabeledContent("Model", value: plan.catalog.name) }
            Text("The files go into the shared Hugging Face cache.")
            if showModel { LabeledContent("License", value: plan.licenseLabel) }
            if showModel || !plan.hasSpace { LabeledContent("Download", value: ModelStorageText.bytes(plan.transferBytes)) }
            if plan.cacheBytes > 0 { LabeledContent("From cache", value: ModelStorageText.bytes(plan.cacheBytes)) }
            if plan.stagedBytes > 0 { LabeledContent("Already downloaded", value: ModelStorageText.bytes(plan.stagedBytes)) }
            if showModel || plan.catalog.information == nil, let page = plan.catalog.modelPage {
                Link("Review terms on Hugging Face", destination: page)
                    .tint(.accentColor).foregroundStyle(Color.accentColor).help("Revision \(plan.revision)")
                    .accessibilityHint("Revision \(plan.revision)")
            }
            Text("\(ModelStorageText.bytes(plan.requiredFreeBytes)) needed · \(ModelStorageText.bytes(plan.freeBytes)) free")
            if !plan.hasSpace { Text("Free more space and check again.").foregroundStyle(.orange) }
        }
    }

    private func stopRow(_ change: ModelManager.Change) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("To finish changing \(CatalogModel.displayName(of: change.model)), Studio needs to stop the idle Engine and restart it afterward.")
            if let error = manager.error { Text(error).foregroundStyle(.secondary).help(manager.errorDetail ?? error) }
            if blocksRestart { Text("Wait for the running and waiting images to finish.").foregroundStyle(.secondary) }
            VStack(alignment: .leading) {
                Button("Stop and Continue") { manager.begin(change, using: studio, consent: true, resolvingStop: true) }
                    .disabled(blocksRestart)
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

// Consume Escape once so it goes back or closes the list regardless of text field focus.
private struct EnginePanelEscape: NSViewRepresentable {
    let handleEscape: () -> Void

    func makeNSView(context: Context) -> MonitorView { MonitorView() }

    func updateNSView(_ view: MonitorView, context: Context) {
        view.handleEscape = handleEscape
    }

    final class MonitorView: NSView {
        var handleEscape: (() -> Void)?
        private var monitor: Any?

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            super.viewWillMove(toWindow: newWindow)
            if let monitor {
                NSEvent.removeMonitor(monitor)
                self.monitor = nil
            }
            guard newWindow != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard event.keyCode == 53,
                      event.modifierFlags.isDisjoint(with: [.command, .option, .control, .shift]),
                      let window = self?.window, NSApp.modalWindow == nil,
                      window.attachedSheet == nil, window.parent?.attachedSheet == nil,
                      let handleEscape = self?.handleEscape else { return event }
                let target = event.window ?? NSApp.keyWindow
                guard target == nil || target === window || target === window.parent else { return event }
                handleEscape()
                return nil
            }
        }
    }
}
