import AppKit
import ResutStudioCore
import SwiftUI

struct StudioSettings: View {
    private enum Pane: Hashable { case engine, storage }
    @Bindable var studio: StudioModel
    @State private var pane = Pane.engine
    @State private var advanced = false
    @State private var editing: EngineConfiguration.Override?
    @State private var draft = ""
    @State private var error: String?
    @State private var applying = false
    @State private var clearHistory = false
    @State private var confirmStop = false

    var body: some View {
        TabView(selection: $pane) {
            engine.tabItem { Label("Engine", systemImage: "gearshape") }.tag(Pane.engine)
            storage.tabItem { Label("Storage", systemImage: "internaldrive") }.tag(Pane.storage)
        }
        .frame(width: 540, height: 390)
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

    private var engine: some View {
        Form {
            Section {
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
            Section("Connected Engine") {
                if let identity = studio.identity {
                    LabeledContent("Version", value: identity.engineVersion)
                    LabeledContent("Build", value: identity.variant.capitalized)
                        .help(identity.displayName)
                }
                LabeledContent("Location") {
                    Text(studio.configuration.cliPath.isEmpty ? "No Engine selected" : studio.configuration.cliPath)
                        .lineLimit(1).truncationMode(.middle)
                        .foregroundStyle(.secondary)
                        .help(studio.configuration.cliPath)
                    Button("Change…") { Task { await studio.chooseEngine() } }
                        .accessibilityLabel("Change Engine Location")
                        .disabled(locked)
                }
                if let issue = studio.selectionError ?? studio.error {
                    Text(issue).foregroundStyle(.secondary)
                        .help(studio.issueDetail ?? issue)
                }
            }
            Section {
                DisclosureGroup("Advanced", isExpanded: $advanced) {
                    setting(.dataRoot)
                    setting(.runtimeRoot)
                    setting(.memoryBudget)
                    Text("Restart the Engine after changing these options.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
    }

    private var storage: some View {
        Form {
            Section {
                setting(.modelStore, location: studio.configuration.modelStoreVolumeLocation.path,
                        size: studio.models.installed.map { _ in ModelStorageText.bytes(studio.models.storeBytes) })
                setting(.huggingFaceCache, location: studio.configuration.huggingFaceCache.path,
                        size: studio.models.cache.map { ModelStorageText.bytes($0.bytes) })
                Text("Other apps may use the Hugging Face cache. Studio and the Engine use the same folder.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("History") {
                LabeledContent("Saved prompts and previews") {
                    Text(studio.history.count.formatted()).foregroundStyle(.secondary)
                    Button("Clear…", role: .destructive) { clearHistory = true }
                        .accessibilityLabel("Clear History")
                        .disabled(studio.history.isEmpty)
                }
                if let error = studio.historyError { Text(error).foregroundStyle(.secondary) }
            }
        }
        .formStyle(.grouped)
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

    private func setting(_ setting: EngineConfiguration.Override, location: String? = nil, size: String? = nil) -> some View {
        let path = studio.configuration.overrides[setting.rawValue]
        let value = location ?? (path?.isEmpty == false ? path : nil)
        return LabeledContent(title(setting)) {
            VStack(alignment: .trailing, spacing: 3) {
                if let size { Text(size).foregroundStyle(.secondary) }
                Text(value ?? "Engine default").lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary)
                    .help(value ?? setting.rawValue)
            }
            Button("Change…") {
                draft = path ?? ""
                error = nil
                editing = setting
            }
            .accessibilityLabel("Change \(title(setting))")
            .help(setting.rawValue)
            .disabled(locked)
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
