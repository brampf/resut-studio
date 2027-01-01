import Darwin
import Foundation
import os

public enum EngineFailure: LocalizedError, Sendable {
    case missingCLI
    case missingExecutable
    case notExecutable
    case wrongCLI
    case invalidVersionOutput
    case versionTimeout
    case missingCompanion(String)
    case buildChanged
    case input(String)
    case incompatible(String)
    case unavailable(String)
    case resourceRefused(StructuredError)
    case cancelled
    case failed(StructuredError)
    case command(StructuredError)
    case protocolError(String)
    case streamLost(String?)
    case exportRefused(StructuredError)
    case artifactIntegrity
    case modelFilesChanged
    case timeout

    case exitStatus(Int32, submissionUnconfirmed: Bool)
    case storageFull(String)

    public init(engine error: StructuredError) {
        self = error.code == .resourceRefused ? .resourceRefused(error) : .command(error)
    }

    public var retryable: Bool {
        switch self {
        case .resourceRefused(let error), .failed(let error), .command(let error), .exportRefused(let error):
            error.retryable
        default:
            false
        }
    }

    public var errorDescription: String? {
        switch self {
        case .missingCLI:
            "Studio needs the Resut Engine."
        case .missingExecutable:
            "Studio can’t find the Engine. It was moved or deleted. Choose it again, or build it anew."
        case .notExecutable:
            "The selected item isn’t an executable file. Choose the resut file from a complete Engine build."
        case .wrongCLI:
            "The selected file isn’t the Resut Engine. Choose the resut file from a complete Engine build."
        case .invalidVersionOutput:
            "The selected file returned invalid version information. Rebuild the Engine or choose another resut file."
        case .versionTimeout:
            "The selected file didn’t respond to the version check. Rebuild the Engine or choose another resut file."
        case .missingCompanion(let name):
            "The Engine build is missing a usable \(name). Follow the Engine README to rebuild, or choose resut from a complete build."
        case .buildChanged:
            "The selected Engine changed. Refresh to check the build again."
        case .input(let message), .incompatible(let message), .protocolError(let message):
            message
        case .unavailable(let message):
            "Engine unavailable. \(message)"
        case .resourceRefused(let error), .failed(let error), .command(let error):
            error.guidance
        case .cancelled:
            "Generation cancelled. Generate again when ready."
        case .streamLost(let id):
            id.map { "Lost contact with job \($0). Refresh the Engine and check its job status before generating again." }
                ?? "Lost the connection before receiving a job ID. Check Engine jobs before generating again."
        case .exportRefused(let error):
            if error.context.resource == "export_destination_io" {
                "Studio couldn’t stage the PNG. Check available disk space and access to Studio’s session folder."
            } else {
                "Studio couldn’t stage the PNG. \(error.guidance)"
            }
        case .artifactIntegrity:
            "The exported PNG did not match the Engine’s artifact metadata. Keep the previous image and check the Engine’s stored artifact."
        case .modelFilesChanged:
            "The local model files changed. Check the download plan again."
        case .timeout:
            "The Engine stopped responding. Check its status before trying again."
        case .exitStatus(let code, let unconfirmed):
            Self.exitMessage(code, unconfirmed: unconfirmed)
        case .storageFull(let operation):
            "Studio couldn’t \(operation) because the disk is full. Free disk space and try again."
        }
    }

    private static func exitMessage(_ code: Int32, unconfirmed: Bool) -> String {
        let advice = switch code {
        case 2: "Check the request and file paths."
        case 3: "Check Engine compatibility and the selected model’s supported settings."
        case 4: "Check Engine status and access to its resources."
        case 5: "Check Engine status, available disk space and the Engine diagnostic log."
        case 6: "Check whether the job was cancelled or interrupted."
        case 7: "Wait for queue space, reduce the image size or review the Engine memory budget."
        default: "Check the configured CLI and Engine status."
        }
        return "Engine CLI exited with status \(code). \(advice)" +
            (unconfirmed ? " No job ID was received. Check Engine jobs before generating again." : "")
    }
}

extension StructuredError {
    var guidance: String {
        if context.resource == "download_required" {
            return EngineFailure.modelFilesChanged.localizedDescription
        }
        if context.resource == "daemon_running" {
            return "The Engine is still serving its model store. Stop the Engine when it is idle before changing the store."
        }
        if context.supportedModels != nil {
            return "The model source is outside the Engine’s catalog. Select a supported repository and revision in Models."
        }
        if code == .integrityFailed, let file = context.field {
            return "The Engine couldn’t verify \(file). Check the Engine’s diagnostics."
        }
        return switch code {
        case .invalidInput: "The Engine rejected the request. Check the generation settings or the file destination."
        case .unsafePath: "The Engine rejected a file path. Choose a directory you own and use its physical path."
        case .unsupportedField: "The Engine doesn’t support a request field. Refresh Engine capabilities and review the generation settings."
        case .unsupportedCapability: "The Engine doesn’t support this model or mode. Refresh capabilities and select an available model."
        case .incompatibleVersion: "This Engine interface is incompatible. Choose an Engine 0.3.x, 0.4.x, 0.5.x, 0.6.x, or 0.7.x CLI with revision 1 in Settings."
        case .unavailable: "The Engine is unavailable. Check its status and wait for any active work to finish."
        case .notFound: "The Engine couldn’t find the requested image or model. Check its status."
        case .permissionDenied: "The Engine denied access. Check ownership and write access for the configured paths or export destination."
        case .executionFailed: "Generation failed. Check the Engine diagnostic log and available disk space."
        case .integrityFailed: "The Engine couldn’t verify the image or model. Check the Engine’s diagnostics."
        case .deadlineExceeded: "The Engine deadline expired. Check its job status. A smaller image or fewer steps may help."
        case .cancelled: "Generation cancelled. Generate again when ready."
        case .interrupted: "Generation interrupted. Check that the Engine is ready before generating again."
        case .queueFull: "The Engine queue is full. Wait for a job to finish before retrying."
        case .resourceRefused: "The Engine does not have enough resources right now. Try a smaller image."
        case .sizeLimitExceeded: "The Engine size limit was exceeded. Shorten the prompt or choose a smaller image."
        }
    }
}

public struct EngineConfiguration: Codable, Equatable, Sendable {
    public enum Override: String, CaseIterable, Sendable {
        case modelStore = "RESUT_MODEL_STORE_ROOT"
        case dataRoot = "RESUT_DATA_ROOT"
        case runtimeRoot = "RESUT_RUNTIME_ROOT"
        case memoryBudget = "RESUT_MEMORY_BUDGET_BYTES"
        case huggingFaceCache = "HF_HUB_CACHE"
    }

    public var cliPath: String = ""
    public var overrides: [String: String] = [:]

    public init(cliPath: String = "", overrides: [String: String] = [:]) {
        self.cliPath = cliPath
        self.overrides = overrides
    }

    private static func isAbsolutePath(_ value: String) -> Bool {
        value.hasPrefix("/") && value.count > 1 && !value.utf8.contains(0)
    }

    func resolve() throws -> (URL, [String: String]) {
        (try selectionURL(), try environment())
    }

    func selectionURL() throws -> URL {
        guard Self.isAbsolutePath(cliPath) else {
            if cliPath.isEmpty { throw EngineFailure.missingCLI }
            throw EngineFailure.input("Enter an absolute path to the Resut Engine CLI.")
        }
        return URL(fileURLWithPath: cliPath)
    }

    func environment() throws -> [String: String] {
        var environment = ProcessInfo.processInfo.environment
        for key in Override.allCases { environment.removeValue(forKey: key.rawValue) }
        for (name, value) in overrides {
            guard let key = Override(rawValue: name) else {
                throw EngineFailure.input("Unsupported Engine environment setting \(name).")
            }
            if value.isEmpty { continue }
            if key == .memoryBudget {
                guard Wire.matches(value, #"\A[0-9]+\z"#), let bytes = UInt64(value), bytes > 0 else {
                    throw EngineFailure.input("Enter a positive memory budget in bytes.")
                }
            } else if !Self.isAbsolutePath(value) {
                throw EngineFailure.input("Enter an absolute path for \(name).")
            }
            environment[name] = value
        }
        environment[Override.huggingFaceCache.rawValue] = huggingFaceCache.path
        return environment
    }

    public var huggingFaceCache: URL {
        let configured = overrides[Override.huggingFaceCache.rawValue]
        return HuggingFaceCache.root(override: configured)
    }

    public var modelStoreVolumeLocation: URL {
        for key in [Override.modelStore, .dataRoot] {
            if let path = overrides[key.rawValue], !path.isEmpty { return URL(fileURLWithPath: path) }
        }
        return FileManager.default.homeDirectoryForCurrentUser
            .appending(path: "Library/Application Support/de.brampf.resut.engine")
    }
}

struct ExecutableStamp: Equatable, Sendable {
    let device: Int32
    let inode: UInt64
    let size: Int64
    let times: [Int]

    init(_ url: URL) throws {
        var info = stat()
        guard stat(url.path, &info) == 0 else {
            if errno == ENOENT || errno == ENOTDIR { throw EngineFailure.missingExecutable }
            throw EngineFailure.notExecutable
        }
        guard info.st_mode & S_IFMT == S_IFREG, FileManager.default.isExecutableFile(atPath: url.path) else {
            throw EngineFailure.notExecutable
        }
        device = info.st_dev
        inode = info.st_ino
        size = info.st_size
        times = [info.st_mtimespec.tv_sec, info.st_mtimespec.tv_nsec,
                 info.st_ctimespec.tv_sec, info.st_ctimespec.tv_nsec]
    }
}

struct CLIProcess: Sendable {
    enum Output: Sendable {
        case data(Data)
        case exit(Int32)
    }

    let executable: URL
    let environment: [String: String]
    let stamp: ExecutableStamp

    init(executable: URL, environment: [String: String]) throws {
        self.executable = executable
        self.environment = environment
        stamp = try ExecutableStamp(executable)
    }

    func checkExecutable() throws {
        guard try ExecutableStamp(executable) == stamp else { throw EngineFailure.buildChanged }
    }

    func run(_ arguments: [String], input: Data? = nil, jsonl: Bool = false, limit: Int,
             timeout: TimeInterval?, interrupt: ModelTransferCancellation? = nil) -> AsyncThrowingStream<Output, Error> {
        AsyncThrowingStream { continuation in
            let child = OSAllocatedUnfairLock(initialState: Child())
            continuation.onTermination = { _ in child.withLock { $0.terminate() } }
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    try execute(arguments, input: input, jsonl: jsonl, limit: limit,
                                timeout: timeout, interrupt: interrupt, child: child, continuation: continuation)
                } catch {
                    continuation.finish(throwing: error)
                }
            }
        }
    }

    private struct Child {
        var process: Process?
        var cancelled = false
        var timedOut = false

        mutating func terminate() {
            cancelled = true
            if let process, process.isRunning { kill(process.processIdentifier, SIGKILL) }
        }
    }

    private func execute(_ arguments: [String], input: Data?, jsonl: Bool, limit: Int, timeout: TimeInterval?,
                         interrupt: ModelTransferCancellation?,
                         child: OSAllocatedUnfairLock<Child>,
                         continuation: AsyncThrowingStream<Output, Error>.Continuation) throws {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = executable
        process.arguments = arguments
        process.environment = environment
        let stdin = input.map { _ in Pipe() }
        if let stdin {
            // An older CLI may exit without reading a single byte.
            guard fcntl(stdin.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1) == 0 else {
                throw EngineFailure.unavailable("Could not open the Engine input.")
            }
            process.standardInput = stdin
        } else {
            process.standardInput = FileHandle.nullDevice
        }
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice

        try child.withLock {
            guard !$0.cancelled else { throw CancellationError() }
            try checkExecutable()
            do {
                try process.run()
            } catch {
                throw EngineFailure.unavailable("Could not launch the configured CLI.")
            }
            $0.process = process
        }
        interrupt?.attach(process)

        let timer = DispatchSource.makeTimerSource()
        timer.schedule(deadline: timeout.map { .now() + $0 } ?? .distantFuture)
        timer.setEventHandler {
            child.withLock {
                $0.timedOut = true
                $0.terminate()
            }
        }
        timer.resume()
        defer {
            timer.cancel()
            child.withLock { $0.terminate() }
            try? pipe.fileHandleForReading.close()
            process.waitUntilExit()
            interrupt?.detach()
        }

        var inputError: Error?
        if let input, let writer = stdin?.fileHandleForWriting {
            defer { try? writer.close() }
            // Read the exit status even if an unsupported command closes stdin early.
            do { try writer.write(contentsOf: input) } catch { inputError = error }
        }
        var pending = Data()
        var descriptor = pollfd(fd: pipe.fileHandleForReading.fileDescriptor, events: Int16(POLLIN), revents: 0)
        // availableData returns after a pipe write. A fixed-length read can hold
        // small JSONL events until the CLI exits and prevent live cancellation.
        while true {
            if child.withLock({ $0.cancelled }) { break }
            let ready = poll(&descriptor, 1, 100)
            if ready == 0 || (ready < 0 && errno == EINTR) { continue }
            guard ready > 0 else { throw EngineFailure.protocolError("Could not read the Engine output.") }
            let chunk = pipe.fileHandleForReading.availableData
            if chunk.isEmpty { break }
            pending.append(chunk)
            if jsonl {
                while let newline = pending.firstIndex(of: 10) {
                    let line = Data(pending[..<newline])
                    guard !line.isEmpty, line.count <= limit else {
                        throw EngineFailure.protocolError("Invalid Engine JSONL line length.")
                    }
                    if case .terminated = continuation.yield(.data(line)) { return }
                    pending.removeSubrange(...newline)
                }
            }
            guard pending.count <= limit else {
                throw EngineFailure.protocolError("Engine output exceeded the revision 1 size limit.")
            }
        }
        process.waitUntilExit()
        if child.withLock({ $0.timedOut }) { throw EngineFailure.timeout }
        if process.terminationStatus == 0, let inputError { throw inputError }
        if jsonl {
            guard pending.isEmpty else { throw EngineFailure.protocolError("Truncated Engine JSONL line.") }
        } else {
            continuation.yield(.data(pending))
        }
        continuation.yield(.exit(process.terminationStatus))
        continuation.finish()
    }
}
