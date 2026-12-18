import Darwin
import Foundation

private typealias Object = [String: Any]

private struct MockCLI {
    private let arguments: [String]
    private let root: URL
    private let scenario: String
    private let files = FileManager.default
    private let job = "job-fixture"
    private let png = Data(base64Encoded: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGPwmG4PAAJJAR+AOmYmAAAAAElFTkSuQmCC")!

    init(arguments: [String], root: URL) throws {
        self.arguments = arguments
        self.root = root
        scenario = try String(contentsOf: root.appending(path: "scenario"), encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines)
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
            guard exists("running") else { return try failure("unavailable") }
            return try jobOrArtifactCommand()
        }
        return 0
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
              (model["profiles"] as? [String])?.first == request["profile"] as? String,
              (model["precision"] as? [String])?.first == parameters["precision"] as? String,
              model["revision"] as? String == request["revision"] as? String,
              request["task"] as? String == "text_to_image", request["request_revision"] as? Int == 1,
              request["output_directory"] == nil else { return try failure("unsupported_capability") }
        if request["width"] as? Int == 2048 && request["height"] as? Int == 2048 {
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
        try emit(fixture("job-event", "progress-steps"))

        if scenario == "out-of-order" {
            try emit(fixture("job-event", "progress-unknown"))
            return 5
        }
        if scenario == "interrupted" {
            try files.removeItem(at: state("running"))
            return 5
        }
        if scenario == "long" {
            try Data().write(to: state("active"), options: .atomic)
            defer { try? files.removeItem(at: state("active")) }
            for step in 1...4 {
                usleep(650_000)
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
        ["id": "image-fixture", "media_type": "image/png", "size_bytes": 69,
         "sha256": "03387165ffd909039b63abd8deecb012b8881296a019fd4dfdcf26e47814ff4b",
         "image": ["width": 1, "height": 1]]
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
        let native = try require((value["models"] as? [Object])?.first)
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
                                       "arithmetic": "bf16", "accumulator": "f32"]]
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

    private func failure(_ label: String) throws -> Int32 {
        let fixture = try row("structured-error", label)
        try emit(object(fixture["instance"]))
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
