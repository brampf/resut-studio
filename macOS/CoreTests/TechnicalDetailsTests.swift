import Foundation
import XCTest
@testable import ResutStudioCore

final class TechnicalDetailsTests: XCTestCase {
    private func sample(_ metric: String, _ value: Double?, stage: String? = nil, unit: String = "nanoseconds",
                        reason: String? = nil) -> JobMeasurement {
        JobMeasurement(metric: metric, stage: stage, unit: unit, source: "fixture",
                       observation: .init(availability: value == nil ? .unavailable : reason == nil ? .measured : .estimated,
                                          value: value, reason: reason))
    }

    private func details(_ samples: [JobMeasurement]?, model: String = "black-forest-labs/FLUX.2-klein-4B",
                         steps: Int = 4, scheduler: String = "flow_match_euler_discrete",
                         warnings: [String] = [], locale: String = "en_US", outputs: [Artifact]? = nil) throws -> TechnicalDetails {
        let data = try Data(contentsOf: ContractTests.directory.appending(path: "generation-result.json"))
        let fixtures = try JSONDecoder().decode([ContractTests.Fixture].self, from: data)
        let success = try XCTUnwrap(fixtures.first { $0.label == "succeeded" })
        let base = try Wire.decode(GenerationResult.self, from: JSONEncoder().encode(success.instance))
        let settings = EffectiveSettings(
            model: model, revision: String(repeating: "a", count: 40),
            width: 1024, height: 768, seed: "000000000000002a", profile: "reference", steps: steps,
            guidance: 3.5, scheduler: scheduler,
            hardwarePath: "mlx_gpu", precision: ["pixels", "scheduler", "vae", "text_encoder", "denoiser"].map {
                .init(component: $0, weights: "bf16", arithmetic: "bf16", accumulator: "f32")
            }, optimizations: ["fast_attention": true])
        let result = GenerationResult(resultRevision: 1, engine: base.engine, jobId: base.jobId,
            outcome: .init(state: .succeeded, outputs: outputs ?? base.outcome.outputs, effectiveSettings: settings,
                           warnings: warnings, measurements: samples, error: nil), exitCode: 0)
        return TechnicalDetails(result, locale: Locale(identifier: locale))
    }

    func testTotalAndStageTimesRoundTogether() throws {
        for (identifier, short) in [("en_US", "4.8 s"), ("de_DE", "4,8 s")] {
            let locale = Locale(identifier: identifier)
            for (seconds, expected) in [(4.84, short), (9.96, "10 s"), (59.6, "1 min 0 s"), (142.6, "2 min 23 s")] {
                let total = TechnicalDetails.performance([], duration: .seconds(seconds), locale: locale)
                XCTAssertEqual(total.first?.value, expected)
                let restored = TechnicalDetails.performance([sample("total_time", seconds * 1e9)], duration: nil, locale: locale)
                XCTAssertEqual(restored.first?.value, expected)
                let d = try details([sample("model_load", seconds * 1e9)], locale: identifier)
                XCTAssertEqual(d.time.first?.value, expected)
            }
            XCTAssertEqual(studioDuration(.seconds(59.6), locale: locale), "59 s")
        }
    }

    func testFortyStepsBecomeOneDrawingRowAndRemainInCopy() throws {
        var samples = [sample("stage_time", 60e6, stage: "queue"), sample("stage_time", 40e6, stage: "model_unload"),
                       sample("stage_time", 10e9, stage: "model_load"), sample("stage_time", 2e9, stage: "text_encoder"),
                       sample("stage_time", 1e9, stage: "vae"), sample("stage_time", 0.4e9, stage: "pixels"),
                       sample("stage_time", 0.1e9, stage: "png")]
        for step in 1...40 {
            samples.append(sample("stage_time", step == 1 ? 23.4e9 : 3.4e9, stage: "denoising_step_\(step)"))
        }
        let d = try details(samples, model: CatalogModel.qwen, steps: 40, scheduler: "qwen_image_euler")
        XCTAssertEqual(d.time.map(\.label), ["Waiting", "Loading the model", "Reading the description", "Drawing", "Finishing"])
        XCTAssertEqual(d.time.map(\.value), ["0.1 s", "10 s", "2.0 s", "2 min 36 s", "1.5 s"])
        XCTAssertEqual(d.time[3].secondary, "40 steps, 3.4 s each")
        XCTAssertEqual(d.calculation.map(\.value), ["40", "Euler"])
        XCTAssertEqual(d.parts.map(\.name), ["Text", "Drawing", "Steps", "Decoder", "Pixels"])
        XCTAssertEqual(d.parts.first?.sentence, "Text, weights BF16, math BF16, sums FP32.")
        XCTAssertEqual(d.optimizations.first?.line, "Fast attention: On")
        let copy = d.plainText(prompt: "An owl\nin a tree", precision: "bf16", duration: .seconds(170))
        XCTAssertTrue(copy.hasPrefix("Prompt\nAn owl\nin a tree"))
        XCTAssertTrue(copy.contains("Total time: 2 min 50 s"))
        XCTAssertTrue(copy.contains("Drawing: 2 min 36 s (40 steps, 3.4 s each)"))
        XCTAssertEqual(copy.split(separator: "\n").filter { $0.hasPrefix("metric=") }.count, samples.count)
        XCTAssertTrue(copy.contains("stage=denoising_step_40"))
        XCTAssertFalse(copy.contains("Guidance"))
    }

    func testZImageShowsScheduledAndCalculatedSteps() throws {
        let samples = (1...8).map { sample("stage_time", 1e9, stage: "denoising_step_\($0)") }
            + [sample("stage_time", nil, stage: "denoising_step_9")]
        let d = try details(samples, model: "Tongyi-MAI/Z-Image-Turbo", steps: 9, scheduler: "z_image_euler")
        XCTAssertEqual(d.time.first?.secondary, "8 steps, 1.0 s each")
        XCTAssertEqual(d.calculation.first?.value, "9, 8 calculated")
        XCTAssertEqual(d.calculation.first?.help, "The last step changes nothing, so the Engine skips it.")
        XCTAssertEqual(d.calculation.last?.value, "Euler")
        XCTAssertEqual(d.calculation.last?.help, "z_image_euler")
        let copy = d.plainText(prompt: "", precision: nil, duration: nil)
        XCTAssertTrue(copy.contains("Steps: 9, 8 calculated"))
        XCTAssertTrue(copy.contains("Scheduler: Euler (z_image_euler)"))
    }

    func testOnlyShorterZImageDrawingShowsCalculatedSteps() throws {
        let samples = (1...10).map { sample("denoising_step_\($0)", 1e9) }
        let shorter = try details(Array(samples.prefix(4)), model: "Tongyi-MAI/Z-Image-Turbo", steps: 5)
        XCTAssertEqual(shorter.calculation.first?.value, "5, 4 calculated")
        for count in [0, 9, 10] {
            let d = try details(Array(samples.prefix(count)), model: "Tongyi-MAI/Z-Image-Turbo", steps: 9)
            XCTAssertEqual(d.calculation.first?.value, "9")
            XCTAssertEqual(d.calculation.first?.help, "")
        }
        let other = try details(Array(samples.prefix(8)), steps: 9, scheduler: "z_image_euler")
        XCTAssertEqual(other.calculation.first?.value, "9")
        XCTAssertEqual(other.calculation.first?.help, "")
    }

    func testFourStepsCacheHitAndLocale() throws {
        let samples = [sample("queue", 99e6), sample("model_cache_hit", 1, unit: "count"), sample("model_load", 0),
                       sample("denoising_step_01", 6e9), sample("denoising_step_02", 1e9),
                       sample("denoising_step_03", 3e9), sample("denoising_step_04", 2e9),
                       sample("estimated_peak_bytes", 12.5e9, unit: "bytes", reason: "Safety margin")]
        for (locale, separator) in [("de_DE", ","), ("en_US", ".")] {
            let d = try details(samples, locale: locale)
            XCTAssertEqual(d.time.map(\.value), ["already loaded", "12 s"])
            XCTAssertEqual(d.time.last?.secondary, "4 steps, 2\(separator)5 s each")
            XCTAssertEqual(d.calculation.map(\.value), ["4", "3\(separator)5", "Euler"])
            XCTAssertTrue(try XCTUnwrap(d.memory.first).value.hasPrefix("12\(separator)5"))
            XCTAssertEqual(d.memory.first?.help, "Safety margin")
        }
    }

    func testMemoryOrderPartsAndZeros() throws {
        let fields = ["os_swap_used_bytes", "process_peak_rss_bytes", "unloaded_other_model_bytes",
                      "retained_other_model_bytes", "estimated_headroom_bytes", "activation_allowance_bytes",
                      "resident_weights_bytes", "estimated_peak_bytes"]
        let d = try details(fields.map { sample($0, 512e6, unit: "bytes") })
        XCTAssertEqual(d.memory.map(\.label), ["Planned", "Model", "Workspace", "Left over", "Other models kept",
                                               "Other models unloaded", "Engine peak", "Swap on this Mac"])
        XCTAssertEqual(d.memory.filter(\.indented).map(\.label), ["Model", "Workspace"])
        XCTAssertTrue(d.memory.allSatisfy { $0.value.contains("MB") && !$0.value.contains("estimated") })
        XCTAssertEqual(d.memory[6].help, "Highest memory use since the Engine was turned on, not only for this image.")
        let zero = try details(fields.prefix(4).map { sample($0, 0, unit: "bytes") })
        XCTAssertEqual(zero.memory.map(\.label), ["Engine peak", "Swap on this Mac"])
        XCTAssertFalse(zero.memory.contains { $0.value.contains("bytes") })
    }

    func testOldEngineAndWarnings() throws {
        let old = try details(nil, scheduler: "future_scheduler")
        XCTAssertTrue(old.time.isEmpty && old.memory.isEmpty && old.notes.isEmpty)
        XCTAssertEqual(old.calculation.last?.value, "future_scheduler")
        XCTAssertEqual(old.origin.map(\.label), ["Engine", "Model version", "Image checksum", "Engine checksum", "Job"])
        XCTAssertEqual(old.origin[1].value, "aaaaaaaa")
        XCTAssertEqual(old.origin[1].fullValue.count, 40)
        let copy = old.plainText(prompt: "", precision: nil, duration: nil)
        XCTAssertFalse(copy.contains("Measurements"))
        XCTAssertTrue(copy.contains(old.origin[1].fullValue))
        let d = try details([sample("png", 0.3e9)], warnings: ["prompt_truncated: ignored", "prompt_truncated", "Another warning"])
        XCTAssertEqual(d.time.map(\.line), ["Finishing: 0.3 s"])
        XCTAssertEqual(d.notes, ["This model read only the beginning of your description. Shorten it, or put the most important things first.",
                                 "Another warning"])
    }

    func testOriginShortensChecksumsOnlyForDisplay() throws {
        let digest = "012345" + String(repeating: "a", count: 52) + "fedcba"
        let image = Artifact(id: "image", mediaType: "image/png", sizeBytes: 123, sha256: digest, image: nil)
        let d = try details(nil, outputs: [image])
        let copy = d.plainText(prompt: "", precision: nil, duration: nil)
        for (label, display, full) in [("Image checksum", "012345…fedcba", digest),
                                       ("Engine checksum", "bbbbbb…bbbbbb", String(repeating: "b", count: 64))] {
            let row = try XCTUnwrap(d.origin.first { $0.label == label })
            XCTAssertEqual(row.value, display)
            XCTAssertEqual(row.help, full)
            XCTAssertEqual(row.fullValue, full)
            XCTAssertTrue(copy.contains("\(label): \(full)"))
        }
    }

    func testOriginSeparatesHashesFromVersionAndJobText() throws {
        let rows = try details(nil).origin
        let engine = try XCTUnwrap(rows.first { $0.label == "Engine" })
        XCTAssertEqual(engine.text, "0.1.0 · ")
        XCTAssertEqual(engine.hash, "aaaaaaaa")
        XCTAssertEqual(engine.value, "0.1.0 · aaaaaaaa")
        XCTAssertEqual(rows.first { $0.label == "Model version" }?.hash, "aaaaaaaa")
        let job = try XCTUnwrap(rows.first { $0.label == "Job" })
        XCTAssertEqual(job.text, "job-fixture")
        XCTAssertNil(job.hash)
    }

    func testRestoredImageDoesNotRepeatStageTimesInPerformance() throws {
        let samples = [sample("wall_time", 20e9), sample("wall_time", 1e9, stage: "text_encoder"),
                       sample("wall_time", 2e9, stage: "denoising_step_01"),
                       sample("wall_time", nil, stage: "denoising_step_02", reason: "Clock unavailable")]
        let d = try details(samples, scheduler: "flow-match-euler")
        XCTAssertEqual(TechnicalDetails.performance(samples, duration: nil).map(\.label), ["Elapsed time"])
        XCTAssertEqual(d.time.map(\.label), ["Reading the description", "Drawing"])
        XCTAssertEqual(d.time.last?.secondary, "1 step, 2.0 s each")
        XCTAssertEqual(d.calculation.last?.value, "Euler")
        XCTAssertTrue(d.plainText(prompt: "", precision: nil, duration: nil).contains("Clock unavailable"))
    }

    func testUnknownAndUnavailableStayInRawCopyOnly() throws {
        let path = FileManager.default.temporaryDirectory.appending(path: "private.png").path
        let d = try details([sample("future", 123, stage: "text_encoder"), sample("denoising_step_x", 1),
                             sample("process_peak_rss_bytes", nil, unit: "bytes", reason: "No access\n\(path)")],
                            warnings: ["No access to \(path)"])
        XCTAssertTrue(d.time.isEmpty && d.memory.isEmpty)
        let copy = d.plainText(prompt: "a tree", precision: nil, duration: nil)
        XCTAssertFalse(copy.contains(path))
        let lines = copy.split(separator: "\n").suffix(3)
        XCTAssertTrue(lines.first?.hasPrefix("metric=future stage=text_encoder value=123.0 unit=nanoseconds source=fixture availability=measured") == true)
        XCTAssertTrue(lines.last?.contains(#"availability=unavailable reason="No access\n[path]""#) == true)
    }
}
