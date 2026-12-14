import ResutStudioCore
import SwiftUI

@main
struct ResutStudioApp: App {
    @State private var studio = StudioModel()

    var body: some Scene {
        Window("Resut Studio", id: "studio") {
            StudioView(studio: studio)
                .task { await studio.connect() }
                .frame(minWidth: 760, minHeight: 540)
        }
        .defaultSize(width: 940, height: 640)

        Settings {
            EngineSettings(studio: studio)
        }
    }
}

private struct StudioView: View {
    @Bindable var studio: StudioModel

    var body: some View {
        VStack(spacing: 0) {
            connectionBar
            if let error = studio.error {
                Label(error, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(.red.opacity(0.08))
                    .textSelection(.enabled)
            }
            Divider()
            if studio.configuration.cliPath.isEmpty {
                ContentUnavailableView {
                    Label("Connect Resut Engine", systemImage: "terminal")
                } description: {
                    Text("Choose a compatible Resut Engine CLI in Settings. Then start the Engine to see available models and generate images.")
                } actions: {
                    SettingsLink { Text("Open Settings") }
                }
            } else {
                HSplitView {
                    form.frame(minWidth: 300, idealWidth: 340, maxWidth: 420)
                    preview.frame(minWidth: 370, maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .confirmationDialog("Stop Resut Engine?", isPresented: $studio.confirmStop, titleVisibility: .visible) {
            Button("Stop Engine", role: .destructive) { Task { await studio.stop() } }
        } message: {
            Text("The Engine will finish running and queued jobs before it stops.")
        }
    }

    private var connectionBar: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Engine").font(.headline)
                if let identity = studio.capabilities?.engine ?? studio.identity {
                    let status = studio.daemon?.state.rawValue.capitalized ?? "Unavailable"
                    Text("\(status) · \(identity.engineVersion) · \(identity.variant.capitalized)\(identity.dirty ? " · Dirty build" : "")")
                        .foregroundStyle(.secondary)
                } else {
                    Text(studio.configuration.cliPath.isEmpty ? "CLI required" : "Disconnected")
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            if studio.connecting { ProgressView().controlSize(.small).accessibilityLabel("Checking Engine") }
            if !studio.configuration.cliPath.isEmpty {
                Button("Refresh") { Task { await studio.connect() } }
                    .disabled(studio.busy)
                if studio.daemon?.state == .stopped {
                    Button("Start") { Task { await studio.start() } }
                        .disabled(studio.busy)
                } else if studio.daemon != nil {
                    Button("Stop") { Task { await studio.requestStop() } }
                        .disabled(studio.busy)
                }
            }
        }
        .padding(16)
    }

    private var form: some View {
        VStack(spacing: 0) {
            Form {
                Section("Generation") {
                    Picker("Model", selection: $studio.modelID) {
                        if studio.modelID == nil {
                            Text("No model available").tag(String?.none)
                        }
                        ForEach(studio.capabilities?.models ?? []) { model in
                            Text(model.canGenerate ? model.name : "\(model.name) (\(model.state))")
                                .tag(Optional(model.id))
                        }
                    }
                    if let model = studio.selectedModel {
                        LabeledContent("Mode", value: [model.profiles.first, model.precision.first].compactMap { $0 }.joined(separator: " / "))
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Prompt")
                        TextEditor(text: $studio.prompt)
                            .accessibilityLabel("Prompt")
                            .font(.body)
                            .frame(minHeight: 92, maxHeight: 140)
                            .border(.quaternary)
                    }
                    TextField("Width", text: $studio.width)
                    TextField("Height", text: $studio.height)
                    if let model = studio.selectedModel {
                        Text("Width \(model.width.min)–\(model.width.max), multiples of \(model.width.multipleOf). Height \(model.height.min)–\(model.height.max), multiples of \(model.height.multipleOf).")
                            .font(.caption).foregroundStyle(.secondary)
                        if let width = Int(studio.width), let height = Int(studio.height),
                           model.exceedsAdmissibleSquare(width: width, height: height) {
                            Label("The Engine is likely to refuse this size at its current budget.", systemImage: "exclamationmark.triangle")
                                .font(.callout).foregroundStyle(.orange)
                        }
                        if let range = model.steps {
                            TextField("Steps (\(range.min)–\(range.max))", text: $studio.steps, prompt: Text("Engine default"))
                        }
                        if let range = model.guidance {
                            TextField("Guidance (\(range.min.formatted())–\(range.max.formatted()))", text: $studio.guidance,
                                      prompt: Text("Engine default"))
                        }
                    }
                    TextField("Seed", text: Binding(
                        get: { studio.seed },
                        set: {
                            studio.seed = $0
                            studio.lockSeed = true
                        }
                    ))
                    .font(.system(.body, design: .monospaced))
                    Toggle("Lock seed", isOn: $studio.lockSeed)
                }
            }
            .formStyle(.grouped)
            .disabled(studio.generating)
            Divider()
            HStack {
                Button("Generate") { Task { await studio.generate() } }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(!studio.canGenerate)
                Button("Cancel") { Task { await studio.cancel() } }
                    .disabled(studio.jobID == nil || studio.cancelling)
                Spacer()
            }
            .padding(16)
        }
    }

    private var preview: some View {
        VStack(spacing: 16) {
            if let image = studio.image {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityLabel("Generated image")
                if let settings = studio.effective {
                    Text("\(settings.width) × \(settings.height) · \(settings.steps) steps · Seed \(settings.seed)")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
            } else {
                ContentUnavailableView("Image Preview", systemImage: "photo", description: Text("Generated images appear here."))
                    .frame(maxHeight: .infinity)
            }
            if let message = studio.message {
                if let completed = studio.progress?.completed, let total = studio.progress?.total {
                    ProgressView(value: Double(completed), total: Double(total)) {
                        Text(message)
                    } currentValueLabel: {
                        Text("\(completed) of \(total) steps")
                    }
                } else if studio.generating {
                    ProgressView(message)
                } else {
                    Text(message).frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            HStack {
                Spacer()
                Button("Save PNG…") { Task { await studio.save() } }
                    .disabled(studio.output == nil)
            }
        }
        .padding(20)
        .background(.background.secondary)
    }
}

private struct EngineSettings: View {
    @Bindable var studio: StudioModel
    @State private var draft = EngineConfiguration()
    @State private var error: String?
    @State private var advanced = false

    var body: some View {
        Form {
            Section("Resut Engine") {
                HStack {
                    TextField("CLI path", text: $draft.cliPath)
                    Button("Choose…", action: chooseCLI)
                }
                Text("Choose the resut executable from a trusted Engine installation. Studio supports Engine 0.1.x with CLI and discovery revision 1.")
                    .foregroundStyle(.secondary)
            }
            DisclosureGroup("Advanced environment", isExpanded: $advanced) {
                ForEach(EngineConfiguration.Override.allCases, id: \.rawValue) { key in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(key.rawValue).font(.caption.monospaced())
                        TextField(key.rawValue, text: Binding(
                            get: { draft.overrides[key.rawValue, default: ""] },
                            set: { draft.overrides[key.rawValue] = $0 }
                        ), prompt: Text(key == .memoryBudget ? "Engine default" : "Engine default path"))
                        .labelsHidden()
                    }
                }
                Text("Restart the Engine after changing start-time settings. Leave fields blank for Engine defaults.")
                    .foregroundStyle(.secondary)
            }
            if let error { Text(error).foregroundStyle(.red) }
            Button("Apply") {
                Task {
                    do {
                        try await studio.apply(draft)
                        error = nil
                    } catch {
                        self.error = error.localizedDescription
                    }
                }
            }
            .disabled(studio.busy || draft == studio.configuration)
        }
        .formStyle(.grouped)
        .frame(width: 560)
        .onAppear { draft = studio.configuration }
    }

    private func chooseCLI() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Choose CLI"
        Task {
            if await panel.begin() == .OK, let url = panel.url { draft.cliPath = url.path }
        }
    }
}
