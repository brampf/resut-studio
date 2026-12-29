import AppKit
import ResutStudioCore
import SwiftUI
import UniformTypeIdentifiers

struct StudioWindow: View {
    @Bindable var studio: StudioModel
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings
    @State private var columns: NavigationSplitViewVisibility = .all
    @State private var details = false
    @State private var compact = false

    var body: some View {
        NavigationSplitView(columnVisibility: $columns) {
            HistorySidebar(studio: studio)
                .navigationSplitViewColumnWidth(min: 200, ideal: 248, max: 300)
        } detail: {
            StudioDetail(studio: studio, compact: compact)
                .navigationTitle(title)
                .navigationSubtitle(subtitle)
                .toolbar { toolbar }
        }
        .inspector(isPresented: $details) {
            StudioInspector(studio: studio)
                .inspectorColumnWidth(min: 245, ideal: 270, max: 340)
        }
        .onGeometryChange(for: Bool.self, of: { $0.size.width <= 810 }) { compact in
            self.compact = compact
            if compact { columns = .detailOnly }
        }
        .onAppear { if studio.reviewSmallWindow { compact = true; columns = .detailOnly } }
        .onChange(of: studio.daemon?.state) { _, state in
            if state == .ready, studio.historyImageState == .engineStopped, !studio.openingHistory,
               let id = studio.imageSelection.historyID {
                Task { await studio.selectHistory(id, action: .reloadImage) }
            }
        }
        .focusedSceneValue(\.studioDetails, $details)
        .alert("Clear the history?", isPresented: $studio.confirmClearHistory) {
            Button("Cancel", role: .cancel) {}
            Button("Clear History", role: .destructive) { studio.clearHistory() }
        } message: {
            Text("Prompts and previews will be removed. Images you saved stay where they are.")
        }
        .confirmationDialog("Stop the Engine?", isPresented: $studio.confirmStop, titleVisibility: .visible) {
            Button("Stop Engine", role: .destructive) { Task { await studio.stop() } }
        } message: {
            Text("The Engine will finish running and queued jobs before it stops.")
        }
        .task {
            await studio.connect()
            #if DEBUG
            switch studio.reviewScene {
            case "models-checking", "models-legacy-main": break
            case let scene? where scene.hasPrefix("models"): openWindow(id: "models")
            case "settings", "settings-storage": openSettings()
            default: break
            }
            await studio.populateReviewScene()
            if ["history-reduced", "qwen-history", "qwen-turbo-result"].contains(studio.reviewScene) { details = true }
            #endif
            await studio.monitorEngine()
        }
    }

    private var title: String {
        guard !studio.showingCreation, studio.image != nil || studio.selectedHistory != nil else { return "New Image" }
        let line = studio.displayedPrompt.split(whereSeparator: \.isNewline).first ?? ""
        return line.isEmpty ? "New Image" : String(line.prefix(90))
    }

    private var subtitle: String {
        if studio.needsEngine { return "No Engine connected" }
        if studio.connecting { return "Checking Engine…" }
        if studio.selectionError != nil { return "Engine needs attention" }
        if studio.client == nil { return "Checking Engine…" }
        if studio.models.inventoryCheck == .checking { return "Checking your models…" }
        switch studio.initialModelCheck {
        case .pending: return ""
        case .checking: return "Checking your models…"
        case .failed: return "Model check needed"
        case .idle: break
        }
        if studio.cancelling { return "Cancelling…" }
        if studio.generating, studio.imageSelection.historyID == nil { return "Creating image" }
        if studio.generating { return "Creating another image" }
        if studio.openingHistory { return "Opening image…" }
        if studio.creationCancelled { return "Creation cancelled" }
        if studio.daemon?.maintenanceLocked == true { return "Engine maintenance" }
        if let status = studio.daemon, let identity = studio.identity, status.isDifferentBuild(from: identity) {
            return "A different Engine build is running"
        }
        if studio.daemon?.hasWork == true && !studio.generating { return "The Engine is working on another image" }
        if let result = studio.effective {
            let model = CatalogModel.displayName(of: result.model)
            return "\(model) · \(result.width) × \(result.height)"
        }
        if studio.needsModel { return "No models ready" }
        if studio.daemon?.state == .starting { return "Starting the Engine…" }
        return "Ready"
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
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
                    if !studio.needsEngine && (!studio.needsModel || studio.generating || studio.selectedHistory != nil || studio.image != nil) {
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
    @Entry var modelsWindow: Bool?

    fileprivate var studioDetails: Binding<Bool>? {
        get { self[DetailsFocusKey.self] }
        set { self[DetailsFocusKey.self] = newValue }
    }
}

struct StudioCommands: Commands {
    var studio: StudioModel
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings
    @FocusedValue(\.studioDetails) private var details
    @FocusedValue(\.modelsWindow) private var modelsWindow

    var body: some Commands {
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
                .disabled(studio.result == nil && studio.selectedHistory == nil)
        }
        CommandMenu("Model") {
            ModelChoices(studio: studio)
            Button("Manage Models…") { openWindow(id: "models") }
        }
        CommandMenu("Engine") {
            Button("Start Engine") { Task { await studio.start() } }
                .disabled(studio.daemon?.state != .stopped || studio.busy)
            Button("Stop Engine") { Task { await studio.requestStop() } }
                .disabled(studio.daemon == nil || studio.daemon?.state == .stopped || studio.busy)
            Button("Refresh Engine Status") { Task { await studio.connect() } }
                .disabled(studio.busy)
            Button("Engine Settings…") { openSettings() }
        }
        CommandGroup(after: .sidebar) {
            Button("Details") { details?.wrappedValue.toggle() }
                .disabled(details == nil)
            Button("Refresh Models") { Task { await studio.models.refresh(using: studio) } }
                .keyboardShortcut("r")
                .disabled(modelsWindow != true || studio.models.locksConfiguration || studio.models.checkingStore || studio.client == nil)
        }
        CommandGroup(after: .windowArrangement) {
            Button("Models") { openWindow(id: "models") }
                .keyboardShortcut("m", modifiers: [.command, .shift])
        }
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
