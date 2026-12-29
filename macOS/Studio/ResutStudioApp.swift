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
            .defaultSize(width: studio.reviewSmallWindow ? 620 : 740, height: studio.reviewSmallWindow ? 470 : 690)

        Settings {
            StudioSettings(studio: studio).preferredColorScheme(studio.reviewAppearance)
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
        Task { await studio.becameActive() }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard studio.models.operation != nil else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = "A model operation is still running."
        if studio.models.operation?.isDownload == true {
            alert.informativeText = "Studio will cancel the model change. Downloaded files are kept."
            alert.addButton(withTitle: "Cancel Model Change and Quit")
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
