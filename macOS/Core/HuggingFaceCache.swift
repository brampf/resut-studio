import Darwin
import Foundation

public struct HuggingFaceCache: Sendable {
    public struct Repository: Identifiable, Sendable {
        public let id: String
        public let model: String
        public let type: String
        public let format: String?
        public let precision: String?
        public let license: String?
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
        public let freeBytes: UInt64?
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
    private static let metadataLimit = 256 * 1024
    private static let metadataFilesPerRepository = 8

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

    public func scan() async throws -> Snapshot {
        let task = Task.detached(priority: .utility) { try scanLocal() }
        return try await withTaskCancellationHandler {
            try await task.value
        } onCancel: { task.cancel() }
    }

    private func scanLocal() throws -> Snapshot {
        try Task.checkCancellation()
        guard let physical = Self.physicalPath(root.path) else {
            if errno == ENOENT {
                return Snapshot(repositories: [], bytes: 0, freeBytes: Self.freeSpace(at: root), truncated: false)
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
            let scanned = try scanDirectory(child, cacheRoot: physical, includeMetadata: model != nil, budget: &budget)
            limited = limited || scanned.truncated
            all.merge(scanned.sizes)
            if let model {
                repositories.append(Repository(
                    id: name, model: model, type: scanned.metadata.type, format: scanned.metadata.format,
                    precision: scanned.metadata.precision, license: scanned.metadata.license,
                    bytes: scanned.sizes.total, removableBytes: scanned.sizes.removable,
                    root: physical, rootIdentity: Identity(rootInfo), identity: Identity(info)
                ))
            }
        }
        return Snapshot(repositories: repositories.sorted { $0.model.localizedStandardCompare($1.model) == .orderedAscending },
                        bytes: all.total, freeBytes: Self.freeSpace(at: directory), truncated: limited)
    }

    public func trash(_ repository: Repository, activeModel: String?,
                      move: @Sendable (URL) throws -> Void) throws {
        guard activeModel?.caseInsensitiveCompare(repository.model) != .orderedSame else {
            throw EngineFailure.input("Wait for this model’s download or installation to finish.")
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
        let current = try scanDirectory(child, cacheRoot: repository.root, includeMetadata: false, budget: &budget)
        guard !current.truncated, current.sizes.total == repository.bytes, current.sizes.removable == repository.removableBytes,
              let rootNow = Self.info(repository.root), Self.isDirectory(rootNow), Identity(rootNow) == repository.rootIdentity,
              let childNow = Self.info(child.path), Self.isDirectory(childNow), Identity(childNow) == repository.identity else {
            throw EngineFailure.input("The cached repository changed or its size could not be verified. Refresh Models before moving it.")
        }
        try move(child)
    }

    private func scanDirectory(_ directory: URL, cacheRoot: String, includeMetadata: Bool, budget: inout Int)
        throws -> (sizes: FileSizes, metadata: Metadata, truncated: Bool) {
        var sizes = FileSizes()
        var metadata = Metadata()
        var metadataBudget = Self.metadataFilesPerRepository
        var truncated = false
        guard let entries = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: []) else {
            return (sizes, metadata, true)
        }
        while let url = entries.nextObject() as? URL {
            try Task.checkCancellation()
            guard budget > 0 else { return (sizes, metadata, true) }
            budget -= 1
            guard let file = Self.info(url.path) else { continue }
            if entries.level >= Self.depthLimit, Self.isDirectory(file) {
                truncated = true
                entries.skipDescendants()
            }
            let name = url.lastPathComponent
            let kind = name.lowercased()
            let target: String
            if Self.isRegular(file) {
                target = url.path
                sizes.insert(file, insideRepository: true)
            } else if file.st_mode & S_IFMT == S_IFLNK,
                      let resolved = Self.physicalPath(url.path),
                      resolved.hasPrefix(directory.path + "/") || resolved.hasPrefix(cacheRoot + "/blobs/"),
                      let destination = Self.info(resolved), Self.isRegular(destination) {
                // Enumeration never descends into a symlink. The physical target
                // contributes to totals once, even across snapshots or repositories.
                target = resolved
                sizes.insert(destination)
            } else { continue }
            guard includeMetadata else { continue }
            metadata.observe(filename: kind)
            if entries.level <= 3, metadataBudget > 0, ["config.json", "model_index.json", "readme.md"].contains(kind) {
                metadataBudget -= 1
                if let bytes = Self.metadata(at: target, root: cacheRoot) { metadata.observe(bytes, filename: kind) }
            }
        }
        return (sizes, metadata, truncated)
    }

    private static func metadata(at path: String, root: String) -> Data? {
        // Use the physical path selected during sizing. Open every component
        // without following links so a replaced parent cannot redirect the read.
        guard path.hasPrefix(root + "/") else { return nil }
        var directory = open(root, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard directory >= 0 else { return nil }
        defer { close(directory) }
        let components = path.dropFirst(root.count + 1).split(separator: "/")
        for component in components.dropLast() {
            let child = openat(directory, String(component), O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            guard child >= 0 else { return nil }
            close(directory)
            directory = child
        }
        guard let name = components.last else { return nil }
        let file = openat(directory, String(name), O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard file >= 0 else { return nil }
        let handle = FileHandle(fileDescriptor: file, closeOnDealloc: true)
        var info = stat()
        guard fstat(file, &info) == 0, isRegular(info), info.st_size <= metadataLimit,
              let bytes = try? handle.read(upToCount: metadataLimit + 1), bytes.count <= metadataLimit else { return nil }
        return bytes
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

    private static func freeSpace(at url: URL) -> UInt64? {
        var directory = url
        while true {
            if let attributes = try? FileManager.default.attributesOfFileSystem(forPath: directory.path),
               let size = attributes[.systemFreeSize] as? NSNumber { return size.uint64Value }
            let parent = directory.deletingLastPathComponent()
            if parent.path == directory.path || parent.path.isEmpty { return nil }
            directory = parent
        }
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

    private struct Metadata {
        var type = "Unknown type"
        var formats = Set<String>()
        var format: String? { formats.isEmpty ? nil : formats.sorted().joined(separator: ", ") }
        var precision: String?
        var license: String?

        mutating func observe(filename: String) {
            if filename.hasSuffix(".gguf") {
                formats.insert("GGUF")
                if precision == nil, let range = filename.range(of: #"(?:^|[_.-])q[2-8](?=[_.-])"#, options: .regularExpression) {
                    precision = "\(filename[range].last ?? "?")-bit"
                }
            }
            if filename.hasSuffix(".safetensors") { formats.insert("Safetensors") }
        }

        mutating func observe(_ data: Data, filename: String) {
            if filename == "readme.md" {
                let lines = String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline)
                guard lines.first == "---" else { return }
                for line in lines.dropFirst().prefix(while: { $0 != "---" }) {
                    let fields = line.split(separator: ":", maxSplits: 1)
                    guard fields.count == 2, let value = clean(String(fields[1])) else { continue }
                    if fields[0] == "license" { license = value }
                    if fields[0] == "pipeline_tag" { classify(value) }
                }
                return
            }
            guard let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return }
            if let kind = json["model_type"] as? String { classify(kind) }
            if let names = json["architectures"] as? [String] {
                for name in names.prefix(8) { classify(name) }
            }
            if let name = json["_class_name"] as? String { classify(name) }
            if let quant = json["quantization_config"] as? [String: Any] {
                if quant["load_in_4bit"] as? Bool == true { precision = "4-bit" }
                else if quant["load_in_8bit"] as? Bool == true { precision = "8-bit" }
                else if let bits = quant["bits"] as? Int, (1...32).contains(bits) { precision = "\(bits)-bit" }
                else if let method = quant["quant_method"] as? String { precision = clean(method) ?? precision }
            }
            if precision == nil, let dtype = (json["dtype"] ?? json["torch_dtype"]) as? String {
                precision = clean(dtype)
            }
        }

        private mutating func classify(_ raw: String) {
            let value = raw.lowercased()
            if value.contains("diffusion") || value.contains("text-to-image") || value.contains("image-to-image") ||
                value.contains("flux") || value.contains("zimage") {
                type = "Image model"
            } else if type == "Unknown type" {
                if value.contains("causallm") || value.contains("text-generation") ||
                    ["llama", "mistral", "qwen2", "qwen3", "gemma", "gpt2"].contains(value) {
                    type = "Language model"
                } else if value.contains("whisper") || value.contains("audio") || value.contains("speech") {
                    type = "Audio model"
                } else if value.contains("feature-extraction") || value.contains("sentence-similarity") {
                    type = "Embedding model"
                }
            }
        }

        private func clean(_ raw: String) -> String? {
            let value = String(raw.prefix(80)).trimmingCharacters(in: .whitespacesAndNewlines.union(
                CharacterSet(charactersIn: "\"'")
            ))
            return value.isEmpty || value.rangeOfCharacter(from: .controlCharacters) != nil ? nil : value
        }
    }
}
