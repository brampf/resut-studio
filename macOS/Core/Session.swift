import CryptoKit
import Darwin
import Foundation

public struct VerifiedImage: Sendable {
    public let url: URL
    public let artifact: Artifact

    func verifiedBytes() throws -> Data {
        let descriptor = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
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
