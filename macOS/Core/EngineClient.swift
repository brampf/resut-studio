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
        try job.outcome?.validate()
        return job
    }

    public func generate(_ request: GenerationRequest,
                         onEvent: @Sendable (JobEvent) async throws -> Void) async throws -> GenerationResult {
        let capabilities = try await discover()
        let bytes = try Wire.encode(request)
        guard bytes.count <= min(capabilities.limits.requestBytes, 65_536) else {
            throw EngineFailure.input("This request exceeds the Engine’s JSON size limit.")
        }
        let directory = try session.makeDirectory(prefix: "request")
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appending(path: "request.json")
        try bytes.write(to: file, options: .atomic)

        let timeout = Double(capabilities.limits.queueTimeoutMs) / 1000 +
            Double(capabilities.limits.jobTimeoutMs) / 1000 + 30
        let limit = min(capabilities.limits.eventBytes, 65_536)
        var watch = JobWatch()
        do {
            try await receive(["generate", "--request", file.path, "--events", "jsonl"],
                              watch: &watch, limit: limit, timeout: timeout, onEvent: onEvent)
        } catch let error as EventDeliveryError {
            throw error.underlying
        } catch {
            if let result = watch.result { return result }
            if let error = error as? EngineFailure {
                switch error {
                case .command, .resourceRefused, .unavailable, .incompatible, .cancelled: throw error
                default: break
                }
            }
            try Task.checkCancellation()
        }
        if let result = watch.result { return result }
        guard let id = watch.id else { throw EngineFailure.streamLost(nil) }

        do {
            try await receive(["job", "wait", id, "--events", "jsonl"], watch: &watch,
                              limit: limit, timeout: timeout, onEvent: onEvent)
        } catch let error as EventDeliveryError {
            throw error.underlying
        } catch {
            try Task.checkCancellation()
        }
        guard let result = watch.result else { throw EngineFailure.streamLost(id) }
        return result
    }

    private func receive(_ arguments: [String], watch: inout JobWatch, limit: Int,
                         timeout: TimeInterval, onEvent: @Sendable (JobEvent) async throws -> Void) async throws {
        for try await output in cli.run(arguments, jsonl: true, limit: limit, timeout: timeout) {
            try Task.checkCancellation()
            guard case .data(let data) = output else { continue }
            if let error = try? Wire.decode(StructuredError.self, from: data), watch.result == nil {
                try Wire.requireRevision(error.errorRevision)
                throw EngineFailure(engine: error)
            }
            let event = try Wire.decode(JobEvent.self, from: data)
            if try watch.consume(event) {
                do {
                    try await onEvent(event)
                } catch {
                    throw EventDeliveryError(underlying: error)
                }
            }
        }
    }

    public func exportPNG(_ result: GenerationResult) async throws -> VerifiedImage {
        if result.outcome.state == .cancelled { throw EngineFailure.cancelled }
        if let error = result.outcome.error {
            if error.code == .resourceRefused { throw EngineFailure.resourceRefused(error) }
            throw EngineFailure.failed(error)
        }
        guard let artifact = result.outcome.outputs?.first(where: { $0.mediaType == "image/png" }),
              Wire.matches(artifact.id, #"\A[A-Za-z0-9][A-Za-z0-9_.-]{0,127}\z"#) else {
            throw EngineFailure.protocolError("The Engine result contains no usable PNG.")
        }

        let directory = try session.makeDirectory(prefix: "image")
        do {
            let reply: IPCResponse.Reply
            do {
                reply = try await ipc(["artifact", "export", artifact.id, "--directory", directory.path, "--json"])
            } catch let failure as EngineFailure {
                switch failure {
                case .command(let error): throw EngineFailure.exportRefused(error)
                default: throw failure
                }
            }
            guard reply.kind == .artifactExport, reply.artifact == artifact, let path = reply.path else {
                throw EngineFailure.artifactIntegrity
            }
            let image = VerifiedImage(directory: directory, path: path, artifact: artifact)
            _ = try image.verifiedBytes()
            try session.retainRecentImages()
            return image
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
            throw EngineFailure.protocolError("Engine CLI failed with exit status \(exit.map(String.init) ?? "unknown").")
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
    var result: GenerationResult?

    mutating func consume(_ event: JobEvent) throws -> Bool {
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
        if let sequence, event.sequence <= sequence, event.event.type != .result { return false }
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
        sequence = event.sequence
        return true
    }
}
