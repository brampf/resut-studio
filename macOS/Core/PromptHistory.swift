import Darwin
import Foundation

public struct PromptHistoryEntry: Codable, Identifiable, Sendable {
    public let id: UUID
    public let prompt: String
    public let modelID: String
    public let width: Int
    public let height: Int
    public let steps: Int?
    public let guidance: Double?
    public let seed: String
    public let lockSeed: Bool
    public let precision: String?

    public init(request: GenerationRequest, lockSeed: Bool) {
        id = UUID()
        prompt = request.prompt
        modelID = "\(request.model)@\(request.revision)"
        width = request.width
        height = request.height
        steps = request.parameters.steps
        guidance = request.parameters.guidance
        seed = request.seed
        self.lockSeed = lockSeed
        precision = request.parameters.precision
    }

    public var modelName: String {
        modelID.split(separator: "@", maxSplits: 1).first?.split(separator: "/").last.map(String.init) ?? modelID
    }

    fileprivate func matches(_ other: Self) -> Bool {
        prompt == other.prompt && modelID == other.modelID && width == other.width && height == other.height &&
        steps == other.steps && guidance == other.guidance && precision == other.precision && lockSeed == other.lockSeed &&
        (!lockSeed || seed == other.seed)
    }
}

public struct PromptHistory {
    private struct Stored: Codable {
        let revision: Int
        let entries: [PromptHistoryEntry]
    }

    private static let revision = 1
    private static let limit = 200
    // Each admitted request fits inside the 64 KiB wire limit.
    private static let fileLimit = limit * 65_536
    private let directory: URL
    private var file: URL { directory.appending(path: "prompt-history.json") }

    public init(directory: URL) {
        self.directory = directory
    }

    public func load() throws -> [PromptHistoryEntry] {
        let descriptor = open(file.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard descriptor >= 0 else {
            if errno == ENOENT { return [] }
            throw EngineFailure.input("Studio could not open prompt history.")
        }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        var info = stat()
        guard fstat(descriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              info.st_uid == geteuid(), info.st_size <= Self.fileLimit,
              let bytes = try handle.read(upToCount: Self.fileLimit + 1), bytes.count <= Self.fileLimit,
              let stored = try? JSONDecoder().decode(Stored.self, from: bytes),
              stored.entries.count <= Self.limit,
              Set(stored.entries.map(\.id)).count == stored.entries.count else {
            throw EngineFailure.input("Studio could not read prompt history. The file was preserved.")
        }
        guard stored.revision == Self.revision else {
            throw EngineFailure.input("This prompt history version is unsupported. The file was preserved.")
        }
        return stored.entries
    }

    public func record(_ entry: PromptHistoryEntry) throws -> [PromptHistoryEntry] {
        try update { entries in
            entries.removeAll { $0.matches(entry) }
            entries.insert(entry, at: 0)
            if entries.count > Self.limit { entries.removeLast() }
        }
    }

    public func delete(_ id: PromptHistoryEntry.ID) throws -> [PromptHistoryEntry] {
        try update { $0.removeAll { $0.id == id } }
    }

    public func clear() throws -> [PromptHistoryEntry] {
        try update { $0.removeAll() }
    }

    private func update(_ change: (inout [PromptHistoryEntry]) -> Void) throws -> [PromptHistoryEntry] {
        let files = FileManager.default
        try files.createDirectory(at: directory, withIntermediateDirectories: true,
                                  attributes: [.posixPermissions: 0o700])

        // Serialize read-modify-write across copies that use the same bundle identifier.
        let lock = open(directory.appending(path: ".prompt-history.lock").path,
                        O_WRONLY | O_CREAT | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC, 0o600)
        guard lock >= 0 else { throw EngineFailure.input("Studio could not lock prompt history.") }
        defer { close(lock) }
        guard flock(lock, LOCK_EX | LOCK_NB) == 0 else {
            throw EngineFailure.input("Prompt history is being updated by another copy of Studio.")
        }
        var entries = try load()
        change(&entries)
        let bytes = try JSONEncoder().encode(Stored(revision: Self.revision, entries: entries))

        // Stage on the same volume, with private permissions before publishing the replacement.
        let staging = directory.appending(path: ".history-\(UUID().uuidString)", directoryHint: .isDirectory)
        try files.createDirectory(at: staging, withIntermediateDirectories: false,
                                  attributes: [.posixPermissions: 0o700])
        defer { try? files.removeItem(at: staging) }
        let temporary = staging.appending(path: file.lastPathComponent)
        guard files.createFile(atPath: temporary.path, contents: bytes, attributes: [.posixPermissions: 0o600]),
              rename(temporary.path, file.path) == 0 else {
            throw EngineFailure.input("Studio could not save prompt history.")
        }
        return entries
    }
}
