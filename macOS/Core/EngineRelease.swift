import CryptoKit
import Darwin
import Foundation

enum ReleaseVerificationError: String, LocalizedError {
    case noTrustedPin = "No trusted Engine release pin configured."
    case invalidKey = "InvalidKey"
    case missingSignature = "MissingSignature"
    case invalidSignature = "InvalidSignature"
    case invalidManifest = "InvalidManifest"
    case wrongRepository = "WrongRepository"
    case wrongProduct = "WrongProduct"
    case unsupportedPlatform = "UnsupportedPlatform"
    case unsupportedOS = "UnsupportedOs"
    case incompatibleVersion = "IncompatibleVersion"
    case incompatibleCLI = "IncompatibleCli"
    case incompatibleIPC = "IncompatibleIpc"
    case incompatibleDiscovery = "IncompatibleDiscovery"
    case prereleaseDisabled = "PrereleaseDisabled"
    case stale = "Stale"
    case downgrade = "Downgrade"
    case replay = "Replay"
    case wrongVariant = "WrongVariant"
    case wrongFilename = "WrongFilename"
    case sizeMismatch = "SizeMismatch"
    case digestMismatch = "DigestMismatch"
    case unreadableArchive = "UnreadableArchive"
    case invalidPolicy = "InvalidPolicy"

    var errorDescription: String? { rawValue }
}

enum ReleasePurpose: String, Decodable {
    case release, fixture
}

enum ReleaseVariant: String, Codable {
    case minimal, standard, observable, research

    var collectors: Set<String> {
        switch self {
        case .minimal: []
        case .standard: ["telemetry"]
        case .observable: ["telemetry", "profiling"]
        case .research: ["telemetry", "profiling", "diagnostics"]
        }
    }

    var includesMCP: Bool { self == .observable || self == .research }
}

struct ReleaseVersion: Comparable {
    let text: String
    private let core: [Substring]
    private let prerelease: [Substring]

    init?(_ text: String) {
        let pattern = #"\A(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(-(0|[1-9][0-9]*|[0-9]*[A-Za-z-][0-9A-Za-z-]*)(\.(0|[1-9][0-9]*|[0-9]*[A-Za-z-][0-9A-Za-z-]*))*)?\z"#
        guard text.utf8.count <= 128, Wire.matches(text, pattern) else { return nil }
        let parts = text.split(separator: "-", maxSplits: 1)
        self.text = text
        core = parts[0].split(separator: ".")
        prerelease = parts.dropFirst().first?.split(separator: ".") ?? []
    }

    var isPrerelease: Bool { !prerelease.isEmpty }

    static func < (lhs: Self, rhs: Self) -> Bool {
        for (left, right) in zip(lhs.core, rhs.core) where left != right {
            return numericLess(left, right)
        }
        if lhs.isPrerelease != rhs.isPrerelease { return lhs.isPrerelease }
        for (left, right) in zip(lhs.prerelease, rhs.prerelease) where left != right {
            let leftNumeric = left.utf8.allSatisfy { (48...57).contains($0) }
            let rightNumeric = right.utf8.allSatisfy { (48...57).contains($0) }
            if leftNumeric != rightNumeric { return leftNumeric }
            return leftNumeric ? numericLess(left, right) : left < right
        }
        return lhs.prerelease.count < rhs.prerelease.count
    }

    private static func numericLess(_ lhs: Substring, _ rhs: Substring) -> Bool {
        lhs.utf8.count == rhs.utf8.count ? lhs < rhs : lhs.utf8.count < rhs.utf8.count
    }
}

struct ReleasePolicy: Codable {
    struct Revisions: Codable {
        let min: UInt32
        let max: UInt32

        func permits(_ revision: UInt32) -> Bool { min <= revision && revision <= max }
    }

    struct Checkpoint: Codable, Equatable {
        let version: String
        let sequence: UInt64
    }

    let variant: ReleaseVariant
    let versionMin: String
    let versionBefore: String
    let cli: Revisions
    let ipc: Revisions
    let discovery: Revisions
    let allowPrerelease: Bool
    let highWater: Checkpoint?

    static func studio(variant: ReleaseVariant, allowPrerelease: Bool = false,
                       highWater: Checkpoint?) -> Self {
        let revisionOne = Revisions(min: 1, max: 1)
        // The generation client rejects every 0.2.0 build, including prereleases.
        return Self(variant: variant, versionMin: "0.1.0", versionBefore: "0.2.0-0",
                    cli: revisionOne, ipc: revisionOne, discovery: revisionOne,
                    allowPrerelease: allowPrerelease, highWater: highWater)
    }
}

struct ReleaseHost {
    let architecture: String
    let os: String

    static var current: Self {
        let os = ProcessInfo.processInfo.operatingSystemVersion
        #if arch(arm64)
        let architecture = "arm64"
        #else
        let architecture = "unsupported"
        #endif
        return Self(architecture: architecture, os: "\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)")
    }
}

struct ReleasePin: Decodable, ContractDocument {
    static let schemaName = "release-key"
    static let exactIntegers = true

    let purpose: ReleasePurpose
    let keyId: String
    let publicKeyBase64: String
    let validFromUnix: UInt64
    let validUntilUnix: UInt64
    let firstSequence: UInt64
}

struct ReleaseManifest: Decodable, ContractDocument {
    static let schemaName = "release-manifest"
    static let exactIntegers = true
    static let repositoryID = "brampf/resut-engine"
    static let productID = "resut-engine"
    static let manifestName = "release-manifest.json"
    static let signatureName = "release-manifest.sig"

    struct Archive: Decodable {
        let filename: String
        let size: UInt64
        let sha256: String
        let cliBuild: BuildIdentity
        let daemonSha256: String
        let mcpSha256: String?

        static func filename(version: ReleaseVersion, variant: ReleaseVariant) -> String {
            "resut-engine-\(version.text)-macos-arm64-\(variant.rawValue).tar.gz"
        }
    }

    let purpose: ReleasePurpose
    let keyId: String
    let repository: String
    let product: String
    let version: String
    let tag: String
    let commit: String
    let platform: String
    let architecture: String
    let minimumOs: String
    let cliRevision: UInt32
    let ipcRevision: UInt32
    let discoveryRevision: UInt32
    let prerelease: Bool
    let sequence: UInt64
    let issuedUnix: UInt64
    let expiresUnix: UInt64
    let archives: [Archive]

    func isFresh(at now: Date) -> Bool {
        let maximumLifetime: UInt64 = 30 * 24 * 60 * 60
        let seconds = now.timeIntervalSince1970
        return issuedUnix < expiresUnix && expiresUnix - issuedUnix <= maximumLifetime
            && seconds >= Double(issuedUnix) && seconds < Double(expiresUnix)
    }
}

struct EngineReleaseVerifier {
    private static let maximumDocumentBytes = 64 * 1024
    private static let maximumSequence: UInt64 = 9_007_199_254_740_991

    // Add only reviewed G10 pins delivered through an authenticated Studio release.
    private static let releasePins: [Data] = []

    // Both published keys are denied by canonical public key bytes, regardless of key ID.
    private static let deniedReleaseKeys: Set<String> = [
        "/uU10uhrNKpcsNFycx08VzddVm6ZRSep/gKNWxV41nY=",
        "hp4iK3aah6M9sBswsc1zwwCi5Je6wr4bd1WMMOKRO8g="
    ]

    private let pins: [Data]
    private let purpose: ReleasePurpose

    static var release: Self { Self(pins: releasePins, purpose: .release) }

    private init(pins: [Data], purpose: ReleasePurpose) {
        self.pins = pins
        self.purpose = purpose
    }

    #if DEBUG
    static func testing(pins: [Data], production: Bool) -> Self {
        Self(pins: pins, purpose: production ? .release : .fixture)
    }
    #endif

    struct VerifiedMetadata {
        let manifest: ReleaseManifest
        let manifestBytes: Data
        let signature: Data
        let version: ReleaseVersion
        let archive: ReleaseManifest.Archive

        fileprivate init(manifest: ReleaseManifest, manifestBytes: Data, signature: Data,
                         version: ReleaseVersion, archive: ReleaseManifest.Archive) {
            self.manifest = manifest
            self.manifestBytes = manifestBytes
            self.signature = signature
            self.version = version
            self.archive = archive
        }

        var checkpoint: ReleasePolicy.Checkpoint {
            .init(version: version.text, sequence: manifest.sequence)
        }

        /// The installer must keep the staged file private through extraction.
        func verifyArchive(at url: URL) throws {
            guard url.isFileURL, url.lastPathComponent == archive.filename else {
                throw ReleaseVerificationError.wrongFilename
            }

            let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
            guard fd >= 0 else { throw ReleaseVerificationError.unreadableArchive }
            let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
            defer { try? file.close() }

            var info = stat()
            guard fstat(fd, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG else {
                throw ReleaseVerificationError.unreadableArchive
            }
            guard info.st_size == archive.size else { throw ReleaseVerificationError.sizeMismatch }

            var hash = SHA256()
            var remaining = archive.size
            while remaining > 0 {
                guard let chunk = try read(file, count: Int(min(remaining, 1024 * 1024))),
                      !chunk.isEmpty else { throw ReleaseVerificationError.sizeMismatch }
                hash.update(data: chunk)
                remaining -= UInt64(chunk.count)
            }
            guard try read(file, count: 1)?.isEmpty ?? true else {
                throw ReleaseVerificationError.sizeMismatch
            }
            guard hash.finalize().map({ String(format: "%02x", $0) }).joined() == archive.sha256 else {
                throw ReleaseVerificationError.digestMismatch
            }
        }

        private func read(_ file: FileHandle, count: Int) throws -> Data? {
            do {
                return try file.read(upToCount: count)
            } catch {
                throw ReleaseVerificationError.unreadableArchive
            }
        }
    }

    func verifyMetadata(_ bytes: Data, signature: Data?, policy: ReleasePolicy,
                        host: ReleaseHost = .current,
                        now: Date = Date(), expectedTag: String? = nil) throws -> VerifiedMetadata {
        guard !pins.isEmpty else { throw ReleaseVerificationError.noTrustedPin }
        guard bytes.count <= Self.maximumDocumentBytes else { throw ReleaseVerificationError.invalidManifest }
        guard let signature else { throw ReleaseVerificationError.missingSignature }
        guard signature.count == 64 else { throw ReleaseVerificationError.invalidSignature }

        // Try the compiled pin set before reading any field from the offered document.
        var keys: [String: ReleasePin] = [:]
        var verifiedIDs = Set<String>()
        for pinBytes in pins {
            let (pin, key) = try loadPin(pinBytes)
            guard keys.updateValue(pin, forKey: pin.keyId) == nil else {
                throw ReleaseVerificationError.invalidKey
            }
            if key.isValidSignature(signature, for: bytes) { verifiedIDs.insert(pin.keyId) }
        }
        guard !verifiedIDs.isEmpty else { throw ReleaseVerificationError.invalidSignature }

        guard String(data: bytes, encoding: .utf8) != nil,
              let manifest = try? Wire.decode(ReleaseManifest.self, from: bytes) else {
            throw ReleaseVerificationError.invalidManifest
        }
        guard verifiedIDs.contains(manifest.keyId), let pin = keys[manifest.keyId],
              manifest.purpose == purpose else { throw ReleaseVerificationError.invalidKey }

        let version = try validate(manifest, pin: pin, policy: policy, host: host,
                                   now: now, expectedTag: expectedTag)
        let archive = try selectArchive(in: manifest, version: version, variant: policy.variant)
        return VerifiedMetadata(manifest: manifest, manifestBytes: bytes, signature: signature,
                                version: version, archive: archive)
    }

    private func loadPin(_ bytes: Data) throws -> (ReleasePin, Curve25519.Signing.PublicKey) {
        guard bytes.count <= Self.maximumDocumentBytes,
              String(data: bytes, encoding: .utf8) != nil,
              let pin = try? Wire.decode(ReleasePin.self, from: bytes),
              pin.purpose == purpose, pin.validFromUnix < pin.validUntilUnix,
              let raw = Data(base64Encoded: pin.publicKeyBase64), raw.count == 32,
              raw.base64EncodedString() == pin.publicKeyBase64,
              purpose != .release || !Self.deniedReleaseKeys.contains(pin.publicKeyBase64),
              let key = try? Curve25519.Signing.PublicKey(rawRepresentation: raw) else {
            throw ReleaseVerificationError.invalidKey
        }
        return (pin, key)
    }

    private func validate(_ manifest: ReleaseManifest, pin: ReleasePin, policy: ReleasePolicy,
                          host: ReleaseHost, now: Date, expectedTag: String?) throws -> ReleaseVersion {
        guard manifest.repository == ReleaseManifest.repositoryID else { throw ReleaseVerificationError.wrongRepository }
        guard manifest.product == ReleaseManifest.productID else { throw ReleaseVerificationError.wrongProduct }
        guard manifest.platform == "macos", manifest.architecture == "arm64",
              manifest.architecture == host.architecture else { throw ReleaseVerificationError.unsupportedPlatform }
        // The schema permits SemVer build metadata in the OS field, which has no precedence.
        let minimumOSVersion = manifest.minimumOs.prefix { $0 != "+" }
        guard let minimumOS = ReleaseVersion(String(minimumOSVersion)),
              let actualOS = ReleaseVersion(host.os), actualOS >= minimumOS else {
            throw ReleaseVerificationError.unsupportedOS
        }
        guard let version = ReleaseVersion(manifest.version), manifest.tag == "v\(version.text)",
              manifest.prerelease == version.isPrerelease,
              expectedTag == nil || expectedTag == manifest.tag else { throw ReleaseVerificationError.invalidManifest }
        guard !version.isPrerelease || policy.allowPrerelease else { throw ReleaseVerificationError.prereleaseDisabled }
        guard let minVersion = ReleaseVersion(policy.versionMin), let beforeVersion = ReleaseVersion(policy.versionBefore),
              minVersion < beforeVersion, policy.cli.min > 0, policy.cli.min <= policy.cli.max,
              policy.ipc.min > 0, policy.ipc.min <= policy.ipc.max,
              policy.discovery.min > 0, policy.discovery.min <= policy.discovery.max else {
            throw ReleaseVerificationError.invalidPolicy
        }
        guard version >= minVersion, version < beforeVersion else { throw ReleaseVerificationError.incompatibleVersion }
        guard policy.cli.permits(manifest.cliRevision) else { throw ReleaseVerificationError.incompatibleCLI }
        guard policy.ipc.permits(manifest.ipcRevision) else { throw ReleaseVerificationError.incompatibleIPC }
        guard policy.discovery.permits(manifest.discoveryRevision) else { throw ReleaseVerificationError.incompatibleDiscovery }

        guard manifest.isFresh(at: now) else { throw ReleaseVerificationError.stale }
        guard manifest.issuedUnix >= pin.validFromUnix, manifest.expiresUnix <= pin.validUntilUnix,
              manifest.sequence >= pin.firstSequence else { throw ReleaseVerificationError.invalidKey }
        if let checkpoint = policy.highWater {
            guard let accepted = ReleaseVersion(checkpoint.version), checkpoint.sequence > 0,
                  checkpoint.sequence <= Self.maximumSequence else { throw ReleaseVerificationError.invalidPolicy }
            guard version >= accepted else { throw ReleaseVerificationError.downgrade }
            guard version > accepted, manifest.sequence > checkpoint.sequence else { throw ReleaseVerificationError.replay }
        }
        return version
    }

    private func selectArchive(in manifest: ReleaseManifest, version: ReleaseVersion,
                               variant: ReleaseVariant) throws -> ReleaseManifest.Archive {
        var entries: [ReleaseVariant: ReleaseManifest.Archive] = [:]
        for archive in manifest.archives {
            let cli = archive.cliBuild
            guard let entryVariant = ReleaseVariant(rawValue: cli.variant),
                  archive.filename == ReleaseManifest.Archive.filename(version: version, variant: entryVariant),
                  cli.engineVersion == manifest.version, cli.gitCommit == manifest.commit,
                  cli.target == "aarch64-apple-darwin",
                  cli.features.count == Set(cli.features).count,
                  Set(cli.features).subtracting(["mcp"]) == entryVariant.collectors,
                  !cli.features.contains("mcp") || entryVariant.includesMCP,
                  (archive.mcpSha256 != nil) == entryVariant.includesMCP,
                  entries.updateValue(archive, forKey: entryVariant) == nil else {
                throw ReleaseVerificationError.invalidManifest
            }
        }
        guard let archive = entries[variant] else { throw ReleaseVerificationError.wrongVariant }
        return archive
    }
}
