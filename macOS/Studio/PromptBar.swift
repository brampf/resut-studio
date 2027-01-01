import AppKit
import ResutStudioCore
import SwiftUI

struct PromptBar: View {
    @Bindable var studio: StudioModel
    @Environment(\.openSettings) private var openSettings
    @FocusState private var focused: Bool
    @State private var selection: TextSelection?
    @ScaledMetric(relativeTo: .caption) private var compactCountWidth = 100

    var body: some View {
        VStack(spacing: 8) {
            notice
            VStack(alignment: .leading, spacing: 9) {
                TextField("Describe an image", text: $studio.prompt, selection: $selection, axis: .vertical)
                    .textFieldStyle(.plain)
                    .font(.body)
                    .lineLimit(2...5)
                    .focused($focused)
                    .defaultFocus($focused, true)
                    .onChange(of: studio.focusPrompt, initial: true) {
                        guard studio.focusPrompt else { return }
                        // The previous editor can still report focus while the inspector updates.
                        focused = false
                        DispatchQueue.main.async { focused = true }
                    }
                    .onChange(of: focused) {
                        guard focused && studio.focusPrompt else { return }
                        selection = TextSelection(insertionPoint: studio.prompt.endIndex)
                        studio.focusPrompt = false
                    }
                    .accessibilityLabel("Prompt")
                    .background {
                        PromptReturnKey(active: focused) {
                            if studio.canCreate { Task { await studio.generate() } }
                        }
                    }
                ViewThatFits(in: .horizontal) {
                    controls(inline: true)
                    VStack(alignment: .leading, spacing: 5) {
                        controls(inline: false)
                        terms
                    }
                }
                if let notice = studio.sizeNotice {
                    Text(notice).font(.callout)
                }
                if let notice = studio.modelNotice {
                    Text(notice).font(.callout.weight(.medium))
                }
                if !studio.generating, studio.models.inventoryCheck == .checking,
                   studio.image != nil || studio.selectedHistory != nil {
                    HStack {
                        ModelProgress()
                        Text("Checking your models…")
                        Button("Cancel") { studio.models.cancelStoreCheck() }
                            .accessibilityLabel("Cancel model check")
                    }
                    .controlSize(.small)
                }
                if let reason = studio.createBlocker {
                    Text(reason).font(.caption).foregroundStyle(.secondary)
                }
                if studio.initialModelCheck == .failed && (studio.image != nil || studio.selectedHistory != nil) {
                    HStack {
                        Text("Studio couldn’t check your models.").font(.caption).foregroundStyle(.secondary)
                        Button("Try Again") { studio.retryModelCheck() }
                        Button("Manage Models…") { studio.panelOpen = true }
                    }
                    .controlSize(.small)
                }
            }
            .padding(.horizontal, 15)
            .padding(.vertical, 12)
            .glassEffect(.regular, in: .rect(cornerRadius: 22))
        }
        .frame(maxWidth: 720)
        .padding(.horizontal, 16)
        .padding(.bottom, 15)
        .padding(.top, 5)
    }

    @ViewBuilder private var terms: some View {
        if let model = studio.selectedModel, let info = model.catalog.information, info.isQwen {
            HStack(spacing: 5) {
                Text(info.imageUse).foregroundStyle(.secondary)
                Link("Terms", destination: info.licenseURL).tint(.accentColor).foregroundStyle(Color.accentColor).fixedSize()
                    .accessibilityLabel(info.licenseTitle)
            }
            .font(.caption)
            .fixedSize(horizontal: false, vertical: true)
            .help(model.license ?? info.licenseTitle)
        } else if let notice = studio.selectedModel?.license {
            Text(notice).font(.caption)
        }
    }

    private func controls(inline: Bool) -> some View {
        let request = studio.promptRequest
        let counting = studio.promptCounter.canCount(request)
        let reserveCount = counting && studio.selectedModel?.isQwen == true
        return HStack(spacing: 8) {
            modelMenu
            sizeButton
            optionsButton
            if inline { terms.fixedSize() }
            // Let the terms wrap before the first count arrives, including room for the warning icon.
            Spacer(minLength: reserveCount ? compactCountWidth : 0)
                .overlay(alignment: .trailing) {
                    if counting, let count = studio.promptCounter.display(for: request) {
                        ViewThatFits(in: .horizontal) {
                            tokenCaption(count, compact: false)
                            tokenCaption(count, compact: true)
                            if !reserveCount { Color.clear.frame(width: 0, height: 0).accessibilityHidden(true) }
                        }
                    }
                }
            if studio.showingCreation {
                Button(studio.cancelling ? "Cancelling…" : "Cancel") { Task { await studio.cancel() } }
                    .disabled(!studio.canCancel)
            } else {
                let hint = studio.generating ? "Wait until the current image is finished." : "Create Image (Return or Command-Return)"
                Button("Create") { Task { await studio.generate() } }
                    .buttonStyle(.glassProminent)
                    .controlSize(.regular)
                    .disabled(!studio.canCreate)
                    .help(hint)
                    .accessibilityHint(hint)
            }
        }
        .controlSize(.small)
    }

    private func tokenCaption(_ count: PromptCount, compact: Bool) -> some View {
        HStack(spacing: 3) {
            if count.exceeded { Image(systemName: "exclamationmark.triangle.fill") }
            Text(count.caption(compact: compact))
        }
        .font(.caption).monospacedDigit().fixedSize()
        .foregroundStyle(count.exceeded ? Color.orange : Color.secondary)
        .help(count.help)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(count.caption())
        .accessibilityHint(count.help)
    }

    @ViewBuilder
    private var notice: some View {
        let validation = studio.backgroundFailure ? nil : studio.validationMessage
        let issue = validation ?? studio.error ?? studio.historyRestoreNotice ?? studio.historyError
        let note = issue == nil ? studio.imageSelection.promptNotice : nil
        if let issue = issue ?? note {
            HStack(spacing: 9) {
                Image(systemName: note == nil ? "exclamationmark.triangle" : "info.circle").foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(issue).font(.callout.weight(.medium))
                    if validation == nil, case .smallerImage(let width, let height) = studio.issueAction {
                        Text(verbatim: "\(width) × \(height) needs more free memory.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
                .help(validation ?? studio.issueDetail ?? issue)
                Spacer(minLength: 0)
                if let note {
                    Button("Dismiss", systemImage: "xmark") { studio.dismissPromptNotice() }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.plain)
                        .onAppear { AccessibilityNotification.Announcement(note).post() }
                } else if validation == nil, let retry = studio.retryAction {
                    Button("Try Again") { Task { await retry() } }.disabled(studio.busy)
                } else if validation == nil, case .engineSettings = studio.issueAction {
                    Button("Choose Engine…") { openSettings() }
                } else if validation == nil, case .smallerImage(let width, let height) = studio.issueAction,
                          !studio.backgroundFailure, studio.imageSelection.historyID == nil, let smaller = smallerSize(width, height) {
                    Button {
                        apply(smaller)
                        studio.clearError()
                        Task { await studio.generate() }
                    } label: { Text(verbatim: "Use \(smaller.width) × \(smaller.height)") }
                    .disabled(!studio.canGenerate)
                }
            }
            .padding(12)
            .background(.regularMaterial, in: .rect(cornerRadius: 12))
            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.separator, lineWidth: 1) }
        }
    }

    private var presets: [SizePreset] { studio.selectedModel.map(SizePreset.choices) ?? [] }
    private var preset: SizePreset? { presets.first { $0.width == Int(studio.settings.width) && $0.height == Int(studio.settings.height) } }
    private var tooLarge: Bool {
        guard let model = studio.selectedModel else { return false }
        return studio.settings.exceedsMemoryEstimate(for: model)
    }

    private func smallerSize(_ requestedWidth: String, _ requestedHeight: String) -> SizePreset? {
        let width = Double(requestedWidth) ?? 0, height = Double(requestedHeight) ?? 0
        let ratio = presets.first { Double($0.width) == width && Double($0.height) == height }?.ratio
        return presets.filter { candidate in
            Double(candidate.width) * Double(candidate.height) < width * height &&
                studio.selectedModel?.exceedsAdmissibleSquare(width: candidate.width, height: candidate.height) == false &&
                (ratio == nil || candidate.ratio == ratio)
        }.max { Double($0.width) * Double($0.height) < Double($1.width) * Double($1.height) }
    }

    private var promptControlColor: Color { Color(nsColor: .secondaryLabelColor) }

    @ViewBuilder private var modelItems: some View {
        ModelChoices(studio: studio)
        Button("Manage Models…") { studio.panelOpen = true }
    }

    private var modelMenu: some View {
        Menu { modelItems } label: {
            Label {
                Text(modelLabel).lineLimit(1).truncationMode(.tail)
            } icon: {
                Image(menuSymbol: "photo", title: "Model").accessibilityHidden(true)
            }
            .foregroundStyle(promptControlColor)
        }
        .menuStyle(.borderlessButton)
        .tint(promptControlColor)
        .modifier(PromptControlHover())
        .layoutPriority(1)
        .accessibilityLabel("Model")
        .accessibilityValue(modelLabel)
        .help(studio.selectedModel?.highlights ?? "Choose a model")
        #if DEBUG
        .background {
            if studio.reviewModelPicker {
                ReviewModelMenu(items: modelItems)
            }
        }
        #endif
    }

    private var modelLabel: String {
        if studio.initialModelCheck == .checking { return "Checking models…" }
        guard let model = studio.selectedModel else { return "Models" }
        return model.name
    }

    private var sizeButton: some View {
        let namedSize = studio.selectedModel == nil ? SizePreset.choices().first {
            $0.width == Int(studio.settings.width) && $0.height == Int(studio.settings.height)
        } : preset
        let title = namedSize.map { "\($0.ratio) · \($0.name)" } ?? "\(studio.settings.width) × \(studio.settings.height)"
        let exceeds = tooLarge
        let sizeIcon = Image(systemName: exceeds ? "exclamationmark.triangle.fill" : "rectangle")
            .foregroundStyle(exceeds ? Color.orange : promptControlColor)
            .imageScale(exceeds ? .small : .medium)
        return Button {
            studio.promptControls = studio.promptControls == .size ? nil : .size
        } label: {
            ViewThatFits(in: .horizontal) {
                Label { Text(title) } icon: { sizeIcon }
                    .lineLimit(1).fixedSize()
                sizeIcon
            }
            .foregroundStyle(promptControlColor)
        }
        .buttonStyle(.borderless)
        .modifier(PromptControlHover())
        .accessibilityLabel("Aspect ratio and size")
        .accessibilityValue(exceeds ? "\(title). \(SizePreset.memoryWarning)" : title)
        .help(exceeds ? SizePreset.memoryWarning : title)
        .disabled(studio.selectedModel == nil)
        .popover(isPresented: shown(.size), arrowEdge: .top) { sizePanel }
    }

    private var optionsButton: some View {
        Button {
            studio.promptControls = studio.promptControls == .options ? nil : .options
        } label: {
            Label("More Options", systemImage: "slider.horizontal.3").labelStyle(.iconOnly)
                .foregroundStyle(promptControlColor)
        }
        .buttonStyle(.borderless)
        .modifier(PromptControlHover())
        .accessibilityLabel("More options")
        .help(studio.settings.lockSeed ? "Options · Seed kept" : "More Options")
        .popover(isPresented: shown(.options), arrowEdge: .top) { optionsPanel }
    }

    private func shown(_ item: StudioModel.PromptControls) -> Binding<Bool> {
        Binding(get: { studio.promptControls == item }, set: {
            if !$0 && studio.promptControls == item { studio.promptControls = nil }
        })
    }

    private var sizeCorrection: (width: Int, height: Int)? {
        guard let model = studio.selectedModel, studio.capabilities != nil || model.isQwen,
              let width = Int(studio.settings.width), let height = Int(studio.settings.height),
              !model.allowsSize(width: width, height: height) else { return nil }
        return model.fittedSize(width: width, height: height)
    }

    private var sizePanel: some View {
        let correction = sizeCorrection
        let suggested = presets.first { $0.width == correction?.width && $0.height == correction?.height }
        let ratios = ["1:1", "4:3", "3:4", "3:2", "2:3", "16:9", "9:16"].filter { ratio in
            presets.contains { $0.ratio == ratio }
        }
        return VStack(alignment: .leading, spacing: 12) {
            Text("Aspect ratio").font(.headline)
            HStack(spacing: 4) {
                ForEach(ratios, id: \.self) { ratio in
                    Button {
                        if let choice = SizePreset.selectingRatio(ratio, from: presets,
                                                                  width: Int(studio.settings.width), height: Int(studio.settings.height)) {
                            apply(choice)
                        }
                    } label: {
                        VStack(spacing: 4) {
                            ratioShape(ratio).frame(height: 17)
                            Text(ratio).font(.caption2)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .modifier(PresetSelection(selected: preset?.ratio == ratio))
                    .accessibilityLabel(ratio)
                }
            }
            Text("Size").font(.headline)
            HStack(spacing: 5) {
                ForEach(presets.filter { $0.ratio == (preset?.ratio ?? suggested?.ratio ?? "1:1") }) { choice in
                    let exceeds = studio.selectedModel?.exceedsAdmissibleSquare(width: choice.width, height: choice.height) == true
                    Button { apply(choice) } label: {
                        HStack(spacing: 3) {
                            Text(["Small": "S", "Medium": "M", "Large": "L", "Extra large": "XL"][choice.name] ?? choice.name)
                            if exceeds {
                                Image(systemName: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(.orange)
                            }
                        }
                    }
                    .modifier(PresetSelection(selected: choice.id == preset?.id))
                    .accessibilityLabel(choice.label)
                    .accessibilityValue(exceeds ? SizePreset.memoryWarning : "")
                    .help(exceeds ? SizePreset.memoryWarning : choice.label)
                }
            }
            HStack {
                Text("Pixels").foregroundStyle(.secondary)
                Spacer()
                TextField("Width", text: $studio.settings.width).accessibilityLabel("Width").frame(width: 56)
                Text("×").accessibilityHidden(true)
                TextField("Height", text: $studio.settings.height).accessibilityLabel("Height").frame(width: 56)
                Button("Swap width and height", systemImage: "arrow.left.arrow.right") {
                    endEditing()
                    (studio.settings.width, studio.settings.height) = (studio.settings.height, studio.settings.width)
                }
                .labelStyle(.iconOnly)
                .accessibilityLabel("Swap width and height")
                .disabled(!canSwap)
            }
            if let model = studio.selectedModel, preset == nil {
                Text(model.dimensionHint).font(.caption).foregroundStyle(.secondary)
                if let size = correction {
                    Button("Use \(String(size.width)) × \(String(size.height))") {
                        endEditing()
                        studio.settings.width = String(size.width)
                        studio.settings.height = String(size.height)
                    }
                }
            }
            if let message = studio.imageAreaValidationMessage {
                Label(message, systemImage: "exclamationmark.triangle")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if tooLarge {
                Label(SizePreset.memoryWarning, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption).foregroundStyle(.orange)
            }
            if let model = studio.selectedModel, let width = Int(studio.settings.width), let height = Int(studio.settings.height),
               let note = SizePreset.qualityNote(for: model, width: width, height: height) {
                Text(note).font(.caption).foregroundStyle(.secondary)
            }
        }
        .textFieldStyle(.roundedBorder)
        .padding(14)
        .frame(width: 335)
    }

    private var canSwap: Bool {
        guard let model = studio.selectedModel, let width = Int(studio.settings.width), let height = Int(studio.settings.height) else { return false }
        if studio.capabilities == nil && !model.isQwen { return studio.validationMessage == nil }
        return model.allowsSize(width: height, height: width)
    }

    private func ratioShape(_ ratio: String) -> some View {
        let sides = ratio.split(separator: ":").compactMap { Double($0) }
        let x = sides.first ?? 1, y = sides.last ?? 1
        let scale = 17 / max(x, y)
        return RoundedRectangle(cornerRadius: 2)
            .strokeBorder(lineWidth: 1)
            .frame(width: x * scale, height: y * scale)
            .accessibilityHidden(true)
    }

    private var optionsPanel: some View {
        Form {
            if let fixed = studio.selectedModel?.fixedSteps {
                LabeledContent("Steps", value: "\(fixed) (fixed)")
            } else if let range = studio.selectedModel?.steps {
                TextField("Steps", text: $studio.settings.steps, prompt: Text("Automatic"))
                    .accessibilityLabel("Steps").help("\(range.min) to \(range.max)")
            }
            if studio.selectedModel?.guidance != nil {
                TextField("Guidance", text: $studio.settings.guidance, prompt: Text("Automatic"))
                    .accessibilityLabel("Guidance")
            }
            Toggle("Keep the same seed", isOn: $studio.settings.lockSeed)
                .accessibilityLabel("Keep the same seed")
            if studio.settings.lockSeed {
                TextField("Seed", text: $studio.settings.seed).accessibilityLabel("Seed")
                if studio.selectedModel?.model.lowercased() == CatalogModel.flux3 {
                    Text("Only the last eight seed digits affect this image.").font(.caption).foregroundStyle(.secondary)
                }
            }
            Text("The same seed and settings give the same image again.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .formStyle(.grouped)
        .frame(width: 310)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func apply(_ size: SizePreset) {
        endEditing()
        studio.settings.width = String(size.width)
        studio.settings.height = String(size.height)
    }

    private func endEditing() {
        // Commit a typed dimension before replacing both field values.
        NSApp.keyWindow?.makeFirstResponder(nil)
    }
}

private struct PresetSelection: ViewModifier {
    let selected: Bool

    func body(content: Content) -> some View {
        Group {
            if selected {
                content.buttonStyle(.borderedProminent).accessibilityAddTraits(.isSelected)
            } else {
                content.buttonStyle(.bordered)
            }
        }
    }
}

private struct PromptControlHover: ViewModifier {
    @State private var hovered = false

    func body(content: Content) -> some View {
        content.padding(.horizontal, 4)
            .padding(.vertical, 3)
            .background(hovered ? Color.primary.opacity(0.08) : .clear, in: .rect(cornerRadius: 6))
            .onHover { hovered = $0 }
    }
}

struct ModelChoices: View {
    let studio: StudioModel

    var body: some View {
        ForEach(CatalogModel.qwenTurboFirst(studio.availableModels.filter(\.canGenerate), by: \.model)) { model in
            Toggle(model.name, isOn: Binding(
                get: { model.id == studio.selectedModel?.id },
                set: { _ in studio.chooseModel(model.id) }
            ))
            .help(model.highlights)
            .accessibilityHint(model.highlights)
        }
    }
}

#if DEBUG
/// Present the same items as a native menu without synthesizing input.
struct ReviewModelMenu<Items: View>: NSViewRepresentable {
    let items: Items

    func makeNSView(context: Context) -> Anchor {
        let view = Anchor()
        view.menuToShow = NSHostingMenu(rootView: items)
        return view
    }

    func updateNSView(_ view: Anchor, context: Context) {}

    final class Anchor: NSView {
        var menuToShow: NSMenu?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard window != nil, let menuToShow else { return }
            self.menuToShow = nil
            Task { @MainActor [weak self] in
                guard let self, window != nil else { return }
                menuToShow.popUp(positioning: nil, at: NSPoint(x: 0, y: bounds.maxY), in: self)
            }
        }
    }
}
#endif

/// The multiline field's AppKit editor receives Return before SwiftUI shortcuts.
private struct PromptReturnKey: NSViewRepresentable {
    let active: Bool
    let create: () -> Void

    func makeNSView(context: Context) -> MonitorView { MonitorView() }

    func updateNSView(_ view: MonitorView, context: Context) {
        view.active = active
        view.create = create
    }

    final class MonitorView: NSView {
        var active = false
        var create: (() -> Void)?
        private var monitor: Any?

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            super.viewWillMove(toWindow: newWindow)
            if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
            guard newWindow != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, self.active, event.window === self.window,
                      [36, 76].contains(event.keyCode) else { return event }
                guard let editor = self.window?.firstResponder as? NSTextView, !editor.hasMarkedText() else { return event }
                if event.modifierFlags.contains(.option) {
                    editor.insertNewlineIgnoringFieldEditor(nil)
                } else {
                    self.create?()
                }
                return nil
            }
        }
    }
}
