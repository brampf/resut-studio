import CryptoKit
import Darwin
import Foundation
import os

public struct VerifiedImage: Sendable {
    fileprivate let directory: URL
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

    public func suggestedFilename(for prompt: String) -> String {
        let safe = CharacterSet.letters.subtracting(.nonBaseCharacters).union(.decimalDigits)
        let words = prompt.precomposedStringWithCanonicalMapping.components(separatedBy: safe.inverted)
            .lazy.filter { !$0.isEmpty }.prefix(5)
        let prefix = String(words.joined(separator: "-").unicodeScalars.prefix(48))
            .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
        return "\(prefix.isEmpty ? "Resut" : prefix)-\(artifact.sha256.prefix(8)).png"
    }

    public func sharingFile(prompt: String) throws -> URL {
        let bytes = try verifiedBytes()
        let folder = directory.appending(path: "share", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let destination = folder.appending(path: suggestedFilename(for: prompt))
        try bytes.write(to: destination, options: .atomic)
        return destination
    }

    public func save(to destination: URL) throws {
        try save(to: destination, writing: Session.atomicWrite)
    }

    func save(to destination: URL, writing: (Data, URL) throws -> Void) throws {
        let parent = destination.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL
        let sessionRoot = directory.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL.path
        guard parent.path != sessionRoot, !parent.path.hasPrefix(sessionRoot + "/") else {
            throw EngineFailure.input("Choose a save location outside Studio’s session directory.")
        }
        try Session.write(verifiedBytes(), to: destination, operation: "save the PNG", writing: writing)
    }
}

public struct Session: Sendable {
    private let publication = OSAllocatedUnfairLock()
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
        do {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false,
                                                    attributes: [.posixPermissions: 0o700])
        } catch {
            throw Self.storageError(error, operation: prefix == "request" ? "prepare the generation request" : "stage the PNG")
        }
        return url
    }

    func publish(_ image: VerifiedImage, from staging: URL, path: String,
                 preserving displayed: VerifiedImage?) throws -> VerifiedImage {
        try publication.withLock {
            let manager = FileManager.default
            let previous = try manager.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.creationDateKey])
                .filter { $0.lastPathComponent.hasPrefix("image-") }
                .sorted {
                    let first = try $0.resourceValues(forKeys: [.creationDateKey]).creationDate ?? .distantPast
                    let second = try $1.resourceValues(forKeys: [.creationDateKey]).creationDate ?? .distantPast
                    return first > second
                }
            // Reserve a slot for the displayed image until the new preview opens.
            let keepDisplayed = displayed.map { previous.contains($0.directory) } == true
            let otherImages = previous.filter { $0 != displayed?.directory }
            for old in otherImages.dropFirst(keepDisplayed ? 1 : 2) { try manager.removeItem(at: old) }
            let target = directory.appending(path: "image-\(UUID().uuidString)", directoryHint: .isDirectory)
            do {
                try manager.moveItem(at: staging, to: target)
            } catch {
                throw Self.storageError(error, operation: "stage the PNG")
            }
            return VerifiedImage(directory: target, path: path, artifact: image.artifact)
        }
    }

    static func atomicWrite(_ bytes: Data, to url: URL) throws {
        try bytes.write(to: url, options: .atomic)
    }

    static func write(_ bytes: Data, to url: URL, operation: String,
                      writing: (Data, URL) throws -> Void = atomicWrite) throws {
        do {
            try writing(bytes, url)
        } catch {
            throw storageError(error, operation: operation)
        }
    }

    private static func storageError(_ error: any Error, operation: String) -> any Error {
        let underlying = error as NSError
        switch (underlying.domain, underlying.code) {
        case (NSCocoaErrorDomain, NSFileWriteOutOfSpaceError), (NSPOSIXErrorDomain, Int(ENOSPC)):
            return EngineFailure.storageFull(operation)
        default:
            if let cause = underlying.userInfo[NSUnderlyingErrorKey] as? NSError,
               case EngineFailure.storageFull = storageError(cause, operation: operation) {
                return EngineFailure.storageFull(operation)
            }
            return error
        }
    }
}
