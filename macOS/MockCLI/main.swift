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
    private var hasPreviousJob: Bool { scenario == "qwen-turbo-history" && exists("previous-job") }
    private var job: String { hasPreviousJob ? "job-current" : "job-fixture" }
    private let klein = "black-forest-labs/FLUX.2-klein-4B"
    private let kleinRevision = "e7b7dc27f91deacad38e78976d1f2b499d76a294"
    private let zImage = "Tongyi-MAI/Z-Image-Turbo"
    private let zRevision = "f332072aa78be7aecdf3ee76d5c247082da564a6"
    private var target: String { arguments.count > 2 && arguments[2].contains(zImage) ? zImage : klein }
    private var targetRevision: String { target == klein ? kleinRevision : zRevision }
    private let flux = "black-forest-labs/flux-3-image-klein"
    private let fluxPromptLimit = 8_192
    private let fluxRevision = "3b767ff9b5261d71645e2ec49d87d298d955238d"
    private let qwen = "Qwen/Qwen-Image-2.1"
    private let qwenRevision = "d26bb61231c349cf6b7896fa83353113880e1ba3"
    private let turbo = "Qwen/Qwen-Image-2.1-Turbo"
    private let turboRevision = "fc13ba1986fcb905854dc8de2f52eee395f49b5b"
    private var qwenScene: Bool { scenario.hasPrefix("qwen-") || scenario.hasPrefix("models-qwen") }
    private var memoryScene: Bool { scenario == "models-qwen-turbo-memory" }
    private var pins: [(String, String)] {
        if memoryScene {
            return [(klein, kleinRevision), (zImage, zRevision), (flux, fluxRevision),
                    (turbo, turboRevision), (qwen, qwenRevision)]
        }
        if scenario == "models-qwen-turbo-panel" {
            return [(klein, kleinRevision), (turbo, turboRevision), (zImage, zRevision),
                    (flux, fluxRevision), (qwen, qwenRevision)]
        }
        var models = [(klein, kleinRevision), (zImage, zRevision), (flux, fluxRevision)]
        if scenario.contains("qwen-turbo") { models.append((turbo, turboRevision)) }
        if qwenScene { models.append((qwen, qwenRevision)) }
        return models
    }

    private func qwenLicense(_ model: String, _ revision: String) -> String {
        "Qwen Research License Agreement (Hangzhou Tongyi Laboratory Technology Co., Ltd.). Research and evaluation use only. https://huggingface.co/\(model)/blob/\(revision)/LICENSE"
    }

    private func isQwen(_ model: String) -> Bool { model == qwen || model == turbo }

    private func skipSnapshot(_ model: String) -> Bool {
        switch model {
        case klein: memoryScene
        case turbo:
            ["qwen-turbo-base-only", "qwen-turbo-neither", "models-qwen-turbo-missing", "models-qwen-turbo-link"].contains(scenario)
        case qwen:
            memoryScene || ["models-qwen-turbo-panel", "qwen-turbo-only", "qwen-turbo-neither", "models-qwen-missing", "models-qwen-incomplete", "models-qwen-link"].contains(scenario)
        default: false
        }
    }
    private var catalogScene: Bool {
        qwenScene || scenario.hasPrefix("flux3-") || scenario.hasPrefix("models") || scenario == "disappearing"
    }
    private let png: Data

    init(arguments: [String], root: URL) throws {
        self.arguments = arguments
        self.root = root
        scenario = try String(contentsOf: root.appending(path: "scenario"), encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        png = (["history-preview", "review-result", "qwen-details", "long-prompt", "flux3-result", "qwen-ready", "qwen-turbo-ready", "qwen-turbo-history"].contains(scenario) ? try? Data(contentsOf: root.appending(path: "review.png")) : nil)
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
            if exists("loaded-model") { try files.removeItem(at: state("loaded-model")) }
            try emit(status())
        case ["capabilities", "--json"]:
            guard exists("running") else { return try failure("unavailable") }
            if scenario == "models-live-check" { sleep(30) }
            try emit(capabilities())
        default:
            if arguments.first == "prompt" { return try promptCount() }
            if arguments.first == "model" { return try modelCommand() }
            guard exists("running") else { return try failure("unavailable") }
            return try jobOrArtifactCommand()
        }
        return 0
    }

    private func promptCount() throws -> Int32 {
        if scenario == "prompt-old" {
            return try failure("invalid_input", message: "unknown or malformed command; see resut --help")
        }
        if scenario == "prompt-usage" { return EX_USAGE }
        if scenario == "prompt-size" {
            try emit(fixture("structured-error", "size_limit_exceeded"))
            return 2
        }
        if scenario == "prompt-timeout" { sleep(15) }
        guard arguments.count == 7, arguments.prefix(3) == ["prompt", "count", "--model"],
              arguments[4] == "--revision", arguments[6] == "--json" else { return 2 }
        let name = arguments[3]
        let input = FileHandle.standardInput.readDataToEndOfFile()
        if scenario == "prompt-missing" { return try failure("not_found") }
        if scenario == "prompt-invalid" { return try failure("invalid_input", field: "/prompt") }
        if scenario == "prompt-slow" || scenario == "prompt-typing" {
            let marker = state("counting")
            let descriptor = open(marker.path, O_WRONLY | O_CREAT | O_EXCL, 0o600)
            guard descriptor >= 0 else {
                try Data().write(to: state("overlap"))
                return 5
            }
            close(descriptor)
            usleep(scenario == "prompt-typing" ? 200_000 : 650_000)
            try files.removeItem(at: marker)
        }
        let refused = name == flux || isQwen(name)
        let text = String(decoding: input, as: UTF8.self)
        try emit(["prompt_count_revision": 1, "model": name,
                  "revision": scenario == "prompt-wrong" ? zRevision : arguments[5],
                  "tokens": text.split(whereSeparator: \.isWhitespace).count,
                  "max_tokens": refused ? 8_178 : 500,
                  "over_limit": refused ? "refused" : "ignored"])
        return 0
    }

    private func modelCommand() throws -> Int32 {
        let events = arguments.suffix(2) == ["--events", "jsonl"]
        if arguments.prefix(2) == ["model", "list"] {
            if events {
                try modelProgress("rehash")
                if scenario == "models-checking" { sleep(120) }
                if ["models-list-wait", "models-verifying"].contains(scenario) { sleep(30) }
            }
            if catalogScene {
                let rows = try inventory()
                try modelResult(reply(kind: "models", values: ["models": rows]), events: events)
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
        guard catalogScene, arguments.count > 3 else { return try failure("invalid_input") }
        if arguments[1] == "inspect" {
            if scenario == "models-qwen-incomplete", arguments[2] == qwen {
                return try failure("qwen-incomplete")
            }
            if try conflictingFileExists() {
                return try failure("integrity_failed", field: "model_index.json", message: "File digest does not match.")
            }
            if ["models-incomplete", "models-repair-plan"].contains(scenario), try !cached(klein, kleinRevision) {
                return try failure("integrity_failed", field: "model_index.json", message: "Required file is missing.")
            }
            if scenario == "models-unreadable" {
                return try failure("permission_denied", field: "tokenizer/tokenizer.json", message: "Cannot open the tokenizer.")
            }
            let row = try require(inventory().first { $0["model"] as? String == arguments[2] })
            try modelResult(reply(kind: "model", values: ["model": row, "manifest": NSNull()]), events: events)
            return 0
        }
        let source = arguments[2]
        if let (name, revision) = pins.first(where: { name, revision in
            [name, "https://huggingface.co/\(name)", "https://huggingface.co/\(name)/tree/\(revision)"].contains(source)
        }), name == flux || isQwen(name) {
            guard arguments[1] == "download", arguments.contains("--plan") else { return try failure("unsupported_capability") }
            var plan = try fixture("model-download-plan", "resume-with-same-volume-clone")
            plan["model"] = name
            plan["revision"] = revision
            plan["license"] = isQwen(name) ? qwenLicense(name, revision) : "FLUX Kommunity License v1.0 and component terms"
            plan["supported"] = try cached(name, revision)
            plan["precisions"] = ["bf16"]
            for key in ["transfer_bytes", "staged_bytes", "conversion_bytes_needed"] { plan[key] = 0 }
            try modelResult(plan, events: events)
            return 0
        }
        if arguments[1] == "download" {
            if target == klein, try conflictingFileExists() {
                return try failure("integrity_failed", field: "model_index.json", message: "File digest does not match.")
            }
            let source = arguments[2]
            guard [target, "https://huggingface.co/\(target)",
                   "https://huggingface.co/\(target)/tree/\(targetRevision)"].contains(source) else {
                return try modelFailure("unsupported-download-source", events: false)
            }
            guard arguments.filter({ $0 == "--precision" }).count == 1,
                  let precision = arguments.firstIndex(of: "--precision"), arguments.dropFirst(precision + 1).first == "bf16" else {
                return try failure("invalid_input")
            }
            var plan = try fixture("model-download-plan", "resume-with-same-volume-clone")
            plan["model"] = target
            plan["revision"] = targetRevision
            plan["precisions"] = ["bf16"]
            let store = try privateStore(target)
            if !files.fileExists(atPath: store.appending(path: "partial").path) {
                var file = try require((plan["files"] as? [Object])?.first)
                if memoryScene, target == klein {
                    file["size_bytes"] = 15_980_131_745
                    plan["original_bytes_needed"] = file["size_bytes"]
                    plan["free_bytes"] = 100_000_000_000
                }
                file["staged_bytes"] = 0
                file["transfer_bytes"] = file["size_bytes"]
                plan["files"] = [file]
                plan["staged_bytes"] = 0
                plan["transfer_bytes"] = file["size_bytes"]
            }
            let installed = try installedPrecisions(target)
            let fromCache = try cached(target, targetRevision)
            let stagedComplete = files.fileExists(atPath: store.appending(path: "staged-complete").path)
            let alreadyInstalled = installed.contains("bf16") || fromCache
            let local = alreadyInstalled || stagedComplete
            if local {
                plan["transfer_bytes"] = 0
                plan["staged_bytes"] = stagedComplete && !alreadyInstalled ? 32 : 0
                plan["original_bytes_needed"] = alreadyInstalled ? 0 : 32
                plan["cache_bytes"] = 0
                var file = try require((plan["files"] as? [Object])?.first)
                for key in ["transfer_bytes", "staged_bytes", "cache_bytes"] { file[key] = plan[key] }
                plan["files"] = [file]
            }
            if !local, target == klein, ["models-incomplete", "models-repair-plan"].contains(scenario) {
                var missing = try require((plan["files"] as? [Object])?.first)
                missing["file"] = "model_index.json"
                missing["size_bytes"] = 8
                missing["transfer_bytes"] = 8
                missing["cache_bytes"] = 0
                var reusable = missing
                reusable["file"] = "config.json"
                reusable["size_bytes"] = 24
                reusable["cache_bytes"] = 24
                reusable["transfer_bytes"] = 0
                plan["files"] = [missing, reusable]
                plan["transfer_bytes"] = 8
                plan["cache_bytes"] = 24
                plan["original_bytes_needed"] = 8
            }
            plan["conversion_bytes_needed"] = 0
            plan["required_free_bytes"] = plan["transfer_bytes"]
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
                return try publishModel(plan: plan, store: store)
            }
            return try transfer(plan: plan)
        }
        if arguments.count >= 6, arguments[1] == "remove", arguments[2] == target,
           arguments[3...4] == ["--revision", targetRevision] {
            if exists("running") { return try modelFailure("daemon-running-during-publication", events: events) }
            let store = try privateStore(target)
            var installed = try installedPrecisions(target)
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
            try modelResult(reply(kind: "model", values: ["model": storeModel(target, targetRevision), "manifest": NSNull()]), events: events)
            return 0
        }
        return try failure("invalid_input")
    }

    private func asset(_ name: String, _ revision: String) throws -> URL {
        _ = try modelStore() // Validate both isolated roots before accessing either.
        let cache = URL(fileURLWithPath: try require(ProcessInfo.processInfo.environment["HF_HUB_CACHE"]))
        let folder = "models--" + name.replacingOccurrences(of: "/", with: "--")
        return cache.appending(path: "\(folder)/snapshots/\(revision)/tokenizer/tokenizer.json")
    }

    private func cached(_ name: String, _ revision: String) throws -> Bool {
        if scenario.hasPrefix("flux3-") { return true }
        return try files.fileExists(atPath: asset(name, revision).path)
    }

    private func publishSnapshot(_ name: String, _ revision: String) throws {
        let file = try asset(name, revision)
        try files.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(repeating: 32, count: 32).write(to: file)
    }

    private func conflictingFileExists() throws -> Bool {
        guard scenario == "models-conflict" else { return false }
        let snapshot = try asset(klein, kleinRevision).deletingLastPathComponent().deletingLastPathComponent()
        return files.fileExists(atPath: snapshot.appending(path: "model_index.json").path)
    }

    private func inventory() throws -> [Object] {
        if !exists("seeded") {
            if ["models-incomplete", "models-repair-plan", "models-conflict"].contains(scenario) {
                let snapshot = try asset(klein, kleinRevision).deletingLastPathComponent().deletingLastPathComponent()
                try files.createDirectory(at: snapshot, withIntermediateDirectories: true)
                let file = scenario == "models-conflict" ? "model_index.json" : "config.json"
                try Data(repeating: 32, count: 24).write(to: snapshot.appending(path: file))
            }
            if qwenScene {
                for (name, revision) in pins {
                    if skipSnapshot(name) {
                        if name == qwen, scenario == "models-qwen-incomplete" {
                            let snapshot = try asset(qwen, revision).deletingLastPathComponent().deletingLastPathComponent()
                            try files.createDirectory(at: snapshot, withIntermediateDirectories: true)
                            try Data().write(to: snapshot.appending(path: "config.json"))
                        }
                        continue
                    }
                    try publishSnapshot(name, revision)
                }
            }
            if scenario.hasPrefix("models-info") || [
                "models-cache", "models-switch-replay", "models-loading", "models-unloading",
                "models-mixed", "models-trash", "models-remove", "models-checking", "models-verifying",
                "disappearing"
            ].contains(scenario) {
                for (name, revision) in pins { try publishSnapshot(name, revision) }
            }
            if ["models-owned", "models-mixed", "models-packed", "models-remove"].contains(scenario) {
                let store = try privateStore(klein)
                try files.createDirectory(at: store, withIntermediateDirectories: true)
                let versions = scenario == "models-owned" ? "bf16,u8,u4" : "u8"
                try versions.write(to: store.appending(path: "installed"), atomically: true, encoding: .utf8)
            }
            if scenario == "models-leftovers" {
                try publishSnapshot(zImage, zRevision)
                for (model, precision) in [(klein, "u8"), (zImage, "u4")] {
                    let store = try privateStore(model)
                    try files.createDirectory(at: store, withIntermediateDirectories: true)
                    try precision.write(to: store.appending(path: "installed"), atomically: true, encoding: .utf8)
                }
            }
            try Data().write(to: state("seeded"))
        } else if scenario == "disappearing", try cached(klein, kleinRevision) {
            try files.removeItem(at: asset(klein, kleinRevision))
        }
        let rows = try pins.map { try storeModel($0.0, $0.1) }
        if scenario == "models-qwen-turbo-panel" || memoryScene { return rows }
        return scenario == "models-terms" || scenario.hasPrefix("models-qwen") ? Array(rows.reversed()) : rows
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

    private func transfer(plan: Object) throws -> Int32 {
        let store = try privateStore(target)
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
        if !staged && scenario == "models-cancel-resume" {
            let deadline = ContinuousClock.now + .seconds(60)
            while !cancelled.withLock({ $0 }) {
                guard ContinuousClock.now < deadline else {
                    return try modelFailure("unavailable", resource: "download_failed", events: true)
                }
                usleep(25_000)
            }
            return try modelFailure("cancelled", events: true)
        }
        if !staged {
            for _ in 0..<(scenario == "models-downloading" ? 1_800 : 320) {
                if cancelled.withLock({ $0 }) { return try modelFailure("cancelled", events: true) }
                usleep(25_000)
            }
        }
        if scenario == "models-failure" {
            return try modelFailure("unavailable", resource: "download_failed", events: true)
        }
        if cancelled.withLock({ $0 }) { return try modelFailure("cancelled", events: true) }
        try Data().write(to: store.appending(path: "staged-complete"))
        if exists("running"), scenario == "models-deferred-download" {
            return try modelFailure("daemon-running-during-publication", events: true)
        }
        return try publishModel(plan: plan, store: store)
    }

    private func publishModel(plan: Object, store: URL) throws -> Int32 {
        try files.createDirectory(at: store, withIntermediateDirectories: true)
        if try !cached(target, targetRevision) { try publishSnapshot(target, targetRevision) }
        for name in ["partial", "staged-complete"] {
            let item = store.appending(path: name)
            if files.fileExists(atPath: item.path) { try files.removeItem(at: item) }
        }
        let response = reply(kind: "model", values: ["model": try storeModel(target, targetRevision), "manifest": NSNull()])
        try emit(["event_revision": 1, "event": ["type": "result", "result": [
            "status": "succeeded", "output": ["download": plan, "response": response]
        ]]])
        return 0
    }

    private func modelFailure(_ label: String, resource: String? = nil, events: Bool) throws -> Int32 {
        var failure = try fixture("structured-error", label)
        if let resource { failure["context"] = ["resource": resource] }
        if label == "unsupported-download-source" {
            failure["context"] = ["field": "/source", "supported_models": pins.map { ["model": $0.0, "revision": $0.1] }]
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

    private func privateStore(_ name: String) throws -> URL {
        let store = try modelStore()
        return name == klein ? store : store.appending(path: name)
    }

    private func installedPrecisions(_ name: String) throws -> [String] {
        let store = try privateStore(name)
        let text = try? String(contentsOf: store.appending(path: "installed"), encoding: .utf8)
        return (text ?? "").split(separator: ",").map(String.init)
    }

    private func storeModel(_ name: String, _ revision: String) throws -> Object {
        let store = try privateStore(name)
        let owned = try installedPrecisions(name)
        let residency = name == klein && ["models-loading", "models-unloading"].contains(scenario)
            ? String(scenario.dropFirst("models-".count)) : "available"
        var versions = owned.map { precision in
            let leftover = scenario == "models-leftovers" && precision != "bf16"
            return ["precision": precision, "profile": precision == "bf16" ? "reference" : "optimized",
                    "state": leftover ? "error" : residency, "source": "engine_store",
                    "store_bytes": leftover ? 128 : (precision == "u4" ? 48 : 64)] as Object
        }
        let shared = try !owned.contains("bf16") && cached(name, revision)
        if shared {
            versions.append(["precision": "bf16", "profile": "reference", "state": residency,
                             "source": "hugging_face_cache", "store_bytes": 0])
        }
        let conflict = try conflictingFileExists()
        let broken = (name == qwen && scenario == "models-qwen-incomplete") || name == klein && (conflict || ["models-incomplete", "models-repair-plan", "models-unreadable"].contains(scenario))
        let modelState = if versions.isEmpty { broken ? "error" : "absent" }
            else if versions.allSatisfy({ $0["state"] as? String == "error" }) { "error" }
            else { residency }
        let partial = files.fileExists(atPath: store.appending(path: "staged-complete").path) ? 32 :
            files.fileExists(atPath: store.appending(path: "partial").path) ? 16 : 0
        var row: Object = ["model": name, "revision": revision, "state": modelState,
                           "store_bytes": versions.reduce(0) { $0 + ($1["store_bytes"] as? Int ?? 0) },
                           "referenced": false, "installed_precisions": versions, "original_bytes": 0, "partial_bytes": partial]
        if isQwen(name) { row["license"] = qwenLicense(name, revision) }
        if scenario.hasPrefix("models-info") || qwenScene, shared {
            // Logical snapshot bytes from E5. The isolated mock files stay tiny.
            let sizes = [klein: 15_980_131_745, zImage: 32_848_305_533, flux: 20_321_000_992,
                         qwen: 33_131_616_761, turbo: 32_451_624_677]
            row["cache_bytes"] = sizes[name]
        } else if !scenario.hasPrefix("models-legacy") {
            row["cache_bytes"] = shared ? 32 : 0
        }
        return row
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
        case ["job", "status", "job-fixture", "--json"] where hasPreviousJob:
            let previous = try JSONSerialization.jsonObject(with: Data(contentsOf: state("previous-job")))
            try emit(reply(kind: "job", values: ["job": previous]))
        case ["job", "status", job, "--json"]:
            if scenario == "history-preview" { sleep(6) }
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
            try emit(event(["type": "result", "result": result(label: "succeeded")], sequence: 6))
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
        let name = try require(request["model"] as? String)
        let qwenModel = isQwen(name)
        if qwenModel {
            guard parameters["guidance"] == nil, parameters["steps"] == nil || parameters["steps"] as? Int == defaultSteps(for: name),
                  parameters["precision"] as? String == "bf16" else { return try failure("unsupported_capability") }
            for axis in ["width", "height"] {
                guard let side = request[axis] as? Int, (256...2560).contains(side), side.isMultiple(of: 32) else {
                    return try failure("invalid_input", field: "/\(axis)", message: "Use a multiple of 32.")
                }
            }
        }
        if request["model"] as? String == flux {
            guard parameters["guidance"] == nil, parameters["steps"] as? Int == 16 else {
                return try failure("unsupported_capability")
            }
            if scenario == "flux3-prompt" {
                return try failure("invalid_input", field: "/prompt",
                                   message: "The prompt uses 8200 tokens including formatting. This model allows \(fluxPromptLimit). Shorten the prompt.")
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
        if scenario == "qwen-turbo-history", attempts == 1 {
            let previous = try snapshot(state: "succeeded")
            try JSONSerialization.data(withJSONObject: previous).write(to: state("previous-job"), options: .atomic)
        }
        try data.write(to: state("request"))
        if exists("cancelled") { try files.removeItem(at: state("cancelled")) }

        if !stream {
            try emit(result(label: "succeeded"))
            return 0
        }
        if scenario == "qwen-cancel-replay" || scenario == "models-switch-replay" {
            let cancelled = scenario == "qwen-cancel-replay"
            let name = cancelled ? "qwen-cancel.jsonl" : "z-image-switch.jsonl"
            let capture = try Data(contentsOf: root.appending(path: "fixtures").appending(path: name))
            if cancelled { try Data().write(to: state("cancelled")) }
            try FileHandle.standardOutput.write(contentsOf: capture)
            return cancelled ? 6 : 0
        }

        try emit(fixture("job-event", "queued"))
        try emit(fixture("job-event", "running"))
        var sequence = 2
        var completed = 0
        func progress(_ stage: String, _ detail: Object = ["kind": "indeterminate"]) throws {
            try emit(event(["type": "progress", "stage": stage, "progress": detail],
                           sequence: sequence, elapsedSteps: completed))
            sequence += 1
        }
        let loaded = try? String(contentsOf: state("loaded-model"), encoding: .utf8)
        if loaded != name {
            if loaded != nil { try progress("model_unload") }
            try progress("model_load")
            try name.write(to: state("loaded-model"), atomically: true, encoding: .utf8)
        }
        try progress("text_encoder")

        let total = parameters["steps"] as? Int ?? defaultSteps(for: name)
        let waitForCancel = ["cancel", "models-loading", "models-unloading"].contains(scenario)
        try Data().write(to: state("active"), options: .atomic)
        defer { try? files.removeItem(at: state("active")) }
        for step in 0...total {
            completed = step
            try progress("denoiser", ["kind": "steps", "completed": step, "total": total])
            switch scenario {
            case "out-of-order":
                try emit(event(["type": "progress", "stage": "text_encoder",
                                "progress": ["kind": "indeterminate"]], sequence: sequence - 2))
                return 5
            case "interrupted":
                try files.removeItem(at: state("running"))
                return 5
            case "reconnect": return 5
            case "failed": return try finish("failed", from: "running", sequence: sequence, exit: 5)
            default: break
            }

            if waitForCancel && step == 1 {
                let deadline = ContinuousClock.now.advanced(by: .seconds(20))
                while !exists("cancelled"), ContinuousClock.now < deadline { usleep(10_000) }
                guard exists("cancelled") else { return 5 }
            } else if step < total {
                switch hasPreviousJob ? "qwen-turbo-slow" : scenario {
                // Show the first estimate immediately, then keep the slow job cancellable.
                case "qwen-slow" where step < 2, "qwen-turbo-slow" where step < 2: break
                case "qwen-slow", "qwen-turbo-slow", "flux3-slow":
                    for _ in 0..<(qwenModel ? 300 : 85) {
                        if exists("cancelled") { break }
                        usleep(100_000)
                    }
                case "long": usleep(650_000)
                case "review-generating": usleep(7_000_000)
                default: break
                }
            }
            if exists("cancelled") {
                try emit(event(["type": "transition", "transition": ["from": "running", "to": "cancelling"]],
                               sequence: sequence, elapsedSteps: step))
                return try finish("cancelled", from: "cancelling", sequence: sequence + 1, exit: 6, elapsedSteps: step)
            }
        }
        try progress("png")
        return try finish("succeeded", from: "running", sequence: sequence, exit: 0, elapsedSteps: total)
    }

    private func defaultSteps(for model: String) -> Int {
        switch model {
        case qwen: 40
        case turbo: 8
        case flux: 16
        case zImage: 9
        default: 4
        }
    }

    private func accepts(precision: String?, profile: String?, model: Object) -> Bool {
        if let installed = model["installed_precisions"] as? [Object] {
            return installed.contains { $0["precision"] as? String == precision && $0["profile"] as? String == profile }
        }
        return (model["profiles"] as? [String])?.first == profile && (model["precision"] as? [String])?.first == precision
    }

    private func finish(_ label: String, from: String, sequence: Int, exit: Int32, elapsedSteps: Int = 0) throws -> Int32 {
        try emit(event(["type": "transition", "transition": ["from": from, "to": label]], sequence: sequence, elapsedSteps: elapsedSteps))
        try emit(event(["type": "result", "result": result(label: label)], sequence: sequence + 1, elapsedSteps: elapsedSteps))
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
        identity["engine_version"] = switch scenario {
        case "version": "0.2.0"
        case "engine-06": "0.6.0"
        case "engine-07", "models-qwen-turbo-panel": "0.7.0"
        case _ where memoryScene: "0.7.1"
        // Preserve the reported identity of the two historical CLI captures.
        case "qwen-cancel-replay", "models-switch-replay": "0.3.0"
        case "models-leftovers": "0.5.0"
        case _ where scenario.contains("qwen-turbo"): "0.5.0"
        case _ where qwenScene: "0.4.0"
        case _ where catalogScene: "0.3.0+mock.1"
        default: "0.5.0+mock.1"
        }
        identity["dirty"] = ["dirty", "rebuilt"].contains(scenario)
        if scenario == "rebuilt" { identity["git_commit"] = String(repeating: "c", count: 40) }
        identity["variant"] = scenario == "minimal" ? "minimal" : "standard"
        identity["features"] = scenario == "minimal" ? [] : ["telemetry"]
        return identity
    }

    private func daemonIdentity() throws -> Object {
        var value = try identity()
        value["binary_sha256"] = String(repeating: "d", count: 64)
        if (scenario == "other-daemon" || exists("different-build")), !exists("selected-start") {
            value["git_commit"] = String(repeating: "e", count: 40)
        }
        return value
    }

    private func capabilities() throws -> Object {
        var value = try fixture("capabilities", catalogScene ? "bounded-area" : "minimal")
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
        case "size-qhd", "size-qhd-portrait", "size-qhd-klein", "size-over-cap", "size-memory", "long-prompt":
            let bounded = try fixture("capabilities", "bounded-area")
            var klein = try require((bounded["models"] as? [Object])?.first)
            klein["model"] = target
            klein["revision"] = targetRevision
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
        if catalogScene {
            let rows = try inventory()
            value["models"] = try rows.map { row in
                var model = native
                for (key, field) in row where key != "referenced" { model[key] = field }
                var versions = try require(row["installed_precisions"] as? [Object])
                for i in versions.indices where versions[i]["state"] as? String != "error" {
                    let bf16 = versions[i]["precision"] as? String == "bf16"
                    versions[i]["admissible_max_square"] = bf16 ? 2000 : 2048
                    if scenario == "models-info-small", row["model"] as? String == flux {
                        versions[i]["admissible_max_square"] = 1024
                    }
                }
                model["admissible_max_square"] = versions.first { $0["admissible_max_square"] != nil }?["admissible_max_square"]
                if memoryScene, let name = row["model"] as? String {
                    model["admissible_max_square"] = [klein: 1760, zImage: 864][name] ?? 0
                }
                model["installed_precisions"] = versions
                model["profiles"] = Array(Set(versions.compactMap { $0["profile"] as? String })).sorted()
                model["precision"] = versions.compactMap { $0["precision"] as? String }
                if let name = row["model"] as? String, isQwen(name) {
                    let steps = defaultSteps(for: name)
                    model["steps"] = ["min": steps, "max": steps]
                    model["guidance"] = nil
                    model["max_prompt_tokens"] = 8_205
                    model["schedulers"] = ["qwen_image_euler"]
                    for axis in ["width", "height"] {
                        model[axis] = ["min": 256, "max": 2560, "multiple_of": 32]
                    }
                }
                if row["model"] as? String == zImage { model["guidance"] = ["min": 0.0, "max": 7.5] }
                if row["model"] as? String == flux {
                    model["steps"] = ["min": 16, "max": 16]
                    model["max_prompt_tokens"] = fluxPromptLimit
                }
                return model
            }
            return value
        }
        var second = native
        second["admissible_max_square"] = 1536
        second["model"] = "example/second-model"
        second["guidance"] = ["min": 0.0, "max": 7.5]
        value["models"] = [native, second]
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
        if label == "cancelled" {
            var outcome = try object(value["outcome"])
            var error = try object(outcome["error"])
            error["message"] = "job was cancelled"
            outcome["error"] = error
            value["outcome"] = outcome
        }
        if label == "succeeded" {
            let request = try object(JSONSerialization.jsonObject(with: Data(contentsOf: state("request"))))
            let parameters = try object(request["parameters"])
            var outcome = try object(value["outcome"])
            var effective = try object(outcome["effective_settings"])
            for key in ["model", "revision", "width", "height", "seed", "profile"] {
                effective[key] = request[key]
            }
            let name = try require(request["model"] as? String)
            if isQwen(name) { effective["scheduler"] = "qwen_image_euler" }
            effective["steps"] = parameters["steps"] ?? defaultSteps(for: name)
            effective["guidance"] = parameters["guidance"] ?? 0
            effective["precision"] = [["component": "transformer", "weights": parameters["precision"] ?? "bf16",
                                       "arithmetic": request["model"] as? String == flux ? "f32" : "bf16", "accumulator": "f32"]]
            outcome["outputs"] = [artifact]
            if scenario == "long-prompt" {
                outcome["warnings"] = ["prompt_truncated: This model reads only the first 512 tokens of a description. The rest was ignored."]
            }
            if scenario == "qwen-details" {
                if name == klein { effective["scheduler"] = "flow_match_euler" }
                effective["precision"] = ["text_encoder", "denoiser", "scheduler", "vae", "pixels"].map {
                    ["component": $0, "weights": "bf16", "arithmetic": $0 == "scheduler" ? "f32" : "bf16", "accumulator": "f32"]
                }
                outcome["measurements"] = detailMeasurements(steps: defaultSteps(for: name))
            }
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

    private func detailMeasurements(steps: Int) -> [Object] {
        func timing(_ stage: String, _ ms: Int) -> Object {
            ["metric": "stage_time", "stage": stage, "unit": "nanoseconds", "source": "host",
             "observation": ["availability": "measured", "value": ms * 1_000_000,
                             "method": ["aggregation": "duration", "clock": "host_monotonic"]]]
        }
        var samples = [timing("queue", 200), timing("model_load", 4500), timing("text_encoder", 800)]
        for step in 1...steps { samples.append(timing("denoising_step_\(step)", 3400)) }
        samples += [timing("vae", 400), timing("pixels", 80), timing("png", 20)]
        for (metric, mb) in [("estimated_peak_bytes", 32500), ("resident_weights_bytes", 26000),
                             ("activation_allowance_bytes", 6500), ("estimated_headroom_bytes", 7000),
                             ("retained_other_model_bytes", 4000), ("unloaded_other_model_bytes", 8000),
                             ("process_peak_rss_bytes", 29000), ("os_swap_used_bytes", 256)] {
            let planned = !metric.hasPrefix("process_") && !metric.hasPrefix("os_")
            var observation: Object = ["availability": planned ? "estimated" : "measured", "value": mb * 1_000_000,
                                       "method": ["aggregation": "instant", "clock": "none"]]
            if planned { observation["reason"] = "Includes a safety margin." }
            samples.append(["metric": metric, "unit": "bytes", "source": planned ? "admission_plan" : "host",
                            "observation": observation])
        }
        return samples
    }

    private func snapshot(state jobState: String) throws -> Object {
        var value = try fixture("job-snapshot", "queued")
        value["engine"] = try daemonIdentity()
        value["state"] = jobState
        value["request"] = try JSONSerialization.jsonObject(with: Data(contentsOf: state("request")))
        if ["succeeded", "cancelled", "interrupted"].contains(jobState) { value["outcome"] = try result(label: jobState)["outcome"] }
        return value
    }

    private func event(_ payload: Object, sequence: Int, elapsedSteps: Int = 0) -> Object {
        // Only completed drawing steps advance the simulated slow clock.
        let elapsed = scenario == "qwen-details" ? 6_000 + elapsedSteps * 3_400 :
            qwenScene ? elapsedSteps * (scenario.hasPrefix("qwen-turbo-") ? 4_000 : 30_000) : 0
        return ["event_revision": 1, "job_id": job, "sequence": sequence,
                "timestamp_unix_ms": 1_760_000_000_000 + elapsed + sequence, "event": payload]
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
        var value = try object(row(name, label)["instance"])
        if hasPreviousJob, value["job_id"] != nil { value["job_id"] = job }
        return value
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
