import AppKit
import ResutStudioCore
import SwiftUI

@main
struct ResutStudioApp: App {
    @NSApplicationDelegateAdaptor(StudioAppDelegate.self) private var appDelegate
    @Environment(\.openWindow) private var openWindow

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
        .commands {
            CommandGroup(after: .windowArrangement) {
                Button("Models") { openWindow(id: "models") }
                    .keyboardShortcut("m", modifiers: [.command, .shift])
            }
        }

        Window("Models", id: "models") { ModelsView(studio: studio) }
            .defaultSize(width: 740, height: 650)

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

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard studio.models.operation != nil else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = "A model operation is still running."
        if studio.models.operation?.isDownload == true {
            alert.informativeText = "Studio will stop the installation safely. Downloaded files remain staged."
            alert.addButton(withTitle: "Cancel Installation and Quit")
        } else {
            alert.informativeText = "Studio will finish the store change before quitting."
            alert.addButton(withTitle: "Finish and Quit")
        }
        alert.addButton(withTitle: "Keep Studio Open")
        guard alert.runModal() == .alertFirstButtonReturn else { return .terminateCancel }
        guard studio.models.operation != nil else { return .terminateNow }
        studio.models.finishBeforeQuitting { sender.reply(toApplicationShouldTerminate: true) }
        return .terminateLater
    }
}

private struct StudioView: View {
    @Bindable var studio: StudioModel
    @Environment(\.openWindow) private var openWindow
    @FocusState private var promptFocused: Bool
    @FocusState private var widthFocused: Bool
    @FocusState private var heightFocused: Bool
    @State private var showHistory = false
    @State private var historySearch = ""
    @State private var confirmClearHistory = false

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
            } else if studio.needsModel, studio.image == nil {
                ContentUnavailableView {
                    Label("Install a model to generate images", systemImage: "internaldrive")
                } description: {
                    Text("Choose a supported model and precision in Models.")
                } actions: {
                    Button("Open Models") { openWindow(id: "models") }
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
        let presets = studio.selectedModel.map { SizePreset.choices(for: $0) } ?? []
        let selectedSize = presets.first { $0.width == Int(studio.width) && $0.height == Int(studio.height) }
        return VStack(spacing: 0) {
            Form {
                Section("Generation") {
                    FormRow("Model") {
                        Spacer(minLength: 0)
                        Picker("", selection: $studio.modelID) {
                            if studio.modelID == nil {
                                Text("No model available").tag(String?.none)
                            }
                            ForEach(studio.capabilities?.models ?? []) { model in
                                Text(model.canGenerate ? model.name : "\(model.name) (\(model.state))")
                                    .tag(Optional(model.id))
                            }
                        }
                        .labelsHidden()
                        .accessibilityLabel("Model")
                        Button("Models…") { openWindow(id: "models") }
                    }
                    if let selected = studio.selectedModel, !selected.selectablePrecisions.isEmpty {
                        FormRow("Precision") {
                            Spacer(minLength: 0)
                            Picker("", selection: $studio.selectedPrecision) {
                                ForEach(selected.selectablePrecisions) { conversion in
                                    Text(InstalledPrecision.label(conversion.precision)).tag(Optional(conversion.precision))
                                }
                            }
                            .labelsHidden()
                            .accessibilityLabel("Precision")
                            .help("Choose an installed precision. Add more in Models.")
                        }
                    }
                    Grid(alignment: .leading, verticalSpacing: 6) {
                        GridRow {
                            HStack {
                                Text("Prompt").accessibilityHidden(true)
                                Spacer()
                                Button {
                                    historySearch = ""
                                    showHistory.toggle()
                                } label: {
                                    Image(systemName: "clock.arrow.circlepath")
                                }
                                .accessibilityLabel("Prompt History")
                                .help("Prompt History")
                                .popover(isPresented: $showHistory, arrowEdge: .trailing) { historyPopover }
                            }
                        }
                        GridRow {
                            TextField("", text: $studio.prompt, prompt: Text("Enter a prompt"), axis: .vertical)
                                .labelsHidden()
                                .multilineTextAlignment(.leading)
                                .lineLimit(4...7)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .accessibilityLabel("Prompt")
                                .modifier(VisibleTextFocus(binding: $promptFocused))
                        }
                    }
                    if let notice = studio.historyError ?? studio.historyRestoreNotice {
                        Text(notice).font(.caption).foregroundStyle(.secondary)
                    }
                    if let model = studio.selectedModel {
                        FormRow("Aspect ratio", labelWidth: 90) {
                            Spacer(minLength: 0)
                            ratioPicker(presets, selected: selectedSize)
                        }
                        FormRow("Size", labelWidth: 90) {
                            Spacer(minLength: 0)
                            sizePicker(presets, selected: selectedSize, model: model)
                        }
                    }
                    FormRow("Width", labelWidth: 90) {
                        FormInput("Width", text: $studio.width, focus: $widthFocused)
                    }
                    FormRow("Height", labelWidth: 90) {
                        FormInput("Height", text: $studio.height, focus: $heightFocused)
                        if studio.selectedModel != nil {
                            Button {
                                finishDimensionEditing()
                                (studio.width, studio.height) = (studio.height, studio.width)
                            } label: {
                                Image(systemName: "arrow.left.arrow.right")
                            }
                            .accessibilityLabel("Swap width and height")
                            .help("Swap width and height")
                        }
                    }
                    if let model = studio.selectedModel {
                        if selectedSize == nil {
                            Text("Width \(model.width.min)–\(model.width.max), multiples of \(model.width.multipleOf). Height \(model.height.min)–\(model.height.max), multiples of \(model.height.multipleOf).")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        if let width = Int(studio.width), let height = Int(studio.height),
                           model.exceedsAdmissibleSquare(width: width, height: height, precision: studio.selectedPrecision) {
                            Label(SizePreset.likelyRefusal, systemImage: "exclamationmark.triangle")
                                .font(.callout).foregroundStyle(.orange)
                        }
                        if let range = model.steps {
                            let title = "Steps (\(range.min)–\(range.max))"
                            FormRow(title) { FormInput(title, text: $studio.steps, prompt: Text("Engine default")) }
                        }
                        if let range = model.guidance {
                            let title = "Guidance (\(range.min.formatted())–\(range.max.formatted()))"
                            FormRow(title) { FormInput(title, text: $studio.guidance, prompt: Text("Engine default")) }
                        }
                    }
                    FormRow("Seed") {
                        FormInput("Seed", text: Binding(
                            get: { studio.seed },
                            set: {
                                studio.seed = $0
                                studio.lockSeed = true
                            }
                        ))
                        .font(.system(.body, design: .monospaced))
                    }
                    FormRow("Lock seed") {
                        Spacer(minLength: 0)
                        Toggle("", isOn: $studio.lockSeed)
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .accessibilityLabel("Lock seed")
                    }
                }
            }
            .formStyle(.grouped)
            .defaultFocus($promptFocused, true)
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

    // Like Model and Precision, these pickers use FormRow for the visible title and accessibilityLabel to name the pop-up.
    private func ratioPicker(_ presets: [SizePreset], selected: SizePreset?) -> some View {
        let ratios = presets.map(\.ratio).reduce(into: [String]()) { ratios, ratio in
            if ratios.last != ratio { ratios.append(ratio) }
        }
        return Picker("", selection: Binding(
            get: { selected?.ratio },
            set: { ratio in
                guard let ratio, let preset = SizePreset.selectingRatio(
                    ratio, from: presets, width: Int(studio.width), height: Int(studio.height)
                ) else { return }
                applyPreset(preset)
            }
        )) {
            if selected == nil { Text("Custom").tag(String?.none) }
            ForEach(ratios, id: \.self) { ratio in
                Text(ratio).tag(Optional(ratio))
            }
        }
        .labelsHidden()
        .accessibilityLabel("Aspect ratio")
        .disabled(presets.isEmpty)
    }

    private func sizePicker(_ presets: [SizePreset], selected: SizePreset?, model: ModelCapability) -> some View {
        let choices = presets.filter { $0.ratio == selected?.ratio }
        return Picker("", selection: Binding(
            get: { selected?.id },
            set: { id in
                if let preset = choices.first(where: { $0.id == id }) { applyPreset(preset) }
            }
        )) {
            if selected == nil { Text("Custom").tag(String?.none) }
            ForEach(choices) { preset in
                let warned = model.exceedsAdmissibleSquare(width: preset.width, height: preset.height,
                                                           precision: studio.selectedPrecision)
                Text(warned ? "\(preset.label) · \(SizePreset.likelyRefusal)" : preset.label)
                    .tag(Optional(preset.id))
            }
        }
        .labelsHidden()
        .accessibilityLabel("Size")
        .frame(maxWidth: 180, alignment: .trailing)
        .disabled(selected == nil)
    }

    private func applyPreset(_ preset: SizePreset) {
        finishDimensionEditing()
        studio.width = String(preset.width)
        studio.height = String(preset.height)
    }

    private func finishDimensionEditing() {
        guard widthFocused || heightFocused else { return }
        // Let AppKit commit the shared field editor before replacing its text.
        NSApp.keyWindow?.makeFirstResponder(nil)
        widthFocused = false
        heightFocused = false
    }

    private var historyPopover: some View {
        let entries = studio.history.filter {
            historySearch.isEmpty || $0.prompt.localizedStandardContains(historySearch) ||
                $0.modelName.localizedStandardContains(historySearch)
        }
        return VStack(alignment: .leading, spacing: 10) {
            TextField("Search History", text: $historySearch)
                .accessibilityLabel("Search History")
            if let error = studio.historyError {
                Text(error).font(.caption).foregroundStyle(.secondary)
            }
            if entries.isEmpty {
                Text(studio.history.isEmpty ? "No recent prompts" : "No matching prompts")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 4) {
                        ForEach(entries) { entry in
                            HStack(alignment: .firstTextBaseline, spacing: 8) {
                                Button {
                                    studio.restore(entry)
                                    showHistory = false
                                    promptFocused = true
                                } label: {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(entry.prompt).lineLimit(2)
                                        Text([entry.modelName, "\(entry.width) × \(entry.height)",
                                              entry.precision.map(InstalledPrecision.label)].compactMap { $0 }.joined(separator: " · "))
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(6)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("Restore history entry")
                                Button {
                                    studio.deleteHistoryEntry(entry.id)
                                } label: {
                                    Image(systemName: "trash")
                                }
                                .accessibilityLabel("Delete history entry")
                                .accessibilityHint(Text(entry.prompt.prefix(80)))
                                .help("Delete this history entry")
                            }
                            Divider()
                        }
                    }
                }
            }
            Button("Clear History…") { confirmClearHistory = true }
                .disabled(studio.history.isEmpty)
        }
        .padding(12)
        .frame(width: 350, height: 310)
        .alert("Clear Prompt History?", isPresented: $confirmClearHistory) {
            Button("Cancel", role: .cancel) {}
            Button("Clear History", role: .destructive) { studio.clearHistory() }
        } message: {
            Text("All saved prompts and settings will be removed.")
        }
    }

    private var preview: some View {
        VStack(alignment: .leading, spacing: 12) {
            status
            Divider()
            TabView {
                Tab("Preview", systemImage: "photo") {
                    if let image = studio.image, let output = studio.output, let filename = studio.outputFilename {
                        Image(nsImage: image)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .overlay {
                                PreviewDrag(image: image, output: output, filename: filename)
                                    .accessibilityHidden(true)
                            }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .accessibilityLabel("Generated image")
                            .help("Drag the image to export a PNG.")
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
                            let name = measurementName(measurement.metric)
                            VStack(alignment: .leading, spacing: 4) {
                                let stage = measurement.stage == "model_load" ? "Model load" : measurement.stage
                                LabeledContent([name, stage].compactMap { $0 }.joined(separator: " · "),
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

    private func measurementName(_ metric: String) -> String {
        switch metric {
        case "admission_peak": "Estimated peak memory at admission"
        case "queue_wait": "Time in queue"
        case "peak_memory": "Peak memory"
        case "kernel_time": "GPU kernel time"
        case "device_time": "Device time"
        case "mlx_active_bytes": "MLX active memory"
        case "mlx_cache_bytes": "MLX cached memory"
        case "mlx_peak_bytes": "MLX peak memory"
        case "mlx_model_load_peak_bytes": "MLX peak memory during model loading"
        case "resident_weights_bytes": "Resident weights"
        case "activation_allowance_bytes": "Activation allowance"
        case "estimated_peak_bytes": "Estimated peak memory"
        case "estimated_headroom_bytes": "Estimated memory headroom"
        default: metric
        }
    }

    private func measurementValue(_ measurement: JobMeasurement) -> String {
        guard let value = measurement.observation.value else { return "Unavailable" }
        let display = switch measurement.unit {
        case "nanoseconds": "\((value / 1_000_000).formatted()) ms"
        case "bytes": Int64(exactly: value)?.formatted(
            .byteCount(style: .binary, spellsOutZero: false, includesActualByteCount: true)
        ) ?? "\(value) bytes"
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

// Keeping the label outside the control gives its editor a stable width and its own focus outline.
private struct FormRow<Content: View>: View {
    let title: String
    let labelWidth: CGFloat
    let content: Content

    init(_ title: String, labelWidth: CGFloat = 136, @ViewBuilder content: () -> Content) {
        self.title = title
        self.labelWidth = labelWidth
        self.content = content()
    }

    var body: some View {
        HStack {
            Text(title)
                .frame(width: labelWidth, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityHidden(true)
            content
        }
    }
}

private struct FormInput: View {
    let title: String
    @Binding var text: String
    let prompt: Text?
    let focus: FocusState<Bool>.Binding?

    init(_ title: String, text: Binding<String>, prompt: Text? = nil, focus: FocusState<Bool>.Binding? = nil) {
        self.title = title
        _text = text
        self.prompt = prompt
        self.focus = focus
    }

    var body: some View {
        TextField("", text: $text, prompt: prompt)
            .labelsHidden()
            .multilineTextAlignment(.leading)
            .frame(minWidth: 0, maxWidth: .infinity)
            .accessibilityLabel(Text(title))
            .modifier(VisibleTextFocus(binding: focus))
    }
}

private struct VisibleTextFocus: ViewModifier {
    @FocusState private var focused: Bool
    var binding: FocusState<Bool>.Binding? = nil

    func body(content: Content) -> some View {
        let focus = binding ?? $focused
        content
            .textFieldStyle(.roundedBorder)
            .focused(focus)
            .overlay {
                RoundedRectangle(cornerRadius: 5)
                    .strokeBorder(focus.wrappedValue ? Color(nsColor: .keyboardFocusIndicatorColor) : .clear, lineWidth: 2)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
    }
}

private struct EngineSettings: View {
    private static let labelWidth: CGFloat = 240

    @Bindable var studio: StudioModel
    @State private var draft = EngineConfiguration()
    @State private var error: String?
    @State private var applying = false

    var body: some View {
        Form {
            Section("Resut Engine") {
                FormRow("Path to resut", labelWidth: 100) {
                    FormInput("Path to resut", text: $draft.cliPath)
                    Button("Choose resut…", action: chooseCLI)
                }
                if let identity = studio.identity { LabeledContent("Selected build", value: identity.displayName) }
                if let selectionError = studio.selectionError { Text(selectionError).foregroundStyle(.red) }
                Text("Choose resut from a source build you trust. Studio supports Engine 0.1.x with CLI and discovery revision 1.")
                    .foregroundStyle(.secondary)
            }
            Section("Advanced environment") {
                ForEach(EngineConfiguration.Override.allCases.filter { $0 != .huggingFaceCache }, id: \.rawValue) { key in
                    FormRow(key.rawValue, labelWidth: Self.labelWidth) {
                        FormInput(key.rawValue, text: Binding(
                            get: { draft.overrides[key.rawValue, default: ""] },
                            set: { draft.overrides[key.rawValue] = $0 }
                        ), prompt: Text(key == .memoryBudget ? "Engine default" : "Engine default path"))
                    }
                }
                Text("Restart the Engine after changing start-time settings. Leave fields blank for Engine defaults.")
                    .foregroundStyle(.secondary)
            }
            Section("Hugging Face cache") {
                let key = EngineConfiguration.Override.huggingFaceCache.rawValue
                HStack {
                    FormInput("Cache folder", text: Binding(
                        get: { draft.overrides[key, default: ""] },
                        set: { draft.overrides[key] = $0 }
                    ), prompt: Text(draft.huggingFaceCache.path))
                    Button("Choose Folder…") { chooseCache(key) }
                }
                Text("Studio and the Engine use this same folder. Set it here if Studio was opened from Finder and your shell uses another cache.")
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
            .disabled(studio.busy || studio.models.locksConfiguration || draft == studio.configuration)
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

    private func chooseCache(_ key: String) {
        Task {
            let panel = NSOpenPanel()
            panel.canChooseDirectories = true
            panel.canChooseFiles = false
            panel.prompt = "Choose Cache Folder"
            if await panel.begin() == .OK, let url = panel.url { draft.overrides[key] = url.path }
        }
    }
}
