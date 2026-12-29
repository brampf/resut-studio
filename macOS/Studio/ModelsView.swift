import ResutStudioCore
import SwiftUI

struct ModelsView: View {
    @Bindable var studio: StudioModel
    @State private var planSheet: PlanSheet?
    @State private var removal: Removal?
    @State private var expandedDiagnostics: [StoreModel.ID: Bool] = [:]
    #if DEBUG
    @State private var presentedReview = false
    #endif

    private enum PlanSheet: Identifiable {
        case link, download(CatalogModel), smaller(StoreModel)

        var id: String { title }
        var title: String {
            switch self {
            case .link: "Add from Link"
            case .download(let model): "Download \(model.name)"
            case .smaller(let row): "Create a smaller version of \(row.catalog.name)"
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
            Section {
                if manager.inventoryCheck == .checking || (manager.checkingStore && manager.inventory == nil) {
                    HStack {
                        ProgressView(value: manager.inventoryProgress) { Text("Checking your models…") }
                        Button("Cancel Model Check") { manager.cancelStoreCheck() }
                    }
                } else if manager.inventoryCheck == .failed {
                    Text("Model check interrupted. Refresh to check again.")
                } else if manager.legacyEngine {
                    Text(ModelManager.legacyMessage)
                } else if studio.client == nil {
                    Text(studio.connecting ? "Checking Engine…" : "Choose an Engine in Settings.")
                }
                if let change = manager.awaitingStop { stopRow(change) }
                if case .remove = manager.operation, let activity = manager.activity {
                    ProgressView(value: manager.progress) { Text(activity) }
                }
                if let error = manager.error, planSheet == nil, manager.awaitingStop == nil {
                    Text(error).foregroundStyle(.secondary).help(manager.errorDetail ?? error)
                }
                if let message = manager.message, planSheet == nil { Text(message).foregroundStyle(.secondary) }
                if let error = manager.inventoryError { Text(error).font(.caption).foregroundStyle(.secondary) }
                if manager.cache?.truncated == true {
                    Text("The cache scan reached its limit. Cache sizes are incomplete.").font(.caption)
                }
                if let error = manager.cacheError { Text(error).font(.caption).foregroundStyle(.secondary) }
            }
            ForEach(manager.inventory ?? []) { row in modelSection(row) }
        }
        .formStyle(.grouped)
        .frame(minWidth: 620, minHeight: 470)
        .navigationSubtitle(subtitle)
        .focusedSceneValue(\.modelsWindow, true)
        .toolbar {
            Button("Refresh Models", systemImage: "arrow.clockwise") {
                Task { await manager.refresh(using: studio) }
            }
            .help("Refresh Models")
            .accessibilityLabel("Refresh Models")
            .disabled(studio.client == nil || manager.locksConfiguration || manager.checkingStore)
            Button("Add from Link", systemImage: "plus") {
                manager.choose(nil)
                planSheet = .link
            }
            .help("Add from Link")
            .accessibilityLabel("Add from Link")
            .disabled(changesBlocked || manager.inventory == nil)
        }
        .onAppear { manager.windowVisible = true }
        .onDisappear { manager.windowVisible = false }
        .task(id: studio.configuration) {
            if studio.client != nil { await manager.refresh(using: studio) }
        }
        .onChange(of: studio.client != nil) { _, connected in
            if connected { Task { await manager.refresh(using: studio) } }
        }
        #if DEBUG
        .onChange(of: manager.cache?.repositories.map(\.id), initial: true) { _, snapshot in
            guard !presentedReview, snapshot != nil, let row = manager.inventory?.first else { return }
            presentedReview = true
            switch studio.reviewScene {
            case "models-smaller": showPlan(.smaller(row), model: row.catalog, precision: "u8")
            case "models-plan", "models-repair-plan": showPlan(.download(row.catalog), model: row.catalog)
            case "models-link", "models-qwen-link":
                manager.choose(nil)
                manager.source = "https://huggingface.co/\(row.model)"
                planSheet = .link
            case "models-trash":
                if let repository = manager.cache?.repositories.first(where: { $0.model == row.model }) {
                    removal = .cache(repository)
                }
            case "models-remove":
                if let version = row.installedPrecisions?.first(where: { $0.source == .store }) {
                    confirmRemoval(row, version)
                }
            default: break
            }
        }
        #endif
        .sheet(item: $planSheet) { confirmation($0) }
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

    private var subtitle: String {
        let used = manager.storeBytes.map { "\(ModelStorageText.bytes($0)) used by Resut" }
        let free = (manager.storeSpace ?? manager.cacheSpace).map { "\(ModelStorageText.bytes($0.freeBytes)) free" }
        return [used, free].compactMap { $0 }.joined(separator: " · ")
    }

    private var changesBlocked: Bool {
        studio.client == nil || manager.locksConfiguration || manager.checkingStore ||
            manager.inventoryCheck == .failed || manager.legacyEngine
    }

    private func modelSection(_ row: StoreModel) -> some View {
        let model = row.catalog
        let cached = manager.cache?.repositories.first { $0.model.caseInsensitiveCompare(model.model) == .orderedSame }
        let versions = (row.installedPrecisions ?? []).filter { $0.source == .store && $0.usable }
        return Section {
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline) {
                    Text(model.name).font(.headline)
                    Spacer()
                    if manager.inventoryCheck == .checking || (manager.checkingStore && !row.ready) {
                        Text("Checking…")
                    } else if manager.inventoryCheck == .failed {
                        Text("Check again")
                    } else if !manager.legacyEngine && manager.operation?.model != row.model {
                        availability(row)
                    }
                    if row.totalBytes > 0 || cached != nil || !row.smallerVersions.isEmpty {
                        modelMenu(row, cached: cached)
                    }
                }
                modelInformation(row)
                if !manager.legacyEngine { storage(row) }
            }
            .fixedSize(horizontal: false, vertical: true)
            if case .download(let plan) = manager.operation, plan.catalog == model, let activity = manager.activity {
                HStack {
                    ProgressView(value: manager.progress) { Text(activity) }
                    Button("Cancel") { manager.cancel() }.accessibilityLabel("Cancel Model Change")
                        .disabled(manager.cancellation?.isRequested != false)
                }
            } else if !manager.legacyEngine && (manager.inventoryCheck == .idle || (manager.inventoryCheck == .pending && row.ready)) {
                if row.availability == .incomplete {
                    if let diagnostic = manager.diagnostics[row.id] {
                        if model.information == .qwen, diagnostic.repair == .downloadMissing {
                            // Inspection includes the full license and command already shown in this row.
                            let expanded = Binding(
                                get: { expandedDiagnostics[row.id] ?? false },
                                set: { expandedDiagnostics[row.id] = $0 }
                            )
                            DisclosureRow(isExpanded: expanded, label: Text("Missing files in the shared cache"))
                            if expanded.wrappedValue {
                                Text(diagnostic.message).textSelection(.enabled).font(.callout)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        } else {
                            Text(diagnostic.message).textSelection(.enabled).font(.callout)
                        }
                        switch diagnostic.repair {
                        case .refresh:
                            refreshButton(model)
                        case .moveToTrash:
                            Text("A file doesn’t match this version. Move the model to the Trash, then download it again.")
                            if let cached {
                                Button("Move to Trash…") { removal = .cache(cached) }
                                    .accessibilityLabel("Move \(model.name) to Trash")
                                    .disabled(changesBlocked || studio.generating)
                            } else {
                                refreshButton(model)
                            }
                        case .downloadMissing:
                            if model.requiresLocalSnapshot { publisherInstructions(model) }
                            else { downloadRow(row) }
                        }
                    } else if !manager.refreshing {
                        refreshButton(model)
                    }
                } else if row.fullQuality == nil && row.availability != .unknown {
                    if model.requiresLocalSnapshot { publisherInstructions(model) }
                    else { downloadRow(row) }
                }
                ForEach(versions) { version in
                    HStack {
                        Text(InstalledPrecision.label(version.precision))
                        Spacer()
                        Text("Resut store · \(ModelStorageText.bytes(version.storeBytes))").foregroundStyle(.secondary)
                        Button("Remove…") { confirmRemoval(row, version) }
                        .accessibilityLabel("Remove \(model.name) \(InstalledPrecision.label(version.precision))")
                        .disabled(changesBlocked)
                    }
                }
            }
        }
    }

    private func modelInformation(_ row: StoreModel) -> some View {
        let model = row.catalog
        let live = studio.daemon?.state == .ready ? studio.capabilities?.models.first { $0.id == model.id } : nil
        let info = model.information
        return VStack(alignment: .leading, spacing: 5) {
            let summary = Text(model.highlights).fixedSize(horizontal: false, vertical: true)
            if info == .qwen {
                let hint = "If Qwen gets a direction or pose wrong, try a different seed."
                summary.help(hint).accessibilityLabel("\(model.highlights) \(hint)")
            } else {
                summary
            }
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 3) {
                if let info {
                    let samples = info.representativeTimings
                    if samples.isEmpty {
                        fact("Speed in tests", info.speed())
                    } else {
                        GridRow(alignment: .firstTextBaseline) {
                            Text("Speed in tests").foregroundStyle(.secondary)
                                .accessibilityHidden(true)
                            Grid(alignment: .trailing, horizontalSpacing: 16, verticalSpacing: 2) {
                                ForEach(samples, id: \.self) { sample in
                                    GridRow {
                                        Text(sample.size)
                                        Text(sample.time())
                                    }
                                }
                            }
                            .monospacedDigit()
                            .fixedSize()
                            // GridRow modifiers apply to both cells. Give the grid one
                            // text representation, including the measurements off screen.
                            .accessibilityRepresentation {
                                Text(verbatim: info.speedAccessibilityText())
                            }
                        }
                        .help(info.speed())
                    }
                }
                if let live, let version = studio.preferredVersion(for: live),
                   let preset = SizePreset.largestFitting(live, precision: version.precision) {
                    let variant = live.selectablePrecisions.count > 1 ? " · \(InstalledPrecision.label(version.precision))" : ""
                    fact("On this Mac", "Up to \(preset.name) (\(preset.width) × \(preset.height))\(variant)")
                        .help("Estimated from the running Engine’s memory budget. The Engine checks each request.")
                }
                if let limit = model.promptLimit(reportedTokens: live?.maxPromptTokens) {
                    let hint = info == .qwen
                        ? "Counts retained tokens, including turn delimiters. The Engine adds \(14.formatted()) system tokens and refuses longer prompts."
                        : live?.maxPromptTokens == nil && (info == .klein || info == .zImage)
                        ? "Some characters count more than once. The Engine counts Unicode scalars."
                        : "The token limit includes prompt formatting."
                    fact("Prompt limit", limit)
                        .help(hint)
                        .accessibilityHint(hint)
                }
                if let info {
                    GridRow(alignment: .top) {
                        Text("Image use").foregroundStyle(.secondary)
                        imageUse(info, name: model.name, notice: row.license)
                    }
                }
                if let notice = row.license, info != .qwen {
                    fact("Model terms", notice)
                }
            }
            .font(.callout)
        }
    }

    @ViewBuilder
    private func imageUse(_ info: ModelInformation, name: String, notice: String? = nil) -> some View {
        let link = Link(info.licenseTitle, destination: info.licenseURL)
            .accessibilityLabel("\(name) license, \(info.licenseTitle)")
        if info == .flux3 || info == .qwen {
            let hint = info == .qwen
                ? notice ?? "Review the agreement before using this model."
                : "Count gross annualized revenue, including affiliates. Read the license for all conditions."
            let summary = Text(info.imageUse).help(hint).accessibilityHint(hint)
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

    private func fact(_ label: String, _ value: String) -> some View {
        GridRow(alignment: .firstTextBaseline) {
            Text(label).foregroundStyle(.secondary)
            Text(value).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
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
        case .missing: Text("Not downloaded")
        case .unknown: Text("Refresh to check")
        }
    }

    @ViewBuilder
    private func storage(_ row: StoreModel) -> some View {
        let cache = row.fullQuality?.source == .cache
        let originals = row.originalBytes ?? 0
        let partial = row.partialBytes ?? 0
        VStack(alignment: .leading, spacing: 2) {
            if cache {
                Text("Shared Hugging Face cache" + (row.cacheBytes.map { " · \(ModelStorageText.bytes($0))" } ?? ""))
            }
            if row.storeBytes > 0 { Text("Resut store · \(ModelStorageText.bytes(row.storeBytes)) total") }
            if originals > 0 { Text("Includes \(ModelStorageText.bytes(originals)) of originals") }
            if partial > 0 { Text("Partial download in Resut · \(ModelStorageText.bytes(partial))") }
        }
        .font(.caption).foregroundStyle(.secondary)
    }

    private func refreshButton(_ model: CatalogModel) -> some View {
        Button("Refresh") { Task { await manager.refresh(using: studio) } }
            .accessibilityLabel("Refresh \(model.name)")
            .disabled(changesBlocked || manager.refreshing)
    }

    private func downloadRow(_ row: StoreModel) -> some View {
        let model = row.catalog
        let incomplete = row.availability == .incomplete
        let resume = (row.partialBytes ?? 0) > 0 || manager.resumePlan?.catalog == model
        return HStack {
            if row.ready { Text("Full quality unavailable") }
            if !incomplete && !resume, let bytes = model.snapshotBytes {
                Text("Full download · \(ModelStorageText.bytes(bytes))").foregroundStyle(.secondary)
            }
            Spacer()
            Button(incomplete ? "Download Missing Files…" : resume ? "Resume…" : "Download…") { showPlan(.download(model), model: model) }
                .accessibilityLabel(incomplete ? "Download missing files for \(model.name)" : resume ? "Resume \(model.name)" : "Download \(model.name)")
                .disabled(changesBlocked)
        }
    }

    private func publisherInstructions(_ model: CatalogModel) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            if model.information == .qwen, let bytes = model.snapshotBytes {
                Text("If the terms allow your use, run this command in Terminal with the Hugging Face CLI. The required files total \(ModelStorageText.bytes(bytes)).")
                if let command = model.localDownloadCommand {
                    Text(command).font(.caption.monospaced()).textSelection(.enabled)
                    Button("Copy Command") { studio.copy(command) }
                        .accessibilityHint("Copies the Qwen-Image-2.1 download command for Terminal.")
                }
            } else if model.isFlux3, let page = model.modelPage {
                Link("1. Accept the terms on the Hugging Face model page.", destination: page)
                HStack {
                    Text("2. Run the Hugging Face command in Terminal to download the files.")
                    if let command = model.localDownloadCommand {
                        Button("Copy Command") { studio.copy(command) }
                            .help(command)
                            .accessibilityHint("Copies the FLUX 3 download command for Terminal.")
                    }
                }
            } else {
                Text("Supply the authorized snapshot for this revision in the shared Hugging Face cache.")
            }
            Text("Resut finds the model automatically.").foregroundStyle(.secondary)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func confirmRemoval(_ row: StoreModel, _ version: InstalledPrecision) {
        removal = .store(row, .precision(version.precision), InstalledPrecision.label(version.precision),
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
        .menuStyle(.borderlessButton)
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
        if let first = stored.smallerVersions.first {
            Button("Create smaller version…") {
                showPlan(.smaller(stored), model: stored.catalog, precision: first)
            }
            if stored.totalBytes > 0 || cached != nil { Divider() }
        }
        Group {
            if let size = stored.originalBytes, size > 0 {
                Button("Remove Originals…") {
                    removal = .store(stored, .originals, "originals", size,
                                     "Creating another version may require the originals again.", restart: needsRestart)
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

    private func showPlan(_ sheet: PlanSheet, model: CatalogModel, precision: String = "bf16") {
        manager.choose(model, precision: precision)
        planSheet = sheet
        Task { await manager.prepare(using: studio) }
    }

    private func confirmation(_ item: PlanSheet) -> some View {
        @Bindable var manager = manager
        return VStack(alignment: .leading, spacing: 14) {
            Text(item.title).font(.headline)
            if item.isLink {
                HStack {
                    TextField("Hugging Face link or owner/name", text: $manager.source)
                        .accessibilityLabel("Hugging Face link or owner/name")
                        .disabled(manager.planning)
                    Button("Check Link") { Task { await manager.prepare(using: studio) } }
                        .disabled(changesBlocked || manager.source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            if case .smaller(let row) = item {
                Picker("Version", selection: Binding(get: { manager.precision }, set: { precision in
                    manager.choose(row.catalog, precision: precision)
                    Task { await manager.prepare(using: studio) }
                })) {
                    ForEach(row.smallerVersions, id: \.self) { Text(InstalledPrecision.label($0)).tag($0) }
                }
                .pickerStyle(.segmented)
                .disabled(manager.planning)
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
                    ProgressView(value: manager.planProgress) { Text("Checking files…") }
                    Button("Cancel Check") { manager.cancelPlanCheck() }
                }
            }
            if let plan = manager.plan {
                if let issue = manager.blockingDiagnostic(for: plan) {
                    Text(issue.message)
                    Text("Close this sheet and follow the steps in Models.")
                } else if plan.alreadyReady(in: manager.inventory ?? []) {
                    Text("\(plan.catalog.name) is ready.")
                } else if plan.localOnly {
                    if plan.catalog.requiresLocalSnapshot {
                        if plan.catalog.information == .qwen {
                            Text(plan.catalog.name).font(.headline)
                            imageUse(.qwen, name: plan.catalog.name)
                        }
                        publisherInstructions(plan.catalog)
                    } else { Text("This Engine can’t download the requested model.") }
                } else {
                    planSummary(plan, showModel: item.isLink)
                }
            }
            HStack {
                Spacer()
                Button("Close") { manager.cancelPlanCheck(); planSheet = nil }
                    .keyboardShortcut(.cancelAction)
                if let plan = manager.plan, manager.blockingDiagnostic(for: plan) == nil,
                   !plan.localOnly, !plan.alreadyReady(in: manager.inventory ?? []) {
                    let restart = needsRestart && plan.createsSmallerVersion
                    Button(plan.createsSmallerVersion ? (plan.transferBytes > 0 ? "Download and Create" : "Create") :
                            plan.transferBytes > 0 ? "Download" : "Finish Download") {
                        planSheet = nil
                        manager.begin(.download(plan), using: studio, consent: restart)
                    }
                    .keyboardShortcut(.defaultAction)
                    .disabled(changesBlocked || !plan.hasSpace || (restart && blocksRestart && plan.transferBytes == 0))
                }
            }
        }
        .padding(22)
        .frame(width: 510)
    }

    private func planSummary(_ plan: ModelDownloadPlan, showModel: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if showModel { LabeledContent("Model", value: plan.catalog.name) }
            if plan.createsSmallerVersion {
                let version = InstalledPrecision.label(manager.precision)
                Text("The \(version) version uses less memory but may reduce image quality.")
                LabeledContent("Version size", value: ModelStorageText.bytes(plan.conversionBytesNeeded))
            } else {
                Text("The files go into the shared Hugging Face cache.")
            }
            if !plan.createsSmallerVersion || plan.transferBytes > 0 {
                LabeledContent("License", value: plan.licenseLabel)
                LabeledContent("Download", value: ModelStorageText.bytes(plan.transferBytes))
                if plan.cacheBytes > 0 { LabeledContent("From cache", value: ModelStorageText.bytes(plan.cacheBytes)) }
                if plan.stagedBytes > 0 { LabeledContent("Already downloaded", value: ModelStorageText.bytes(plan.stagedBytes)) }
                if let page = plan.catalog.modelPage {
                    Link("Review terms on Hugging Face", destination: page)
                        .help("Revision \(plan.revision)")
                        .accessibilityHint("Revision \(plan.revision)")
                }
            }
            if plan.requiredFreeBytes != plan.conversionBytesNeeded || !plan.createsSmallerVersion {
                LabeledContent("Space needed", value: ModelStorageText.bytes(plan.requiredFreeBytes))
            }
            LabeledContent("Free space", value: ModelStorageText.bytes(plan.freeBytes))
            if !plan.hasSpace { Text("Free more space and check again.").foregroundStyle(.orange) }
            if needsRestart && plan.createsSmallerVersion {
                Text(blocksRestart && plan.transferBytes == 0 ? "Wait for the Engine to finish before continuing." :
                     "Studio will stop the Engine when it’s idle and restart it after creating the smaller version.")
                    .foregroundStyle(.secondary)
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
