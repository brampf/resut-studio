import ResutStudioCore
import SwiftUI

/// Measure the actual split-view detail. A detached NavigationSplitView defers
/// creating its columns and would report zero even with an oversized detail.
@main @MainActor
struct WindowLayout {
    static func main() async throws {
        guard let profile = ProcessInfo.processInfo.environment["RESUT_STUDIO_REVIEW_PROFILE"] else {
            fatalError("Run through tools/check-window-layout.sh with an isolated mock profile.")
        }
        let scenario = URL(filePath: profile).appending(path: "data/scenario")
        let studio = StudioModel()
        await studio.connect()
        await studio.models.waitForInventory()
        precondition(studio.availableModels.count == 5 && studio.daemon?.state == .ready)
        studio.prompt = "A pear"
        (studio.settings.width, studio.settings.height) = ("1280", "720")

        func measure(_ name: String) -> [CGSize] {
            var results = [CGSize]()
            for compact in [false, true] {
                let viewport = compact ? CGSize(width: 780, height: 560) : CGSize(width: 1180, height: 760)
                let detail = NSHostingController(rootView: StudioDetail(studio: studio, compact: compact))
                let minimum = detail.sizeThatFits(in: .zero)
                let ideal = detail.view.fittingSize
                precondition(detail.sizeThatFits(in: viewport) == viewport, name)
                precondition(minimum.height <= viewport.height && ideal.height <= viewport.height, name)
                // Force the geometry reader to lay out the contents at real detail widths.
                let area = compact ? CGSize(width: 490, height: 500) : CGSize(width: 940, height: 708)
                detail.view.frame = CGRect(origin: .zero, size: area)
                detail.view.layoutSubtreeIfNeeded()
                precondition(detail.view.frame.size == area, name)
                results += [minimum, ideal]
            }
            // Also catch a reintroduced vertical fixedSize on a wrapping bar message.
            let bar = NSHostingController(rootView: PromptBar(studio: studio))
            let narrow = bar.sizeThatFits(in: CGSize(width: 490, height: 500))
            precondition(bar.sizeThatFits(in: .zero).height <= narrow.height, name)
            print(name, "minimum and ideal", results[0], results[1], "narrow bar", narrow.height)
            return results
        }

        let baseline = measure("ready")
        guard let qwenID = studio.availableModels.first(where: { $0.model == CatalogModel.qwenTurbo })?.id,
              let firstModelID = studio.availableModels.first?.id else {
            fatalError("Expected the mock model catalog to include Qwen Turbo.")
        }
        studio.chooseModel(qwenID)
        precondition(studio.sizeNotice != nil && studio.settings.height == "736")
        precondition(measure("adjustment") == baseline)
        studio.settings.height = "720"
        precondition(studio.sizeNotice == nil && studio.validationMessage != nil)
        precondition(measure("validation") == baseline)
        studio.settings.height = "736"
        precondition(measure("terms") == baseline)
        // A saved, zero-padded input produces an adjustment longer than the viewport.
        studio.settings.height = String(repeating: "0", count: 1600) + "720"
        studio.chooseModel(firstModelID)
        studio.chooseModel(qwenID)
        let wrapping = NSHostingController(rootView: PromptBar(studio: studio))
        let full = wrapping.sizeThatFits(in: CGSize(width: 490, height: 10000))
        precondition(full.width <= 490 && full.height > 560 && measure("long adjustment") == baseline)
        studio.settings.height = "768"
        precondition(studio.beginModelMaintenance() && studio.createBlocker != nil)
        precondition(measure("maintenance") == baseline)
        studio.endModelMaintenance()

        try "qwen-turbo-slow".write(to: scenario, atomically: true, encoding: .utf8)
        let job = Task { await studio.generate() }
        let deadline = ContinuousClock.now.advanced(by: .seconds(10))
        while studio.remainingTime == nil && ContinuousClock.now < deadline { await Task.yield() }
        precondition(studio.remainingTime != nil && measure("drawing") == baseline)
        await studio.cancel()
        await job.value
        precondition(studio.creationCancelled && measure("cancelled") == baseline)
        await studio.models.waitForInventory()
        try "models-cache".write(to: scenario, atomically: true, encoding: .utf8)
        await studio.models.recheck(using: studio)
        precondition(studio.modelNotice != nil && measure("model unavailable") == baseline)
        guard let fluxID = studio.availableModels.first(where: { $0.model == CatalogModel.flux3 })?.id else {
            fatalError("Expected the mock model catalog to include FLUX 3.")
        }
        studio.chooseModel(fluxID)
        precondition(studio.selectedModel?.promptHint != nil && measure("prompt hint") == baseline)
        try "flux3-prompt".write(to: scenario, atomically: true, encoding: .utf8)
        await studio.generate()
        precondition(studio.error != nil && measure("error") == baseline)
        await studio.models.waitForInventory()
    }
}
