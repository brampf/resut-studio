import Foundation
import os

public enum EngineFailure: LocalizedError, Sendable {
    case missingCLI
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
    case timeout

    init(engine error: StructuredError) {
        switch error.code {
        case .unavailable: self = .unavailable(error.message)
        case .resourceRefused: self = .resourceRefused(error)
        case .cancelled: self = .cancelled
        case .incompatibleVersion: self = .incompatible(error.message)
        default: self = .command(error)
        }
    }

    public var errorDescription: String? {
        switch self {
        case .missingCLI:
            "Choose the Resut Engine CLI in Settings."
        case .input(let message), .incompatible(let message), .protocolError(let message):
            message
        case .unavailable(let message):
            "Engine unavailable. \(message)"
        case .resourceRefused:
            "Engine refused this job under its current resource limits. Try a smaller image, or review RESUT_MEMORY_BUDGET_BYTES in Settings."
        case .cancelled:
            "Generation cancelled."
        case .failed(let error):
            "Generation failed. \(error.message)"
        case .command(let error):
            error.message
        case .streamLost(let id):
            id.map { "Lost the connection to job \($0). The Engine may still be running it." }
                ?? "Lost the connection before receiving a job ID. Check the Engine before generating again."
        case .exportRefused(let error):
            "Engine could not export the image into Studio’s session directory. \(error.message)"
        case .artifactIntegrity:
            "The exported PNG did not match the Engine’s size and SHA-256."
        case .timeout:
            "The Engine CLI stopped responding. An admitted job may still be running."
        }
    }
}

public struct EngineConfiguration: Codable, Equatable, Sendable {
    public enum Override: String, CaseIterable, Sendable {
        case modelStore = "RESUT_MODEL_STORE_ROOT"
        case dataRoot = "RESUT_DATA_ROOT"
        case runtimeRoot = "RESUT_RUNTIME_ROOT"
        case memoryBudget = "RESUT_MEMORY_BUDGET_BYTES"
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
        guard Self.isAbsolutePath(cliPath) else {
            if cliPath.isEmpty { throw EngineFailure.missingCLI }
            throw EngineFailure.input("Enter an absolute path to the Resut Engine CLI.")
        }
        let url = URL(fileURLWithPath: cliPath)
        let values = try? url.resolvingSymlinksInPath().resourceValues(forKeys: [.isRegularFileKey])
        guard values?.isRegularFile == true, FileManager.default.isExecutableFile(atPath: cliPath) else {
            throw EngineFailure.input("The configured Resut Engine CLI is missing or is not executable.")
        }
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
        return (url, environment)
    }
}

struct CLIProcess: Sendable {
    enum Output: Sendable {
        case data(Data)
        case exit(Int32)
    }

    let executable: URL
    let environment: [String: String]

    func run(_ arguments: [String], jsonl: Bool = false, limit: Int,
             timeout: TimeInterval) -> AsyncThrowingStream<Output, Error> {
        AsyncThrowingStream { continuation in
            let child = OSAllocatedUnfairLock(initialState: Child())
            continuation.onTermination = { _ in child.withLock { $0.terminate() } }
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    try execute(arguments, jsonl: jsonl, limit: limit,
                                timeout: timeout, child: child, continuation: continuation)
                } catch {
                    continuation.finish(throwing: error)
                }
            }
        }
    }

    private struct Child {
        var process: Process?
        var cancelled = false

        mutating func terminate() {
            cancelled = true
            if let process, process.isRunning { process.terminate() }
        }
    }

    private func execute(_ arguments: [String], jsonl: Bool, limit: Int, timeout: TimeInterval,
                         child: OSAllocatedUnfairLock<Child>,
                         continuation: AsyncThrowingStream<Output, Error>.Continuation) throws {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = executable
        process.arguments = arguments
        process.environment = environment
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice

        do {
            try child.withLock {
                guard !$0.cancelled else { throw CancellationError() }
                try process.run()
                $0.process = process
            }
        } catch {
            throw EngineFailure.unavailable("Could not launch the configured CLI.")
        }

        let timer = DispatchSource.makeTimerSource()
        timer.schedule(deadline: .now() + timeout)
        timer.setEventHandler {
            child.withLock { $0.terminate() }
        }
        timer.resume()
        defer {
            timer.cancel()
            child.withLock { $0.terminate() }
            try? pipe.fileHandleForReading.close()
            process.waitUntilExit()
        }

        var pending = Data()
        // availableData returns after a pipe write. A fixed-length read can hold
        // small JSONL events until the CLI exits and prevent live cancellation.
        while true {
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
        if process.terminationReason == .uncaughtSignal && process.terminationStatus == SIGTERM {
            throw EngineFailure.timeout
        }
        if jsonl {
            guard pending.isEmpty else { throw EngineFailure.protocolError("Truncated Engine JSONL line.") }
        } else {
            continuation.yield(.data(pending))
        }
        continuation.yield(.exit(process.terminationStatus))
        continuation.finish()
    }
}
