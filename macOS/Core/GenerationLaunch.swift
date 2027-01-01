import Foundation
import os

/// One Create action owns preparation and submission until its outcome arrives.
public final class GenerationLaunch: Sendable {
    private enum State { case preparing, submitting, cancelled }
    private let state = OSAllocatedUnfairLock(initialState: State.preparing)

    public init() {}

    @discardableResult
    public func cancelBeforeSubmission() -> Bool {
        state.withLock {
            guard $0 != .submitting else { return false }
            $0 = .cancelled
            return true
        }
    }

    public func checkCancellation() throws {
        if state.withLock({ $0 == .cancelled }) { throw CancellationError() }
        try Task.checkCancellation()
    }

    func claimSubmission() throws {
        try state.withLock {
            guard $0 == .preparing else { throw CancellationError() }
            $0 = .submitting
        }
    }
}

public struct CreationStatus {
    public let canCancel: Bool
    public let jobToCancelOnStop: String?

    public init(generating: Bool, jobID: String?, state: JobState?, cancelling: Bool) {
        canCancel = generating && !cancelling && state?.isTerminal != true
        jobToCancelOnStop = canCancel ? jobID : nil
    }

    public var stopMessage: String {
        jobToCancelOnStop == nil
            ? "Running and queued jobs finish first. Then the Engine stops."
            : "This cancels the image you are creating. Other jobs finish first."
    }
}

public struct ImageSelection {
    public struct RunningImage: Identifiable {
        public let id = UUID()
        public let prompt: String
        public let modelID: String
        public let settings: ModelSettings

        public func completed(request: GenerationRequest, jobID: String, at date: Date, preview: Data?) -> PromptHistoryEntry {
            PromptHistoryEntry(request: request, lockSeed: settings.lockSeed, jobID: jobID,
                               completedAt: date, preview: preview, id: id)
        }
    }

    private enum Target { case newImage, running, history(PromptHistoryEntry) }
    private var target = Target.newImage
    public private(set) var running: RunningImage?
    public private(set) var revision = 0
    public private(set) var promptNotice: String?

    public init() {}

    public var showingCreation: Bool {
        if case .running = target { return true }
        return false
    }

    // Keep the displayed entry even if a background result pushes it past the history limit.
    public var historyEntry: PromptHistoryEntry? {
        if case .history(let entry) = target { return entry }
        return nil
    }
    public var historyID: UUID? { historyEntry?.id }
    public var rowID: UUID? { showingCreation ? running?.id : historyID }

    public func frameSize(in area: CGSize, imageSize: CGSize) -> CGSize {
        let size = historyEntry.map { CGSize(width: $0.width, height: $0.height) } ?? imageSize
        guard size.width > 0, size.height > 0, area.width > 0, area.height > 0 else { return .zero }
        let scale = min(area.width / size.width, area.height / size.height)
        return CGSize(width: size.width * scale, height: size.height * scale)
    }

    // A → B → A still invalidates the first request for A.
    public func acceptsHistoryImage(_ requestRevision: Int) -> Bool {
        historyID != nil && revision == requestRevision
    }

    @discardableResult
    public mutating func begin(prompt: String, modelID: String, settings: ModelSettings) -> RunningImage {
        let image = RunningImage(prompt: prompt, modelID: modelID, settings: settings)
        running = image
        selectRunning()
        return image
    }

    public mutating func selectRunning() {
        guard running != nil else { return }
        target = .running
        revision += 1
        promptNotice = nil
    }

    public mutating func select(_ entry: PromptHistoryEntry?, warnings: [String] = []) {
        target = entry.map(Target.history) ?? .newImage
        revision += 1
        promptNotice = warnings.lazy.compactMap(Self.promptWarning).first
    }

    public mutating func useDisplayedSettings(outputPrompt: String, effective: EffectiveSettings?,
                                              models: [ModelCapability], live: Bool, current: ModelSettings)
        -> (prompt: String, model: ModelCapability?, settings: ModelSettings, notice: String?, skipped: [String])? {
        let entry = historyEntry
        guard !showingCreation, entry != nil || effective != nil else { return nil }
        defer { select(nil) }
        let prompt = entry?.prompt ?? outputPrompt
        var values = current
        if let effective, entry?.precision == nil || entry?.precision == "bf16" {
            values.width = String(effective.width)
            values.height = String(effective.height)
            let id = "\(effective.model)@\(effective.revision)"
            if let model = models.first(where: { $0.id == id && $0.canGenerate }) {
                values.steps = String(effective.steps)
                values.guidance = model.guidance == nil ? "" : String(effective.guidance)
                values.seed = effective.seed
                values.lockSeed = true
                let skipped = values.reconcile(with: model, live: live)
                return (prompt, model, values, nil, skipped)
            }
        } else if let entry {
            if let restored = entry.restoredSettings(in: models, live: live, keepSeed: true) {
                return (prompt, restored.model, restored.settings, restored.notice, restored.skipped)
            }
            values.width = String(entry.width)
            values.height = String(entry.height)
        }
        return (prompt, nil, values, "This model is unavailable.", [])
    }

    /// Only replace the canvas if the job is selected at delivery time.
    @discardableResult
    public mutating func finish(saved: PromptHistoryEntry?, warnings: [String] = []) -> Bool {
        running = nil
        guard showingCreation else { return false }
        select(saved, warnings: warnings)
        return true
    }

    public mutating func stop(failure: String?) -> (notice: String?, cancelled: Bool) {
        let selected = finish(saved: nil)
        guard let failure else { return (nil, selected) }
        return (selected ? failure : "The image in progress failed. " + failure, false)
    }

    static func promptWarning(_ warning: String) -> String? {
        warning == "prompt_truncated" || warning.hasPrefix("prompt_truncated:")
            ? "This model read only the beginning of your description. Shorten it, or put the most important things first."
            : nil
    }

    public mutating func dismissPromptNotice() {
        promptNotice = nil
    }
}

public struct DrawingProgress {
    public let fraction: Double
    public let caption: String
    public let stepLabel: String

    public init?(_ steps: JobEvent.Progress?) {
        guard steps?.kind == .steps, let count = steps?.completed, let total = steps?.total,
              total > 0, (0...total).contains(count) else { return nil }
        fraction = Double(count) / Double(total)
        caption = "Step \(count) of \(total)"
        stepLabel = "\(count) of \(total) steps complete"
    }
}

extension JobMeasurement {
    public func appearsInPerformanceSummary(hasDuration: Bool) -> Bool {
        guard observation.availability != .unavailable, observation.value != nil else { return false }
        return switch metric {
        case "total_time", "wall_time": !hasDuration && stage == nil
        case "peak_memory", "admission_peak": true
        case "mlx_model_load_peak_bytes":
            // Staged loading can allocate nothing during the separate load phase.
            observation.availability != .measured || observation.value != 0
        default: false
        }
    }
}

public func studioDuration(_ duration: Duration, locale: Locale = .autoupdatingCurrent) -> String {
    let seconds = max(0, duration.components.seconds)
    let format = IntegerFormatStyle<Int64>.number.locale(locale)
    let hours = seconds / 3600
    let minutes = seconds / 60 % 60
    return [
        hours > 0 ? "\(hours.formatted(format)) h" : nil,
        minutes > 0 ? "\(minutes.formatted(format)) min" : nil,
        "\((seconds % 60).formatted(format)) s"
    ].compactMap { $0 }.joined(separator: " ")
}

/// Revision 1 defines progress kinds but leaves stage identifiers open.
/// Use steps for new drawing stages while keeping setup and decoding separate.
public enum GenerationStage: String, Sendable {
    case switching = "Switching model…"
    case loading = "Loading model…"
    case prompt = "Reading prompt…"
    case drawing = "Creating image…"
    case finishing = "Finishing image…"
    case other = "Working…"

    public init(_ identifier: String, progress: JobEvent.Progress.Kind? = nil) {
        switch identifier {
        case "model_unload": self = .switching
        case "model_load", "load": self = .loading
        case "text_encoder": self = .prompt
        case "denoiser", "denoise": self = .drawing
        case "png": self = .finishing
        default: self = progress == .steps ? .drawing : .other
        }
    }
}

extension JobEvent.Event {
    public var generationStage: GenerationStage {
        GenerationStage(stage ?? "", progress: progress?.kind)
    }

    public var drawingSteps: JobEvent.Progress? {
        guard type == .progress, progress?.kind == .steps, generationStage == .drawing else { return nil }
        return progress
    }
}

/// Sample only completed steps in one uninterrupted stage. Queueing, loading,
/// reconnects and final decoding are outside this estimate.
public struct StepEstimate: Sendable {
    public static let hint = "Based on completed drawing steps. Excludes final decoding and saving."

    private var start: (stage: String, completed: Int, total: Int, timestamp: UInt64)?
    public private(set) var label: String?

    public init() {}

    public mutating func update(_ event: JobEvent) {
        label = nil
        guard let progress = event.event.drawingSteps, let stage = event.event.stage,
              let count = progress.completed, let total = progress.total,
              count >= 0, count < total else {
            start = nil
            return
        }
        let now = event.timestampUnixMs
        guard let start, start.stage == stage, start.total == total,
              now > start.timestamp, count > start.completed else {
            start = (stage, count, total, now)
            return
        }
        let steps = count - start.completed
        guard steps >= 2 else { return }
        let seconds = Double(now - start.timestamp) / 1000 / Double(steps) * Double(total - count)
        guard seconds >= 1 else { return }
        label = seconds < 60 ? "Under a minute left" :
            "About \((seconds / 60).rounded().formatted()) min left"
    }
}
