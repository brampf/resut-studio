import CryptoKit
import Darwin
import Foundation

public struct VerifiedImage: Sendable {
    private let directory: URL
    private let components: [String]
    public let artifact: Artifact

    public var url: URL {
        components.reduce(directory) { $0.appending(path: $1) }
    }

    init(directory: URL, path: String, artifact: Artifact) {
        self.directory = directory
        components = path.components(separatedBy: "/")
        self.artifact = artifact
    }

    public func verifiedBytes() throws -> Data {
        guard components.allSatisfy({ Wire.matches($0, #"\A[A-Za-z0-9_-](?:[A-Za-z0-9_.-]*[A-Za-z0-9_-])?\z"#) }),
              url.pathExtension.lowercased() == "png" else { throw EngineFailure.artifactIntegrity }

        var parent = open(directory.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard parent >= 0 else { throw EngineFailure.artifactIntegrity }
        defer { close(parent) }
        for component in components.dropLast() {
            let child = openat(parent, component, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            guard child >= 0 else { throw EngineFailure.artifactIntegrity }
            close(parent)
            parent = child
        }
        guard let name = components.last else { throw EngineFailure.artifactIntegrity }
        let descriptor = openat(parent, name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard descriptor >= 0 else { throw EngineFailure.artifactIntegrity }
        let file = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        var info = stat()
        guard fstat(descriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              let expected = Int(exactly: artifact.sizeBytes), info.st_size == expected,
              expected > 0, expected < Int.max else { throw EngineFailure.artifactIntegrity }
        let bytes = try file.read(upToCount: expected + 1) ?? Data()
        let digest = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
        guard bytes.count == expected, digest == artifact.sha256 else {
            throw EngineFailure.artifactIntegrity
        }
        return bytes
    }

    public func save(to destination: URL) throws {
        let parent = destination.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL
        let sessionRoot = directory.deletingLastPathComponent().standardizedFileURL.path
        guard parent.path != sessionRoot, !parent.path.hasPrefix(sessionRoot + "/") else {
            throw EngineFailure.input("Choose a save location outside Studio’s session directory.")
        }
        try verifiedBytes().write(to: destination, options: .atomic)
    }
}

public struct Session: Sendable {
    public let directory: URL

    public init(directory: URL, clearPrevious: Bool = false) throws {
        let manager = FileManager.default
        if clearPrevious, manager.fileExists(atPath: directory.path) {
            try manager.removeItem(at: directory)
        }
        try manager.createDirectory(at: directory, withIntermediateDirectories: true,
                                    attributes: [.posixPermissions: 0o700])
        self.directory = directory.resolvingSymlinksInPath()
    }

    func makeDirectory(prefix: String) throws -> URL {
        let url = directory.appending(path: "\(prefix)-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        return url
    }

    func retainRecentImages() throws {
        let manager = FileManager.default
        let directories = try manager.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: [.creationDateKey]
        ).filter { $0.lastPathComponent.hasPrefix("image-") }
        let dated = directories.map { url in
            (url, (try? url.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast)
        }
        for (url, _) in dated.sorted(by: { $0.1 > $1.1 }).dropFirst(3) {
            try manager.removeItem(at: url)
        }
    }
}
