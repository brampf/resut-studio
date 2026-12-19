import AppKit
import ResutStudioCore
import SwiftUI

@main
struct ResutStudioApp: App {
    @NSApplicationDelegateAdaptor(StudioAppDelegate.self) private var appDelegate

    var body: some Scene {
        let studio = appDelegate.studio
        Window("Resut Studio", id: "studio") {
            StudioWindow(studio: studio)
                .background(StudioWindowSizing(reviewSize: studio.reviewWindowSize))
                .preferredColorScheme(studio.reviewAppearance)
        }
        .defaultSize(width: 1180, height: 760)
        .windowToolbarStyle(.unified)
        .commands { StudioCommands(studio: studio) }

        Window("Models", id: "models") { ModelsView(studio: studio).preferredColorScheme(studio.reviewAppearance) }
            .defaultSize(width: 740, height: 650)

        Settings {
            EngineSettings(studio: studio).preferredColorScheme(studio.reviewAppearance)
        }
    }
}

private struct StudioWindowSizing: NSViewRepresentable {
    let reviewSize: CGSize?

    func makeNSView(context: Context) -> SizingView { SizingView() }

    func updateNSView(_ view: SizingView, context: Context) {
        view.reviewSize = reviewSize
        view.configure()
    }

    final class SizingView: NSView {
        var reviewSize: CGSize?
        private weak var configuredWindow: NSWindow?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            configure()
        }

        func configure() {
            guard let window, configuredWindow !== window else { return }
            configuredWindow = window
            // Run after SwiftUI has applied the window's restored frame.
            DispatchQueue.main.async { [weak self, weak window] in
                guard let self, let window, self.window === window else { return }
                window.minSize = CGSize(width: 780, height: 560)
                if let size = self.reviewSize {
                    window.setFrame(CGRect(origin: window.frame.origin, size: size), display: true)
                }
            }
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
