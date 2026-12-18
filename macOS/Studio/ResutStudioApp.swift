import AppKit
import ResutStudioCore
import SwiftUI

@main
struct ResutStudioApp: App {
    @NSApplicationDelegateAdaptor(StudioAppDelegate.self) private var appDelegate

    var body: some Scene {
        let studio = appDelegate.studio
        Window("Resut Studio", id: "studio") {
            StudioView(studio: studio)
                .task {
                    await studio.connect()
                    await studio.monitorEngine()
                }
                .frame(minWidth: 760, minHeight: 540)
        }
        .defaultSize(width: 940, height: 640)

        Settings {
            EngineSettings(studio: studio)
        }
    }
}

@MainActor
private final class StudioAppDelegate: NSObject, NSApplicationDelegate {
    let studio = StudioModel()

    func applicationDidBecomeActive(_ notification: Notification) {
        Task { await studio.refreshSelectionIfNeeded() }
    }
}

private struct StudioView: View {
    @Bindable var studio: StudioModel

    var body: some View {
        VStack(spacing: 0) {
            connectionBar
            if let error = studio.error {
                HStack {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.red)
                        .textSelection(.enabled)
                    Spacer(minLength: 0)
                    if let retry = studio.retryAction {
                        Button("Retry") { Task { await retry() } }
                            .disabled(studio.busy)
                    }
                }
                .padding(12)
                .background(.red.opacity(0.08))
            }
            Divider()
            if studio.needsEngine {
                ContentUnavailableView {
                    Label("Studio needs the Resut Engine", systemImage: "terminal")
                } description: {
                    VStack(spacing: 6) {
                        Text(EngineSelection.buildInstructions)
                        Text(EngineSelection.selectionInstructions)
                    }
                } actions: {
                    HStack {
                        Link("Open Engine README", destination: URL(string: "https://github.com/brampf/resut-engine")!)
                        Button("Choose resut…") { Task { await studio.chooseEngine() } }
                            .disabled(studio.busy)
                    }
                    .fixedSize()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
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
        let presentation = studio.selection.presentation(daemon: studio.daemon)
        return HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Engine").font(.headline)
                Text(presentation.status).foregroundStyle(.secondary)
                if let selected = presentation.selectedBuild {
                    Text("Selected build · \(selected)").foregroundStyle(.secondary)
                }
                if studio.selection.client != nil {
                    if let daemon = studio.daemon, daemon.state != .stopped {
                        let active = daemon.activeJob == nil ? "Idle" : "Job active"
                        let lock = daemon.maintenanceLocked ? " · Maintenance locked" : ""
                        Text("\(active) · \(daemon.waitingJobs) queued\(lock)")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if !studio.generating, let job = studio.externalJob {
                        Text("External job · \(job.state.rawValue.capitalized)")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                if let hint = presentation.hint { Text(hint).font(.callout) }
                if let error = studio.selectionError {
                    Text(error).font(.callout).foregroundStyle(.red)
                }
            }
            Spacer()
            if studio.connecting { ProgressView().controlSize(.small).accessibilityLabel("Checking Engine") }
            if !studio.needsEngine {
                if presentation.offersReplacement {
                    Button("Choose resut…") { Task { await studio.chooseEngine() } }
                        .disabled(studio.busy)
                }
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
                        Text("Prompt").accessibilityHidden(true)
                        TextField("Enter a prompt", text: $studio.prompt, axis: .vertical)
                            .textFieldStyle(.roundedBorder)
                            .lineLimit(4...7)
                            .accessibilityLabel("Prompt")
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
                    .keyboardShortcut(".", modifiers: .command)
                    .disabled(studio.jobID == nil || studio.cancelling)
                Spacer()
            }
            .padding(16)
        }
    }

    private var preview: some View {
        VStack(alignment: .leading, spacing: 12) {
            status
            Divider()
            TabView {
                Tab("Preview", systemImage: "photo") {
                    if let image = studio.image {
                        Image(nsImage: image)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .accessibilityLabel("Generated image")
                    } else {
                        ContentUnavailableView("Image Preview", systemImage: "photo")
                    }
                }
                Tab("Metrics", systemImage: "gauge") { metrics }
                Tab("Provenance", systemImage: "doc.text") { provenance }
            }
            HStack {
                if let settings = studio.effective {
                    Text("\(settings.width) × \(settings.height) · Seed \(settings.seed)")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Save PNG…") { Task { await studio.save() } }
                    .keyboardShortcut("s", modifiers: .command)
                    .disabled(studio.output == nil)
            }
        }
        .padding(16)
        .background(.background.secondary)
    }

    private var status: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(studio.jobState?.rawValue.capitalized ?? "Generation").font(.headline)
                Spacer()
                if let start = studio.startedAt {
                    TimelineView(.periodic(from: .now, by: 1)) { _ in
                        let duration = studio.finishedAfter ?? start.duration(to: .now)
                        LabeledContent("Elapsed", value: duration.formatted(.time(pattern: .hourMinuteSecond)))
                            .monospacedDigit()
                            .fixedSize()
                    }
                }
            }
            if let completed = studio.progress?.completed, let total = studio.progress?.total {
                ProgressView(value: Double(completed), total: Double(total)) {
                    Text(studio.message ?? "Running")
                } currentValueLabel: {
                    Text("\(completed) of \(total) steps")
                }
            } else if let message = studio.message {
                if studio.generating {
                    ProgressView(message)
                } else {
                    Text(message).foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .contain)
    }

    private var metrics: some View {
        Group {
            if let measurements = studio.measurements {
                if measurements.isEmpty {
                    ContentUnavailableView("Telemetry unavailable", systemImage: "gauge",
                                           description: Text("The Engine reported no measurements for this job."))
                } else {
                    Form {
                        ForEach(Array(measurements.enumerated()), id: \.offset) { _, measurement in
                            let name = measurement.metric.replacingOccurrences(of: "_", with: " ").capitalized
                            VStack(alignment: .leading, spacing: 4) {
                                LabeledContent([name, measurement.stage].compactMap { $0 }.joined(separator: " · "),
                                               value: measurementValue(measurement))
                                if let reason = measurement.observation.reason {
                                    Text(reason).foregroundStyle(.secondary).font(.caption)
                                }
                            }
                        }
                    }
                    .formStyle(.grouped)
                }
            } else {
                ContentUnavailableView("Job Metrics", systemImage: "gauge",
                                       description: Text("Measurements appear when a job finishes."))
            }
        }
    }

    private func measurementValue(_ measurement: JobMeasurement) -> String {
        guard let value = measurement.observation.value else { return "Unavailable" }
        let display = switch measurement.unit {
        case "nanoseconds": "\((value / 1_000_000).formatted()) ms"
        case "bytes": "\(value.formatted()) bytes"
        case "ratio": value.formatted(.percent)
        default: value.formatted()
        }
        return measurement.observation.availability == .estimated ? "\(display) (estimated)" : display
    }

    private var provenance: some View {
        Group {
            if let result = studio.result, let settings = studio.effective, let output = studio.output,
               let reproduction = studio.reproduction {
                VStack(alignment: .leading, spacing: 10) {
                    Form {
                        Section("Effective settings") {
                            LabeledContent("Model", value: settings.model)
                            LabeledContent("Model revision", value: settings.revision)
                            LabeledContent("Size", value: "\(settings.width) × \(settings.height)")
                            LabeledContent("Seed", value: settings.seed)
                            LabeledContent("Profile", value: settings.profile)
                            LabeledContent("Steps", value: settings.steps.formatted())
                            LabeledContent("Guidance", value: settings.guidance.formatted())
                            LabeledContent("Scheduler", value: settings.scheduler)
                            LabeledContent("Hardware path", value: settings.hardwarePath)
                            ForEach(settings.precision, id: \.component) { precision in
                                LabeledContent(precision.component, value: [
                                    "Weights \(precision.weights)", "Arithmetic \(precision.arithmetic)",
                                    precision.accumulator.map { "Accumulator \($0)" }
                                ].compactMap { $0 }.joined(separator: " · "))
                            }
                            ForEach(settings.optimizations.keys.sorted(), id: \.self) { name in
                                LabeledContent(name, value: settings.optimizations[name] == true ? "On" : "Off")
                            }
                        }
                        Section("Output") {
                            LabeledContent("Job ID", value: result.jobId)
                            LabeledContent("Engine", value: "\(result.engine.engineVersion) · \(result.engine.variant)")
                            LabeledContent("Engine commit", value: result.engine.gitCommit)
                            if let digest = result.engine.binarySha256 {
                                LabeledContent("Engine SHA-256", value: digest)
                            }
                            LabeledContent("PNG SHA-256", value: output.artifact.sha256)
                            if let warnings = result.outcome.warnings, !warnings.isEmpty {
                                LabeledContent("Engine warnings", value: warnings.joined(separator: "\n"))
                            }
                        }
                    }
                    .formStyle(.grouped)
                    .textSelection(.enabled)
                    HStack {
                        Button("Copy request JSON") { studio.copy(reproduction.requestJSON) }
                        Button("Copy CLI invocation") { studio.copy(reproduction.invocation) }
                    }
                }
            } else {
                ContentUnavailableView("Output Provenance", systemImage: "doc.text",
                                       description: Text("Generate an image to see the effective settings and copy the request."))
            }
        }
    }
}

private struct EngineSettings: View {
    @Bindable var studio: StudioModel
    @State private var draft = EngineConfiguration()
    @State private var error: String?
    @State private var applying = false

    var body: some View {
        Form {
            Section("Resut Engine") {
                HStack {
                    TextField("Path to resut", text: $draft.cliPath)
                    Button("Choose resut…", action: chooseCLI)
                }
                if let identity = studio.identity { LabeledContent("Selected build", value: identity.displayName) }
                if let selectionError = studio.selectionError { Text(selectionError).foregroundStyle(.red) }
                Text("Choose resut from a source build you trust. Studio supports Engine 0.1.x with CLI and discovery revision 1.")
                    .foregroundStyle(.secondary)
            }
            Section("Advanced environment") {
                ForEach(EngineConfiguration.Override.allCases, id: \.rawValue) { key in
                    TextField(key.rawValue, text: Binding(
                        get: { draft.overrides[key.rawValue, default: ""] },
                        set: { draft.overrides[key.rawValue] = $0 }
                    ), prompt: Text(key == .memoryBudget ? "Engine default" : "Engine default path"))
                    .accessibilityLabel(Text(key.rawValue))
                }
                Text("Restart the Engine after changing start-time settings. Leave fields blank for Engine defaults.")
                    .foregroundStyle(.secondary)
            }
            if let error { Text(error).foregroundStyle(.red) }
            Button("Apply") {
                let submitted = draft
                applying = true
                Task {
                    defer { applying = false }
                    do {
                        try await studio.apply(submitted)
                        draft = studio.configuration
                        error = nil
                    } catch {
                        if draft == submitted { self.error = error.localizedDescription }
                    }
                }
            }
            .keyboardShortcut(.defaultAction)
            .disabled(studio.busy || draft == studio.configuration)
        }
        .formStyle(.grouped)
        .frame(width: 560)
        .disabled(applying)
        .onAppear { draft = studio.configuration }
        .onChange(of: studio.configuration) { _, value in draft = value }
        .onChange(of: draft) { error = nil }
    }

    private func chooseCLI() {
        Task {
            if let path = await StudioModel.chooseExecutable() { draft.cliPath = path }
        }
    }
}
