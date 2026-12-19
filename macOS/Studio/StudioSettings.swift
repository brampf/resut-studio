import AppKit
import ResutStudioCore
import SwiftUI

struct StudioSettings: View {
    private enum Pane: Hashable { case engine, storage }
    @Bindable var studio: StudioModel
    @State private var pane = Pane.engine
    @State private var paneHeights: [Pane: CGFloat] = [:]
    @State private var advanced = false
    @State private var editing: EngineConfiguration.Override?
    @State private var draft = ""
    @State private var error: String?
    @State private var applying = false
    @State private var clearHistory = false
    @State private var confirmStop = false

    var body: some View {
        TabView(selection: $pane) {
            sizedPane(.engine) { engine }
                .tabItem { Label("Engine", systemImage: "gearshape") }.tag(Pane.engine)
            sizedPane(.storage) { storage }
                .tabItem { Label("Storage", systemImage: "internaldrive") }.tag(Pane.storage)
        }
        .frame(width: 540, height: paneHeights[pane] ?? 270)
        .fixedSize(horizontal: false, vertical: true)
        .disabled(applying)
        .onAppear {
            #if DEBUG
            if studio.reviewScene == "settings-storage" { pane = .storage }
            #endif
        }
        .alert("Clear the history?", isPresented: $clearHistory) {
            Button("Cancel", role: .cancel) {}
            Button("Clear History", role: .destructive) { studio.clearHistory() }
        } message: {
            Text("Prompts and previews will be removed. Images you saved stay where they are.")
        }
        .confirmationDialog("Stop the Engine?", isPresented: $confirmStop, titleVisibility: .visible) {
            Button("Stop Engine", role: .destructive) { Task { await studio.stop() } }
        } message: {
            Text("The Engine will finish running and waiting images before it stops.")
        }
        .sheet(isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } })) {
            if let editing { editOverride(editing) }
        }
    }

    private func sizedPane<Content: View>(_ pane: Pane, @ViewBuilder content: () -> Content) -> some View {
        content()
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self, of: { ceil($0.size.height) }) { height in
                paneHeights[pane] = height
            }
    }

    private var engine: some View {
        VStack(spacing: 12) {
            GroupBox {
                VStack(alignment: .leading, spacing: 6) {
                    LabeledContent("Status") {
                        HStack {
                            Text(engineStatus).foregroundStyle(.secondary)
                            if let current = studio.daemon {
                                if current.state == .stopped {
                                    Button("Start") { Task { await studio.start() } }
                                        .disabled(studio.busy)
                                } else if current.state == .ready {
                                    Button("Stop") {
                                        if current.hasWork { confirmStop = true }
                                        else { Task { await studio.requestStop() } }
                                    }
                                    .disabled(studio.busy)
                                }
                            }
                        }
                    }
                    Text("Starts when you create an image and stays on after you quit Studio.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            GroupBox("Connected Engine") {
                VStack(alignment: .leading, spacing: 8) {
                    if let identity = studio.identity {
                        LabeledContent("Version", value: identity.engineVersion)
                        LabeledContent("Build", value: identity.variant.capitalized)
                            .help(identity.displayName)
                    }
                    let path = studio.configuration.cliPath
                    locationRow("Location", path: path, display: path.isEmpty ? "No Engine selected" : path) {
                        Button("Change…") { Task { await studio.chooseEngine() } }
                            .accessibilityLabel("Change Engine Location")
                    }
                    if let issue = studio.selectionError ?? studio.error {
                        Text(issue).foregroundStyle(.secondary).help(studio.issueDetail ?? issue)
                    }
                }
            }
            GroupBox {
                DisclosureGroup("Advanced", isExpanded: $advanced) {
                    VStack(alignment: .leading, spacing: 8) {
                        setting(.dataRoot)
                        setting(.runtimeRoot)
                        setting(.memoryBudget)
                        Text("Restart the Engine after changing these options.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .padding(.top, 8)
                }
            }
        }
    }

    private var storage: some View {
        let store = studio.configuration.modelStoreVolumeLocation
        let cache = studio.configuration.huggingFaceCache
        return VStack(spacing: 12) {
            GroupBox {
                VStack(alignment: .leading, spacing: 8) {
                    setting(.modelStore, location: store,
                            standard: EngineConfiguration().modelStoreVolumeLocation,
                            size: studio.models.installed.map { _ in ModelStorageText.bytes(studio.models.storeBytes) })
                    Divider()
                    setting(.huggingFaceCache, location: cache,
                            standard: HuggingFaceCache.root(environment: [:]),
                            size: studio.models.cache.map { ModelStorageText.bytes($0.bytes) })
                    Text("Other apps may use the Hugging Face cache. Studio and the Engine use the same folder.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            GroupBox("History") {
                VStack(alignment: .leading, spacing: 6) {
                    LabeledContent("Saved prompts and previews") {
                        Text(studio.history.count.formatted()).foregroundStyle(.secondary)
                        Button("Clear…", role: .destructive) { clearHistory = true }
                            .accessibilityLabel("Clear History")
                            .disabled(studio.history.isEmpty)
                    }
                    if let error = studio.historyError { Text(error).foregroundStyle(.secondary) }
                }
            }
        }
        .task(id: studio.configuration) { await studio.models.refresh(using: studio) }
    }

    private var engineStatus: String {
        if studio.connecting { return "Checking…" }
        if studio.selectionError != nil { return "Needs attention" }
        switch studio.daemon?.state {
        case .ready: return "On"
        case .stopped: return "Off"
        case .starting: return "Starting…"
        case .draining, .stopping: return "Stopping…"
        case nil: return "Not connected"
        }
    }

    private var locked: Bool { studio.busy || studio.models.locksConfiguration }

    private func setting(_ setting: EngineConfiguration.Override, location: URL? = nil,
                         standard: URL? = nil, size: String? = nil) -> some View {
        let value = studio.configuration.overrides[setting.rawValue, default: ""]
        let path = location?.path ?? value
        let isStandard = standard != nil && location?.standardizedFileURL == standard?.standardizedFileURL
        let display = isStandard ? "Standard location" : path.isEmpty ? "Engine default" : path
        return locationRow(title(setting), path: path, display: display, size: size) {
            Button("Change…") {
                draft = value
                error = nil
                editing = setting
            }
            .accessibilityLabel("Change \(title(setting))")
            .help(setting.rawValue)
        }
    }

    private func locationRow<Action: View>(_ title: String, path: String, display: String, size: String? = nil,
                                           @ViewBuilder action: () -> Action) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                Text(display)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(path)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let size { Text(size).foregroundStyle(.secondary).fixedSize() }
            action().fixedSize().disabled(locked)
        }
    }

    private func editOverride(_ setting: EngineConfiguration.Override) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title(setting)).font(.headline)
            HStack {
                TextField(title(setting), text: $draft, prompt: Text(setting == .huggingFaceCache ? "Standard cache folder" : "Engine default"))
                    .accessibilityLabel(title(setting))
                    .help(setting.rawValue)
                if setting != .memoryBudget {
                    Button("Choose Folder…") { Task { await chooseFolder() } }
                }
            }
            if let error { Text(error).foregroundStyle(.secondary) }
            HStack {
                Spacer()
                Button("Cancel") { editing = nil }.keyboardShortcut(.cancelAction)
                Button("Apply") { Task { await apply(setting) } }
                    .keyboardShortcut(.defaultAction)
                    .disabled(locked)
            }
        }
        .padding(22)
        .frame(width: 440)
        .onChange(of: draft) { _, _ in error = nil }
    }

    private func apply(_ setting: EngineConfiguration.Override) async {
        guard !locked else { return }
        applying = true
        defer { applying = false }
        var updated = studio.configuration
        updated.overrides[setting.rawValue] = draft
        do {
            try await studio.apply(updated)
            editing = nil
        } catch {
            if case EngineFailure.input = error, setting != .memoryBudget {
                self.error = "Enter an absolute folder path."
            } else {
                self.error = error.localizedDescription
            }
        }
    }

    private func chooseFolder() async {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.prompt = "Choose Folder"
        if await panel.begin() == .OK, let url = panel.url { draft = url.path }
    }

    private func title(_ setting: EngineConfiguration.Override) -> String {
        switch setting {
        case .modelStore: "Model store"
        case .huggingFaceCache: "Hugging Face cache"
        case .dataRoot: "Engine data folder"
        case .runtimeRoot: "Engine runtime folder"
        case .memoryBudget: "Memory limit in bytes"
        }
    }
}
