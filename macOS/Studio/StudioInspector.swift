import ResutStudioCore
import SwiftUI

struct StudioInspector: View {
    let studio: StudioModel
    @State private var showTechnicalDetails = false

    var body: some View {
        Form {
            if studio.result != nil || studio.selectedHistory != nil {
                if !studio.displayedPrompt.isEmpty {
                    Section("Prompt") { Text(studio.displayedPrompt).textSelection(.enabled) }
                }
                Section("Image") {
                    if let model = studio.effective.map({ CatalogModel.displayName(of: $0.model) }) ?? studio.selectedHistory?.modelName {
                        LabeledContent("Model", value: model)
                    }
                    if let precision = studio.displayedPrecision {
                        LabeledContent("Precision", value: InstalledPrecision.label(precision))
                    }
                    if let width = studio.effective?.width ?? studio.selectedHistory?.width,
                       let height = studio.effective?.height ?? studio.selectedHistory?.height {
                        LabeledContent("Size", value: "\(width) × \(height)")
                    }
                    if let seed = studio.effective?.seed ?? studio.selectedHistory?.seed {
                        LabeledContent("Seed", value: seed).textSelection(.enabled)
                    }
                    Button("Use These Settings") { studio.useDisplayedSettings() }
                }
                if studio.displayedDuration != nil || !performance.isEmpty {
                    Section("Performance") {
                        if let duration = studio.displayedDuration {
                            LabeledContent("Total time", value: studioDuration(duration))
                        }
                        ForEach(performance, id: \.offset) { _, sample in
                            LabeledContent(measurementName(sample.metric), value: measurementValue(sample))
                        }
                    }
                }
                if let reproduction = studio.reproduction {
                    Section("Reproduce") {
                        Button("Copy Command") { studio.copy(reproduction.invocation) }
                        Button("Copy Request") { studio.copy(reproduction.requestJSON) }
                    }
                }
                if let result = studio.result {
                    Section {
                        DisclosureRow(isExpanded: $showTechnicalDetails, label: Text("Technical Details"))
                        if showTechnicalDetails { technicalDetails(result) }
                    }
                }
            } else {
                Text("Details appear when the image is finished.").foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .accessibilityLabel("Details")
    }

    private var performance: [(offset: Int, element: JobMeasurement)] {
        Array((studio.measurements ?? []).enumerated()).filter {
            switch $0.element.metric {
            case "total_time", "wall_time": studio.displayedDuration == nil
            case "peak_memory", "mlx_model_load_peak_bytes", "admission_peak": true
            default: false
            }
        }
    }

    @ViewBuilder
    private func technicalDetails(_ result: GenerationResult) -> some View {
        if let settings = result.outcome.effectiveSettings {
            LabeledContent("Model", value: settings.model)
            LabeledContent("Model revision", value: settings.revision)
            LabeledContent("Size", value: "\(settings.width) × \(settings.height)")
            LabeledContent("Seed", value: settings.seed)
            LabeledContent("Profile", value: settings.profile)
            LabeledContent("Steps", value: settings.steps.formatted())
            if !CatalogModel.isQwenRepository(settings.model) {
                LabeledContent("Guidance", value: settings.guidance.formatted())
            }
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
        LabeledContent("Job ID", value: result.jobId)
        LabeledContent("Engine", value: "\(result.engine.engineVersion) · \(result.engine.variant)")
        LabeledContent("Engine commit", value: result.engine.gitCommit)
        if let digest = result.engine.binarySha256 { LabeledContent("Engine SHA-256", value: digest) }
        if let digest = result.outcome.outputs?.first(where: { $0.mediaType == "image/png" })?.sha256 {
            LabeledContent("PNG SHA-256", value: digest)
        }
        if let warnings = result.outcome.warnings, !warnings.isEmpty {
            LabeledContent("Engine warnings", value: warnings.joined(separator: "\n"))
        }
        if let elapsed = studio.displayedDuration {
            LabeledContent("Reported elapsed", value: studioDuration(elapsed))
        }
        if let samples = studio.measurements, !samples.isEmpty {
            ForEach(Array(samples.enumerated()), id: \.offset) { _, sample in
                let stage = sample.stage.flatMap { name -> String? in
                    switch GenerationStage(name) {
                    case .switching: "Model switch"
                    case .loading: "Model load"
                    case .prompt: "Prompt processing"
                    case .drawing: "Image creation"
                    case .finishing: "Image finishing"
                    case .other: nil
                    }
                }
                LabeledContent([sample.metric, stage].compactMap { $0 }.joined(separator: " · "),
                               value: measurementValue(sample, technical: true))
                if let reason = sample.observation.reason {
                    Text(reason).foregroundStyle(.secondary).font(.caption)
                }
                Text("\(sample.source) · \(sample.unit)").font(.caption).foregroundStyle(.secondary)
            }
        } else {
            Text("No measurements reported").foregroundStyle(.secondary)
        }
    }

    private func measurementName(_ metric: String) -> String {
        switch metric {
        case "total_time": "Total time"
        case "wall_time": "Elapsed time"
        case "admission_peak": "Memory needed"
        case "peak_memory": "Peak memory"
        case "mlx_model_load_peak_bytes": "Memory while loading"
        default: metric
        }
    }

    private func measurementValue(_ measurement: JobMeasurement, technical: Bool = false) -> String {
        guard let value = measurement.observation.value else { return "Unavailable" }
        let display = switch measurement.unit {
        case "nanoseconds": "\((value / 1_000_000).formatted()) ms"
        case "bytes":
            if technical {
                Int64(exactly: value).map { "\($0.formatted()) bytes" } ?? "\(value) bytes"
            } else {
                Int64(exactly: value).flatMap(UInt64.init(exactly:)).map(ModelStorageText.bytes) ?? "\(value) bytes"
            }
        case "ratio": value.formatted(.percent)
        default: value.formatted()
        }
        return measurement.observation.availability == .estimated ? "\(display) (estimated)" : display
    }
}
