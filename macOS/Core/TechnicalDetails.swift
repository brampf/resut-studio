import Foundation

/// A presentation of one result. Keep the original samples in order for explicit export.
public struct TechnicalDetails {
    public struct Row {
        public let label: String
        public let text: String
        public let hash: String?
        public var value: String { text + (hash ?? "") }
        public let secondary: String?
        public let help: String
        private let full: String?
        public var fullValue: String { full ?? value }
        public let indented: Bool

        init(_ label: String, _ text: String = "", hash: String? = nil, secondary: String? = nil, help: String? = nil,
             full: String? = nil, indented: Bool = false) {
            self.label = label
            self.text = text
            self.hash = hash
            self.secondary = secondary
            self.help = help ?? full ?? ""
            self.full = full
            self.indented = indented
        }

        var line: String { "\(label): \(fullValue)" + (secondary.map { " (\($0))" } ?? "") }
    }

    public struct Part {
        public let name: String
        public let weights: String
        public let math: String
        public let sums: String
        public var sentence: String { "\(name), weights \(weights), math \(math), sums \(sums)." }
    }

    private static let partNames = [("text_encoder", "Text"), ("denoiser", "Drawing"), ("scheduler", "Steps"),
                                    ("vae", "Decoder"), ("pixels", "Pixels")]
    public static let memoryCaption = "Planned values are estimates with a safety margin."
    public private(set) var time: [Row] = []
    public private(set) var memory: [Row] = []
    public private(set) var calculation: [Row] = []
    public private(set) var parts: [Part] = []
    public private(set) var optimizations: [Row] = []
    public private(set) var origin: [Row] = []
    public private(set) var notes: [String] = []
    private let result: GenerationResult
    private let locale: Locale

    public init(_ result: GenerationResult, locale: Locale = .autoupdatingCurrent) {
        self.result = result
        self.locale = locale
        let available = (result.outcome.measurements ?? []).filter {
            $0.observation.availability != .unavailable && ($0.observation.value ?? -1) >= 0
        }
        let timing = Self.times(available, locale: locale)
        time = timing.rows
        memory = Self.memoryRows(available, locale: locale)
        let engine = result.engine
        origin.append(Row("Engine", "\(engine.engineVersion) · ", hash: String(engine.gitCommit.prefix(8)),
                          full: "\(engine.engineVersion) · \(engine.gitCommit)"))
        if let settings = result.outcome.effectiveSettings {
            let scheduled = settings.steps.formatted(.number.locale(locale))
            if settings.model.lowercased() == "tongyi-mai/z-image-turbo",
               timing.drawingSteps > 0, timing.drawingSteps < settings.steps {
                let calculated = timing.drawingSteps.formatted(.number.locale(locale))
                calculation.append(Row("Steps", "\(scheduled), \(calculated) calculated",
                                       help: "The last step changes nothing, so the Engine skips it."))
            } else {
                calculation.append(Row("Steps", scheduled))
            }
            if !CatalogModel.isQwenRepository(settings.model) {
                calculation.append(Row("Guidance", settings.guidance.formatted(.number.locale(locale))))
            }
            let scheduler = settings.scheduler
            let name = scheduler.replacingOccurrences(of: "-", with: "_")
            let euler = name.hasSuffix("_euler") || name == "flow_match_euler_discrete"
            calculation.append(Row("Scheduler", euler ? "Euler" : scheduler, help: scheduler,
                                   full: euler ? "Euler (\(scheduler))" : scheduler))
            func precision(_ value: String) -> String {
                switch value {
                case "f32": "FP32"
                case "f16": "FP16"
                default: value.uppercased()
                }
            }
            for (key, name) in Self.partNames {
                guard let part = settings.precision.first(where: { $0.component == key }) else { continue }
                parts.append(Part(name: name, weights: precision(part.weights), math: precision(part.arithmetic),
                                  sums: part.accumulator.map(precision) ?? "—"))
            }
            for (key, enabled) in settings.optimizations.sorted(by: { $0.key < $1.key }) {
                let words = key.split { "_-.".contains($0) }.joined(separator: " ")
                optimizations.append(Row(words.prefix(1).uppercased() + words.dropFirst(), enabled ? "On" : "Off"))
            }
            origin.append(Row("Model version", hash: String(settings.revision.prefix(8)), full: settings.revision))
        }
        func checksum(_ label: String, _ digest: String) -> Row {
            let short = digest.count > 12 ? "\(digest.prefix(6))…\(digest.suffix(6))" : digest
            return Row(label, hash: short, full: digest)
        }
        if let image = result.outcome.outputs?.first(where: { $0.mediaType == "image/png" }) {
            origin.append(checksum("Image checksum", image.sha256))
        }
        if let digest = engine.binarySha256 { origin.append(checksum("Engine checksum", digest)) }
        origin.append(Row("Job", result.jobId, help: result.jobId))
        for warning in result.outcome.warnings ?? [] {
            let note = ImageSelection.promptWarning(warning) ?? Self.withoutPaths(warning)
            if !notes.contains(note) { notes.append(note) }
        }
    }

    private static func formattedTime(_ seconds: Double, locale: Locale) -> String {
        let tenths = (max(0, seconds) * 10).rounded()
        if tenths < 100 {
            return (tenths / 10).formatted(.number.precision(.fractionLength(1)).locale(locale)) + " s"
        }
        let whole = Int64(exactly: seconds.rounded()) ?? Int64.max
        return studioDuration(.seconds(whole), locale: locale)
    }

    private static func times(_ samples: [JobMeasurement], locale: Locale) -> (rows: [Row], drawingSteps: Int) {
        var durations: [String: Double] = [:]
        var steps: [Double] = []
        for sample in samples where sample.unit == "nanoseconds" {
            guard let value = sample.observation.value else { continue }
            let stage: String
            switch sample.metric {
            case "stage_time", "stage_time_ns", "stage_duration", "stage_duration_ns", "duration", "duration_ns",
                 "stage_wall_time", "stage_wall_time_ns", "wall_time", "elapsed_ns":
                guard let name = sample.stage else { continue }
                stage = name
            default: stage = sample.metric
            }
            if stage.hasPrefix("denoising_step_"), UInt(stage.dropFirst("denoising_step_".count)) != nil {
                steps.append(value)
            } else {
                durations[stage, default: 0] += value
            }
        }
        func duration(_ ns: Double) -> String {
            formattedTime(ns / 1e9, locale: locale)
        }
        var rows: [Row] = []
        func add(_ label: String, _ stages: [String], minimum: Double = 0) {
            let values = stages.compactMap { durations[$0] }
            let sum = values.reduce(0, +)
            if !values.isEmpty, sum >= minimum, Int64(exactly: sum.rounded()) != nil {
                rows.append(Row(label, duration(sum)))
            }
        }
        add("Waiting", ["queue", "queue_wait", "model_unload"], minimum: 100_000_000)
        if samples.contains(where: { $0.metric == "model_cache_hit" && $0.observation.value == 1 }) {
            rows.append(Row("Loading the model", "already loaded"))
        } else {
            add("Loading the model", ["model_load"])
        }
        add("Reading the description", ["text_encoder"])
        let sum = steps.reduce(0, +)
        if !steps.isEmpty, Int64(exactly: sum.rounded()) != nil {
            steps.sort()
            let median = (steps[(steps.count - 1) / 2] + steps[steps.count / 2]) / 2
            let count = steps.count.formatted(.number.locale(locale))
            rows.append(Row("Drawing", duration(sum),
                            secondary: "\(count) \(steps.count == 1 ? "step" : "steps"), \(duration(median)) each"))
        }
        add("Finishing", ["vae", "pixels", "png"])
        return (rows, steps.count)
    }

    private static func memoryRows(_ samples: [JobMeasurement], locale: Locale) -> [Row] {
        let fields = [("estimated_peak_bytes", "Planned"), ("resident_weights_bytes", "Model"),
                      ("activation_allowance_bytes", "Workspace"), ("estimated_headroom_bytes", "Left over"),
                      ("retained_other_model_bytes", "Other models kept"),
                      ("unloaded_other_model_bytes", "Other models unloaded"),
                      ("process_peak_rss_bytes", "Engine peak"), ("os_swap_used_bytes", "Swap on this Mac")]
        return fields.compactMap { metric, label in
            let sample = samples.first {
                $0.unit == "bytes" && ($0.metric == metric ||
                    (metric == "unloaded_other_model_bytes" && $0.metric == "evicted_other_model_bytes"))
            }
            guard let sample,
                  let value = sample.observation.value, let bytes = Int64(exactly: value),
                  bytes > 0 || !metric.hasSuffix("_other_model_bytes") else { return nil }
            let text = bytes.formatted(.byteCount(style: .file, allowedUnits: bytes < 1_000_000_000 ? .mb : .gb,
                                                  spellsOutZero: false).locale(locale))
            let help = metric == "process_peak_rss_bytes"
                ? "Highest memory use since the Engine was turned on, not only for this image."
                : sample.observation.reason.map(withoutPaths)
            return Row(label, text, help: help, indented: metric == "resident_weights_bytes" || metric == "activation_allowance_bytes")
        }
    }

    public static func performance(_ samples: [JobMeasurement], duration: Duration?,
                                   locale: Locale = .autoupdatingCurrent) -> [Row] {
        var rows = duration.map { [Row("Total time", formattedTime($0 / .seconds(1), locale: locale))] } ?? []
        for sample in samples where sample.appearsInPerformanceSummary(hasDuration: duration != nil) {
            guard let value = sample.observation.value else { continue }
            let name = switch sample.metric {
            case "total_time": "Total time"
            case "wall_time": "Elapsed time"
            case "admission_peak": "Memory needed"
            case "peak_memory": "Peak memory"
            default: "Memory while loading"
            }
            let display: String
            switch sample.unit {
            case "nanoseconds" where sample.metric == "total_time": display = formattedTime(value / 1e9, locale: locale)
            case "nanoseconds": display = (value / 1e6).formatted(.number.locale(locale)) + " ms"
            case "bytes":
                guard let bytes = Int64(exactly: value), bytes >= 0 else { continue }
                display = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
            case "ratio": display = value.formatted(.percent.locale(locale))
            default: display = value.formatted(.number.locale(locale))
            }
            let suffix = sample.observation.availability == .estimated ? " (estimated)" : ""
            rows.append(Row(name, display + suffix, help: sample.observation.reason.map(withoutPaths)))
        }
        return rows
    }

    public func plainText(prompt: String, precision: String?, duration: Duration?) -> String {
        var groups: [String] = []
        func group(_ name: String, _ lines: [String]) {
            if !lines.isEmpty { groups.append(([name] + lines).joined(separator: "\n")) }
        }
        if !prompt.isEmpty { group("Prompt", [Self.withoutPaths(prompt)]) }
        if let s = result.outcome.effectiveSettings {
            let name = CatalogModel.displayName(of: s.model)
            var image = ["Model: " + (name == s.model ? name : "\(name) (\(s.model))")]
            if let precision { image.append("Precision: \(InstalledPrecision.label(precision))") }
            image += ["Size: \(s.width) × \(s.height)", "Seed: \(s.seed)", "Profile: \(s.profile)", "Hardware path: \(s.hardwarePath)"]
            group("Image", image)
        }
        let samples = result.outcome.measurements ?? []
        group("Performance", Self.performance(samples, duration: duration, locale: locale).map(\.line))
        group("Time", time.map(\.line))
        group("Memory", memory.isEmpty ? [] : memory.map(\.line) + [Self.memoryCaption])
        var settings = calculation.map(\.line) + parts.map(\.sentence) + optimizations.map(\.line)
        for part in result.outcome.effectiveSettings?.precision ?? [] {
            guard !Self.partNames.contains(where: { $0.0 == part.component }) else { continue }
            settings.append("\(part.component): \(part.weights), \(part.arithmetic), \(part.accumulator ?? "—")")
        }
        group("Calculation", settings)
        group("Origin", origin.map(\.line) + ["Engine variant: \(result.engine.variant)"])
        let originalWarnings = (result.outcome.warnings ?? []).map(Self.withoutPaths)
        group("Notes", notes + originalWarnings.filter { !notes.contains($0) })
        group("Measurements", samples.map { sample in
            let observation = sample.observation
            let value = observation.value.map { String($0) } ?? "null"
            let reason = observation.reason.map(Self.withoutPaths) ?? ""
            return "metric=\(sample.metric) stage=\(sample.stage ?? "") value=\(value) unit=\(sample.unit) "
                + "source=\(sample.source) availability=\(observation.availability.rawValue) reason=\(reason.debugDescription)"
        })
        return groups.joined(separator: "\n\n")
    }

    private static func withoutPaths(_ text: String) -> String {
        text.replacingOccurrences(of: #"(?<![\w/])(?:file://|~)?/[^\s/]\S*"#, with: "[path]", options: .regularExpression)
    }
}
