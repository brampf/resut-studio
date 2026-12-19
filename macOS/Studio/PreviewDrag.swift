import AppKit
import ResutStudioCore
import SwiftUI
import UniformTypeIdentifiers

struct PreviewDrag: NSViewRepresentable {
    let image: NSImage
    let output: VerifiedImage
    let filename: String

    func makeNSView(context: Context) -> DragView { DragView() }

    func updateNSView(_ view: DragView, context: Context) {
        view.image = image
        view.promise = PNGPromise(output: output, filename: filename)
    }

    final class DragView: NSView, NSDraggingSource {
        var image: NSImage?
        fileprivate var promise: PNGPromise?

        override func hitTest(_ point: NSPoint) -> NSView? {
            if let event = NSApp.currentEvent,
               event.type == .rightMouseDown || (event.type == .leftMouseDown && event.modifierFlags.contains(.control)) {
                // Let the SwiftUI canvas present its context menu.
                return nil
            }
            return super.hitTest(point)
        }

        override func mouseDown(with event: NSEvent) {}

        override func mouseDragged(with event: NSEvent) {
            guard let image, let promise else { return }
            let provider = NSFilePromiseProvider(fileType: UTType.png.identifier, delegate: promise)
            // AppKit keeps the provider for the drop. Keep its weak delegate alive with it.
            provider.userInfo = promise
            let item = NSDraggingItem(pasteboardWriter: provider)
            item.setDraggingFrame(bounds, contents: image)
            beginDraggingSession(with: [item], event: event, source: self)
        }

        func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext)
            -> NSDragOperation {
            .copy
        }
    }
}

private final class PNGPromise: NSObject, NSFilePromiseProviderDelegate {
    private let output: VerifiedImage
    private let filename: String

    init(output: VerifiedImage, filename: String) {
        self.output = output
        self.filename = filename
    }

    func filePromiseProvider(_ filePromiseProvider: NSFilePromiseProvider, fileNameForType fileType: String) -> String {
        filename
    }

    func operationQueue(for filePromiseProvider: NSFilePromiseProvider) -> OperationQueue {
        let queue = OperationQueue()
        queue.qualityOfService = .utility
        return queue
    }

    func filePromiseProvider(_ filePromiseProvider: NSFilePromiseProvider, writePromiseTo url: URL,
                             completionHandler: @escaping (Error?) -> Void) {
        do {
            try output.save(to: url)
            completionHandler(nil)
        } catch {
            completionHandler(error)
        }
    }
}
