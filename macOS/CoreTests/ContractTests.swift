import Foundation
import XCTest
@testable import ResutStudioCore

final class ContractTests: XCTestCase {
    func testStudioMarketingVersion() throws {
        let products = Bundle(for: ContractTests.self).bundleURL.deletingLastPathComponent()
        let studio = try XCTUnwrap(Bundle(url: products.appending(path: "Resut Studio.app")))
        XCTAssertEqual(studio.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String, "0.7.1")
        XCTAssertEqual(studio.object(forInfoDictionaryKey: "CFBundleVersion") as? String, "1")
    }

    func testStudioBuildUsesOnlyFullGitHashesAndBooleanFlags() {
        let hash = "6cb1a5c4" + String(repeating: "0", count: 32)
        XCTAssertEqual(studioBuild(["ResutGitCommit": hash, "ResutGitModified": false]), "6cb1a5c4")
        XCTAssertEqual(studioBuild(["ResutGitCommit": hash, "ResutGitModified": true]), "6cb1a5c4 · modified")
        XCTAssertEqual(studioBuild(["ResutGitCommit": hash, "ResutGitModified": "true"]), "6cb1a5c4")
        XCTAssertEqual(studioBuild(["ResutGitCommit": hash, "ResutGitModified": NSNumber(value: 1)]), "6cb1a5c4")
        XCTAssertEqual(studioBuild([:]), "")
        for invalid in [123, "", "$Format:%H$", "6cb1a5c4", hash + "0", hash.dropLast() + "g"] as [Any] {
            XCTAssertEqual(studioBuild(["ResutGitCommit": invalid, "ResutGitModified": true]), "")
        }
    }

    func testElapsedTimeAcrossMinutesAndHours() {
        XCTAssertEqual(studioDuration(.seconds(0)), "0 s")
        XCTAssertEqual(studioDuration(.seconds(135)), "2 min 15 s")
        XCTAssertEqual(studioDuration(.seconds(3661)), "1 h 1 min 1 s")
    }

    func testLoadMemorySummaryOmitsMeasuredZeroAndUnavailable() {
        func appearsInSummary(_ observation: JobMeasurement.Observation) -> Bool {
            JobMeasurement(metric: "mlx_model_load_peak_bytes", stage: nil, unit: "bytes",
                           source: "mlx", observation: observation)
                .appearsInPerformanceSummary(hasDuration: true)
        }

        XCTAssertFalse(appearsInSummary(.init(availability: .measured, value: 0, reason: nil)))
        XCTAssertTrue(appearsInSummary(.init(availability: .measured, value: 4096, reason: nil)))
        XCTAssertFalse(appearsInSummary(.init(availability: .unavailable, value: nil, reason: "Unavailable")))
        XCTAssertTrue(appearsInSummary(.init(availability: .estimated, value: 0, reason: nil)))
    }

    func testResearchOnlyTermsAndContradictoryTransferPlans() throws {
        let data = try Data(contentsOf: Self.directory.appending(path: "model-download-plan.json"))
        let fixtures = try JSONDecoder().decode([Fixture].self, from: data)
        var plan = try XCTUnwrap(fixtures.first?.instance.members)
        plan["license"] = .string("Example research-use-only license")
        plan["supported"] = .boolean(false)
        let refused = try Wire.decode(ModelDownloadPlan.self, from: JSONEncoder().encode(plan))
        XCTAssertTrue(refused.licenseLabel.hasPrefix("Research only"))
        XCTAssertFalse(refused.isBF16Plan)
        plan["model"] = .string(CatalogModel.flux3)
        plan["supported"] = .boolean(true)
        plan["precisions"] = .array([.string("bf16")])
        let conflicting = try Wire.decode(ModelDownloadPlan.self, from: JSONEncoder().encode(plan))
        XCTAssertFalse(conflicting.isBF16Plan)
    }

    func testOnlyDownloadsWithAnOverallTotalReportProgressAndNeverGoBackwards() {
        func transfer(total: UInt64) -> ModelTransferProgress {
            let files: [ModelDownloadPlan.File] = [
                .init(file: "a", transferBytes: 16, stagedBytes: 16, cacheBytes: 0),
                .init(file: "b", transferBytes: 32, stagedBytes: 0, cacheBytes: 0)
            ]
            return ModelTransferProgress(plan: .init(
                supported: true, model: "example/model", revision: "example", license: "MIT", precisions: ["bf16"],
                files: total == 0 ? [] : files, transferBytes: total, cacheBytes: 0, stagedBytes: total == 0 ? 0 : 16,
                originalBytesNeeded: total, conversionBytesNeeded: 0, requiredFreeBytes: total, freeBytes: 64))
        }
        func event(_ phase: ModelOperationEvent.Phase, _ file: String, _ bytes: UInt64) -> ModelOperationEvent.Event {
            .init(type: .progress, phase: phase, file: file, completedBytes: bytes, totalBytes: 32, result: nil)
        }

        var local = transfer(total: 0)
        XCTAssertNil(local.update(event(.download, "a", 16)))
        var progress = transfer(total: 48)
        XCTAssertNil(progress.update(event(.rehash, "a", 16)))
        XCTAssertEqual(progress.update(event(.download, "a", 24)), 8)
        XCTAssertEqual(progress.update(event(.download, "a", 20)), 8)
        XCTAssertNil(progress.update(event(.rehash, "b", 32)))
        XCTAssertEqual(progress.update(event(.download, "b", 2)), 18)
        XCTAssertEqual(progress.update(event(.download, "b", 32)), 48)
        XCTAssertNil(progress.update(event(.convert, "b", 4)))
        XCTAssertNil(progress.update(event(.import, "b", 1)))
    }

    func testOnlyFirstCheckExplainsTheDelayAndLaterChecksWaitAFullSecond() {
        var session = ModelInventoryCheck.Session()
        XCTAssertEqual(session.begin(), .milliseconds(500))
        XCTAssertTrue(session.first)
        for success in [true, false, true] {
            var check = ModelInventoryCheck.idle
            XCTAssertEqual(session.begin(), .seconds(1))
            XCTAssertFalse(session.first)
            check.begin()
            XCTAssertEqual(check, .pending)
            check.finish(succeeded: success)
            check.reveal()
            XCTAssertEqual(check, success ? .idle : .failed)
        }
    }

    func testInitialInventoryCheckStaysHiddenForQuickSuccess() {
        var check = ModelInventoryCheck.idle
        check.begin()
        XCTAssertEqual(check.initialStatus(hasInventory: false), .pending)
        check.finish(succeeded: true)
        check.reveal()
        XCTAssertEqual(check.initialStatus(hasInventory: false), .idle)
    }

    func testInitialInventoryCheckReportsLongChecksAndAllowsRetryAfterFailure() {
        var check = ModelInventoryCheck.idle
        check.begin()
        check.reveal()
        XCTAssertTrue(check.isRunning)
        XCTAssertEqual(check.initialStatus(hasInventory: false), .checking)
        XCTAssertEqual(check.initialStatus(hasInventory: true), .idle)

        check.finish(succeeded: false)
        XCTAssertFalse(check.isRunning)
        XCTAssertEqual(check.initialStatus(hasInventory: false), .failed)
        XCTAssertEqual(check.initialStatus(hasInventory: true), .idle)
        check.begin()
        XCTAssertTrue(check.isRunning)
        XCTAssertEqual(check.initialStatus(hasInventory: false), .failed)
        check.reveal()
        XCTAssertEqual(check.initialStatus(hasInventory: false), .checking)
    }

    func testStandardPresetNamesAreAvailableBeforeTheModelIsKnown() {
        let preset = SizePreset.choices().first { $0.width == 512 && $0.height == 512 }
        XCTAssertEqual(preset?.ratio, "1:1")
        XCTAssertEqual(preset?.name, "Small")
    }

    struct Fixture: Decodable {
        let label: String
        let valid: Bool
        let instance: ContractJSON
    }

    static var directory: URL {
        Bundle(for: ContractTests.self).resourceURL!.appending(path: "fixtures")
    }

    func testEveryPinnedFixtureMatchesItsLabel() throws {
        let files = try FileManager.default.contentsOfDirectory(at: Self.directory, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }
        XCTAssertEqual(files.count, 22)
        let types: [String: any ContractDocument.Type] = [
            PromptCount.schemaName: PromptCount.self,
            BuildIdentity.schemaName: BuildIdentity.self,
            Capabilities.schemaName: Capabilities.self,
            DaemonStatus.schemaName: DaemonStatus.self,
            GenerationRequest.schemaName: GenerationRequest.self,
            GenerationResult.schemaName: GenerationResult.self,
            IPCResponse.schemaName: IPCResponse.self,
            JobEvent.schemaName: JobEvent.self,
            JobSnapshot.schemaName: JobSnapshot.self,
            JobSubmission.schemaName: JobSubmission.self,
            JobEvent.Transition.schemaName: JobEvent.Transition.self,
            StructuredError.schemaName: StructuredError.self,
            ModelDownloadPlan.schemaName: ModelDownloadPlan.self,
            ModelDownloadResult.schemaName: ModelDownloadResult.self,
            ModelOperationEvent.schemaName: ModelOperationEvent.self
        ]
        for file in files.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
            let name = file.deletingPathExtension().lastPathComponent
            let rows = try JSONDecoder().decode([Fixture].self, from: Data(contentsOf: file))
            XCTAssertFalse(rows.isEmpty, name)
            for row in rows {
                let testCase = "\(name)/\(row.label)"
                let bytes = try JSONEncoder().encode(row.instance)
                let decode = {
                    _ = try ContractSchema.decodeDocument(name, from: bytes)
                    if let type = types[name] { _ = try Wire.decode(type, from: bytes) }
                }
                if row.valid {
                    XCTAssertNoThrow(try decode(), testCase)
                } else {
                    XCTAssertThrowsError(try decode(), testCase)
                }
            }
        }
    }

    func testOptionalLicenseInAllFiveResponseSchemas() throws {
        let captured = try fixtureData("model-operation-event", "qwen-stopped-inventory")
        let event = try Wire.decode(ModelOperationEvent.self, from: captured)
        guard case .reply(let response) = event.event.result?.output else { return XCTFail("Expected inventory") }
        let rows = try XCTUnwrap(response.reply.models)
        XCTAssertEqual(rows.count, 4)
        XCTAssertTrue(rows.dropLast().allSatisfy { $0.license == nil })
        let qwen = try XCTUnwrap(rows.last)
        let notice = try XCTUnwrap(qwen.license)
        XCTAssertTrue(notice.contains(ModelInformation.qwen.imageUse))
        XCTAssertTrue(notice.hasSuffix(ModelInformation.qwen.licenseURL.absoluteString))
        XCTAssertEqual(qwen.catalog.information, .qwen)
        XCTAssertEqual(qwen.availability, .missing)
        XCTAssertEqual(ModelCapability.whileStopped(qwen).inventoryRow.license, notice)

        // Exercise the same member in each embedding, including the strict
        // server-hello schema that Studio validates without speaking IPC.
        for (schema, label) in [("capabilities", "bounded-area"), ("server-hello", "accepted"),
                                ("ipc-response", "installed-precisions"), ("model-download-result", "completed-download"),
                                ("model-operation-event", "completed-download")] {
            let bytes = try fixtureData(schema, label)
            // Only model objects have a revision and state. Locate them by
            // structure, since precision rows can have their own state.
            let object = try JSONSerialization.jsonObject(with: bytes)
            func inserting(_ value: Any, in node: Any) -> Any {
                if var dict = node as? [String: Any] {
                    if dict["model"] is String && dict["state"] != nil { dict["license"] = value }
                    return dict.mapValues { inserting(value, in: $0) }
                }
                if let list = node as? [Any] { return list.map { inserting(value, in: $0) } }
                return node
            }
            func encoded(_ value: Any) throws -> Data {
                try JSONSerialization.data(withJSONObject: inserting(value, in: object))
            }
            for value: Any in [notice, NSNull()] {
                _ = try ContractSchema.decodeDocument(schema, from: encoded(value))
            }
            XCTAssertThrowsError(try ContractSchema.decodeDocument(schema, from: encoded(42)), schema)
            if schema == "model-download-result" {
                XCTAssertEqual(try Wire.decode(ModelDownloadResult.self, from: encoded(notice)).response.reply.model?.license, notice)
            }
        }
    }

    func testModelInformationDescribesRelativeSpeedWithoutReferenceTimes() {
        let expected: [(ModelInformation, String)] = [
            (.klein, "Fastest, for everyday images"),
            (.zImage, "Fast, with fine detail"),
            (.qwenTurbo, "Medium speed, lettering and portraits · research only"),
            (.flux3, "Slower, lettering and detailed scenes"),
            (.qwen, "Slowest, 40 steps · research only")
        ]
        for (model, summary) in expected {
            XCTAssertEqual(model.summary, summary)
            for text in [model.summary, model.highlights, model.imageUse, model.licenseTitle] {
                XCTAssertFalse(text.contains("M5 Pro"))
                XCTAssertNil(text.range(of: #"\d\s*(s|sec|seconds?|min|minutes?)\b"#, options: .regularExpression))
            }
        }
    }

    func testTurboInformationUsesItsOwnPin() throws {
        let catalog = CatalogModel(model: "Qwen/Qwen-Image-2.1-Turbo",
                                   revision: "fc13ba1986fcb905854dc8de2f52eee395f49b5b")
        let info = try XCTUnwrap(catalog.information)
        XCTAssertEqual(catalog.name, "Qwen-Image-2.1 Turbo")
        XCTAssertEqual(catalog.snapshotBytes, 32_451_624_677)
        XCTAssertEqual(info.licenseURL.absoluteString,
            "https://huggingface.co/Qwen/Qwen-Image-2.1-Turbo/blob/fc13ba1986fcb905854dc8de2f52eee395f49b5b/LICENSE")
        XCTAssertEqual(info.imageUse, ModelInformation.qwen.imageUse)
        let unknown = CatalogModel(model: catalog.model, revision: String(repeating: "a", count: 40))
        XCTAssertTrue(unknown.requiresLocalSnapshot)
        XCTAssertNil(unknown.information)
        XCTAssertNil(unknown.localDownloadCommand)
    }

    func testStepEstimateExcludesSetupAndResetsBetweenStages() {
        var estimate = StepEstimate()
        func sample(_ count: Int, _ seconds: UInt64, stage: String = "denoise") {
            let progress = JobEvent.Progress(kind: .steps, completed: count, total: 40)
            let event = JobEvent.Event(type: .progress, transition: nil, stage: stage, progress: progress, result: nil)
            estimate.update(JobEvent(eventRevision: 1, jobId: "test", sequence: 1, timestampUnixMs: seconds * 1000, event: event))
        }
        sample(0, 500)
        sample(1, 530)
        XCTAssertNil(estimate.label)
        sample(2, 560)
        XCTAssertEqual(estimate.label, "About 19 min left")
        sample(20, 1_100)
        XCTAssertEqual(estimate.label, "About 10 min left")
        sample(39, 1_670)
        XCTAssertEqual(estimate.label, "Under a minute left")
        sample(40, 1_700)
        XCTAssertNil(estimate.label)
        sample(4, 1_800)
        sample(8, 1_900)
        XCTAssertNotNil(estimate.label)
        sample(9, 1_910, stage: "png")
        XCTAssertNil(estimate.label)
        sample(12, 2_000, stage: "png")
        XCTAssertNil(estimate.label)
        sample(0, 2_100, stage: "denoiser")
        sample(2, 2_160, stage: "denoiser")
        XCTAssertEqual(estimate.label, "About 19 min left")
        sample(3, 2_100, stage: "denoiser")
        XCTAssertNil(estimate.label)

        sample(0, 3_000, stage: "new_sampler")
        sample(2, 3_060, stage: "new_sampler")
        XCTAssertEqual(estimate.label, "About 19 min left")
        sample(5, 3_150, stage: "another_sampler")
        XCTAssertNil(estimate.label)
        for stage in ["load", "model_unload", "model_load", "text_encoder", "png"] {
            sample(0, 4_000, stage: stage)
            sample(2, 4_060, stage: stage)
            XCTAssertNil(estimate.label, stage)
        }
        XCTAssertEqual(GenerationStage("model_load").rawValue, "Loading model…")
        XCTAssertEqual(GenerationStage("png").rawValue, "Finishing image…")
        XCTAssertEqual(GenerationStage("new_stage", progress: .indeterminate).rawValue, "Working…")
    }

    func testNonObjectsAndUnknownRevisionsAreRejected() throws {
        for bytes in ["[]", "\"text\"", "null", "42"] {
            XCTAssertThrowsError(try Wire.decode(DaemonStatus.self, from: Data(bytes.utf8)))
        }
        let unknown = Data(#"{"event_revision":2,"job_id":"job","sequence":0,"timestamp_unix_ms":0,"event":{"type":"queued"}}"#.utf8)
        XCTAssertThrowsError(try Wire.decode(JobEvent.self, from: unknown))
    }

    func testRepeatedJSONMemberNamesAreRejectedAfterUnescaping() throws {
        let repeated = Data(#"{"event_revision":1,"event_\u0072evision":1,"job_id":"job","sequence":0,"timestamp_unix_ms":0,"event":{"type":"queued"}}"#.utf8)
        XCTAssertThrowsError(try Wire.decode(JobEvent.self, from: repeated))
    }

    func testBuildIdentitySyntaxAndVersionRange() throws {
        let bytes = try fixtureData("build-identity", "version-with-build-metadata")
        let identity = try Wire.decode(BuildIdentity.self, from: bytes)
        XCTAssertThrowsError(try identity.checkCompatibility())

        let cases = ["0.1.0": false, "0.2.99": false, "0.3.0-rc.1": false,
                     "0.3.0": true, "0.3.0+local": true, "0.3.7-alpha.1": true, "0.3.99": true,
                     "0.4.0-rc.1": false, "0.4.0": true, "0.4.8+local": true,
                     "0.5.0-rc.1": false, "0.5.0": true, "0.5.1-rc.1": true, "0.5.9+local": true,
                     "0.6.0-rc.1": false, "0.6.0": true, "0.6.0+local": true,
                     "0.6.1-rc.1": true, "0.6.9": true,
                     "0.7.0-rc.1": false, "0.7.0": true, "0.7.9+local": true, "0.8.0": false, "1.0.0": false]
        for (version, supported) in cases {
            let data = Data(String(decoding: bytes, as: UTF8.self)
                .replacingOccurrences(of: identity.engineVersion, with: version).utf8)
            let candidate = try Wire.decode(BuildIdentity.self, from: data)
            if supported { XCTAssertNoThrow(try candidate.checkCompatibility(), version) }
            else { XCTAssertThrowsError(try candidate.checkCompatibility(), version) }
        }
    }

    func testAdvertisedGeometryAndParameterRules() throws {
        let data = try fixtureData("capabilities", "minimal")
        let model = try XCTUnwrap(Wire.decode(Capabilities.self, from: data).models.first)
        XCTAssertNil(model.maxImageArea)
        XCTAssertTrue(model.width.contains(256))
        XCTAssertTrue(model.width.contains(2048))
        XCTAssertFalse(model.width.contains(257))
        XCTAssertFalse(model.width.contains(2064))
        XCTAssertFalse(model.exceedsAdmissibleSquare(width: 2048, height: 2048))

        let seed = "ffffffffffffffff"
        let request = try GenerationRequest(model: model, prompt: "Pear", width: 2048, height: 256, seed: seed, steps: 4)
        let encoded = try Wire.encode(request)
        let roundTrip = try Wire.decode(GenerationRequest.self, from: encoded)
        XCTAssertEqual(roundTrip.seed, seed)
        XCTAssertEqual(roundTrip.profile, "reference")
        XCTAssertEqual(roundTrip.parameters.precision, "bf16")
        XCTAssertEqual(roundTrip.parameters.steps, 4)
        XCTAssertNil(roundTrip.parameters.guidance)

        XCTAssertThrowsError(try GenerationRequest(model: model, prompt: " ", width: 256, height: 256, seed: seed))
        XCTAssertThrowsError(try GenerationRequest(model: model, prompt: "Pear", width: 255, height: 256, seed: seed))
        XCTAssertThrowsError(try GenerationRequest(model: model, prompt: "Pear", width: 256, height: 256, seed: "100"))
        XCTAssertThrowsError(try GenerationRequest(model: model, prompt: "Pear", width: 256, height: 256, seed: seed, guidance: 1))
        XCTAssertThrowsError(try GenerationRequest(model: model, prompt: "Pear", width: 256, height: 256, seed: seed, steps: 51))
    }

    func testPromptTokenLimitIsOptionalAndStrictlyPositive() throws {
        let data = try fixtureData("capabilities", "minimal")
        let model = try XCTUnwrap(Wire.decode(Capabilities.self, from: data).models.first)
        XCTAssertNil(model.maxPromptTokens)
        var wire = try XCTUnwrap(JSONSerialization.jsonObject(with: Wire.encode(model)) as? [String: Any])
        wire["max_prompt_tokens"] = NSNull()
        XCTAssertNil(try decodeModel(from: JSONSerialization.data(withJSONObject: wire)).maxPromptTokens)
        for invalid in [0, -1] {
            wire["max_prompt_tokens"] = invalid
            XCTAssertThrowsError(try decodeModel(from: JSONSerialization.data(withJSONObject: wire))) { error in
                guard case DecodingError.dataCorrupted = error else { return XCTFail("Unexpected error \(error)") }
            }
        }
        wire["max_prompt_tokens"] = 1
        XCTAssertEqual(try decodeModel(from: JSONSerialization.data(withJSONObject: wire)).maxPromptTokens, 1)
    }

    func testFirstSizeRespectsUnusualLimitsAndPixelCap() throws {
        let data = try fixtureData("capabilities", "minimal")
        let model = try XCTUnwrap(Wire.decode(Capabilities.self, from: data).models.first)
        var wire = try XCTUnwrap(JSONSerialization.jsonObject(with: Wire.encode(model)) as? [String: Any])
        wire["max_image_area"] = 800_000
        let capped = try decodeModel(from: JSONSerialization.data(withJSONObject: wire))
        let smaller = ModelSettings(firstUse: capped)
        XCTAssertEqual([smaller.width, smaller.height], ["768", "768"])
        wire["width"] = ["min": 416, "max": 416, "multiple_of": 16]
        let narrow = try decodeModel(from: JSONSerialization.data(withJSONObject: wire))
        let custom = ModelSettings(firstUse: narrow)
        XCTAssertEqual([custom.width, custom.height], ["416", "1024"])
    }

    func testPixelCapDecodingAndGeometry() throws {
        let data = try fixtureData("capabilities", "bounded-area")
        let model = try XCTUnwrap(Wire.decode(Capabilities.self, from: data).models.first)
        XCTAssertEqual(model.maxImageArea, 4_194_304)
        XCTAssertEqual(try decodeModel(from: Wire.encode(model)).maxImageArea, 4_194_304)
        XCTAssertTrue(model.allowsSize(width: 2048, height: 2048))
        XCTAssertTrue(model.allowsSize(width: 2560, height: 1440))
        XCTAssertTrue(model.allowsSize(width: 1440, height: 2560))
        XCTAssertFalse(model.allowsSize(width: 2561, height: 256))
        XCTAssertFalse(model.exceedsImageArea(width: 2561, height: 256))
        XCTAssertTrue(model.width.contains(2560))
        XCTAssertTrue(model.height.contains(2560))
        XCTAssertFalse(model.allowsSize(width: 2560, height: 2560))
        XCTAssertTrue(model.exceedsImageArea(width: Int.max, height: Int.max))

        var wire = try XCTUnwrap(JSONSerialization.jsonObject(with: Wire.encode(model)) as? [String: Any])
        wire["max_image_area"] = NSNull()
        let uncapped = try decodeModel(from: JSONSerialization.data(withJSONObject: wire))
        XCTAssertNil(uncapped.maxImageArea)
        XCTAssertTrue(uncapped.allowsSize(width: 2560, height: 2560))
        for invalid in [0, -1] {
            wire["max_image_area"] = invalid
            XCTAssertThrowsError(try decodeModel(from: JSONSerialization.data(withJSONObject: wire)))
        }
    }

    func testLargestPresetUsesBothAxesGridAreaAndAdmissibleSquare() throws {
        let data = try fixtureData("capabilities", "bounded-area")
        let source = try XCTUnwrap(Wire.decode(Capabilities.self, from: data).models.first)
        var wire = try XCTUnwrap(JSONSerialization.jsonObject(with: Wire.encode(source)) as? [String: Any])
        func largest() throws -> String? {
            let model = try decodeModel(from: JSONSerialization.data(withJSONObject: wire))
            return SizePreset.largestFitting(model)?.id
        }
        XCTAssertNil(try largest(), "A hard cap alone cannot predict a memory budget.")
        wire["admissible_max_square"] = 1920
        XCTAssertEqual(try largest(), "2560x1440", "QHD has exactly the area of a 1920 square.")
        wire["admissible_max_square"] = 1919
        XCTAssertEqual(try largest(), "1920x1280")
        wire["admissible_max_square"] = 2048
        wire["max_image_area"] = 1920 * 1088
        XCTAssertEqual(try largest(), "1920x1088")
        wire["max_image_area"] = 1920 * 1088 - 1
        XCTAssertEqual(try largest(), "1600x1200")
        wire["max_image_area"] = NSNull()
        wire["width"] = ["min": 256, "max": 1440, "multiple_of": 16]
        XCTAssertEqual(try largest(), "1440x2560")
        wire["height"] = ["min": 256, "max": 1080, "multiple_of": 16]
        XCTAssertEqual(try largest(), "1280x960")
        wire["admissible_max_square"] = 256
        XCTAssertNil(try largest(), "A custom size may fit even if no preset does.")
    }

    func testMemoryEstimateComesOnlyFromTheModelEvenBeforeDownload() throws {
        let data = try fixtureData("capabilities", "installed-precisions")
        let model = try XCTUnwrap(Wire.decode(Capabilities.self, from: data).models.first)
        XCTAssertEqual(SizePreset.largestFitting(model)?.id, "1024x1024")
        var wire = try XCTUnwrap(JSONSerialization.jsonObject(with: Wire.encode(model)) as? [String: Any])
        wire["admissible_max_square"] = nil
        let unknown = try decodeModel(from: JSONSerialization.data(withJSONObject: wire))
        XCTAssertNil(SizePreset.largestFitting(unknown))
        XCTAssertNil(SizePreset.memoryEstimate(for: unknown).warning)
        XCTAssertFalse(unknown.exceedsAdmissibleSquare(width: 2048, height: 2048))
        wire["precision"] = ["u8", "bf16"]
        wire["admissible_max_square"] = 900
        let reducedPrimary = try decodeModel(from: JSONSerialization.data(withJSONObject: wire))
        XCTAssertEqual(SizePreset.largestFitting(reducedPrimary)?.id, "1024x768")
        XCTAssertTrue(reducedPrimary.exceedsAdmissibleSquare(width: 1024, height: 1024))
        wire["installed_precisions"] = []
        wire["state"] = "absent"
        let missing = try decodeModel(from: JSONSerialization.data(withJSONObject: wire))
        XCTAssertFalse(missing.canGenerate)
        XCTAssertEqual(SizePreset.largestFitting(missing)?.id, "1024x768")
        XCTAssertEqual(SizePreset.memoryEstimate(for: missing).warning, "Up to 1024 × 768 on this Mac")
        XCTAssertTrue(missing.exceedsAdmissibleSquare(width: 1024, height: 1024))
    }

    func testMemoryWarningUsesOfferedAreasAndTheReportingEngineVersion() throws {
        let data = try fixtureData("capabilities", "bounded-area")
        var wire = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        var engine = try XCTUnwrap(wire["engine"] as? [String: Any])
        var row = try XCTUnwrap((wire["models"] as? [[String: Any]])?.first)
        func model(_ side: Int, _ version: String = "0.7.1") throws -> ModelCapability {
            engine["engine_version"] = version
            wire["engine"] = engine
            row["admissible_max_square"] = side
            wire["models"] = [row]
            return try XCTUnwrap(Wire.decode(Capabilities.self, from: JSONSerialization.data(withJSONObject: wire)).models.first)
        }
        let all = try model(1920)
        XCTAssertNil(SizePreset.memoryEstimate(for: all).warning)
        XCTAssertEqual(SizePreset.largestFitting(all)?.id, "2560x1440")
        var typed = ModelSettings()
        typed.width = "2560"
        typed.height = "1440"
        XCTAssertFalse(typed.exceedsMemoryEstimate(for: all))
        typed.height = "1456"
        XCTAssertTrue(typed.exceedsMemoryEstimate(for: all))
        XCTAssertNoThrow(try GenerationRequest(model: all, prompt: "Pear", width: 2560, height: 1456, seed: typed.seed))
        typed.height = ""
        XCTAssertFalse(typed.exceedsMemoryEstimate(for: all))
        let none = "Probably needs more memory than this Mac has"
        XCTAssertEqual(SizePreset.memoryEstimate(for: try model(256)).warning, none)
        XCTAssertEqual(SizePreset.memoryEstimate(for: try model(0, "0.7.0")).warning, none)
        row["state"] = "absent"
        let old = try model(0, "0.7.0+local")
        XCTAssertNil(SizePreset.memoryEstimate(for: old).warning)
        XCTAssertNil(SizePreset.memoryEstimate(for: try model(0, "0.7.1-rc.1")).warning)
        XCTAssertFalse(old.exceedsAdmissibleSquare(width: 512, height: 512))
        XCTAssertNotNil(SizePreset.memoryEstimate(for: try model(864, "0.6.1")).warning)
        let absent = try model(0, "0.7.1+local")
        XCTAssertNil(SizePreset.largestFitting(absent))
        XCTAssertEqual(SizePreset.memoryEstimate(for: absent).warning, none)
        XCTAssertTrue(absent.exceedsAdmissibleSquare(width: 256, height: 256))
    }

    func testTokenCaptionsAndModelFactsUseOnlyTheUnformattedLimit() throws {
        let english = Locale(identifier: "en_US")
        let german = Locale(identifier: "de_DE")
        func count(_ used: Int, limit: Int, policy: PromptCount.Policy) -> PromptCount {
            PromptCount(model: "example/model", revision: String(repeating: "a", count: 40),
                        tokens: used, maxTokens: limit, overLimit: policy)
        }
        let full = count(500, limit: 500, policy: .refused)
        XCTAssertFalse(full.exceeded)
        XCTAssertNil(full.blocker())
        XCTAssertEqual(full.caption(locale: english), "500 of 500 tokens")
        XCTAssertEqual(full.fact(locale: english).help, "About 400 English words. This model refuses longer descriptions.")
        let ignored = count(620, limit: 500, policy: .ignored)
        XCTAssertTrue(ignored.exceeded)
        XCTAssertNil(ignored.blocker())
        XCTAssertEqual(ignored.caption(locale: english), "620 of 500 tokens · the end will be ignored")
        XCTAssertEqual(ignored.help, "Tokens are pieces of words. English text has about 4 tokens for every 3 words. This model ignores everything beyond the limit.")
        let refused = count(9000, limit: 8178, policy: .refused)
        XCTAssertEqual(refused.caption(locale: english), "9,000 of 8,178 tokens · too long")
        XCTAssertEqual(refused.caption(compact: true, locale: german), "9.000 / 8.178")
        XCTAssertEqual(refused.blocker(locale: english), "Shorten your description. This model reads at most 8,178 tokens.")
        let fact = refused.fact(locale: german)
        XCTAssertEqual(fact.value, "8.178")
        XCTAssertEqual(fact.label, "tokens per description")
        XCTAssertEqual(fact.help, "About 6.150 English words. This model refuses longer descriptions.")
    }

    func testModelInformationIsBoundToTheValidatedPin() throws {
        let flux = CatalogModel(model: CatalogModel.flux3, revision: "3b767ff9b5261d71645e2ec49d87d298d955238d")
        XCTAssertEqual(flux.information, .flux3)
        XCTAssertTrue(try XCTUnwrap(flux.information).licenseURL.absoluteString.contains("/\(flux.revision)/LICENSE.md"))
        for model in [CatalogModel(model: "example/future", revision: flux.revision),
                      CatalogModel(model: flux.model, revision: String(repeating: "a", count: 40))] {
            XCTAssertNil(model.information)
            XCTAssertTrue(model.highlights.hasPrefix("Image model from "))
        }
    }

    func testGenerationRequestEnforcesCapButKeepsMemoryAdvisory() throws {
        let data = try fixtureData("capabilities", "bounded-area")
        let original = try XCTUnwrap(Wire.decode(Capabilities.self, from: data).models.first)
        var wire = try XCTUnwrap(JSONSerialization.jsonObject(with: Wire.encode(original)) as? [String: Any])
        wire["admissible_max_square"] = 2000
        let model = try decodeModel(from: JSONSerialization.data(withJSONObject: wire))
        let seed = "ffffffffffffffff"
        XCTAssertFalse(model.exceedsAdmissibleSquare(width: 2560, height: 1440))
        XCTAssertFalse(model.exceedsAdmissibleSquare(width: 2000, height: 2000))
        XCTAssertTrue(model.exceedsAdmissibleSquare(width: 2016, height: 2016))
        XCTAssertTrue(model.allowsSize(width: 2016, height: 2016))
        XCTAssertNoThrow(try GenerationRequest(model: model, prompt: "Pear", width: 2048, height: 2048, seed: seed))
        XCTAssertThrowsError(try GenerationRequest(model: model, prompt: "Pear", width: 2560, height: 2560, seed: seed)) {
            guard case EngineFailure.input(let message) = $0 else { return XCTFail("Expected an input error") }
            XCTAssertEqual(message, model.imageAreaLimitMessage)
        }
    }

    func testSizePresetsFollowAdvertisedLimits() throws {
        let data = try fixtureData("capabilities", "minimal")
        let model = try XCTUnwrap(Wire.decode(Capabilities.self, from: data).models.first)
        let choices = SizePreset.choices(for: model)
        XCTAssertEqual(Set(choices.map(\.ratio)), ["1:1", "4:3", "3:4", "3:2", "2:3", "16:9", "9:16"])
        XCTAssertTrue(choices.contains { $0.ratio == "3:2" && $0.id == "1152x768" })
        XCTAssertTrue(choices.contains { $0.ratio == "16:9" && $0.id == "1920x1088" })
        XCTAssertTrue(choices.contains { $0.ratio == "9:16" && $0.id == "1088x1920" })
        XCTAssertFalse(choices.contains { $0.name == "QHD" })
        XCTAssertFalse(choices.contains { ["2048x1440", "1440x2048"].contains($0.id) })

        var limits = try XCTUnwrap(JSONSerialization.jsonObject(with: Wire.encode(model)) as? [String: Any])
        limits["width"] = ["min": 521, "max": 1030, "multiple_of": 64]
        limits["height"] = ["min": 259, "max": 710, "multiple_of": 32]
        let restricted = try decodeModel(from: JSONSerialization.data(withJSONObject: limits))
        let adjusted = SizePreset.choices(for: restricted)
        XCTAssertEqual(adjusted.map(\.id), ["640x480", "768x512", "640x352"])
        XCTAssertEqual(Set(adjusted.map(\.id)).count, adjusted.count)
        XCTAssertTrue(adjusted.allSatisfy { restricted.width.contains($0.width) && restricted.height.contains($0.height) })
    }

    func testQHDPresetsAndQualityNote() throws {
        let data = try fixtureData("capabilities", "bounded-area")
        let original = try XCTUnwrap(Wire.decode(Capabilities.self, from: data).models.first)
        var wire = try XCTUnwrap(JSONSerialization.jsonObject(with: Wire.encode(original)) as? [String: Any])
        wire["model"] = "Tongyi-MAI/Z-Image-Turbo"
        let zImage = try decodeModel(from: JSONSerialization.data(withJSONObject: wire))
        let choices = SizePreset.choices(for: zImage)
        let qhd = choices.filter { $0.name == "QHD" }
        XCTAssertEqual(qhd.map(\.id), ["2560x1440", "1440x2560"])
        XCTAssertEqual(qhd.map(\.ratio), ["16:9", "9:16"])
        XCTAssertEqual(choices.filter { $0.ratio == "16:9" }.count, 5)
        XCTAssertEqual(SizePreset.selectingRatio("9:16", from: choices, width: 2560, height: 1440)?.id, "1440x2560")
        XCTAssertEqual(SizePreset.selectingRatio("4:3", from: choices, width: 1440, height: 2560)?.id, "1600x1200")
        XCTAssertEqual(SizePreset.qualityNote(for: zImage, width: 2560, height: 1440),
                       "Detail can break down towards the right edge at this size.")
        XCTAssertEqual(SizePreset.qualityNote(for: zImage, width: 1440, height: 2560),
                       "Detail can break down towards the bottom edge at this size.")
        XCTAssertNil(SizePreset.qualityNote(for: zImage, width: 1920, height: 1088))
        wire["model"] = "black-forest-labs/FLUX.2-klein-4B"
        wire["max_image_area"] = 3_686_399
        let tight = try decodeModel(from: JSONSerialization.data(withJSONObject: wire))
        XCTAssertEqual(SizePreset.choices(for: tight).filter { $0.ratio == "16:9" }.count, 4)
        XCTAssertFalse(SizePreset.choices(for: tight).contains { $0.name == "QHD" })
        XCTAssertNil(SizePreset.qualityNote(for: tight, width: 2560, height: 1440))
        XCTAssertNil(SizePreset.qualityNote(for: tight, width: 1440, height: 2560))
        wire.removeValue(forKey: "max_image_area")
        let uncapped = try decodeModel(from: JSONSerialization.data(withJSONObject: wire))
        XCTAssertEqual(SizePreset.choices(for: uncapped).filter { $0.name == "QHD" }.map(\.id), qhd.map(\.id))
    }

    private func decodeModel(from data: Data) throws -> ModelCapability {
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(ModelCapability.self, from: data)
    }

    func testChangingAspectRatioKeepsTheStepOrFindsTheNearestArea() throws {
        let data = try fixtureData("capabilities", "minimal")
        let model = try XCTUnwrap(Wire.decode(Capabilities.self, from: data).models.first)
        let choices = SizePreset.choices(for: model)

        XCTAssertEqual(SizePreset.selectingRatio("3:2", from: choices, width: 768, height: 768)?.id, "1152x768")
        XCTAssertEqual(SizePreset.selectingRatio("3:2", from: choices, width: 1001, height: 900)?.id, "1152x768")
        XCTAssertEqual(SizePreset.selectingRatio("3:2", from: choices, width: 257, height: 512)?.id, "768x512")
        XCTAssertEqual(SizePreset.selectingRatio("3:2", from: choices, width: nil, height: 512)?.id, "768x512")
        let withoutMedium = choices.filter { $0.id != "1152x768" }
        XCTAssertEqual(SizePreset.selectingRatio("3:2", from: withoutMedium, width: 768, height: 768)?.id, "768x512")
    }

    func testOwnershipAndReadinessUsePrecisionRowsRatherThanByteCounts() throws {
        let data = try fixtureData("capabilities", "installed-precisions")
        var document = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        var model = try XCTUnwrap((document["models"] as? [[String: Any]])?.first)
        var version = try XCTUnwrap((model["installed_precisions"] as? [[String: Any]])?.first)
        func decode() throws -> ModelCapability {
            document["models"] = [model]
            let data = try JSONSerialization.data(withJSONObject: document)
            let capabilities = try Wire.decode(Capabilities.self, from: data)
            return try XCTUnwrap(capabilities.models.first)
        }
        let legacy = try decode()
        XCTAssertNil(legacy.cacheBytes)
        XCTAssertNil(legacy.storeBytes)
        XCTAssertNil(legacy.bf16?.source)
        model["store_bytes"] = 120
        model["original_bytes"] = 80
        model["partial_bytes"] = 11
        model["cache_bytes"] = 900
        model["installed_precisions"] = NSNull()
        XCTAssertFalse(try decode().canGenerate)
        version["source"] = "hugging_face_cache"
        version["store_bytes"] = 0
        for state in ["available", "resident", "loading", "unloading", "error", "absent"] {
            model["state"] = state
            version["state"] = state
            model["installed_precisions"] = [version]
            let live = try decode()
            let row = live.inventoryRow
            XCTAssertEqual(row.totalBytes, 131)
            XCTAssertEqual(row.originalBytes, 80)
            XCTAssertEqual(row.cacheBytes, 900)
            XCTAssertEqual(StoreModel.usedBytes(in: [row, row]), 1_031)
            let usable = ["available", "resident", "loading", "unloading"].contains(state)
            XCTAssertEqual(row.ready, usable)
            XCTAssertEqual(row.availability, usable ? .ready : state == "error" ? .incomplete : .missing)
            if usable {
                XCTAssertNotNil(row.bf16)
                XCTAssertNil(ModelSelection(previousID: live.id, models: [live]).notice)
                _ = try GenerationRequest(model: live, prompt: "Pear", width: 256, height: 256,
                                          seed: "0000000000000000")
            }
            XCTAssertEqual(live.canGenerate, row.ready)
            XCTAssertEqual(ModelCapability.whileStopped(row).canGenerate, row.ready)
        }
        version["source"] = "other"
        model["installed_precisions"] = [version]
        XCTAssertThrowsError(try decode())
    }

    func testGenerationDefersSelectionUntilTheLatestInventoryIsApplied() throws {
        let data = try fixtureData("capabilities", "installed-precisions")
        let live = try Wire.decode(Capabilities.self, from: data)
        let model = try XCTUnwrap(live.models.first)
        let row = model.inventoryRow
        let fullOnly = StoreModel(model: row.model, revision: row.revision, state: "available", storeBytes: 64,
                                  cacheBytes: 0, installedPrecisions: [try XCTUnwrap(row.bf16)],
                                  originalBytes: nil, partialBytes: nil, license: nil)
        var updates = ModelInventoryUpdates()
        XCTAssertNotNil(updates.receive(live, rows: [row]))
        for latest in [[fullOnly], []] {
            updates.beginGeneration()
            XCTAssertNil(updates.receive(live, rows: [row]))
            XCTAssertNil(updates.receive(nil, rows: latest))
            XCTAssertTrue(updates.generating)
            let applied = try XCTUnwrap(updates.endGeneration())
            XCTAssertFalse(updates.generating)
            XCTAssertNil(applied.capabilities)
            let selection = ModelSelection(previousID: model.id,
                                           models: applied.rows.map(ModelCapability.whileStopped))
            XCTAssertEqual(selection.id, latest.first?.id)
                XCTAssertEqual(selection.notice == nil, !latest.isEmpty)
            updates.beginGeneration()
            XCTAssertNil(updates.endGeneration())
        }
    }

    func testFlux3CommandUsesOnlyTheOfficialRepositoryAndAFullCommit() {
        let pin = "3b767ff9b5261d71645e2ec49d87d298d955238d"
        XCTAssertEqual(CatalogModel(model: CatalogModel.flux3, revision: pin).flux3DownloadCommand,
                       "hf download black-forest-labs/flux-3-image-klein --revision \(pin) --exclude \"variants/*\"")
        XCTAssertNil(CatalogModel(model: "example/model", revision: pin).flux3DownloadCommand)
        for invalid in ["main", String(pin.prefix(39)), pin + "\n", pin + " --local-dir x"] {
            XCTAssertNil(CatalogModel(model: CatalogModel.flux3, revision: invalid).flux3DownloadCommand)
        }
    }

    func testReducedHistoryRetainsRecordedPrecisionAndRestoresWithBF16() throws {
        let data = try fixtureData("capabilities", "installed-precisions")
        let model = try XCTUnwrap(Wire.decode(Capabilities.self, from: data).models.first)
        let request = try GenerationRequest(model: model, prompt: "Pear", width: 1280, height: 1280,
                                            seed: "000000000000002a", steps: 4)
        var old = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(
            PromptHistoryEntry(request: request, lockSeed: false))) as? [String: Any])
        for precision in ["u8", "u4"] {
            old["precision"] = precision
            let entry = try JSONDecoder().decode(PromptHistoryEntry.self, from: JSONSerialization.data(withJSONObject: old))
            let restored = try XCTUnwrap(entry.restoredSettings(in: [model], live: true))
            XCTAssertEqual(entry.precision, precision)
            XCTAssertEqual(entry.prompt, "Pear")
            XCTAssertEqual(restored.settings.width, "1280")
            XCTAssertEqual(restored.settings.height, "1280")
            XCTAssertEqual(restored.settings.steps, "4")
            XCTAssertEqual(restored.settings.seed, "000000000000002a")
            XCTAssertTrue(restored.settings.lockSeed)
            XCTAssertTrue(restored.skipped.isEmpty)
            let label = precision == "u8" ? "8-bit" : "4-bit"
            XCTAssertEqual(restored.notice,
                           "This image used the \(label) version. Studio now uses the full model, so the result can differ.")
            let recalled = try GenerationRequest(model: restored.model, prompt: entry.prompt,
                                                 width: XCTUnwrap(Int(restored.settings.width)),
                                                 height: XCTUnwrap(Int(restored.settings.height)), seed: restored.settings.seed)
            XCTAssertEqual(recalled.parameters.precision, "bf16")
        }
        old.removeValue(forKey: "precision")
        let decoded = try JSONDecoder().decode(PromptHistoryEntry.self, from: JSONSerialization.data(withJSONObject: old))
        XCTAssertNil(decoded.precision)
        XCTAssertEqual(decoded.prompt, request.prompt)
        XCTAssertNil(decoded.restoredSettings(in: [model], live: true)?.notice)
    }

    func testCacheRepairChecksOnlyTheReportedEntryInThePinnedSnapshot() async throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? files.removeItem(at: root) }
        let model = CatalogModel(model: "example/model", revision: String(repeating: "a", count: 40))
        let snapshot = root.appending(path: "models--example--model/snapshots/\(model.revision)")
        try files.createDirectory(at: snapshot, withIntermediateDirectories: true)
        try files.createSymbolicLink(at: snapshot.appending(path: "redirect"), withDestinationURL: root)
        try files.createSymbolicLink(atPath: snapshot.appending(path: "occupied").path, withDestinationPath: "gone")
        let cache = HuggingFaceCache(root: root)
        func repair(_ field: String, code: StructuredError.Code = .integrityFailed) async -> HuggingFaceCache.Repair {
            let context = StructuredError.Context(field: field, jobId: nil, model: nil, resource: nil, limit: nil,
                                                  supportedRevisions: nil, retryAfterMs: nil, supportedModels: nil)
            let failure = StructuredError(errorRevision: 1, code: code, message: "Same diagnostic", retryable: false, context: context)
            return await cache.repair(for: model, failure: failure)
        }
        let nested = await repair("tokenizer/tokenizer.json")
        let occupied = await repair("occupied")
        XCTAssertEqual(nested, .downloadMissing)
        XCTAssertEqual(occupied, .moveToTrash)
        for field in ["", "/absolute", "some/../file", "redirect/file", "file\0suffix"] {
            let action = await repair(field)
            XCTAssertEqual(action, .refresh)
        }
        for code in [StructuredError.Code.permissionDenied, .unsafePath, .executionFailed] {
            let action = await repair("occupied", code: code)
            XCTAssertEqual(action, .refresh)
        }
    }

    func testCacheTotalCoversAllAppsButOnlySupportedModelsHaveTrashActions() async throws {
        let files = FileManager.default
        let workspace = files.temporaryDirectory.appending(path: UUID().uuidString)
        let root = workspace.appending(path: "hub")
        defer { try? files.removeItem(at: workspace) }

        func write(_ data: Data, _ destination: URL) throws {
            try files.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: destination)
        }
        func link(_ path: URL, to destination: String) throws {
            try files.createDirectory(at: path.deletingLastPathComponent(), withIntermediateDirectories: true)
            try files.createSymbolicLink(atPath: path.path, withDestinationPath: destination)
        }
        let local = root.appending(path: "models--fixture--local")
        let first = root.appending(path: "models--fixture--first")
        let second = root.appending(path: "models--fixture--second")
        try write(Data(repeating: 0, count: 11), local.appending(path: "blobs/weights"))
        try link(local.appending(path: "snapshots/a/weights"), to: "../../blobs/weights")
        try write(Data(repeating: 0, count: 23), root.appending(path: "blobs/common"))
        try write(Data(repeating: 0, count: 13), first.appending(path: "snapshots/a/config.json"))
        try link(first.appending(path: "blobs"), to: "../blobs")
        try link(first.appending(path: "snapshots/a/weights"), to: "../../blobs/common")
        try link(second.appending(path: "snapshots/a/weights"), to: "../../../blobs/common")
        try write(Data([1, 2]), workspace.appending(path: "outside"))
        try link(first.appending(path: "snapshots/a/redirect"), to: workspace.appending(path: "outside").path)
        try link(root.appending(path: "models--fixture--alias"), to: local.path)

        let cache = HuggingFaceCache(root: root)
        let catalog = ["fixture/first", "fixture/alias"].map { CatalogModel(model: $0, revision: "fixture") }
        let snapshot = try await cache.scan(catalog: catalog)
        XCTAssertEqual(snapshot.repositories.map(\.model), ["fixture/first"])
        XCTAssertEqual(snapshot.bytes, 11 + 23 + 13)
        let shared = try XCTUnwrap(snapshot.repositories.first)
        XCTAssertEqual(shared.sharedBytes, 23)
        XCTAssertEqual(shared.removableBytes, 13)

        let trash = workspace.appending(path: "trash")
        XCTAssertThrowsError(try cache.trash(shared, activeModel: "fixture/first") { _ in
            XCTFail("An active repository must not be moved.")
        })
        try cache.trash(shared, activeModel: nil) { try FileManager.default.moveItem(at: $0, to: trash) }
        XCTAssertTrue(files.fileExists(atPath: trash.path))
        XCTAssertTrue(files.fileExists(atPath: second.appending(path: "snapshots/a/weights").path))
        try link(first, to: second.path)
        XCTAssertThrowsError(try cache.trash(shared, activeModel: nil) { _ in
            XCTFail("A symlink substituted after scanning must not be moved.")
        })
        XCTAssertTrue(files.fileExists(atPath: second.path))
    }

    func testFreeSpaceUsesAnExistingParent() {
        let missing = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        XCTAssertNotNil(ModelVolumeSpace.read(at: missing))
    }

    func testPromptHistoryKeepsRepeatedImagesAndCapsEntries() throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? files.removeItem(at: root) }
        let store = PromptHistory(directory: root)
        let data = try fixtureData("capabilities", "minimal")
        let model = try XCTUnwrap(Wire.decode(Capabilities.self, from: data).models.first)
        func entry(_ prompt: String, seed: String = "0000000000000000", locked: Bool = false) throws -> PromptHistoryEntry {
            let request = try GenerationRequest(model: model, prompt: prompt, width: 768, height: 512, seed: seed, steps: 4)
            return PromptHistoryEntry(request: request, lockSeed: locked)
        }

        let session = root.appending(path: "session")
        _ = try Session(directory: session)
        _ = try store.record(entry("Pear"))
        _ = try store.record(entry("Apple"))
        let updatedSeed = "ffffffffffffffff"
        let recent = try store.record(entry("Pear", seed: updatedSeed))
        XCTAssertEqual(recent.map(\.prompt), ["Pear", "Apple", "Pear"])
        XCTAssertEqual(recent.first?.steps, 4)
        XCTAssertEqual(recent.first?.seed, updatedSeed)
        XCTAssertEqual(recent.first?.lockSeed, false)
        _ = try store.record(entry("Pear", locked: true))
        XCTAssertEqual(try store.record(entry("Pear", seed: updatedSeed, locked: true)).count, 5)
        _ = try Session(directory: session, clearPrevious: true)
        XCTAssertEqual(try PromptHistory(directory: root).load().count, 5)
        let path = root.appending(path: "prompt-history.json").path
        let permissions = try files.attributesOfItem(atPath: path)[.posixPermissions] as? NSNumber
        XCTAssertEqual(permissions?.intValue, 0o600)

        for number in 0..<201 { _ = try store.record(entry("Prompt \(number)")) }
        let capped = try store.load()
        XCTAssertEqual(capped.count, 200)
        XCTAssertEqual(capped.first?.prompt, "Prompt 200")
        XCTAssertEqual(capped.last?.prompt, "Prompt 1")
        XCTAssertEqual(try store.delete(capped[0].id).first?.prompt, "Prompt 199")
        _ = try store.clear()
        XCTAssertTrue(try PromptHistory(directory: root).load().isEmpty)
    }

    func testPromptHistoryPreservesDamagedAndNewerFiles() throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appending(path: UUID().uuidString)
        try files.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? files.removeItem(at: root) }
        let url = root.appending(path: "prompt-history.json")
        let store = PromptHistory(directory: root)
        let data = try fixtureData("capabilities", "minimal")
        let model = try XCTUnwrap(Wire.decode(Capabilities.self, from: data).models.first)
        let request = try GenerationRequest(model: model, prompt: "Pear", width: 512, height: 512, seed: "0000000000000000")
        let entry = PromptHistoryEntry(request: request, lockSeed: true)
        for contents in ["{damaged", #"{"revision":3,"entries":[]}"#] {
            let bytes = Data(contents.utf8)
            try bytes.write(to: url)
            XCTAssertThrowsError(try store.load())
            XCTAssertThrowsError(try store.record(entry))
            XCTAssertThrowsError(try store.clear())
            XCTAssertEqual(try Data(contentsOf: url), bytes)
        }
    }

    func testHistoryMigratesLegacyEntriesAndRemovesPreviewWithEntry() throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appending(path: UUID().uuidString)
        try files.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? files.removeItem(at: root) }
        let url = root.appending(path: "prompt-history.json")
        let legacyID = UUID()
        try Data("""
        {"revision":1,"entries":[{"id":"\(legacyID)","prompt":"Earlier pear","modelID":"example/fixture@sha",
        "width":512,"height":512,"seed":"0000000000000001","lockSeed":true}]}
        """.utf8).write(to: url)
        let store = PromptHistory(directory: root)
        let before = try XCTUnwrap(store.load().first)
        XCTAssertNil(before.completedAt)
        XCTAssertNil(before.preview)
        let scratch = root.appending(path: ".history-\(UUID().uuidString)")
        try files.createDirectory(at: scratch, withIntermediateDirectories: false)
        let data = try fixtureData("capabilities", "minimal")
        let model = try XCTUnwrap(Wire.decode(Capabilities.self, from: data).models.first)
        let request = try GenerationRequest(model: model, prompt: "Finished pear", width: 512, height: 512,
                                            seed: "0000000000000001")
        let png = try XCTUnwrap(Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGPwmG4PAAJJAR+AOmYmAAAAAElFTkSuQmCC"))
        let preview = try XCTUnwrap(PromptHistory.preview(from: png))
        let image = PromptHistoryEntry(request: request, lockSeed: true, jobID: "job-fixture",
                                       completedAt: Date(timeIntervalSince1970: 42), preview: preview)
        _ = try store.record(image)
        let reopened = try store.load()
        XCTAssertEqual(reopened.map(\.id), [image.id, legacyID])
        XCTAssertEqual(reopened.first?.preview, preview)
        XCTAssertEqual(reopened.first?.jobID, "job-fixture")
        XCTAssertEqual(reopened.last?.prompt, "Earlier pear")
        XCTAssertFalse(files.fileExists(atPath: scratch.path))
        let stored = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        XCTAssertEqual(stored["revision"] as? Int, 2)
        _ = try store.delete(image.id)
        XCTAssertEqual(try store.load().map(\.id), [legacyID])
        XCTAssertFalse(try String(contentsOf: url, encoding: .utf8).contains(preview.base64EncodedString()))
    }

    func testStopMessageTracksTheJobThatWouldBeCancelled() {
        let cancels = "This cancels the image you are creating. Other jobs finish first."
        let drains = "Running and queued jobs finish first. Then the Engine stops."
        for state in [JobState.queued, .running] {
            let active = CreationStatus(generating: true, jobID: "own", state: state, cancelling: false)
            XCTAssertEqual(active.stopMessage, cancels)
            XCTAssertEqual(active.jobToCancelOnStop, "own")
        }
        for status in [
            CreationStatus(generating: false, jobID: nil, state: nil, cancelling: false),
            CreationStatus(generating: true, jobID: nil, state: nil, cancelling: false),
            CreationStatus(generating: true, jobID: "own", state: .running, cancelling: true),
            CreationStatus(generating: true, jobID: "own", state: .cancelling, cancelling: true),
            CreationStatus(generating: true, jobID: "own", state: .succeeded, cancelling: false)
        ] {
            XCTAssertEqual(status.stopMessage, drains)
            XCTAssertNil(status.jobToCancelOnStop)
        }
    }

    private func selectionRequest() throws -> GenerationRequest {
        let model = try XCTUnwrap(Wire.decode(Capabilities.self, from: fixtureData("capabilities", "minimal")).models.first)
        return try GenerationRequest(model: model, prompt: "Pear", width: 512, height: 512, seed: "0000000000000000")
    }

    func testHistoryFrameFitsRecordedPixelsEvenForASmallPreview() throws {
        let model = try XCTUnwrap(Wire.decode(Capabilities.self, from: fixtureData("capabilities", "minimal")).models.first)
        func entry(_ width: Int, _ height: Int) throws -> PromptHistoryEntry {
            let request = try GenerationRequest(model: model, prompt: "Pear", width: width, height: height,
                                                seed: "0000000000000000")
            return PromptHistoryEntry(request: request, lockSeed: false)
        }
        let area = CGSize(width: 720, height: 360)
        var selection = ImageSelection()
        selection.select(try entry(768, 512))
        let preview = CGSize(width: 256, height: 171)
        let full = CGSize(width: 768, height: 512)
        for size in [CGSize.zero, preview, full] {
            XCTAssertEqual(selection.frameSize(in: area, imageSize: size), CGSize(width: 540, height: 360))
        }
        let narrow = CGSize(width: 300, height: 360)
        XCTAssertEqual(selection.frameSize(in: narrow, imageSize: preview), CGSize(width: 300, height: 200))
        selection.select(try entry(512, 768))
        XCTAssertEqual(selection.frameSize(in: area, imageSize: preview), CGSize(width: 240, height: 360))
        selection.select(try entry(256, 256))
        XCTAssertEqual(selection.frameSize(in: area, imageSize: preview), CGSize(width: 360, height: 360))
        XCTAssertEqual(selection.frameSize(in: .zero, imageSize: full), .zero)
        selection.select(nil)
        XCTAssertEqual(selection.frameSize(in: area, imageSize: full), CGSize(width: 540, height: 360))
    }

    func testHistoryCacheKeepsSixRecentJobsAndDropsDeletedImages() throws {
        let request = try selectionRequest()
        let entries = (0...6).map { PromptHistoryEntry(request: request, lockSeed: false, jobID: "job-\($0)") }
        var cache = HistoryImageCache<Int>()
        for i in 0..<6 { cache.insert(i, for: entries[i]) }
        XCTAssertEqual(cache.image(for: entries[0]), 0)
        cache.insert(6, for: entries[6])
        XCTAssertNil(cache.image(for: entries[1]))
        for i in [0, 2, 3, 4, 5, 6] { XCTAssertEqual(cache.image(for: entries[i]), i) }
        cache.insert(42, for: entries[0])
        XCTAssertEqual(cache.image(for: entries[0]), 42)
        XCTAssertEqual(cache.image(for: entries[2]), 2)
        let reusedID = PromptHistoryEntry(request: request, lockSeed: false, jobID: "job-0")
        XCTAssertNil(cache.image(for: reusedID))
        cache.retain(entries.filter { $0.id != entries[0].id })
        XCTAssertNil(cache.image(for: entries[0]))
        XCTAssertEqual(cache.image(for: entries[2]), 2)
        cache.retain([])
        for entry in entries { XCTAssertNil(cache.image(for: entry)) }
    }

    func testHistoryLoadCannotPublishAfterReselectionOrReturningToRunningJob() throws {
        let request = try selectionRequest()
        let first = PromptHistoryEntry(request: request, lockSeed: false, jobID: "first")
        let second = PromptHistoryEntry(request: request, lockSeed: false, jobID: "second")
        var selection = ImageSelection()
        selection.begin(prompt: "Pear", modelID: first.modelID, settings: .init())
        selection.select(first)
        let original = selection.revision
        selection.select(second)
        let next = selection.revision
        selection.select(first)
        let latest = selection.revision
        XCTAssertFalse(selection.acceptsHistoryImage(original))
        XCTAssertFalse(selection.acceptsHistoryImage(next))
        XCTAssertTrue(selection.acceptsHistoryImage(latest))
        selection.selectRunning()
        XCTAssertFalse(selection.acceptsHistoryImage(latest))
        selection.select(first)
        let deleted = selection.revision
        selection.select(nil)
        XCTAssertFalse(selection.acceptsHistoryImage(deleted))
    }

    func testPromptNoticeBelongsOnlyToTheFreshImage() throws {
        var selection = ImageSelection()
        let image = PromptHistoryEntry(request: try selectionRequest(), lockSeed: false)
        let warnings = ["unknown", "prompt_truncated: This model reads only the first 512 tokens of a description. The rest was ignored."]
        selection.select(image, warnings: ["prompt_truncated"])
        XCTAssertNotNil(selection.promptNotice)
        selection.select(image, warnings: ["prompt_truncated_later: The rest was ignored."])
        XCTAssertNil(selection.promptNotice)
        selection.select(image, warnings: warnings)
        XCTAssertNotNil(selection.promptNotice)
        selection.dismissPromptNotice()
        XCTAssertNil(selection.promptNotice)
        XCTAssertEqual(selection.historyID, image.id)

        selection.select(image, warnings: warnings)
        selection.select(PromptHistoryEntry(request: try selectionRequest(), lockSeed: false))
        XCTAssertNil(selection.promptNotice)
        selection.select(image)
        XCTAssertNil(selection.promptNotice)
        selection.select(nil, warnings: warnings)
        XCTAssertNotNil(selection.promptNotice)
        selection.select(nil) // New Image or the next creation
        XCTAssertNil(selection.promptNotice)
    }

    func testRunningRowBecomesTheSelectedResultEvenAfterVisitingHistory() throws {
        let request = try selectionRequest()
        for visitHistory in [false, true] {
            var selection = ImageSelection()
            var settings = ModelSettings()
            settings.width = "768"
            settings.lockSeed = true
            let job = selection.begin(prompt: "Pear", modelID: "model@revision", settings: settings)
            XCTAssertTrue(selection.showingCreation)
            XCTAssertEqual(selection.rowID, job.id)
            XCTAssertNil(selection.historyID)
            if visitHistory {
                let other = PromptHistoryEntry(request: request, lockSeed: false)
                selection.select(other)
                let opening = selection.revision
                XCTAssertFalse(selection.showingCreation)
                XCTAssertEqual(selection.historyID, other.id)
                selection.selectRunning()
                XCTAssertNotEqual(selection.revision, opening)
                XCTAssertTrue(selection.showingCreation)
                XCTAssertEqual(selection.running?.prompt, "Pear")
                XCTAssertEqual(selection.running?.modelID, "model@revision")
                XCTAssertEqual(selection.running?.settings, settings)
            }
            let saved = job.completed(request: request, jobID: "job", at: .now, preview: nil)
            XCTAssertTrue(selection.finish(saved: saved, warnings: ["prompt_truncated"]))
            XCTAssertNil(selection.running)
            XCTAssertFalse(selection.showingCreation)
            XCTAssertEqual(selection.historyID, job.id)
            XCTAssertNotNil(selection.promptNotice)
        }
    }

    func testUseSettingsKeepsEffectiveValuesAfterClearingThePicture() throws {
        let data = try fixtureData("capabilities", "minimal")
        let original = try XCTUnwrap(Wire.decode(Capabilities.self, from: data).models.first)
        var wire = try XCTUnwrap(JSONSerialization.jsonObject(with: Wire.encode(original)) as? [String: Any])
        wire["guidance"] = ["min": 0, "max": 10]
        let model = try decodeModel(from: JSONSerialization.data(withJSONObject: wire))
        let effective = EffectiveSettings(model: model.model, revision: model.revision, width: 768, height: 512,
                                          seed: "000000000000002a", profile: "reference", steps: 12, guidance: 3.5,
                                          scheduler: "fixture-schedule", hardwarePath: "", precision: [], optimizations: [:])
        let request = try GenerationRequest(model: model, prompt: "Pear", width: 768, height: 512, seed: effective.seed)
        let entry = PromptHistoryEntry(request: request, lockSeed: false)
        for saved in [entry, nil] {
            var selection = ImageSelection()
            selection.select(saved, warnings: ["prompt_truncated"])
            let draft = try XCTUnwrap(selection.useDisplayedSettings(
                outputPrompt: saved == nil ? "Pear" : "", effective: effective, models: [model], live: true, current: .init()))
            XCTAssertNil(selection.rowID)
            XCTAssertNil(selection.promptNotice)
            XCTAssertEqual(draft.prompt, "Pear")
            XCTAssertEqual(draft.model?.id, model.id)
            XCTAssertEqual(draft.settings.width, "768")
            XCTAssertEqual(draft.settings.height, "512")
            XCTAssertEqual(draft.settings.steps, "12")
            XCTAssertEqual(draft.settings.guidance, "3.5")
            XCTAssertEqual(draft.settings.seed, "000000000000002a")
            XCTAssertTrue(draft.settings.lockSeed)
        }
    }

    func testUseSettingsFromHistoryKeepsSeedAndLeavesRunningJobAlone() throws {
        let model = try XCTUnwrap(Wire.decode(Capabilities.self, from: fixtureData("capabilities", "minimal")).models.first)
        let request = try GenerationRequest(model: model, prompt: "Pear", width: 768, height: 512,
                                            seed: "000000000000002a", steps: 7)
        let entry = PromptHistoryEntry(request: request, lockSeed: false)
        var selection = ImageSelection()
        let job = selection.begin(prompt: "Plum", modelID: model.id, settings: .init())
        selection.select(entry)
        let opening = selection.revision
        let draft = try XCTUnwrap(selection.useDisplayedSettings(
            outputPrompt: "", effective: nil, models: [model], live: false, current: .init()))
        XCTAssertNil(selection.rowID)
        XCTAssertFalse(selection.acceptsHistoryImage(opening))
        XCTAssertEqual(draft.prompt, "Pear")
        XCTAssertEqual(draft.settings.steps, "7")
        XCTAssertEqual(draft.settings.seed, "000000000000002a")
        XCTAssertTrue(draft.settings.lockSeed)
        XCTAssertFalse(entry.lockSeed)
        XCTAssertEqual(selection.running?.id, job.id)
        XCTAssertFalse(selection.finish(saved: entry))
        XCTAssertNil(selection.rowID)
    }

    func testUseSettingsWithoutTheModelCarriesPromptAndSize() throws {
        let model = try XCTUnwrap(Wire.decode(Capabilities.self, from: fixtureData("capabilities", "minimal")).models.first)
        let request = try GenerationRequest(model: model, prompt: "Pear", width: 768, height: 640,
                                            seed: "000000000000002a", steps: 7)
        var selection = ImageSelection()
        selection.select(PromptHistoryEntry(request: request, lockSeed: false))
        var current = ModelSettings()
        current.steps = "12"
        let draft = try XCTUnwrap(selection.useDisplayedSettings(
            outputPrompt: "", effective: nil, models: [], live: true, current: current))
        XCTAssertNil(selection.rowID)
        XCTAssertNil(draft.model)
        XCTAssertNotNil(draft.notice)
        XCTAssertEqual(draft.prompt, "Pear")
        XCTAssertEqual(draft.settings.width, "768")
        XCTAssertEqual(draft.settings.height, "640")
        XCTAssertEqual(draft.settings.steps, "12")
    }

    func testFinishingElsewherePreservesHistoryOrNewImage() throws {
        let request = try selectionRequest()
        for other in [PromptHistoryEntry(request: request, lockSeed: false), nil] {
            var selection = ImageSelection()
            let job = selection.begin(prompt: "Pear", modelID: "model", settings: .init())
            selection.select(other)
            let revision = selection.revision
            XCTAssertFalse(selection.showingCreation)
            XCTAssertEqual(selection.rowID, other?.id)
            XCTAssertEqual(selection.running?.id, job.id)
            let saved = job.completed(request: request, jobID: "job", at: .now, preview: nil)
            XCTAssertFalse(selection.finish(saved: saved, warnings: ["prompt_truncated"]))
            XCTAssertEqual(selection.revision, revision)
            XCTAssertEqual(selection.historyID, other?.id)
            XCTAssertNil(selection.running)
            XCTAssertNil(selection.promptNotice)
        }
    }

    func testFailureAndCancellationOnlyReplaceTheSelectedJob() throws {
        let request = try selectionRequest()
        for selected in [true, false] {
            for failure in ["An error.", nil] {
                var selection = ImageSelection()
                selection.begin(prompt: "Pear", modelID: "model", settings: .init())
                let other = PromptHistoryEntry(request: request, lockSeed: false)
                if !selected { selection.select(other) }
                let stopped = selection.stop(failure: failure)
                XCTAssertNil(selection.running)
                XCTAssertFalse(selection.showingCreation)
                XCTAssertEqual(selection.rowID, selected ? nil : other.id)
                XCTAssertEqual(stopped.cancelled, selected && failure == nil)
                XCTAssertEqual(stopped.notice, failure == nil ? nil :
                    (selected ? "An error." : "The image in progress failed. An error."))
            }
        }
    }

    func testRunningImageIsFirstTodayDespiteSearchAndOnlySavedOnCompletion() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = PromptHistory(directory: root)
        let request = try selectionRequest()
        var selection = ImageSelection()
        let job = selection.begin(prompt: request.prompt, modelID: "model", settings: .init())
        let now = Date()
        let today = Calendar.current.startOfDay(for: now)
        let old = PromptHistoryEntry(request: request, lockSeed: false, completedAt: now)
        let hits = HistorySection.groups([old], running: job, query: "pear", today: now)
        XCTAssertEqual(hits.map(\.day), [today])
        XCTAssertEqual(hits.first?.rows.map(\.id), [job.id, old.id])
        let misses = HistorySection.groups([old], running: job, query: "apple", today: now)
        XCTAssertEqual(misses.map(\.day), [today])
        XCTAssertEqual(misses.first?.rows.map(\.id), [job.id])
        XCTAssertTrue(try store.load().isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appending(path: "prompt-history.json").path))
        let entry = job.completed(request: request, jobID: "job", at: now, preview: nil)
        let saved = try store.record(entry)
        XCTAssertTrue(selection.finish(saved: entry))
        XCTAssertEqual(try store.load().map(\.id), [job.id])
        XCTAssertEqual(HistorySection.groups(saved, running: selection.running, query: "", today: now).first?.rows.map(\.id), [job.id])
        XCTAssertTrue(HistorySection.groups(saved, running: nil, query: "apple").isEmpty)
    }

    func testDrawingRingUsesOnlyMeasuredSteps() throws {
        XCTAssertNil(DrawingProgress(nil))
        XCTAssertNil(DrawingProgress(.init(kind: .indeterminate, completed: nil, total: nil)))
        XCTAssertNil(DrawingProgress(.init(kind: .steps, completed: 0, total: 0)))
        let drawing = try XCTUnwrap(DrawingProgress(.init(kind: .steps, completed: 3, total: 8)))
        XCTAssertEqual(drawing.caption, "Step 3 of 8")
        XCTAssertEqual(drawing.stepLabel, "3 of 8 steps complete")
        XCTAssertEqual(drawing.fraction, 0.375)
    }

    private func fixtureData(_ schema: String, _ label: String) throws -> Data {
        let file = Self.directory.appending(path: "\(schema).json")
        let fixtures = try JSONDecoder().decode([Fixture].self, from: Data(contentsOf: file))
        return try JSONEncoder().encode(XCTUnwrap(fixtures.first { $0.label == label }).instance)
    }
}
