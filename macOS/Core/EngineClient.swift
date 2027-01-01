import Darwin
import Foundation
import os

public enum EngineSelection: Sendable {
    case firstRun
    case checking
    case unavailable(EngineFailure, BuildIdentity? = nil)
    case selected(EngineClient, BuildIdentity)

    public static let buildInstructions = "Follow the Engine README to build the Engine from source on this Mac."
    public static let selectionInstructions = "Then choose the file named resut. By default, it’s in build/target/release, next to resutd."

    public var client: EngineClient? {
        if case .selected(let client, _) = self { return client }
        return nil
    }

    public var identity: BuildIdentity? {
        switch self {
        case .selected(_, let identity): identity
        case .unavailable(_, let identity): identity
        case .firstRun, .checking: nil
        }
    }

    public var failure: EngineFailure? {
        if case .unavailable(let failure, _) = self { return failure }
        return nil
    }

    public func shouldRecheck(isBusy: Bool) -> Bool {
        guard !isBusy else { return false }
        switch self {
        case .firstRun, .checking: return false
        case .unavailable: return true
        case .selected(let client, _): return client.buildChanged
        }
    }

    public struct Presentation: Equatable, Sendable {
        public let status: String
        public let selectedBuild: String?
        public let hint: String?
        public let offersReplacement: Bool

        fileprivate init(status: String, selectedBuild: String? = nil, hint: String? = nil,
                         offersReplacement: Bool = false) {
            self.status = status
            self.selectedBuild = selectedBuild
            self.hint = hint
            self.offersReplacement = offersReplacement
        }
    }

    public func presentation(daemon: DaemonStatus?) -> Presentation {
        switch self {
        case .firstRun:
            return Presentation(status: "Engine required")
        case .checking:
            return Presentation(status: "Checking…")
        case .unavailable(_, let identity):
            return Presentation(status: "Engine unavailable", selectedBuild: identity?.displayName,
                                offersReplacement: true)
        case .selected(_, let identity):
            let state = daemon?.state.rawValue.capitalized ?? "Unavailable"
            if let daemon, daemon.isDifferentBuild(from: identity) {
                return Presentation(status: "Running build · \(state) · \(daemon.engine.displayName)",
                                    selectedBuild: identity.displayName,
                                    hint: "The builds differ. To use the selected build, stop the Engine, then start it again.")
            }
            return Presentation(status: "\(state) · \(identity.displayName)")
        }
    }

    public static func inspect(_ configuration: EngineConfiguration, session: Session) async throws -> Self {
        guard !configuration.cliPath.isEmpty else { return .firstRun }
        var identity: BuildIdentity?
        do {
            let client = try EngineClient(configuration: configuration, session: session)
            let reported = try await client.reportedVersion()
            identity = reported
            try client.accept(reported)
            return .selected(client, reported)
        } catch let failure as EngineFailure {
            return .unavailable(failure, identity)
        }
    }
}

public struct EngineClient: Sendable {
    private let cli: CLIProcess
    var executableStamp: ExecutableStamp { cli.stamp }
    private let checked = OSAllocatedUnfairLock<Result<BuildIdentity, EngineFailure>?>(initialState: nil)
    public let session: Session

    public init(configuration: EngineConfiguration, session: Session) throws {
        let (executable, environment) = try configuration.resolve()
        cli = try CLIProcess(executable: executable, environment: environment)
        self.session = session
    }

    public func version() async throws -> BuildIdentity {
        do {
            let identity = try await reportedVersion()
            try accept(identity)
            return identity
        } catch let failure as EngineFailure {
            checked.withLock { $0 = .failure(failure) }
            throw failure
        }
    }

    fileprivate func reportedVersion() async throws -> BuildIdentity {
        let names = [cli.executable, cli.executable.resolvingSymlinksInPath()].map { $0.lastPathComponent.lowercased() }
        guard !names.contains("resutd"), !names.contains("resut-mcp") else { throw EngineFailure.wrongCLI }
        let output: (bytes: Data, exit: Int32?)
        do {
            output = try await collect(["--version", "--json"], limit: 1_048_576, timeout: 5)
        } catch EngineFailure.timeout {
            throw EngineFailure.versionTimeout
        } catch EngineFailure.protocolError {
            throw EngineFailure.invalidVersionOutput
        } catch EngineFailure.unavailable {
            throw EngineFailure.notExecutable
        }
        guard output.exit == 0, let first = output.bytes.first(where: { ![9, 10, 13, 32].contains($0) }),
              first == 123 || first == 91 else { throw EngineFailure.wrongCLI }
        if let document = try? JSONDecoder().decode(ContractJSON.self, from: output.bytes),
           document["engine_version"] == nil {
            throw EngineFailure.wrongCLI
        }
        guard let identity = try? Wire.decode(BuildIdentity.self, from: output.bytes) else {
            throw EngineFailure.invalidVersionOutput
        }
        return identity
    }

    fileprivate func accept(_ identity: BuildIdentity) throws {
        try identity.checkCompatibility()
        try cli.checkExecutable()
        try checkCompanions(for: identity)
        checked.withLock { $0 = .success(identity) }
    }

    public var buildChanged: Bool {
        do {
            try cli.checkExecutable()
            guard let identity = try checked.withLock({ $0 })?.get() else { return true }
            try checkCompanions(for: identity)
            return false
        } catch {
            return true
        }
    }

    private func checkCompanions(for identity: BuildIdentity) throws {
        let directory = cli.executable.resolvingSymlinksInPath().deletingLastPathComponent()
        guard (try? ExecutableStamp(directory.appending(path: "resutd"))) != nil else {
            throw EngineFailure.missingCompanion("resutd")
        }
        if identity.engineVersion.hasPrefix("0.7.") {
            for name in ["Resut_ResutMetal.bundle", "Resut_ResutModels.bundle",
                         "Resut_ResutEngine.bundle", "Resut_ResutContracts.bundle"] {
                let bundle = directory.appending(path: name)
                guard (try? bundle.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true,
                      FileManager.default.isReadableFile(atPath: bundle.path) else {
                    throw EngineFailure.missingCompanion(name)
                }
            }
            return
        }
        let library = directory.appending(path: "mlx.metallib")
        guard (try? library.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
              FileManager.default.isReadableFile(atPath: library.path) else {
            throw EngineFailure.missingCompanion("mlx.metallib")
        }
    }

    private func checkSelection() async throws {
        if let result = checked.withLock({ $0 }) {
            _ = try result.get()
        } else {
            _ = try await version()
        }
    }

    public func discover() async throws -> Capabilities {
        _ = try await version()
        return try await capabilities()
    }

    public func capabilities() async throws -> Capabilities {
        let capabilities: Capabilities = try await command(["capabilities", "--json"], timeout: 120)
        try capabilities.checkCompatibility()
        return capabilities
    }

    public func status() async throws -> DaemonStatus {
        try await command(["status", "--json"])
    }

    /// Event streams always inspect the invoking CLI's cache. When serving,
    /// capabilities verifies the daemon’s own cache and reports its live limits.
    public func modelInventory(onProgress: @Sendable (ModelOperationEvent.Event) async -> Void = { _ in }) async throws -> ModelInventory {
        let status = try await status()
        if status.state == .ready {
            let live = try await capabilities()
            return ModelInventory(status: status, capabilities: live, rows: live.models.map(\.inventoryRow))
        }
        let rows = try await models(onProgress: onProgress)
        return ModelInventory(status: status, capabilities: nil, rows: rows)
    }

    public func models(cancellation: ModelTransferCancellation? = nil,
                       onProgress: @Sendable (ModelOperationEvent.Event) async -> Void = { _ in }) async throws -> [StoreModel] {
        let output = try await modelOperation(["model", "list"], cancellation: cancellation, onProgress: onProgress)
        guard case .reply(let response) = output, response.reply.kind == .models, let models = response.reply.models else {
            throw EngineFailure.protocolError("Expected the Engine model list.")
        }
        return models
    }

    public func inspectModel(_ model: CatalogModel) async throws -> StoreModel {
        let reply = try await ipc(["model", "inspect", model.model, "--revision", model.revision, "--json"])
        guard reply.kind == .model, let row = reply.model, row.catalog == model else {
            throw EngineFailure.protocolError("Expected the requested model revision.")
        }
        return row
    }

    public func removeModel(_ model: CatalogModel, removal: ModelRemoval, cancellation: ModelTransferCancellation? = nil,
                            onProgress: @Sendable (ModelOperationEvent.Event) async -> Void = { _ in }) async throws {
        try await changeModel(["model", "remove", model.model, "--revision", model.revision] + removal.arguments,
                              model: model, cancellation: cancellation, onProgress: onProgress)
    }

    public func modelDownloadPlan(source: String, cancellation: ModelTransferCancellation? = nil,
                                  onProgress: @Sendable (ModelOperationEvent.Event) async -> Void = { _ in }) async throws -> ModelDownloadPlan {
        let arguments = try downloadArguments(source: source)
        let output = try await modelOperation(arguments + ["--plan"], cancellation: cancellation, onProgress: onProgress)
        if cancellation?.isRequested == true { throw CancellationError() }
        guard case .plan(let plan) = output, plan.isBF16Plan else {
            throw EngineFailure.protocolError("The Engine returned an unexpected download plan.")
        }
        return plan
    }

    public func downloadModel(_ plan: ModelDownloadPlan, offline: Bool = false, cancellation: ModelTransferCancellation,
                              onProgress: @Sendable (ModelOperationEvent.Event) async -> Void) async throws {
        guard !plan.localOnly, plan.isBF16Plan else {
            throw EngineFailure.input("This model requires a local snapshot.")
        }
        let source = "https://huggingface.co/\(plan.model)/tree/\(plan.revision)"
        var arguments = try downloadArguments(source: source)
        if offline || plan.transferBytes == 0 { arguments.append("--offline") }
        let output: ModelOperationEvent.Result.Output
        do {
            output = try await modelOperation(arguments, cancellation: cancellation, onProgress: onProgress)
        } catch let error as StructuredError where error.context.resource == "download_required" {
            throw EngineFailure.modelFilesChanged
        }
        guard case .download(let finished, let response) = output,
              finished.supported, finished.model == plan.model, finished.revision == plan.revision, finished.isBF16Plan,
              response.reply.kind == .model, response.reply.model?.catalog == plan.catalog else {
            throw EngineFailure.protocolError("The Engine did not confirm the requested model download.")
        }
    }

    private func changeModel(_ arguments: [String], model: CatalogModel, cancellation: ModelTransferCancellation?,
                             onProgress: @Sendable (ModelOperationEvent.Event) async -> Void) async throws {
        let output = try await modelOperation(arguments, cancellation: cancellation, onProgress: onProgress)
        guard case .reply(let response) = output, response.reply.kind == .model, response.reply.model?.catalog == model else {
            throw EngineFailure.protocolError("The Engine did not confirm the requested model change.")
        }
    }

    private func modelOperation(_ arguments: [String], cancellation: ModelTransferCancellation? = nil,
                                onProgress: @Sendable (ModelOperationEvent.Event) async -> Void) async throws
        -> ModelOperationEvent.Result.Output {
        try await checkSelection()
        try Task.checkCancellation()
        if cancellation?.isRequested == true { throw CancellationError() }
        var terminal: ModelOperationEvent.Result?
        var standalone: StructuredError?
        var exit: Int32?
        var sawProgress = false
        for try await output in cli.run(arguments + ["--events", "jsonl"], jsonl: true, limit: 1_048_576,
                                        timeout: nil, interrupt: cancellation) {
            switch output {
            case .exit(let code):
                exit = code
            case .data(let data):
                guard terminal == nil, standalone == nil else {
                    throw EngineFailure.protocolError("The Engine sent output after the model operation ended.")
                }
                if !sawProgress, let error = try? Wire.decode(StructuredError.self, from: data) {
                    standalone = error
                    continue
                }
                let document = try Wire.decode(ModelOperationEvent.self, from: data)
                try Wire.requireRevision(document.eventRevision)
                let event = document.event
                if event.type == .result {
                    terminal = event.result
                } else {
                    guard let completed = event.completedBytes, let total = event.totalBytes, completed <= total else {
                        throw EngineFailure.protocolError("Invalid Engine model progress.")
                    }
                    sawProgress = true
                    await onProgress(event)
                }
            }
        }
        try Task.checkCancellation()
        if let failure = terminal?.error ?? standalone {
            try Wire.requireRevision(failure.errorRevision)
            // Preserve existing download callers’ access to the terminal structured failure.
            if arguments.prefix(2) == ["model", "download"], !arguments.contains("--plan") { throw failure }
            throw EngineFailure(engine: failure)
        }
        guard exit == 0, terminal?.status == "succeeded", let output = terminal?.output else {
            if terminal == nil, cancellation?.isRequested == true, exit == SIGINT { throw CancellationError() }
            throw EngineFailure.protocolError("The Engine closed without confirming the model operation. Refresh Models before trying again.")
        }
        let response: IPCResponse? = switch output {
        case .reply(let value), .download(_, let value): value
        case .plan: nil
        }
        if let response { try Wire.requireRevision(response.ipcRevision) }
        return output
    }

    private func downloadArguments(source: String) throws -> [String] {
        guard !source.isEmpty, !source.hasPrefix("-"), source.utf8.count <= 4096,
              source.rangeOfCharacter(from: .controlCharacters) == nil else {
            throw EngineFailure.input("Enter a Hugging Face model link or owner/name.")
        }
        return ["model", "download", source, "--precision", "bf16"]
    }

    public func start() async throws -> DaemonStatus {
        _ = try await version()
        return try await command(["start", "--json"], timeout: 40)
    }

    public func stop(cancelling jobID: String) async throws -> DaemonStatus {
        do { _ = try await cancel(jobID) }
        catch EngineFailure.command(let error) where error.code == .notFound {
            // The job finished while the confirmation was visible.
        }
        return try await stop()
    }

    public func stop() async throws -> DaemonStatus {
        try await command(["stop", "--json"], timeout: 70)
    }

    // Called only after the user consents to a store change. The public stop
    // command drains any work another client admits after this idle check.
    public func stopForModelChange(expectedBuild: BuildIdentity?, cancellation: ModelTransferCancellation? = nil)
        async throws -> DaemonStatus? {
        let current = try await status()
        if current.state == .stopped { return nil }
        guard current.state == .ready, !current.hasWork, !current.maintenanceLocked, current.measurementLease == nil else {
            throw EngineFailure.input("Wait for the Engine to become idle, or cancel the current job before trying again.")
        }
        if let expectedBuild, current.isDifferentBuild(from: expectedBuild) {
            throw EngineFailure.input("Select the running Engine’s build in Settings before asking Studio to restart it.")
        }
        if cancellation?.isRequested == true { throw CancellationError() }
        let stopped = try await stop()
        guard stopped.state == .stopped else { throw EngineFailure.input("The Engine is still running.") }
        return stopped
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

    public func prepareGeneration(_ launch: GenerationLaunch,
                                  onStarting: @Sendable () async -> Void = {}) async throws -> Capabilities {
        try launch.checkCancellation()
        var current = try await status()
        try launch.checkCancellation()
        if current.state == .stopped || current.state == .starting {
            await onStarting()
            try launch.checkCancellation()
            if current.state == .stopped { current = try await start() }
            let deadline = ContinuousClock.now.advanced(by: .seconds(40))
            while current.state == .starting && ContinuousClock.now < deadline {
                try launch.checkCancellation()
                try await Task.sleep(for: .milliseconds(250))
                current = try await status()
            }
        }
        try launch.checkCancellation()
        guard current.state == .ready else {
            throw EngineFailure.input("The Engine isn’t ready. Check Engine status and try again.")
        }
        guard !current.maintenanceLocked else {
            throw EngineFailure.input("The Engine is being serviced. Try again when it’s ready.")
        }
        let live = try await capabilities()
        try launch.checkCancellation()
        return live
    }

    public struct HistoryImage: Sendable {
        public let job: JobSnapshot
        public let output: VerifiedImage?
    }

    public func historyImage(_ entry: PromptHistoryEntry, preserving previous: VerifiedImage? = nil) async throws -> HistoryImage? {
        guard let id = entry.jobID else { return nil }
        let job: JobSnapshot
        do { job = try await jobStatus(id) }
        catch EngineFailure.command(let error) where error.code == .notFound { return nil }
        let request = job.request
        guard request.prompt == entry.prompt, "\(request.model)@\(request.revision)" == entry.modelID,
              request.width == entry.width, request.height == entry.height, request.seed == entry.seed,
              job.state == .succeeded, let result = job.result else { return nil }
        do { return HistoryImage(job: job, output: try await exportPNG(result, preserving: previous)) }
        catch EngineFailure.exportRefused(let error) where error.code == .notFound {
            return HistoryImage(job: job, output: nil)
        }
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

    public func generate(_ request: GenerationRequest, launch: GenerationLaunch? = nil,
                         onReconnect: @Sendable () async -> Void = {},
                         onEvent: @Sendable (JobEvent) async throws -> Void) async throws -> GenerationResult {
        let capabilities = try await discover()
        // The daemon may have changed between preparing the form and submission.
        guard let current = capabilities.models.first(where: { $0.model == request.model && $0.revision == request.revision }) else {
            throw EngineFailure.input("This model is no longer available. Check the selection and try again.")
        }
        try current.validateSize(width: request.width, height: request.height)
        let bytes = try Wire.encode(request)
        guard bytes.count <= capabilities.limits.requestBytes else {
            throw EngineFailure.input("Shorten the prompt. The request uses \(bytes.count) bytes and the Engine allows \(capabilities.limits.requestBytes).")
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
        try launch?.claimSubmission()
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
                // Foundation can shorten physical paths such as /private/tmp back to /tmp.
                // The Engine checks every component of the supplied path for symlinks.
                guard let physicalPath = realpath(directory.path, nil) else {
                    throw EngineFailure.input("Studio could not resolve the PNG staging directory.")
                }
                defer { free(physicalPath) }
                let path = String(cString: physicalPath)
                reply = try await ipc(["artifact", "export", artifact.id, "--directory", path, "--json"])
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

    func promptCount(_ input: Data, model: CatalogModel) async throws -> PromptCount? {
        try await checkSelection()
        let arguments = ["prompt", "count", "--model", model.model, "--revision", model.revision, "--json"]
        let (bytes, exit) = try await collect(arguments, input: input, limit: 1_048_576, timeout: 10)
        if (exit == 2 || exit == EX_USAGE) && bytes.isEmpty { return nil }
        // A rejected prompt or model does not mean the command is missing.
        if exit == 2, let error = try? Wire.decode(StructuredError.self, from: bytes),
           error.code == .invalidInput, error.message.hasPrefix("unknown or malformed command") { return nil }
        guard exit == 0 else { throw EngineFailure.unavailable("Prompt count failed.") }
        let count = try Wire.decode(PromptCount.self, from: bytes)
        guard count.model == model.model, count.revision == model.revision else {
            throw EngineFailure.protocolError("Unexpected prompt count model.")
        }
        return count
    }

    private func collect(_ arguments: [String], input: Data? = nil, limit: Int, timeout: TimeInterval) async throws -> (bytes: Data, exit: Int32?) {
        var bytes = Data()
        var exit: Int32?
        for try await output in cli.run(arguments, input: input, limit: limit, timeout: timeout) {
            switch output {
            case .data(let data): bytes = data
            case .exit(let code): exit = code
            }
        }
        try Task.checkCancellation()
        return (bytes, exit)
    }

    private func command<T: ContractDocument>(_ arguments: [String], timeout: TimeInterval = 35) async throws -> T {
        try await checkSelection()
        let (bytes, exit) = try await collect(arguments, limit: 1_048_576, timeout: timeout)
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
