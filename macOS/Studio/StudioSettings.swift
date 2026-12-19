import AppKit
import ResutStudioCore
import SwiftUI

struct StudioSettings: View {
    private enum Pane: Hashable { case engine, storage }

    private struct OverrideEditor: Identifiable {
        let setting: EngineConfiguration.Override
        var id: String { setting.rawValue }
    }
    @Bindable var studio: StudioModel
    @State private var pane = Pane.engine
    @State private var advanced = false
    @State private var editing: OverrideEditor?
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
        .frame(width: 540, height: pane == .engine ? engineHeight : 310)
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
        .sheet(item: $editing) { editOverride($0.setting) }
    }

    // The expanded section adds three 52-point rows and a 30-point footer.
    private var engineHeight: CGFloat { 350 + (advanced ? 3 * 52 + 30 : 0) }

    private var engine: some View {
        Form {
            Section("Engine") {
                LabeledContent {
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
                } label: {
                    rowLabel("Status", caption: "Starts when you create an image and stays on after you quit Studio.")
                }
            }
            Section("Connected Engine") {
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
            Section {
                DisclosureRow(isExpanded: $advanced, label: Text("Advanced"))
                if advanced {
                    setting(.dataRoot)
                    setting(.runtimeRoot)
                    setting(.memoryBudget)
                }
            } footer: {
                if advanced {
                    Text("Restart the Engine after changing these options.")
                }
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)
    }

    private var storage: some View {
        let store = studio.configuration.modelStoreVolumeLocation
        let cache = studio.configuration.huggingFaceCache
        return Form {
            Section {
                setting(.modelStore, location: store,
                        standard: EngineConfiguration().modelStoreVolumeLocation,
                        size: studio.models.installed.map { _ in ModelStorageText.bytes(studio.models.storeBytes) })
                setting(.huggingFaceCache, location: cache,
                        standard: HuggingFaceCache.root(environment: [:]),
                        size: studio.models.cache.map { ModelStorageText.bytes($0.bytes) })
            } header: {
                Text("Locations")
            } footer: {
                Text("Other apps may use the Hugging Face cache. Studio and the Engine use the same folder.")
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
        .scrollDisabled(true)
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
                editing = OverrideEditor(setting: setting)
            }
            .accessibilityLabel("Change \(title(setting))")
            .help(setting.rawValue)
        }
    }

    private func locationRow<Action: View>(_ title: String, path: String, display: String, size: String? = nil,
                                           @ViewBuilder action: () -> Action) -> some View {
        LabeledContent {
            if let size { Text(size).foregroundStyle(.secondary).fixedSize() }
            action().fixedSize().disabled(locked)
        } label: {
            rowLabel(title, caption: display)
                .lineLimit(1)
                .truncationMode(.middle)
                .help(path)
        }
    }

    private func rowLabel(_ title: String, caption: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
            Text(caption).font(.caption).foregroundStyle(.secondary)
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

struct DisclosureRowStyle: DisclosureGroupStyle {
    let spokenLabel: String
    let spokenValue: String

    func makeBody(configuration: Configuration) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            DisclosureRow(isExpanded: configuration.$isExpanded, label: configuration.label,
                          spokenLabel: spokenLabel, spokenValue: spokenValue)
            if configuration.isExpanded {
                configuration.content
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct DisclosureRow<Label: View>: View {
    @Binding var isExpanded: Bool
    let label: Label
    var spokenLabel: String? = nil
    var spokenValue: String? = nil

    var body: some View {
        Button {
            isExpanded.toggle()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 12)
                    .accessibilityHidden(true)
                label
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityRepresentation {
            // Keep the native disclosure role and expanded state for the single row.
            DisclosureGroup(isExpanded: $isExpanded) {
                EmptyView()
            } label: {
                label
            }
            .disclosureGroupStyle(.automatic)
            .accessibilityLabel(spokenLabel ?? "", isEnabled: spokenLabel != nil)
            .accessibilityValue(spokenValue ?? "", isEnabled: spokenValue != nil)
        }
    }
}
