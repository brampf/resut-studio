import AppKit
import ResutStudioCore
import SwiftUI
import UniformTypeIdentifiers

struct StudioWindow: View {
    @Bindable var studio: StudioModel
    @Environment(\.openSettings) private var openSettings
    @State private var columns: NavigationSplitViewVisibility = .all
    @State private var details = false
    @State private var returnToPanel = false
    @State private var compact = false

    var body: some View {
        NavigationSplitView(columnVisibility: $columns) {
            HistorySidebar(studio: studio)
                .navigationSplitViewColumnWidth(min: 200, ideal: 248, max: 300)
        } detail: {
            NavigationStack {
                StudioDetail(studio: studio, compact: compact)
                    .inspector(isPresented: $details) {
                        StudioInspector(studio: studio)
                            .accessibilityElement(children: .contain)
                            .accessibilityIdentifier("StudioInspector")
                            .inspectorColumnWidth(min: 245, ideal: studio.reviewSmallWindow ? 245 : 270, max: 340)
                    }
                    .navigationTitle(title)
                    .navigationSubtitle(subtitle)
                    .toolbar { toolbar }
            }
        }
        .onGeometryChange(for: Bool.self, of: { $0.size.width <= 810 }) { compact in
            self.compact = compact
            if compact { columns = .detailOnly }
        }
        .onAppear { if studio.reviewSmallWindow { compact = true; columns = .detailOnly } }
        .onChange(of: studio.daemon?.state) { _, state in
            if state == .ready, studio.historyImageState == .engineStopped {
                studio.loadHistoryImage()
            }
        }
        #if DEBUG
        .onChange(of: studio.jobID) { _, id in
            if id != nil, studio.reviewScene == "job-in-history", let previous = studio.history.first {
                studio.selectHistory(previous.id)
            }
        }
        #endif
        .task(id: studio.promptRequest) { [request = studio.promptRequest] in
            await studio.promptCounter.update(request)
        }
        .onChange(of: studio.promptCounter.display?.exceeded) { before, after in
            if let after, before != nil || after, let count = studio.promptCounter.display {
                AccessibilityNotification.Announcement(count.caption()).post()
            }
        }
        .focusedSceneValue(\.studioDetails, $details)
        .alert("Clear the history?", isPresented: $studio.confirmClearHistory) {
            Button("Cancel", role: .cancel) {}
            Button("Clear History", role: .destructive) { studio.clearHistory() }
        } message: {
            Text("Prompts and previews will be removed. Images you saved stay where they are.")
        }
        .onChange(of: studio.confirmStop) { _, asking in
            if asking && studio.panelOpen {
                returnToPanel = true
                studio.panelOpen = false
            } else if !asking && returnToPanel {
                returnToPanel = false
                studio.panelOpen = true
            }
        }
        .confirmationDialog("Stop the Engine?", isPresented: $studio.confirmStop, titleVisibility: .visible) {
            Button("Stop Engine", role: .destructive) { Task { await studio.stop() } }
        } message: {
            Text(studio.creationStatus.stopMessage)
        }
        .task {
            await studio.connect()
            #if DEBUG
            switch studio.reviewScene {
            case "models-legacy-main": break
            case "memory-list", "memory-page": studio.panelOpen = true
            case let scene? where scene.hasPrefix("models") || scene.hasPrefix("panel"): studio.panelOpen = true
            case let scene? where scene.hasPrefix("settings"): openSettings()
            default: break
            }
            await studio.populateReviewScene()
            if ["qwen-details", "flux-details"].contains(studio.reviewScene) {
                studio.showTechnicalDetails = true
                details = true
            }
            if ["history-preview", "history-reduced", "qwen-history", "qwen-turbo-result", "use-settings"].contains(studio.reviewScene) { details = true }
            #endif
            await studio.monitorEngine()
        }
    }

    private var title: String {
        guard studio.showingCreation || studio.image != nil || studio.selectedHistory != nil else { return "New Image" }
        let line = studio.displayedPrompt.split(whereSeparator: \.isNewline).first ?? ""
        return line.isEmpty ? "New Image" : String(line.prefix(90))
    }

    private var subtitle: String {
        if studio.needsEngine { return "No Engine connected" }
        if studio.selectionError != nil { return "Check the Engine connection" }
        if studio.client == nil { return "Checking Engine…" }
        if studio.showingCreation { return studio.cancelling ? "Cancelling…" : "Creating image" }
        if studio.creationCancelled { return "Creation cancelled" }
        if studio.daemon?.maintenanceLocked == true { return "Engine maintenance" }
        if let status = studio.daemon, let identity = studio.identity, status.isDifferentBuild(from: identity) {
            return "A different Engine build is running"
        }
        if studio.daemon?.hasWork == true && !studio.generating { return "The Engine is working on another image" }
        if let entry = studio.selectedHistory {
            return "\(entry.modelName) · \(entry.width) × \(entry.height)"
        }
        if let result = studio.effective {
            let model = CatalogModel.displayName(of: result.model)
            return "\(model) · \(result.width) × \(result.height)"
        }
        return ""
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem {
            EnginePanel(studio: studio, compact: compact)
        }
        ToolbarSpacer(.fixed)
        ToolbarItem {
            Button("New Image", systemImage: "square.and.pencil") { studio.newImage() }
                .help("New Image")
        }
        ToolbarSpacer(.fixed)
        ToolbarItemGroup {
            StudioShareLink(studio: studio)
            Button("Save PNG", systemImage: "arrow.down.to.line") { Task { await studio.save() } }
                .help("Save PNG")
                .disabled(!studio.canExport)
        }
        ToolbarSpacer(.fixed)
        ToolbarItem {
            Button("Details", systemImage: "info.circle") { details.toggle() }
                .help(details ? "Hide Details" : "Show Details")
                .accessibilityValue(details ? "Shown" : "Hidden")
        }
    }
}

/// The split view probes the detail at zero width. Only the allocated viewport
/// should determine how tall the canvas and its wrapping prompt bar can be.
struct StudioDetail: View {
    let studio: StudioModel
    let compact: Bool

    var body: some View {
        GeometryReader { viewport in
            StudioCanvas(studio: studio, compact: compact)
                .safeAreaBar(edge: .bottom, spacing: 0) {
                    if studio.historyRestoreNotice != nil ||
                       !studio.needsEngine && (!studio.needsModel || studio.generating || studio.backgroundFailure ||
                                               studio.selectedHistory != nil || studio.image != nil) {
                        // Use the bar's natural height at the actual width. Reserve room
                        // for the canvas even if a diagnostic spans many lines.
                        ScrollView { PromptBar(studio: studio) }
                            .scrollBounceBehavior(.basedOnSize)
                            .frame(maxHeight: viewport.size.height * 0.6)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
        }
    }
}

extension Image {
    /// AppKit can use a menu button's native image description as its AX label.
    init(menuSymbol symbol: String, title: String) {
        if let image = NSImage(systemSymbolName: symbol, accessibilityDescription: title) {
            self.init(nsImage: image)
        } else {
            self.init(systemName: symbol)
        }
    }
}

private struct DetailsFocusKey: FocusedValueKey {
    typealias Value = Binding<Bool>
}

extension FocusedValues {
    fileprivate var studioDetails: Binding<Bool>? {
        get { self[DetailsFocusKey.self] }
        set { self[DetailsFocusKey.self] = newValue }
    }
}

struct StudioCommands: Commands {
    var studio: StudioModel
    @Environment(\.openWindow) private var openWindow
    @FocusedValue(\.studioDetails) private var details

    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button("About Resut Studio") {
                NSApp.orderFrontStandardAboutPanel(options: [.version: studioBuild(Bundle.main.infoDictionary ?? [:])])
            }
        }
        CommandGroup(replacing: .newItem) {
            Button("New Image") { openWindow(id: "studio"); studio.newImage() }
                .keyboardShortcut("n")
            Button("Create") {
                guard (NSApp.keyWindow?.firstResponder as? NSTextView)?.hasMarkedText() != true else { return }
                Task { await studio.generate() }
            }
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(!studio.canCreate)
            Button("Cancel Creation") { Task { await studio.cancel() } }
                .keyboardShortcut(".", modifiers: .command)
                .disabled(!studio.canCancel)
            Divider()
            Button("Save PNG…") { Task { await studio.save() } }
                .keyboardShortcut("s")
                .disabled(!studio.canExport)
            Button("Copy Image") { Task { await studio.copyImage() } }
                .disabled(!studio.canExport)
            StudioShareLink(studio: studio)
        }
        CommandMenu("History") {
            Button("Clear History…") { studio.confirmClearHistory = true }
                .disabled(studio.history.isEmpty)
        }
        CommandMenu("Image") {
            Button("Image Size…") { showPromptControls(.size) }
                .disabled(studio.selectedModel == nil)
            Button("More Options…") { showPromptControls(.options) }
                .disabled(studio.needsEngine || studio.needsModel)
            Button("Use These Settings") { studio.useDisplayedSettings() }
                .disabled(!studio.hasImageDetails)
        }
        CommandMenu("Model") {
            ModelChoices(studio: studio)
            Divider()
            Button("Manage Models…") { showPanel() }
            Menu("Model Details") {
                ForEach(studio.models.catalog) { model in
                    Button(model.name) {
                        studio.panelModelID = model.id
                        showPanel()
                    }
                }
            }
            Button("Add from Link…") {
                openWindow(id: "studio")
                studio.addFromLink()
            }
            .disabled(studio.client == nil || studio.models.inventory == nil || studio.models.legacyEngine ||
                      studio.models.inventoryCheck != .idle || studio.models.locksConfiguration || studio.addingModel)
            if studio.models.operation?.isDownload == true {
                Button("Cancel Model Change") { studio.models.cancel() }
                    .disabled(studio.models.cancellation?.isRequested != false)
            }
        }
        CommandMenu("Engine") {
            Button("Start Engine") { Task { await studio.start() } }
                .disabled(studio.daemon?.state != .stopped || studio.busy)
            Button("Stop Engine") { Task { await studio.requestStop() } }
                .disabled(!studio.canRequestStop)
            Button("Refresh Engine Status") { Task { await studio.connect() } }
                .disabled(studio.busy)
            Button("Engine and Models") { showPanel() }
        }
        CommandGroup(after: .sidebar) {
            Button("Details") { details?.wrappedValue.toggle() }
                .disabled(details == nil)
            Button("Refresh Models") {
                studio.models.choose(nil)
                Task { await studio.models.refresh(using: studio) }
            }
                .keyboardShortcut("r")
                .disabled(!studio.panelOpen || studio.models.locksConfiguration || studio.models.checkingStore || studio.client == nil)
        }
        CommandGroup(after: .windowArrangement) {
            Button("Models") { showPanel() }
                .keyboardShortcut("m", modifiers: [.command, .shift])
        }
    }

    private func showPanel() {
        openWindow(id: "studio")
        studio.panelOpen = true
    }

    private func showPromptControls(_ controls: StudioModel.PromptControls) {
        openWindow(id: "studio")
        studio.promptControls = controls
    }
}

struct StudioShareLink: View {
    let studio: StudioModel

    var body: some View {
        if let output = studio.output, studio.canExport {
            ShareLink(item: SharedPNG(output: output, prompt: studio.outputPrompt),
                      preview: SharePreview("Generated Image")) {
                Label("Share", systemImage: "square.and.arrow.up")
            }
            .help("Share Image")
        } else {
            Button("Share", systemImage: "square.and.arrow.up") {}
                .disabled(true)
        }
    }
}

private struct SharedPNG: Transferable {
    let output: VerifiedImage
    let prompt: String

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .png) { item in
            SentTransferredFile(try item.output.sharingFile(prompt: item.prompt))
        }
    }
}
