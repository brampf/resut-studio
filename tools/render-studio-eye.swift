import AppKit
import SwiftUI

@main
struct RenderStudioEye {
    @MainActor static func main() throws {
        let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for scheme in [ColorScheme.light, .dark] {
            for opening in [0.0, 0.5, 1.0] {
                let renderer = ImageRenderer(content: StudioEye(progress: opening)
                    .padding(12)
                    .background(scheme == .dark ? Color.black : Color.white)
                    .environment(\.colorScheme, scheme))
                renderer.scale = 2
                guard let image = renderer.cgImage,
                      let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
                    throw CocoaError(.fileWriteUnknown)
                }
                let appearance = scheme == .light ? "light" : "dark"
                try png.write(to: directory.appendingPathComponent("\(appearance)-\(opening).png"))
            }
        }
    }
}
