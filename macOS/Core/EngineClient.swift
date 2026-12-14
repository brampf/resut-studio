import Foundation

public struct EngineClient: Sendable {
    private let cli: CLIProcess
    public let session: Session

    public init(configuration: EngineConfiguration, session: Session) throws {
        let (executable, environment) = try configuration.resolve()
        cli = CLIProcess(executable: executable, environment: environment)
        self.session = session
    }

    public func version() async throws -> BuildIdentity {
        let identity: BuildIdentity = try await command(["--version", "--json"])
        try identity.checkCompatibility()
        return identity
    }

    public func discover() async throws -> Capabilities {
        _ = try await version()
        return try await capabilities()
    }

    public func capabilities() async throws -> Capabilities {
        let capabilities: Capabilities = try await command(["capabilities", "--json"])
        try capabilities.checkCompatibility()
        return capabilities
    }

    public func status() async throws -> DaemonStatus {
        try await command(["status", "--json"])
    }

    public func start() async throws -> DaemonStatus {
        _ = try await version()
        return try await command(["start", "--json"], timeout: 40)
    }

    public func stop() async throws -> DaemonStatus {
        try await command(["stop", "--json"], timeout: 70)
    }

    public func jobStatus(_ jobID: String) async throws -> JobSnapshot {
        try await jobCommand("status", id: jobID)
    }

    @discardableResult
    public func cancel(_ jobID: String) async throws -> JobSnapshot {
        try await jobCommand("cancel", id: jobID)
    }

    private func jobCommand(_ operation: String, id: String) async throws -> JobSnapshot {
        let reply = try await ipc(["job", operation, id, "--json"])
        guard reply.kind == .job, let job = reply.job, job.jobId == id else {
            throw EngineFailure.protocolError("Expected the requested Engine job.")
        }
        try Wire.requireRevision(job.request.requestRevision)
        guard job.state.isTerminal == (job.outcome != nil),
              job.outcome == nil || job.outcome?.state == job.state else {
            throw EngineFailure.protocolError("Engine job status and outcome disagree.")
        }
        try job.outcome?.validate()
        return job
    }

    public struct Reproduction: Sendable {
        public let requestJSON: String
        public let invocation: String
    }

    public func reproduction(of request: GenerationRequest) throws -> Reproduction {
        let json = String(decoding: try Wire.encode(request), as: UTF8.self)
        func quote(_ value: String) -> String {
            "'" + value.replacingOccurrences(of: "'", with: "'\"'\"'") + "'"
        }
        let keys = EngineConfiguration.Override.allCases.map(\.rawValue)
        let unset = keys.flatMap { ["-u", $0] }
        let overrides = keys.compactMap { key in cli.environment[key].map { quote("\(key)=\($0)") } }
        let command = (["/usr/bin/env"] + unset + overrides + [quote(cli.executable.path)]).joined(separator: " ")
        let invocation = """
            (
              umask 077
              request=$(/usr/bin/mktemp "${TMPDIR:-/tmp}/resut-request.XXXXXXXX") || exit
              trap '/bin/rm -f -- "$request"' EXIT
              printf '%s' \(quote(json)) > "$request" || exit
              \(command) generate --request "$request" --json
            )
            """
        return Reproduction(requestJSON: json, invocation: invocation)
    }

    public func generate(_ request: GenerationRequest,
                         onReconnect: @Sendable () async -> Void = {},
                         onEvent: @Sendable (JobEvent) async throws -> Void) async throws -> GenerationResult {
        let capabilities = try await discover()
        let bytes = try Wire.encode(request)
        guard bytes.count <= min(capabilities.limits.requestBytes, 65_536) else {
            throw EngineFailure.input("This request exceeds the Engine’s JSON size limit.")
        }
        let directory = try session.makeDirectory(prefix: "request")
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appending(path: "request.json")
        try Session.write(bytes, to: file, operation: "prepare the generation request")

        let timeout = Double(capabilities.limits.queueTimeoutMs) / 1000 +
            Double(capabilities.limits.jobTimeoutMs) / 1000 + 30
        let deadline = ContinuousClock.now.advanced(by: .seconds(timeout))
        let limit = min(capabilities.limits.eventBytes, 65_536)
        var watch = JobWatch()
        do {
            try await receive(["generate", "--request", file.path, "--events", "jsonl"],
                              watch: &watch, limit: limit, timeout: timeout, onEvent: onEvent)
        } catch let error as EventDeliveryError {
            throw error.underlying
        } catch {
            try Task.checkCancellation()
            if watch.id == nil, let failure = error as? EngineFailure {
                switch failure {
                case .command, .resourceRefused, .exitStatus: throw failure
                default: break
                }
            }
        }
        if let result = watch.result { return result }
        guard let id = watch.id else { throw EngineFailure.streamLost(nil) }

        await onReconnect()
        watch.streamSequence = nil
        do {
            let remaining = ContinuousClock.now.duration(to: deadline).components
            try await receive(["job", "wait", id, "--events", "jsonl"], watch: &watch, limit: limit,
                              timeout: max(1, Double(remaining.seconds)), onEvent: onEvent)
        } catch let error as EventDeliveryError {
            throw error.underlying
        } catch {
            try Task.checkCancellation()
        }
        if let result = watch.result { return result }

        // During a daemon restart wait can fail before the endpoint is ready.
        // Poll the acknowledged ID for its durable outcome within the original deadline.
        repeat {
            try Task.checkCancellation()
            do {
                let snapshot = try await jobStatus(id)
                if let outcome = snapshot.outcome {
                    return GenerationResult(resultRevision: 1, engine: snapshot.engine,
                                            jobId: id, outcome: outcome, exitCode: nil)
                }
            } catch EngineFailure.command(let error) where error.code == .unavailable {
                // The endpoint may be down while the daemon restarts.
            }
            if ContinuousClock.now >= deadline { break }
            try await Task.sleep(for: .seconds(1))
        } while ContinuousClock.now < deadline
        throw EngineFailure.streamLost(id)
    }

    private func receive(_ arguments: [String], watch: inout JobWatch, limit: Int,
                         timeout: TimeInterval, onEvent: @Sendable (JobEvent) async throws -> Void) async throws {
        let resuming = watch.id != nil
        for try await output in cli.run(arguments, jsonl: true, limit: limit, timeout: timeout) {
            try Task.checkCancellation()
            switch output {
            case .exit(let code):
                if code != 0, watch.id == nil { throw EngineFailure.exitStatus(code, submissionUnconfirmed: true) }
            case .data(let data):
                if watch.id == nil, let error = try? Wire.decode(StructuredError.self, from: data) {
                    try Wire.requireRevision(error.errorRevision)
                    throw EngineFailure(engine: error)
                }
                let event = try Wire.decode(JobEvent.self, from: data)
                if try watch.consume(event, resuming: resuming) {
                    do {
                        try await onEvent(event)
                    } catch {
                        throw EventDeliveryError(underlying: error)
                    }
                }
            }
        }
    }

    public func exportPNG(_ result: GenerationResult, preserving previous: VerifiedImage? = nil) async throws -> VerifiedImage {
        if result.outcome.state == .cancelled, result.outcome.error?.retryable != true { throw EngineFailure.cancelled }
        if let error = result.outcome.error {
            if error.code == .resourceRefused { throw EngineFailure.resourceRefused(error) }
            throw EngineFailure.failed(error)
        }
        guard let artifact = result.outcome.outputs?.first(where: { $0.mediaType == "image/png" }),
              Wire.matches(artifact.id, #"\A[A-Za-z0-9][A-Za-z0-9_.-]{0,127}\z"#) else {
            throw EngineFailure.protocolError("The Engine result contains no usable PNG.")
        }

        let directory = try session.makeDirectory(prefix: "staging")
        do {
            let reply: IPCResponse.Reply
            do {
                reply = try await ipc(["artifact", "export", artifact.id, "--directory", directory.path, "--json"])
            } catch let failure as EngineFailure {
                switch failure {
                case .command(let error), .resourceRefused(let error): throw EngineFailure.exportRefused(error)
                default: throw failure
                }
            }
            guard reply.kind == .artifactExport, reply.artifact == artifact, let path = reply.path else {
                throw EngineFailure.artifactIntegrity
            }
            let image = VerifiedImage(directory: directory, path: path, artifact: artifact)
            _ = try image.verifiedBytes()
            return try session.publish(image, from: directory, path: path, preserving: previous)
        } catch {
            try? FileManager.default.removeItem(at: directory)
            throw error
        }
    }

    private func ipc(_ arguments: [String]) async throws -> IPCResponse.Reply {
        let response: IPCResponse = try await command(arguments)
        try Wire.requireRevision(response.ipcRevision)
        if let error = response.reply.error {
            try Wire.requireRevision(error.errorRevision)
            throw EngineFailure(engine: error)
        }
        return response.reply
    }

    private func command<T: ContractDocument>(_ arguments: [String], timeout: TimeInterval = 35) async throws -> T {
        var bytes = Data()
        var exit: Int32?
        for try await output in cli.run(arguments, limit: 1_048_576, timeout: timeout) {
            switch output {
            case .data(let data): bytes = data
            case .exit(let code): exit = code
            }
        }
        try Task.checkCancellation()
        if let error = try? Wire.decode(StructuredError.self, from: bytes) {
            try Wire.requireRevision(error.errorRevision)
            throw EngineFailure(engine: error)
        }
        guard exit == 0 else {
            if let response = try? Wire.decode(IPCResponse.self, from: bytes), let error = response.reply.error {
                try Wire.requireRevision(response.ipcRevision)
                try Wire.requireRevision(error.errorRevision)
                throw EngineFailure(engine: error)
            }
            guard let exit else { throw EngineFailure.protocolError("Engine CLI closed without an exit status.") }
            throw EngineFailure.exitStatus(exit, submissionUnconfirmed: false)
        }
        return try Wire.decode(T.self, from: bytes)
    }
}

private struct EventDeliveryError: Error {
    let underlying: any Error
}

private struct JobWatch {
    var id: String?
    var sequence: UInt64?
    var streamSequence: UInt64?
    var result: GenerationResult?

    mutating func consume(_ event: JobEvent, resuming: Bool) throws -> Bool {
        try Wire.requireRevision(event.eventRevision)
        guard Wire.matches(event.jobId, #"\A[A-Za-z0-9][A-Za-z0-9_.-]{0,127}\z"#),
              id == nil || id == event.jobId, result == nil else {
            throw EngineFailure.protocolError("Unexpected Engine job event.")
        }
        if id == nil {
            guard event.event.type == .queued, event.sequence == 0 else {
                throw EngineFailure.protocolError("Expected the Engine’s queued event.")
            }
            id = event.jobId
        }
        if let streamSequence, event.sequence <= streamSequence {
            throw EngineFailure.protocolError("Engine job events arrived out of order.")
        }
        streamSequence = event.sequence
        let alreadyObserved = resuming && sequence.map { event.sequence <= $0 } == true
        if alreadyObserved, event.event.type != .result { return false }
        if event.event.type == .queued, event.sequence != 0 {
            throw EngineFailure.protocolError("Unexpected queued event in the Engine job stream.")
        }
        switch event.event.type {
        case .queued: break
        case .transition:
            guard event.event.transition != nil else {
                throw EngineFailure.protocolError("Missing job transition.")
            }
        case .progress:
            guard event.event.stage != nil, let progress = event.event.progress else {
                throw EngineFailure.protocolError("Missing job progress.")
            }
            if progress.kind == .steps {
                guard let completed = progress.completed, let total = progress.total,
                      completed >= 0, total > 0, completed <= total else {
                    throw EngineFailure.protocolError("Invalid Engine step progress.")
                }
            }
        case .result:
            guard let terminal = event.event.result, terminal.jobId == event.jobId else {
                throw EngineFailure.protocolError("Missing terminal job result.")
            }
            try Wire.requireRevision(terminal.resultRevision)
            try terminal.outcome.validate()
            result = terminal
        }
        if alreadyObserved { return false }
        sequence = event.sequence
        return true
    }
}
