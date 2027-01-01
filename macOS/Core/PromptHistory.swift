import Darwin
import Foundation
import ImageIO
import UniformTypeIdentifiers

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
    public let completedAt: Date?
    public let jobID: String?
    public let preview: Data?

    public init(request: GenerationRequest, lockSeed: Bool, jobID: String? = nil,
                completedAt: Date? = nil, preview: Data? = nil, id: UUID = UUID()) {
        self.id = id
        prompt = request.prompt
        modelID = "\(request.model)@\(request.revision)"
        width = request.width
        height = request.height
        steps = request.parameters.steps
        guidance = request.parameters.guidance
        seed = request.seed
        self.lockSeed = lockSeed
        precision = request.parameters.precision
        self.completedAt = completedAt
        self.jobID = jobID
        self.preview = preview.flatMap { $0.count <= PromptHistory.previewLimit ? $0 : nil }
    }

    public func restoredSettings(in models: [ModelCapability], live: Bool, keepSeed: Bool = false)
        -> (model: ModelCapability, settings: ModelSettings, notice: String?, skipped: [String])? {
        guard let model = models.first(where: { $0.id == modelID && $0.canGenerate }) else { return nil }
        var values = ModelSettings(self)
        if keepSeed { values.lockSeed = true }
        let notice: String?
        if let precision, precision != "bf16" {
            values.lockSeed = true
            notice = "This image used the \(InstalledPrecision.label(precision)) version. Studio now uses the full model, so the result can differ."
        } else {
            notice = nil
        }
        let skipped = values.reconcile(with: model, live: live)
        return (model, values, notice, skipped)
    }

    public var modelName: String {
        CatalogModel.displayName(of: modelID.split(separator: "@", maxSplits: 1).first.map(String.init) ?? modelID)
    }
}

/// Display pixels only. File access always requires a fresh verified export.
public struct HistoryImageCache<Bitmap> {
    private var recent: [(job: String, entry: UUID, image: Bitmap)] = []

    public init() {}

    public mutating func image(for entry: PromptHistoryEntry) -> Bitmap? {
        guard let index = recent.firstIndex(where: { $0.job == entry.jobID && $0.entry == entry.id }) else { return nil }
        let hit = recent.remove(at: index)
        recent.append(hit)
        return hit.image
    }

    public mutating func insert(_ image: Bitmap, for entry: PromptHistoryEntry) {
        guard let job = entry.jobID else { return }
        recent.removeAll { $0.job == job }
        recent.append((job, entry.id, image))
        if recent.count > 6 { recent.removeFirst() }
    }

    public mutating func retain(_ history: [PromptHistoryEntry]) {
        recent.removeAll { item in !history.contains { $0.id == item.entry } }
    }
}

public struct HistorySection {
    public enum Row: Identifiable {
        case running(ImageSelection.RunningImage)
        case saved(PromptHistoryEntry)

        public var id: UUID {
            switch self {
            case .running(let image): image.id
            case .saved(let entry): entry.id
            }
        }
    }

    public let day: Date?
    public let rows: [Row]

    public static func groups(_ history: [PromptHistoryEntry], running: ImageSelection.RunningImage?,
                              query: String, today: Date = Date()) -> [Self] {
        let calendar = Calendar.current
        let hits = history.filter {
            query.isEmpty || $0.prompt.localizedStandardContains(query) || $0.modelName.localizedStandardContains(query)
        }
        var byDay = Dictionary(grouping: hits) {
            $0.completedAt.map { calendar.startOfDay(for: $0) }
        }.mapValues { $0.map(Row.saved) }
        if let running {
            byDay[calendar.startOfDay(for: today), default: []].insert(.running(running), at: 0)
        }
        var groups = byDay.keys.compactMap { $0 }.sorted(by: >).map { Self(day: $0, rows: byDay[$0] ?? []) }
        if let earlier = byDay[nil] { groups.append(Self(day: nil, rows: earlier)) }
        return groups
    }
}

public struct PromptHistory {
    private struct Stored: Codable {
        let revision: Int
        let entries: [PromptHistoryEntry]
    }

    private static let revision = 2
    private static let limit = 200
    fileprivate static let previewLimit = 64 * 1024
    // JSON can escape a single control character as six ASCII bytes.
    private static let fileLimit = limit * (6 * 65_536 + 2 * previewLimit)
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
              stored.entries.count <= Self.limit, stored.entries.allSatisfy({ ($0.preview?.count ?? 0) <= Self.previewLimit }),
              Set(stored.entries.map(\.id)).count == stored.entries.count else {
            throw EngineFailure.input("Studio could not read prompt history. The file was preserved.")
        }
        guard stored.revision == 1 || stored.revision == Self.revision else {
            throw EngineFailure.input("This prompt history version is unsupported. The file was preserved.")
        }
        return stored.entries
    }

    public func record(_ entry: PromptHistoryEntry) throws -> [PromptHistoryEntry] {
        try update { entries in
            entries.removeAll { $0.id == entry.id }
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

    public static func preview(from png: Data) -> Data? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 256
        ]
        guard let source = CGImageSourceCreateWithData(png as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let bytes = NSMutableData()
        guard let writer = CGImageDestinationCreateWithData(bytes, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(writer, image, [kCGImageDestinationLossyCompressionQuality: 0.72] as CFDictionary)
        guard CGImageDestinationFinalize(writer), bytes.length <= previewLimit else { return nil }
        return bytes as Data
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
        // Inline previews disappear atomically with their entries. Remove temporary
        // manifests left by an interrupted write while we hold the writer lock.
        for item in try files.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            where item.lastPathComponent.hasPrefix(".history-") &&
                UUID(uuidString: String(item.lastPathComponent.dropFirst(".history-".count))) != nil {
            try? files.removeItem(at: item)
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .withoutEscapingSlashes
        let bytes = try encoder.encode(Stored(revision: Self.revision, entries: entries))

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
