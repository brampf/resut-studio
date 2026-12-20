import Darwin
import CryptoKit
import Foundation
import os

private typealias Object = [String: Any]

private struct MockCLI {
    private let arguments: [String]
    private let root: URL
    private let scenario: String
    private let files = FileManager.default
    private let job = "job-fixture"
    private let managedModel = "black-forest-labs/FLUX.2-klein-4B"
    private let managedRevision = "e7b7dc27f91deacad38e78976d1f2b499d76a294"
    private let flux = "black-forest-labs/flux-3-image-klein"
    private let fluxRevision = "3b767ff9b5261d71645e2ec49d87d298d955238d"
    private var fluxScene: Bool { scenario.hasPrefix("flux3-") || scenario.hasPrefix("models-flux3") }
    private var fluxInstalled: Bool { scenario.hasPrefix("flux3-") || exists("flux-installed") }
    private let png: Data

    init(arguments: [String], root: URL) throws {
        self.arguments = arguments
        self.root = root
        scenario = try String(contentsOf: root.appending(path: "scenario"), encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        png = (["review-result", "flux3-result"].contains(scenario) ? try? Data(contentsOf: root.appending(path: "review.png")) : nil)
            ?? Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGPwmG4PAAJJAR+AOmYmAAAAAElFTkSuQmCC")!
    }

    func run() throws -> Int32 {
        if exists("record-commands") {
            let descriptor = open(state("commands").path, O_WRONLY | O_APPEND | O_CREAT, 0o600)
            guard descriptor >= 0 else { throw FixtureError.missing }
            let log = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
            try log.write(contentsOf: Data((arguments.joined(separator: " ") + "\n").utf8))
        }
        switch arguments {
        case ["--version", "--json"]:
            switch scenario {
            case "wrong":
                print("Another program 1.0")
                return 0
            case "invalid-version":
                print("{\"engine_version\":")
                return 0
            case "large-version":
                try FileHandle.standardOutput.write(contentsOf: Data(repeating: 123, count: 1_048_577))
                return 0
            case "hang-version":
                signal(SIGTERM, SIG_IGN)
                sleep(60)
                return 0
            default: break
            }
            try emit(identity())
        case ["status", "--json"]:
            try emit(status())
        case ["start", "--json"]:
            let starts = (try? String(contentsOf: state("starts"), encoding: .utf8)).flatMap(Int.init) ?? 0
            try String(starts + 1).write(to: state("starts"), atomically: true, encoding: .utf8)
            if scenario == "start-failed" { return try failure("unavailable") }
            if scenario == "slow-start" {
                try Data().write(to: state("starting"))
                usleep(300_000)
                try files.removeItem(at: state("starting"))
            }
            try Data().write(to: state("running"))
            if scenario == "other-daemon" { try Data().write(to: state("selected-start")) }
            if exists("request") { try Data().write(to: state("restarted")) }
            try emit(status())
        case ["stop", "--json"]:
            if exists("running") { try files.removeItem(at: state("running")) }
            try emit(status())
        case ["capabilities", "--json"]:
            guard exists("running") else { return try failure("unavailable") }
            try emit(capabilities())
        default:
            if arguments.first == "model" { return try modelCommand() }
            guard exists("running") else { return try failure("unavailable") }
            return try jobOrArtifactCommand()
        }
        return 0
    }

    private func modelCommand() throws -> Int32 {
        let managing = scenario.hasPrefix("models")
        let events = arguments.suffix(2) == ["--events", "jsonl"]
        if arguments.prefix(2) == ["model", "list"] {
            if events {
                try modelProgress("rehash")
                if scenario == "models-list-wait" { sleep(20) }
            }
            if fluxScene {
                let models = try require(capabilities()["models"] as? [Object])
                let rows = models.map { row in
                    if row["model"] as? String == flux { return fluxRow }
                    return ["model": row["model"]!, "revision": row["revision"]!, "state": row["state"]!,
                     "store_bytes": 64, "referenced": false,
                     "installed_precisions": row["installed_precisions"]!] as Object
                }
                // Keep the import row visible at the top of the review window.
                let visible = scenario.hasPrefix("models-flux3") ? Array(rows.reversed()) : rows
                try modelResult(reply(kind: "models", values: ["models": visible]), events: events)
            } else if managing {
                try modelResult(reply(kind: "models", values: ["models": [storeModel()]]), events: events)
            } else {
                let rows = try require(capabilities()["models"] as? [Object])
                let summaries = rows.map { row in
                    ["model": row["model"]!, "revision": row["revision"]!, "state": "available",
                     "store_bytes": 64, "referenced": false,
                     "installed_precisions": [[
                        "profile": (row["profiles"] as? [String])?.first ?? "reference",
                        "precision": (row["precision"] as? [String])?.first ?? "bf16",
                        "state": "available", "store_bytes": 64
                     ]]]
                }
                try modelResult(reply(kind: "models", values: ["models": summaries]), events: events)
            }
            return 0
        }
        if fluxScene, arguments.count > 3, arguments[2].contains(flux) {
            return try fluxCommand(events: events)
        }
        guard managing, arguments.count > 3 else { return try failure("invalid_input") }
        if arguments[1] == "download" {
            let source = arguments[2]
            guard [managedModel, "https://huggingface.co/\(managedModel)",
                   "https://huggingface.co/\(managedModel)/tree/\(managedRevision)"].contains(source) else {
                return try modelFailure("unsupported-download-source", events: false)
            }
            var selected: [String] = []
            for index in arguments.indices where arguments[index] == "--precision" && index + 1 < arguments.count {
                selected.append(arguments[index + 1])
            }
            var plan = try fixture("model-download-plan", "resume-with-same-volume-clone")
            plan["model"] = managedModel
            plan["revision"] = managedRevision
            plan["precisions"] = selected
            let store = try modelStore()
            if !files.fileExists(atPath: store.appending(path: "partial").path) {
                var file = try require((plan["files"] as? [Object])?.first)
                file["staged_bytes"] = 0
                file["transfer_bytes"] = file["size_bytes"]
                plan["files"] = [file]
                plan["staged_bytes"] = 0
                plan["transfer_bytes"] = file["size_bytes"]
            }
            let installed = try installedPrecisions()
            let hasOriginals = files.fileExists(atPath: store.appending(path: "originals").path)
            let fromCache = try files.fileExists(atPath: cachedModelFile().path)
            let stagedComplete = files.fileExists(atPath: store.appending(path: "staged-complete").path)
            let alreadyInstalled = selected.allSatisfy(installed.contains)
            let local = alreadyInstalled || hasOriginals || fromCache || stagedComplete
            if local {
                plan["transfer_bytes"] = 0
                plan["staged_bytes"] = stagedComplete && !alreadyInstalled && !hasOriginals ? 32 : 0
                plan["original_bytes_needed"] = hasOriginals || alreadyInstalled ? 0 : 32
                plan["conversion_bytes_needed"] = alreadyInstalled ? 0 : 128
                plan["cache_bytes"] = fromCache && !hasOriginals && !alreadyInstalled && !stagedComplete ? 32 : 0
                var file = try require((plan["files"] as? [Object])?.first)
                for key in ["transfer_bytes", "staged_bytes", "cache_bytes"] { file[key] = plan[key] }
                plan["files"] = [file]
            }
            let offline = arguments.contains("--offline")
            if arguments.contains("--plan") {
                guard !offline else { return try failure("invalid_input") }
                if events { try modelProgress("rehash") }
                try modelResult(plan, events: events)
                return 0
            }
            guard events else { return try failure("invalid_input") }
            if offline {
                guard local else { return try modelFailure("offline-install-download-required", events: false) }
                try modelProgress("rehash")
                if exists("running") { return try modelFailure("daemon-running-during-publication", events: true) }
                return try publishModel(plan: plan, selected: selected, store: store)
            }
            return try transfer(plan: plan, selected: selected)
        }
        if arguments.count >= 6, arguments[1] == "remove", arguments[2] == managedModel,
           arguments[3...4] == ["--revision", managedRevision] {
            if exists("running") { return try modelFailure("daemon-running-during-publication", events: events) }
            let store = try modelStore()
            var installed = try installedPrecisions()
            if let index = arguments.firstIndex(of: "--precision"), index + 1 < arguments.count {
                installed.removeAll { $0 == arguments[index + 1] }
                try installed.joined(separator: ",").write(to: store.appending(path: "installed"), atomically: true, encoding: .utf8)
            } else {
                let targets = arguments.contains("--originals") ? ["originals"] :
                    arguments.contains("--partial") ? ["partial", "staged-complete"] :
                    ["installed", "originals", "partial", "staged-complete"]
                for target in targets {
                    let url = store.appending(path: target)
                    if files.fileExists(atPath: url.path) { try files.removeItem(at: url) }
                }
            }
            try modelResult(reply(kind: "model", values: ["model": storeModel(), "manifest": NSNull()]), events: events)
            return 0
        }
        return try failure("invalid_input")
    }

    private func fluxCommand(events: Bool) throws -> Int32 {
        _ = try modelStore()
        let cached = scenario == "models-flux3-import" || exists("flux-cache")
        let bytes = 18_000_000_000
        var plan = try fixture("model-download-plan", "resume-with-same-volume-clone")
        plan["model"] = flux
        plan["revision"] = fluxRevision
        plan["license"] = "FLUX Kommunity License v1.0 and component terms"
        plan["supported"] = cached || fluxInstalled
        plan["precisions"] = ["bf16"]
        plan["free_bytes"] = scenario == "models-flux3-space" ? 1_000 : 60_000_000_000
        plan["required_free_bytes"] = fluxInstalled ? 0 : 2 * bytes
        plan["original_bytes_needed"] = fluxInstalled ? 0 : bytes
        plan["conversion_bytes_needed"] = fluxInstalled ? 0 : bytes
        plan["cache_bytes"] = cached && !fluxInstalled ? bytes : 0
        plan["transfer_bytes"] = 0
        plan["staged_bytes"] = 0
        var file = try require((plan["files"] as? [Object])?.first)
        file["file"] = "weights.safetensors"
        file["size_bytes"] = bytes
        for key in ["transfer_bytes", "staged_bytes", "cache_bytes"] { file[key] = plan[key] }
        plan["files"] = [file]

        let download = arguments[1] == "download"
        if download {
            guard arguments.count >= 5, arguments[3...4] == ["--precision", "bf16"],
                  [flux, "https://huggingface.co/\(flux)", "https://huggingface.co/\(flux)/tree/\(fluxRevision)"].contains(arguments[2])
            else { return try modelFailure("unsupported-download-source", events: false) }
            if arguments.contains("--plan") {
                try modelResult(plan, events: events)
                return 0
            }
            guard arguments.contains("--offline") else { return try failure("unsupported_capability") }
            guard cached else { return try modelFailure("offline-install-download-required", events: false) }
        } else {
            guard arguments.count >= 7, arguments[2...4] == [flux, "--revision", fluxRevision] else {
                return try failure("invalid_input", field: "/revision", message: "Wrong snapshot revision.")
            }
        }
        if exists("running") { return try modelFailure("daemon-running-during-publication", events: false) }
        if scenario == "models-flux3-space" {
            return try modelFailure("resource_refused", resource: "disk_space", events: false)
        }
        if arguments[1] == "import" {
            guard arguments[5] == "--directory", arguments[6].hasPrefix("/") else { return try failure("invalid_input") }
            if scenario == "models-flux3-revision" {
                return try failure("integrity_failed", field: "weights.safetensors", message: "File does not match the pinned revision.")
            }
            try Data().write(to: state("flux-originals"))
        } else if !download {
            guard arguments[1] == "convert", arguments[5...6] == ["--precision", "bf16"],
                  exists("flux-originals") else { return try failure("invalid_input") }
        }
        if events {
            try modelProgress("rehash")
            if download || arguments[1] == "import" { try modelProgress("import") }
            if scenario == "models-flux3-import" { sleep(20) }
        }
        if download || arguments[1] == "convert" {
            if events { try modelProgress("convert") }
            try Data().write(to: state("flux-installed"))
        }
        let response = reply(kind: "model", values: ["model": fluxRow, "manifest": NSNull()])
        try modelResult(download ? ["download": plan, "response": response] : response, events: events)
        return 0
    }

    private var fluxRow: Object {
        let conversions: [Object] = fluxInstalled ? [
            ["profile": "reference", "precision": "bf16", "state": "available", "store_bytes": 18_000_000_000]
        ] : []
        return ["model": flux, "revision": fluxRevision, "state": fluxInstalled ? "available" : "absent",
                "referenced": false, "store_bytes": fluxInstalled ? 36_000_000_000 : 0,
                "installed_precisions": conversions]
    }

    private func cachedModelFile() throws -> URL {
        _ = try modelStore() // Verify that both mock roots are in the test workspace.
        let cache = URL(fileURLWithPath: try require(ProcessInfo.processInfo.environment["HF_HUB_CACHE"]))
        return cache.appending(path: "models--black-forest-labs--FLUX.2-klein-4B/snapshots/\(managedRevision)/tokenizer/tokenizer.json")
    }

    private func modelProgress(_ phase: String) throws {
        var fixture = try fixture("model-operation-event", "resumed-file-progress")
        var event = try object(fixture["event"])
        event["phase"] = phase
        fixture["event"] = event
        try emit(fixture)
    }

    private func modelResult(_ document: Object, events: Bool) throws {
        try emit(events ? ["event_revision": 1, "event": ["type": "result", "result": [
            "status": "succeeded", "output": document
        ]]] : document)
    }

    private func transfer(plan: Object, selected: [String]) throws -> Int32 {
        let store = try modelStore()
        try files.createDirectory(at: store, withIntermediateDirectories: true)
        let partial = store.appending(path: "partial")
        let staged = files.fileExists(atPath: partial.path)
        let cancelled = OSAllocatedUnfairLock(initialState: false)
        signal(SIGINT, SIG_IGN)
        let interrupt = DispatchSource.makeSignalSource(signal: SIGINT, queue: .global())
        interrupt.setEventHandler { cancelled.withLock { $0 = true } }
        interrupt.resume()
        defer { interrupt.cancel() }
        try emit(fixture("model-operation-event", "resumed-file-progress"))
        try Data().write(to: partial)
        if !staged {
            for _ in 0..<(scenario == "models-installing" ? 1_800 : 320) {
                if cancelled.withLock({ $0 }) { return try modelFailure("cancelled", events: true) }
                usleep(25_000)
            }
        }
        if scenario == "models-failure" {
            return try modelFailure("unavailable", resource: "download_failed", events: true)
        }
        if cancelled.withLock({ $0 }) { return try modelFailure("cancelled", events: true) }
        try Data().write(to: store.appending(path: "staged-complete"))
        if exists("running") { return try modelFailure("daemon-running-during-publication", events: true) }
        return try publishModel(plan: plan, selected: selected, store: store)
    }

    private func publishModel(plan: Object, selected: [String], store: URL) throws -> Int32 {
        try files.createDirectory(at: store, withIntermediateDirectories: true)
        let installed = Set(try installedPrecisions() + selected).sorted()
        try installed.joined(separator: ",").write(to: store.appending(path: "installed"), atomically: true, encoding: .utf8)
        try Data().write(to: store.appending(path: "originals"))
        for name in ["partial", "staged-complete"] {
            let item = store.appending(path: name)
            if files.fileExists(atPath: item.path) { try files.removeItem(at: item) }
        }
        let response = reply(kind: "model", values: ["model": try storeModel(), "manifest": NSNull()])
        try emit(["event_revision": 1, "event": ["type": "result", "result": [
            "status": "succeeded", "output": ["download": plan, "response": response]
        ]]])
        return 0
    }

    private func modelFailure(_ label: String, resource: String? = nil, events: Bool) throws -> Int32 {
        var failure = try fixture("structured-error", label)
        if let resource { failure["context"] = ["resource": resource] }
        if label == "unsupported-download-source" {
            failure["context"] = ["field": "/source", "supported_models": [
                ["model": managedModel, "revision": managedRevision],
                ["model": "Tongyi-MAI/Z-Image-Turbo", "revision": "f332072aa78be7aecdf3ee76d5c247082da564a6"]
            ]]
        }
        if events {
            try emit(["event_revision": 1, "event": ["type": "result", "result": ["status": "failed", "error": failure]]])
        } else {
            try emit(failure)
        }
        return Int32(try row("structured-error", label)["exit_code"] as? Int ?? 4)
    }

    private func modelStore() throws -> URL {
        let environment = ProcessInfo.processInfo.environment
        let store = URL(fileURLWithPath: try require(environment["RESUT_MODEL_STORE_ROOT"]))
        let cache = URL(fileURLWithPath: try require(environment["HF_HUB_CACHE"]))
        let workspace = root.deletingLastPathComponent().resolvingSymlinksInPath().path
        guard store.resolvingSymlinksInPath().path.hasPrefix(workspace + "/"),
              cache.resolvingSymlinksInPath().path.hasPrefix(workspace + "/") else { throw FixtureError.missing }
        return store
    }

    private func installedPrecisions() throws -> [String] {
        let store = try modelStore()
        let text = try? String(contentsOf: store.appending(path: "installed"), encoding: .utf8)
        return (text ?? "").split(separator: ",").map(String.init)
    }

    private func storeModel() throws -> Object {
        let store = try modelStore()
        let installed = try installedPrecisions().map { precision in
            ["precision": precision, "profile": precision == "bf16" ? "reference" : "optimized",
             "state": "available", "store_bytes": 64] as Object
        }
        let original = files.fileExists(atPath: store.appending(path: "originals").path) ? 128 : 0
        let partial = files.fileExists(atPath: store.appending(path: "staged-complete").path) ? 32 :
            files.fileExists(atPath: store.appending(path: "partial").path) ? 16 : 0
        return ["model": managedModel, "revision": managedRevision, "state": installed.isEmpty ? "absent" : "available",
                "store_bytes": installed.count * 64 + original, "referenced": false,
                "installed_precisions": installed, "original_bytes": original, "partial_bytes": partial]
    }

    private func jobOrArtifactCommand() throws -> Int32 {
        if arguments.count >= 4, Array(arguments.prefix(2)) == ["generate", "--request"] {
            let file = URL(fileURLWithPath: arguments[2])
            switch Array(arguments.dropFirst(3)) {
            case ["--events", "jsonl"]: return try generate(at: file, stream: true)
            case ["--json"]: return try generate(at: file, stream: false)
            default: break
            }
        }
        switch arguments {
        case ["job", "cancel", job, "--json"]:
            guard exists("active") else { return try failure("not_found") }
            try Data().write(to: state("cancelled"), options: .atomic)
            try emit(reply(kind: "job", values: ["job": snapshot(state: "cancelling")]))
        case ["job", "status", job, "--json"]:
            if scenario == "pruned" { return try failure("not_found") }
            let jobState: String
            if scenario == "interrupted" {
                guard exists("restarted") else { return try failure("unavailable") }
                jobState = "interrupted"
            } else {
                jobState = exists("cancelled") ? "cancelled" : exists("active") ? "running" : "succeeded"
            }
            try emit(reply(kind: "job", values: ["job": snapshot(state: jobState)]))
        case ["job", "wait", job, "--events", "jsonl"]:
            if scenario == "interrupted" { return try failure("unavailable") }
            guard ["reconnect", "out-of-order"].contains(scenario) else { return try failure("not_found") }
            try emit(fixture("job-event", "queued"))
            try emit(fixture("job-event", "running"))
            try emit(event(["type": "result", "result": result(label: "succeeded")], sequence: 5))
        default:
            if arguments.count == 6, Array(arguments.prefix(3)) == ["artifact", "export", "image-fixture"],
               arguments[3] == "--directory", arguments[5] == "--json" {
                return try export(to: arguments[4])
            }
            return try failure("invalid_input")
        }
        return 0
    }

    private func generate(at file: URL, stream: Bool) throws -> Int32 {
        let attempts = (try? String(contentsOf: state("attempts"), encoding: .utf8)).flatMap(Int.init) ?? 0
        try String(attempts + 1).write(to: state("attempts"), atomically: true, encoding: .utf8)
        if scenario.hasPrefix("error:") { return try failure(String(scenario.dropFirst("error:".count))) }
        if scenario.hasPrefix("exit:"), let code = Int32(scenario.dropFirst("exit:".count)) { return code }
        let data = try Data(contentsOf: file)
        let request = try object(JSONSerialization.jsonObject(with: data))
        let parameters = try object(request["parameters"])
        let models = try require(capabilities()["models"] as? [Object])
        guard let model = models.first(where: { $0["model"] as? String == request["model"] as? String }),
              accepts(precision: parameters["precision"] as? String, profile: request["profile"] as? String, model: model),
              model["revision"] as? String == request["revision"] as? String,
              request["task"] as? String == "text_to_image", request["request_revision"] as? Int == 1,
              request["output_directory"] == nil else { return try failure("unsupported_capability") }
        if request["model"] as? String == flux {
            guard fluxInstalled, parameters["guidance"] == nil, parameters["steps"] as? Int == 16 else {
                return try failure("unsupported_capability")
            }
            if scenario == "flux3-prompt" {
                return try failure("invalid_input", field: "/prompt",
                                   message: "The prompt uses 338 tokens including formatting. This model allows 300. Shorten the prompt.")
            }
            if scenario == "flux3-size" {
                return try failure("invalid_input", field: "/width",
                                   message: "This model does not accept 640 × 480. Try 512 × 512.")
            }
        }
        if let cap = model["max_image_area"] as? Int,
           let width = request["width"] as? Int, let height = request["height"] as? Int,
           width > 0, height > 0 {
            if width > cap / height {
                return try failure("invalid_input", field: "/height", message: "Image area exceeds \(cap) pixels.")
            }
            if let side = model["admissible_max_square"] as? Int, width * height > side * side {
                return try failure("resource_refused")
            }
        } else if (request["width"] as? Int == 2048 && request["height"] as? Int == 2048) ||
            (scenario == "review-resource" && request["width"] as? Int == 1536 && request["height"] as? Int == 1024) {
            return try failure("resource_refused")
        }
        if scenario == "lost-submit" {
            try FileHandle.standardOutput.write(contentsOf: Data("{\"event_revision\":".utf8))
            return 5
        }
        try data.write(to: state("request"))
        if exists("cancelled") { try files.removeItem(at: state("cancelled")) }

        if !stream {
            try emit(result(label: "succeeded"))
            return 0
        }
        try emit(fixture("job-event", "queued"))
        try emit(fixture("job-event", "running"))
        try emit(fixture("job-event", "progress-unknown"))
        if request["model"] as? String == flux {
            try Data().write(to: state("active"), options: .atomic)
            defer { try? files.removeItem(at: state("active")) }
            for step in 0...16 {
                try emit(event(["type": "progress", "stage": "denoise",
                                "progress": ["kind": "steps", "completed": step, "total": 16]], sequence: 3 + step))
                if scenario == "flux3-slow", step < 16 {
                    for _ in 0..<85 {
                        if exists("cancelled") {
                            try emit(event(["type": "transition", "transition": ["from": "running", "to": "cancelling"]], sequence: 4 + step))
                            return try finish("cancelled", from: "cancelling", sequence: 5 + step, exit: 6)
                        }
                        usleep(100_000)
                    }
                }
            }
            return try finish("succeeded", from: "running", sequence: 20, exit: 0)
        }
        try emit(fixture("job-event", "progress-steps"))

        if scenario == "out-of-order" {
            try emit(fixture("job-event", "progress-unknown"))
            return 5
        }
        if scenario == "interrupted" {
            try files.removeItem(at: state("running"))
            return 5
        }
        if scenario == "long" || scenario == "review-generating" {
            try Data().write(to: state("active"), options: .atomic)
            defer { try? files.removeItem(at: state("active")) }
            for step in 1...4 {
                usleep(scenario == "review-generating" ? 7_000_000 : 650_000)
                try emit(event(["type": "progress", "stage": "denoise",
                                "progress": ["kind": "steps", "completed": step, "total": 4]], sequence: 3 + step))
            }
            return try finish("succeeded", from: "running", sequence: 8, exit: 0)
        }

        if scenario == "reconnect" { return 5 }
        if scenario == "cancel" {
            try Data().write(to: state("active"), options: .atomic)
            defer { try? files.removeItem(at: state("active")) }
            // The test waits for live progress before issuing the separate cancellation call.
            try emit(event(["type": "progress", "stage": "denoise",
                            "progress": ["kind": "steps", "completed": 1, "total": 4]], sequence: 4))
            let deadline = ContinuousClock.now.advanced(by: .seconds(20))
            while !exists("cancelled"), ContinuousClock.now < deadline { usleep(10_000) }
            guard exists("cancelled") else { return 5 }
            try emit(event(["type": "transition", "transition": ["from": "running", "to": "cancelling"]], sequence: 5))
            return try finish("cancelled", from: "cancelling", sequence: 6, exit: 6)
        }
        if scenario == "failed" { return try finish("failed", from: "running", sequence: 4, exit: 5) }
        return try finish("succeeded", from: "running", sequence: 4, exit: 0)
    }

    private func accepts(precision: String?, profile: String?, model: Object) -> Bool {
        if let installed = model["installed_precisions"] as? [Object] {
            return installed.contains { $0["precision"] as? String == precision && $0["profile"] as? String == profile }
        }
        return (model["profiles"] as? [String])?.first == profile && (model["precision"] as? [String])?.first == precision
    }

    private func finish(_ label: String, from: String, sequence: Int, exit: Int32) throws -> Int32 {
        try emit(event(["type": "transition", "transition": ["from": from, "to": label]], sequence: sequence))
        try emit(event(["type": "result", "result": result(label: label)], sequence: sequence + 1))
        return exit
    }

    private func export(to path: String) throws -> Int32 {
        guard path.hasPrefix("/") else { return try failure("unsafe_path") }
        guard let physicalPath = realpath(path, nil) else { return try failure("unsafe_path") }
        defer { free(physicalPath) }
        guard path == String(cString: physicalPath) else { return try failure("unsafe_path") }
        let directory = URL(fileURLWithPath: path, isDirectory: true)
        var info = stat()
        guard lstat(path, &info) == 0, info.st_uid == geteuid(), info.st_mode & S_IFMT == S_IFDIR else {
            return try failure("unsafe_path")
        }
        if scenario == "export-denied" { return try failure("permission_denied") }
        if scenario == "export-full" {
            // The public E3 contract reports destination I/O for ENOSPC.
            try png.prefix(3).write(to: directory.appending(path: "partial.png"))
            var error = try fixture("structured-error", "execution_failed")
            error["context"] = ["field": "/command/directory", "resource": "export_destination_io"]
            try emit(reply(kind: "error", values: ["error": error]))
            return 5
        }

        let name = "image-fixture.png"
        let target = directory.appending(path: name)
        if files.fileExists(atPath: target.path) { return try failure("invalid_input") }
        let bytes: Data
        switch scenario {
        case "bad-size": bytes = png + Data([0])
        case "bad-digest": bytes = png.dropLast() + Data([0])
        case "symlink":
            try png.write(to: state("outside.png"))
            try files.createSymbolicLink(at: target, withDestinationURL: state("outside.png"))
            bytes = png
        default: bytes = png
        }
        if scenario != "symlink" { try bytes.write(to: target, options: .withoutOverwriting) }
        let exportedPath = scenario == "unsafe-export-path" ? "../image-fixture.png" : name
        try emit(reply(kind: "artifact_export", values: ["artifact": artifact, "path": exportedPath]))
        return 0
    }

    private var artifact: Object {
        let dimensions = png.count >= 24 ? (16..<24).map { Int(png[$0]) } : Array(repeating: 0, count: 8)
        return ["id": "image-fixture", "media_type": "image/png", "size_bytes": png.count,
                "sha256": SHA256.hash(data: png).map { String(format: "%02x", $0) }.joined(),
                "image": ["width": dimensions.prefix(4).reduce(0) { $0 * 256 + $1 },
                          "height": dimensions.suffix(4).reduce(0) { $0 * 256 + $1 }]]
    }

    private func identity() throws -> Object {
        var identity = try fixture("build-identity", "version-with-build-metadata")
        identity["engine_version"] = scenario == "version" ? "0.2.0" : "0.1.3+mock.1"
        identity["dirty"] = ["dirty", "rebuilt"].contains(scenario)
        if scenario == "rebuilt" { identity["git_commit"] = String(repeating: "c", count: 40) }
        identity["variant"] = scenario == "minimal" ? "minimal" : "standard"
        identity["features"] = scenario == "minimal" ? [] : ["telemetry"]
        return identity
    }

    private func daemonIdentity() throws -> Object {
        var value = try identity()
        value["binary_sha256"] = String(repeating: "d", count: 64)
        if scenario == "other-daemon", !exists("selected-start") {
            value["git_commit"] = String(repeating: "e", count: 40)
        }
        return value
    }

    private func capabilities() throws -> Object {
        var value = try fixture("capabilities", "minimal")
        value["engine"] = try daemonIdentity()
        switch scenario {
        case "discovery": value["discovery_revision"] = 2
        case "cli":
            var interfaces = try object(value["interfaces"])
            interfaces["cli"] = [2]
            value["interfaces"] = interfaces
        default: break
        }
        switch scenario {
        case "size-qhd", "size-qhd-portrait", "size-qhd-klein", "size-over-cap", "size-memory":
            let bounded = try fixture("capabilities", "bounded-area")
            var klein = try require((bounded["models"] as? [Object])?.first)
            klein["model"] = managedModel
            klein["revision"] = managedRevision
            klein["admissible_max_square"] = 2048
            var zImage = klein
            zImage["model"] = "Tongyi-MAI/Z-Image-Turbo"
            zImage["revision"] = "f332072aa78be7aecdf3ee76d5c247082da564a6"
            zImage["admissible_max_square"] = 2000
            value["models"] = [klein, zImage]
            return value
        default: break
        }
        let native = try require((value["models"] as? [Object])?.first)
        if fluxScene {
            var klein = native
            klein["model"] = managedModel
            klein["revision"] = managedRevision
            klein["installed_precisions"] = [["precision": "bf16", "profile": "reference", "state": "available", "store_bytes": 64]]
            var zImage = klein
            zImage["model"] = "Tongyi-MAI/Z-Image-Turbo"
            zImage["revision"] = "f332072aa78be7aecdf3ee76d5c247082da564a6"
            zImage["guidance"] = ["min": 0.0, "max": 7.5]
            var third = native
            for key in ["model", "revision", "state", "installed_precisions"] { third[key] = fluxRow[key] }
            third["steps"] = ["min": 16, "max": 16]
            third["max_prompt_tokens"] = scenario == "flux3-prompt" ? 300 : 4096
            third["max_image_area"] = 1_048_576
            for axis in ["width", "height"] { third[axis] = ["min": 256, "max": 1024, "multiple_of": 16] }
            value["models"] = [klein, zImage, third]
            return value
        }
        if scenario.hasPrefix("models") {
            let stored = try storeModel()
            var model = native
            for key in ["model", "revision", "state", "installed_precisions", "original_bytes", "partial_bytes"] {
                model[key] = stored[key]
            }
            let conversions = try require(stored["installed_precisions"] as? [Object])
            model["profiles"] = Array(Set(conversions.compactMap { $0["profile"] as? String })).sorted()
            model["precision"] = conversions.compactMap { $0["precision"] as? String }
            value["models"] = [model]
            return value
        }
        var optimized = native
        optimized["admissible_max_square"] = 1536
        optimized["model"] = "example/optimized-model"
        optimized["profiles"] = ["optimized"]
        optimized["precision"] = ["u4"]
        optimized["guidance"] = ["min": 0.0, "max": 7.5]
        value["models"] = [native, optimized]
        return value
    }

    private func status() throws -> Object {
        var value = try fixture("daemon-status", "ready-with-work")
        value["state"] = exists("running") ? "ready" : "stopped"
        value["active_job"] = exists("active") ? job as Any : NSNull()
        value["waiting_jobs"] = exists("queued") ? 1 : 0
        value["engine"] = try exists("running") ? daemonIdentity() : identity()
        return value
    }

    private func result(label: String) throws -> Object {
        var value = try fixture("generation-result", label)
        value["engine"] = try daemonIdentity()
        if label == "succeeded" {
            let request = try object(JSONSerialization.jsonObject(with: Data(contentsOf: state("request"))))
            let parameters = try object(request["parameters"])
            var outcome = try object(value["outcome"])
            var effective = try object(outcome["effective_settings"])
            for key in ["model", "revision", "width", "height", "seed", "profile"] {
                effective[key] = request[key]
            }
            effective["steps"] = parameters["steps"] ?? 4
            effective["guidance"] = parameters["guidance"] ?? 0
            effective["precision"] = [["component": "transformer", "weights": parameters["precision"] ?? "bf16",
                                       "arithmetic": request["model"] as? String == flux ? "f32" : "bf16", "accumulator": "f32"]]
            outcome["outputs"] = [artifact]
            if scenario == "metrics" || scenario == "long" {
                let method: Object = ["aggregation": "instant", "clock": "none"]
                outcome["measurements"] = [
                    ["metric": "admission_peak", "unit": "bytes", "source": "admission",
                     "observation": ["availability": "estimated", "value": 4096, "method": method,
                                     "reason": "Admission estimate"]],
                    ["metric": "device_time", "unit": "nanoseconds", "source": "device",
                     "observation": ["availability": "unavailable", "value": NSNull(), "reason": "Device clock unavailable"]]
                ]
            }
            outcome["effective_settings"] = effective
            value["outcome"] = outcome
        }
        return value
    }

    private func snapshot(state jobState: String) throws -> Object {
        var value = try fixture("job-snapshot", "queued")
        value["engine"] = try daemonIdentity()
        value["state"] = jobState
        value["request"] = try JSONSerialization.jsonObject(with: Data(contentsOf: state("request")))
        if ["succeeded", "cancelled", "interrupted"].contains(jobState) { value["outcome"] = try result(label: jobState)["outcome"] }
        return value
    }

    private func event(_ payload: Object, sequence: Int) -> Object {
        ["event_revision": 1, "job_id": job, "sequence": sequence,
         "timestamp_unix_ms": 1_760_000_000_000 + sequence, "event": payload]
    }

    private func reply(kind: String, values: Object) -> Object {
        var reply = values
        reply["kind"] = kind
        return ["ipc_revision": 1, "reply": reply]
    }

    private func failure(_ label: String, field: String? = nil, message: String? = nil) throws -> Int32 {
        let fixture = try row("structured-error", label)
        var error = try object(fixture["instance"])
        if let field {
            var context = try object(error["context"])
            context["field"] = field
            error["context"] = context
        }
        if let message { error["message"] = message }
        try emit(error)
        return Int32(try require(fixture["exit_code"] as? Int))
    }

    private func fixture(_ name: String, _ label: String) throws -> Object {
        try object(row(name, label)["instance"])
    }

    private func row(_ name: String, _ label: String) throws -> Object {
        let file = root.appending(path: "fixtures/\(name).json")
        let rows = try require(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [Object])
        return try require(rows.first { $0["label"] as? String == label && $0["valid"] as? Bool == true })
    }

    private func state(_ name: String) -> URL { root.appending(path: name) }
    private func exists(_ name: String) -> Bool { files.fileExists(atPath: state(name).path) }

    private func emit(_ document: Object) throws {
        var data = try JSONSerialization.data(withJSONObject: document, options: [.sortedKeys])
        data.append(10)
        try FileHandle.standardOutput.write(contentsOf: data)
    }
}

private enum FixtureError: Error { case missing }

private func require<T>(_ value: T?) throws -> T {
    guard let value else { throw FixtureError.missing }
    return value
}

private func object(_ value: Any?) throws -> Object { try require(value as? Object) }

do {
    let path = try require(ProcessInfo.processInfo.environment["RESUT_DATA_ROOT"])
    let mock = try MockCLI(arguments: Array(CommandLine.arguments.dropFirst()), root: URL(fileURLWithPath: path))
    exit(try mock.run())
} catch {
    try? FileHandle.standardError.write(contentsOf: Data("Mock CLI fixture failure: \(error)\n".utf8))
    exit(70)
}
