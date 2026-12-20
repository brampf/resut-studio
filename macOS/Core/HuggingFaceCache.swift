import Darwin
import Foundation

public struct HuggingFaceCache: Sendable {
    public struct Repository: Identifiable, Sendable {
        public let id: String
        public let model: String
        public let bytes: UInt64
        public let removableBytes: UInt64
        public var sharedBytes: UInt64 { bytes - removableBytes }
        fileprivate let root: String
        fileprivate let rootIdentity: Identity
        fileprivate let identity: Identity
    }

    public struct Snapshot: Sendable {
        public let repositories: [Repository]
        public let bytes: UInt64
        public let truncated: Bool
    }

    fileprivate struct Identity: Hashable, Sendable {
        let device: Int32
        let inode: UInt64

        init(_ info: stat) {
            device = info.st_dev
            inode = info.st_ino
        }
    }

    private static let entryLimit = 60_000
    private static let depthLimit = 10

    public let root: URL

    public init(root: URL) { self.root = root }

    public static func root(override: String? = nil, environment: [String: String] = ProcessInfo.processInfo.environment,
                            home: URL = FileManager.default.homeDirectoryForCurrentUser) -> URL {
        if let configured = override, !configured.isEmpty { return URL(fileURLWithPath: configured, isDirectory: true) }
        if let cache = environment["HF_HUB_CACHE"], !cache.isEmpty { return URL(fileURLWithPath: cache, isDirectory: true) }
        if let base = environment["HF_HOME"], !base.isEmpty {
            return URL(fileURLWithPath: base, isDirectory: true).appending(path: "hub", directoryHint: .isDirectory)
        }
        return home.appending(path: ".cache/huggingface/hub", directoryHint: .isDirectory)
    }

    public enum Repair: Sendable {
        case downloadMissing, moveToTrash, refresh
    }

    /// Inspection uses integrity_failed for both missing and conflicting files.
    /// Check only the directory entry named by the Engine. Never follow a link
    /// into a blob or infer readiness from the presence of a file.
    public func repair(for model: CatalogModel, failure: StructuredError) async -> Repair {
        guard failure.code == .integrityFailed, let field = failure.context.field,
              Wire.matches(model.revision, #"\A[0-9a-f]{40}\z"#) else { return .refresh }
        let folder = "models--" + model.model.replacingOccurrences(of: "/", with: "--")
        let path = field.components(separatedBy: "/")
        guard Self.modelName(folder) == model.model, let file = path.last,
              path.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." && !$0.contains("\0") }) else { return .refresh }
        return await Task.detached(priority: .utility) { () -> Repair in
            var directory = open(root.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
            guard directory >= 0 else { return .refresh }
            defer { close(directory) }
            let parents = [folder, "snapshots", model.revision] + path.dropLast()
            for (index, component) in parents.enumerated() {
                let child = openat(directory, component, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
                guard child >= 0 else {
                    return errno == ENOENT && index >= 3 ? .downloadMissing : .refresh
                }
                close(directory)
                directory = child
            }
            var info = stat()
            if fstatat(directory, file, &info, AT_SYMLINK_NOFOLLOW) == 0 { return .moveToTrash }
            return errno == ENOENT ? .downloadMissing : .refresh
        }.value
    }

    public func scan(catalog: [CatalogModel]) async throws -> Snapshot {
        let task = Task.detached(priority: .utility) { try scanLocal(catalog: catalog) }
        return try await withTaskCancellationHandler {
            try await task.value
        } onCancel: { task.cancel() }
    }

    private func scanLocal(catalog: [CatalogModel]) throws -> Snapshot {
        try Task.checkCancellation()
        guard let physical = Self.physicalPath(root.path) else {
            if errno == ENOENT {
                return Snapshot(repositories: [], bytes: 0, truncated: false)
            }
            throw EngineFailure.input("Studio could not open the Hugging Face cache folder.")
        }
        let directory = URL(fileURLWithPath: physical, isDirectory: true)
        guard let rootInfo = Self.info(physical), Self.isDirectory(rootInfo),
              let entries = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: [],
                                                           options: [.skipsSubdirectoryDescendants]) else {
            throw EngineFailure.input("Choose a readable Hugging Face cache folder in Settings.")
        }
        var budget = Self.entryLimit
        var limited = false
        var all = FileSizes()
        let supported = Set(catalog.map { $0.model.lowercased() })
        var repositories: [Repository] = []
        for case let child as URL in entries {
            try Task.checkCancellation()
            guard budget > 0 else { limited = true; break }
            budget -= 1
            guard let info = Self.info(child.path) else { continue }
            if Self.isRegular(info) { all.insert(info) }
            guard Self.isDirectory(info) else { continue }
            let name = child.lastPathComponent
            let model = Self.modelName(name)
            let scanned = try scanDirectory(child, cacheRoot: physical, budget: &budget)
            limited = limited || scanned.truncated
            all.merge(scanned.sizes)
            // Settings shows the total across apps. Only catalog models have
            // repository actions in Studio.
            if let model, supported.contains(model.lowercased()) {
                repositories.append(Repository(
                    id: name, model: model,
                    bytes: scanned.sizes.total, removableBytes: scanned.sizes.removable,
                    root: physical, rootIdentity: Identity(rootInfo), identity: Identity(info)
                ))
            }
        }
        return Snapshot(repositories: repositories, bytes: all.total, truncated: limited)
    }

    public func trash(_ repository: Repository, activeModel: String?,
                      move: @Sendable (URL) throws -> Void) throws {
        guard activeModel?.caseInsensitiveCompare(repository.model) != .orderedSame else {
            throw EngineFailure.input("Wait for this model change to finish.")
        }
        guard Self.modelName(repository.id) == repository.model,
              Self.physicalPath(root.path) == repository.root,
              let rootInfo = Self.info(repository.root), Self.isDirectory(rootInfo),
              Identity(rootInfo) == repository.rootIdentity else {
            throw EngineFailure.input("The cache folder changed. Refresh Models and try again.")
        }
        let child = URL(fileURLWithPath: repository.root, isDirectory: true).appending(path: repository.id)
        guard let info = Self.info(child.path), Self.isDirectory(info), Identity(info) == repository.identity else {
            throw EngineFailure.input("The cached repository changed. Refresh Models and try again.")
        }
        var budget = Self.entryLimit
        let current = try scanDirectory(child, cacheRoot: repository.root, budget: &budget)
        guard !current.truncated, current.sizes.total == repository.bytes, current.sizes.removable == repository.removableBytes,
              let rootNow = Self.info(repository.root), Self.isDirectory(rootNow), Identity(rootNow) == repository.rootIdentity,
              let childNow = Self.info(child.path), Self.isDirectory(childNow), Identity(childNow) == repository.identity else {
            throw EngineFailure.input("The cached repository changed or its size could not be verified. Refresh Models before moving it.")
        }
        try move(child)
    }

    private func scanDirectory(_ directory: URL, cacheRoot: String, budget: inout Int)
        throws -> (sizes: FileSizes, truncated: Bool) {
        var sizes = FileSizes()
        var truncated = false
        guard let entries = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: []) else {
            return (sizes, true)
        }
        while let url = entries.nextObject() as? URL {
            try Task.checkCancellation()
            guard budget > 0 else { return (sizes, true) }
            budget -= 1
            guard let file = Self.info(url.path) else { continue }
            if entries.level >= Self.depthLimit, Self.isDirectory(file) {
                truncated = true
                entries.skipDescendants()
            }
            if Self.isRegular(file) {
                sizes.insert(file, insideRepository: true)
            } else if file.st_mode & S_IFMT == S_IFLNK,
                      let resolved = Self.physicalPath(url.path),
                      resolved.hasPrefix(directory.path + "/") || resolved.hasPrefix(cacheRoot + "/blobs/"),
                      let destination = Self.info(resolved), Self.isRegular(destination) {
                // Enumeration never descends into a symlink. The physical target
                // contributes to totals once, even across snapshots or repositories.
                sizes.insert(destination)
            }
        }
        return (sizes, truncated)
    }

    private static func modelName(_ folder: String) -> String? {
        guard folder.hasPrefix("models--") else { return nil }
        let parts = folder.dropFirst("models--".count).components(separatedBy: "--")
        guard (1...2).contains(parts.count),
              parts.allSatisfy({ Wire.matches($0, #"\A[A-Za-z0-9][A-Za-z0-9_.-]*\z"#) }) else { return nil }
        return parts.joined(separator: "/")
    }

    private static func info(_ path: String) -> stat? {
        var value = stat()
        return lstat(path, &value) == 0 ? value : nil
    }

    private static func isRegular(_ info: stat) -> Bool { info.st_mode & S_IFMT == S_IFREG }
    private static func isDirectory(_ info: stat) -> Bool { info.st_mode & S_IFMT == S_IFDIR }

    private static func physicalPath(_ path: String) -> String? {
        guard let resolved = realpath(path, nil) else { return nil }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    private struct FileSizes {
        private struct Size {
            let bytes: UInt64
            let links: UInt64
            var localLinks: UInt64 = 0
        }

        private var files: [Identity: Size] = [:]
        var total: UInt64 { files.values.reduce(0) { $0 + min($1.bytes, UInt64.max - $0) } }
        var removable: UInt64 {
            files.values.filter { $0.localLinks >= $0.links }.reduce(0) { $0 + min($1.bytes, UInt64.max - $0) }
        }

        mutating func insert(_ info: stat, insideRepository: Bool = false) {
            let key = Identity(info)
            let size = Size(bytes: UInt64(max(0, info.st_size)), links: UInt64(info.st_nlink))
            if files[key] == nil { files[key] = size }
            if insideRepository { files[key]?.localLinks += 1 }
        }

        mutating func merge(_ other: Self) { files.merge(other.files) { first, _ in first } }
    }
}

public struct ModelVolumeSpace: Equatable, Sendable {
    public let freeBytes: UInt64

    public static func read(at url: URL) -> Self? {
        var directory = url
        while true {
            if let attributes = try? FileManager.default.attributesOfFileSystem(forPath: directory.path),
               let bytes = attributes[.systemFreeSize] as? NSNumber {
                return Self(freeBytes: bytes.uint64Value)
            }
            let parent = directory.deletingLastPathComponent()
            if parent.path == directory.path || parent.path.isEmpty { return nil }
            directory = parent
        }
    }
}
