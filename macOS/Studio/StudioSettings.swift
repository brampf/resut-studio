import AppKit
import ResutStudioCore
import SwiftUI

struct StudioSettings: View {
    private struct OverrideEditor: Identifiable {
        let setting: EngineConfiguration.Override
        var id: String { setting.rawValue }
    }
    @Bindable var studio: StudioModel
    @State private var advanced = false
    @State private var showingBuild = false
    @State private var editing: OverrideEditor?
    @State private var draft = ""
    @State private var error: String?
    @State private var applying = false
    @State private var clearHistory = false

    var body: some View {
        Form {
            Section("Engine") {
                let path = studio.configuration.cliPath
                let name = studio.identity.map { "Resut Engine \($0.engineVersion)" } ?? "Resut Engine"
                locationRow(name, path: path, display: path.isEmpty ? "No Engine selected" : path, build: studio.identity?.displayName) {
                    Button("Change…") { Task { await studio.chooseEngine() } }
                        .accessibilityLabel("Change Engine Location")
                }
                if let details = studio.buildDetails {
                    DisclosureRow(isExpanded: $showingBuild, label: Text("Build Details"))
                    if showingBuild { buildDetails(details) }
                }
                if let issue = studio.selectionError {
                    Text(issue).foregroundStyle(.secondary).help(studio.issueDetail ?? issue)
                }
            }
            Section("Folders") {
                setting(.huggingFaceCache, location: studio.configuration.huggingFaceCache,
                        size: studio.models.cache.map { ModelStorageText.bytes($0.bytes) })
                setting(.modelStore, location: studio.configuration.modelStoreVolumeLocation,
                        size: studio.models.storeBytes.map(ModelStorageText.bytes))
            }
            Section("History") {
                LabeledContent {
                    Button("Clear…", role: .destructive) { clearHistory = true }
                        .accessibilityLabel("Clear History")
                        .disabled(studio.history.isEmpty)
                } label: {
                    rowLabel(studio.history.count == 1 ? "1 image" : "\(studio.history.count.formatted()) images",
                             caption: "Images you saved stay where they are")
                }
                if let error = studio.historyError { Text(error).foregroundStyle(.secondary) }
            }
            Section {
                DisclosureRow(isExpanded: $advanced, label: Text("Advanced"))
                if advanced {
                    setting(.memoryBudget)
                    setting(.dataRoot)
                    setting(.runtimeRoot)
                }
            } footer: {
                if advanced { Text("Restart the Engine after changing these options.") }
            }
        }
        .formStyle(.grouped)
        .frame(width: 520)
        .frame(maxHeight: NSScreen.main.map { $0.visibleFrame.height - 60 })
        .fixedSize(horizontal: false, vertical: true)
        #if DEBUG
        .onAppear {
            if ["settings-build", "settings-different"].contains(studio.reviewScene) { showingBuild = true }
        }
        #endif
        .disabled(applying)
        .task(id: studio.configuration) {
            if !studio.models.locksConfiguration { await studio.models.refresh(using: studio) }
        }
        .alert("Clear the history?", isPresented: $clearHistory) {
            Button("Cancel", role: .cancel) {}
            Button("Clear History", role: .destructive) { studio.clearHistory() }
        } message: {
            Text("Prompts and previews will be removed. Images you saved stay where they are.")
        }
        .sheet(item: $editing) { editOverride($0.setting) }
    }

    private func buildDetails(_ details: EngineBuildDetails) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 4) {
                ForEach(details.groups, id: \.title) { group in
                    if let title = group.title { Text(title).fontWeight(.semibold).padding(.vertical, 4) }
                    ForEach(group.rows, id: \.label) { row in
                        GridRow {
                            Text(row.label).foregroundStyle(.secondary).fixedSize()
                            Text(row.value)
                                .monospaced(row.digest)
                                .lineLimit(1).truncationMode(.middle)
                                .textSelection(.enabled)
                                .help(row.help ?? row.value)
                        }
                    }
                }
            }
            if let caption = details.caption {
                Text(caption).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            CopyButton(title: "Copy") { studio.copy(details.copyText(studio: Bundle.main.infoDictionary ?? [:])) }
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .font(.callout)
    }

    private var locked: Bool { studio.busy || studio.models.locksConfiguration }

    private func setting(_ setting: EngineConfiguration.Override, location: URL? = nil,
                         size: String? = nil) -> some View {
        let value = studio.configuration.overrides[setting.rawValue, default: ""]
        let path = location?.path ?? value
        let display = path.isEmpty ? "Engine default" : path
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

    private func locationRow<Action: View>(_ title: String, path: String, display: String, size: String? = nil, build: String? = nil,
                                           @ViewBuilder action: () -> Action) -> some View {
        LabeledContent {
            if let size { Text(size).foregroundStyle(.secondary).fixedSize() }
            action().fixedSize().disabled(locked)
        } label: {
            rowLabel(title, caption: (display as NSString).abbreviatingWithTildeInPath)
                .lineLimit(1)
                .truncationMode(.middle)
                .help([build, path].compactMap { $0 }.joined(separator: "\n"))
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
            if setting == .huggingFaceCache {
                Text("Other apps may use this Hugging Face folder. Restart the Engine after changing it.")
                    .font(.caption).foregroundStyle(.secondary)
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
        case .modelStore: "Studio’s own models"
        case .huggingFaceCache: "Shared models"
        case .dataRoot: "Engine data folder"
        case .runtimeRoot: "Engine runtime folder"
        case .memoryBudget: "Memory limit in bytes"
        }
    }
}

struct DisclosureRow<Label: View>: View {
    @Binding var isExpanded: Bool
    let label: Label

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
        }
    }
}
