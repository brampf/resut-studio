import Foundation

enum Wire {
    static func decode<T: ContractDocument>(_ type: T.Type, from data: Data) throws -> T {
        guard data.first(where: { ![9, 10, 13, 32].contains($0) }) == 123 else {
            throw EngineFailure.protocolError("Expected an Engine JSON object.")
        }
        let document = try JSONDecoder().decode(ContractJSON.self, from: data)
        if T.schemaName == Capabilities.schemaName,
           let revision = document["discovery_revision"]?.number, revision != 1 {
            let version = document["engine"]?["engine_version"]?.text ?? "unknown"
            throw EngineFailure.incompatible(
                "Engine \(version) advertises discovery revision \(revision.formatted()). Studio requires revision 1."
            )
        }
        try ContractSchema.validate(document, as: T.schemaName)
        try ContractSchema.checkWireTokens(in: data, exactIntegers: T.exactIntegers)
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(type, from: data)
    }

    static func encode<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(value)
    }

    static func requireRevision(_ revision: Int) throws {
        guard revision == 1 else {
            throw EngineFailure.incompatible("Engine document revision \(revision). Studio supports revision 1.")
        }
    }

    static func matches(_ value: String, _ pattern: String) -> Bool {
        value.range(of: pattern, options: .regularExpression) != nil
    }
}

public struct BuildIdentity: Codable, Equatable, Sendable {
    public let engineVersion: String
    public let gitCommit: String
    public let dirty: Bool
    public let target: String
    public let toolchain: String
    public let cargoLockSha256: String
    public let profile: String
    public let variant: String
    public let features: [String]
    public let compilerFlags: [String]
    public let binarySha256: String?

    public var displayName: String {
        "\(engineVersion) · \(variant.capitalized) · \(gitCommit.prefix(8))" + (dirty ? " · Dirty build" : "")
    }

    func matchesBuild(_ other: Self) -> Bool {
        // The CLI and daemon are separate executables with their own digests.
        engineVersion == other.engineVersion && gitCommit == other.gitCommit && dirty == other.dirty &&
        target == other.target && toolchain == other.toolchain && cargoLockSha256 == other.cargoLockSha256 &&
        profile == other.profile && variant == other.variant &&
        Set(features) == Set(other.features) && compilerFlags == other.compilerFlags
    }

    private static let semver = #"\A(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(?:-((?:0|[1-9][0-9]*|[0-9]*[A-Za-z-][0-9A-Za-z-]*)(?:\.(?:0|[1-9][0-9]*|[0-9]*[A-Za-z-][0-9A-Za-z-]*))*))?(?:\+[0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*)?\z"#

    public func checkCompatibility() throws {
        let base = engineVersion.split(separator: "+", maxSplits: 1)[0].split(separator: "-", maxSplits: 1)
        let version = base[0].split(separator: ".")
        guard Wire.matches(engineVersion, Self.semver), version.count == 3,
              version[0] == "0", ["3", "4", "5", "6", "7"].contains(version[1]), version[2] != "0" || base.count == 1 else {
            throw EngineFailure.incompatible("Found Engine \(engineVersion). Studio works with Engine 0.3.x, 0.4.x, 0.5.x, 0.6.x, or 0.7.x. Choose a supported resut build.")
        }
    }
}

public struct Capabilities: Codable, Sendable {
    public struct Interfaces: Codable, Sendable {
        public let cli: [Int]
        public let ipc: [Int]
        public let evidenceBundle: [Int]
        public let mcpTools: [Int]
    }

    public struct Limits: Codable, Sendable {
        public let requestBytes: Int
        public let responseBytes: Int
        public let eventBytes: Int
        public let queueTimeoutMs: UInt64
        public let jobTimeoutMs: UInt64
    }

    public let discoveryRevision: Int
    public let engine: BuildIdentity
    public let interfaces: Interfaces
    public let models: [ModelCapability]
    public let limits: Limits

    func checkCompatibility() throws {
        try engine.checkCompatibility()
        guard discoveryRevision == 1, interfaces.cli.contains(1) else {
            throw EngineFailure.incompatible(
                "Engine \(engine.engineVersion) advertises discovery \(discoveryRevision) and CLI \(interfaces.cli). Studio requires revision 1 for both."
            )
        }
    }
}

extension Capabilities {
    public init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        discoveryRevision = try fields.decode(Int.self, forKey: .discoveryRevision)
        engine = try fields.decode(BuildIdentity.self, forKey: .engine)
        interfaces = try fields.decode(Interfaces.self, forKey: .interfaces)
        limits = try fields.decode(Limits.self, forKey: .limits)
        var rows = try fields.decode([ModelCapability].self, forKey: .models)
        // Before 0.7.1 an absent model's zero meant the Engine had no estimate.
        let version = engine.engineVersion
        if version.compare("0.7.1", options: .numeric) == .orderedAscending || version.hasPrefix("0.7.1-") {
            for i in rows.indices where rows[i].state == "absent" && rows[i].admissibleMaxSquare == 0 {
                rows[i].admissibleMaxSquare = nil
            }
        }
        models = rows
    }
}

public struct ModelCapability: Codable, Identifiable, Sendable {
    public struct Dimension: Codable, Sendable {
        public let min: Int
        public let max: Int
        public let multipleOf: Int

        public func contains(_ value: Int) -> Bool {
            multipleOf > 0 && value > 0 && value >= min && value <= max && value.isMultiple(of: multipleOf)
        }
    }

    public struct Steps: Codable, Sendable {
        public let min: Int
        public let max: Int
    }

    public struct Guidance: Codable, Sendable {
        public let min: Double
        public let max: Double
    }

    public let model: String
    public let revision: String
    public let state: String
    public let license: String?
    public let tasks: [String]
    public let profiles: [String]
    public let precision: [String]
    public let schedulers: [String]
    public let optimizations: [String]
    public let width: Dimension
    public let height: Dimension
    public let maxImageArea: Int?
    public let maxPromptTokens: Int?
    public let steps: Steps?
    public let guidance: Guidance?
    public fileprivate(set) var admissibleMaxSquare: Int?
    public let storeBytes: UInt64?
    public let cacheBytes: UInt64?
    public let originalBytes: UInt64?
    public let partialBytes: UInt64?
    public let installedPrecisions: [InstalledPrecision]?

    public var id: String { "\(model)@\(revision)" }
    public var name: String { CatalogModel.displayName(of: model) }
    public var catalog: CatalogModel { CatalogModel(model: model, revision: revision) }
    public var highlights: String { catalog.highlights }
    public var fixedSteps: Int? { steps.flatMap { $0.min == $0.max ? $0.min : nil } }
    public var isQwen: Bool { catalog.information?.isQwen == true }

    public static func whileStopped(_ model: StoreModel) -> Self {
        whileStopped(model, estimate: nil)
    }

    public static func whileStopped(_ model: StoreModel, estimate: Int?) -> Self {
        let rows = model.installedPrecisions ?? []
        // Only the validated Qwen pins have a known 32-pixel grid before discovery.
        let steps = model.catalog.information?.qwenSteps
        let qwen = steps != nil
        let dimension = Dimension(min: 256, max: qwen ? 2560 : 1024, multipleOf: qwen ? 32 : 16)
        return Self(model: model.model, revision: model.revision, state: model.state, license: model.license, tasks: ["text_to_image"],
                    profiles: rows.map(\.profile), precision: rows.map(\.precision), schedulers: [], optimizations: [],
                    width: dimension, height: dimension, maxImageArea: qwen ? 4_194_304 : nil,
                    maxPromptTokens: qwen ? ModelInformation.qwenRenderedTokenLimit : nil,
                    steps: steps.map { Steps(min: $0, max: $0) }, guidance: nil,
                    admissibleMaxSquare: estimate, storeBytes: model.storeBytes, cacheBytes: model.cacheBytes,
                    originalBytes: model.originalBytes, partialBytes: model.partialBytes, installedPrecisions: rows)
    }

    public var inventoryRow: StoreModel {
        StoreModel(model: model, revision: revision, state: state, storeBytes: storeBytes ?? 0,
                   cacheBytes: cacheBytes, installedPrecisions: installedPrecisions,
                   originalBytes: originalBytes, partialBytes: partialBytes, license: license)
    }

    public var canGenerate: Bool {
        tasks.contains("text_to_image") && bf16 != nil
    }

    public var bf16: InstalledPrecision? {
        if installedPrecisions != nil { return inventoryRow.bf16 }
        // Only legacy capabilities used the primary arrays without precision rows.
        guard cacheBytes == nil, storeBytes == nil, precision.first == "bf16",
              let profile = profiles.first else { return nil }
        let version = InstalledPrecision(source: nil, precision: "bf16", profile: profile, state: state,
                                         storeBytes: 0, admissibleMaxSquare: admissibleMaxSquare)
        return version.usable ? version : nil
    }

    public var dimensionHint: String {
        if width.min == height.min, width.max == height.max, width.multipleOf == height.multipleOf {
            return "Use multiples of \(width.multipleOf) from \(width.min) to \(width.max) pixels on each side."
        }
        return "Width \(width.min)–\(width.max) in multiples of \(width.multipleOf), height \(height.min)–\(height.max) in multiples of \(height.multipleOf)."
    }

    public func allowsSize(width: Int, height: Int) -> Bool {
        self.width.contains(width) && self.height.contains(height) && !exceedsImageArea(width: width, height: height)
    }

    func validateSize(width: Int, height: Int) throws {
        if exceedsImageArea(width: width, height: height), let message = imageAreaLimitMessage {
            throw EngineFailure.input(message)
        }
        guard self.width.contains(width), self.height.contains(height) else {
            throw EngineFailure.input(dimensionHint)
        }
    }

    public func exceedsImageArea(width: Int, height: Int) -> Bool {
        guard let maxImageArea, width > 0, height > 0 else { return false }
        return width > maxImageArea / height
    }

    public var imageAreaLimitMessage: String? {
        maxImageArea.map { "This model can create at most \($0.formatted()) pixels per image. Choose a smaller size." }
    }

    public func exceedsAdmissibleSquare(width: Int, height: Int) -> Bool {
        guard let side = admissibleMaxSquare, width > 0, height > 0 else { return false }
        return Double(width) * Double(height) > Double(side) * Double(side)
    }
}

extension ModelCapability {
    public init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        model = try fields.decode(String.self, forKey: .model)
        revision = try fields.decode(String.self, forKey: .revision)
        state = try fields.decode(String.self, forKey: .state)
        license = try fields.decodeIfPresent(String.self, forKey: .license)
        tasks = try fields.decode([String].self, forKey: .tasks)
        profiles = try fields.decode([String].self, forKey: .profiles)
        precision = try fields.decode([String].self, forKey: .precision)
        schedulers = try fields.decode([String].self, forKey: .schedulers)
        optimizations = try fields.decode([String].self, forKey: .optimizations)
        width = try fields.decode(Dimension.self, forKey: .width)
        height = try fields.decode(Dimension.self, forKey: .height)
        maxImageArea = try fields.decodeIfPresent(Int.self, forKey: .maxImageArea)
        maxPromptTokens = try fields.decodeIfPresent(Int.self, forKey: .maxPromptTokens)
        if let maxPromptTokens, maxPromptTokens <= 0 {
            throw DecodingError.dataCorruptedError(forKey: .maxPromptTokens, in: fields,
                                                  debugDescription: "The prompt token limit must be positive.")
        }
        if let maxImageArea, maxImageArea <= 0 {
            throw DecodingError.dataCorruptedError(forKey: .maxImageArea, in: fields,
                                                  debugDescription: "The image area limit must be positive.")
        }
        steps = try fields.decodeIfPresent(Steps.self, forKey: .steps)
        guidance = try fields.decodeIfPresent(Guidance.self, forKey: .guidance)
        admissibleMaxSquare = try fields.decodeIfPresent(Int.self, forKey: .admissibleMaxSquare)
        storeBytes = try fields.decodeIfPresent(UInt64.self, forKey: .storeBytes)
        cacheBytes = try fields.decodeIfPresent(UInt64.self, forKey: .cacheBytes)
        originalBytes = try fields.decodeIfPresent(UInt64.self, forKey: .originalBytes)
        partialBytes = try fields.decodeIfPresent(UInt64.self, forKey: .partialBytes)
        installedPrecisions = try fields.decodeIfPresent([InstalledPrecision].self, forKey: .installedPrecisions)
    }
}

public enum JobState: String, Codable, Sendable {
    case queued, running, cancelling, succeeded, failed, cancelled, interrupted

    public var isTerminal: Bool {
        switch self {
        case .queued, .running, .cancelling: false
        case .succeeded, .failed, .cancelled, .interrupted: true
        }
    }
}

public struct DaemonStatus: Codable, Sendable {
    public enum State: String, Codable, Sendable {
        case stopped, starting, ready, draining, stopping
    }

    public struct MeasurementLease: Codable, Sendable {
        public let holder: String
        public let acquiredUnixMs: UInt64
        public let expiresUnixMs: UInt64
    }

    public let state: State
    public let engine: BuildIdentity
    public let activeJob: String?
    public let waitingJobs: Int
    public let maintenanceLocked: Bool
    public let measurementLease: MeasurementLease?

    public var hasWork: Bool { activeJob != nil || waitingJobs > 0 }

    public func isDifferentBuild(from selected: BuildIdentity) -> Bool {
        state != .stopped && !engine.matchesBuild(selected)
    }
}

public struct GenerationRequest: Codable, Sendable {
    public struct Parameters: Codable, Sendable {
        public let steps: Int?
        public let guidance: Double?
        public let precision: String?
        public var scheduler: String? = nil
        public var optimizations: [String: Bool]? = nil
    }

    public let requestRevision: Int
    public let task: String
    public let model: String
    public let revision: String
    public let prompt: String
    public let width: Int
    public let height: Int
    public let seed: String
    public let profile: String
    public let parameters: Parameters
    public var outputDirectory: String? = nil

    public init(model: ModelCapability, prompt: String, width: Int, height: Int,
                seed: String, steps: Int? = nil, guidance: Double? = nil) throws {
        guard model.canGenerate, let conversion = model.bf16 else {
            throw EngineFailure.input("Choose an available text-to-image model.")
        }
        guard !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              prompt.unicodeScalars.count <= 65_536, !prompt.utf8.contains(0) else {
            throw EngineFailure.input("Enter a prompt of up to 65,536 characters without null characters.")
        }
        try model.validateSize(width: width, height: height)
        guard Self.isValidSeed(seed) else {
            throw EngineFailure.input("Enter a seed with 16 hexadecimal digits.")
        }
        if let steps {
            guard let limit = model.steps, steps >= limit.min, steps <= limit.max else {
                throw EngineFailure.input("Choose a step count within the model’s advertised range.")
            }
        }
        if let guidance {
            guard let limit = model.guidance, guidance >= limit.min, guidance <= limit.max else {
                throw EngineFailure.input("Choose guidance within the model’s advertised range.")
            }
        }
        requestRevision = 1
        task = "text_to_image"
        self.model = model.model
        revision = model.revision
        self.prompt = prompt
        self.width = width
        self.height = height
        self.seed = seed
        profile = conversion.profile
        parameters = Parameters(steps: steps ?? model.fixedSteps, guidance: guidance, precision: conversion.precision)
    }

    public static func isValidSeed(_ seed: String) -> Bool {
        Wire.matches(seed, #"\A[0-9a-f]{16}\z"#)
    }

    public static func randomSeed() -> String {
        String(format: "%016llx", UInt64.random(in: .min ... .max))
    }
}

public struct StructuredError: Codable, Error, Sendable {
    public enum Code: String, Codable, CaseIterable, Sendable {
        case invalidInput = "invalid_input"
        case unsafePath = "unsafe_path"
        case unsupportedField = "unsupported_field"
        case unsupportedCapability = "unsupported_capability"
        case incompatibleVersion = "incompatible_version"
        case unavailable
        case notFound = "not_found"
        case permissionDenied = "permission_denied"
        case executionFailed = "execution_failed"
        case integrityFailed = "integrity_failed"
        case deadlineExceeded = "deadline_exceeded"
        case cancelled, interrupted
        case queueFull = "queue_full"
        case resourceRefused = "resource_refused"
        case sizeLimitExceeded = "size_limit_exceeded"
    }

    public struct Context: Codable, Sendable {
        public let field: String?
        public let jobId: String?
        public let model: String?
        public let resource: String?
        public let limit: UInt64?
        public let supportedRevisions: [Int]?
        public let retryAfterMs: UInt64?
        public let supportedModels: [CatalogModel]?
    }

    public let errorRevision: Int
    public let code: Code
    public let message: String
    public let retryable: Bool
    public let context: Context

    public var generationNotice: String? {
        if context.field?.hasSuffix("/prompt") == true || context.resource == "prompt_tokens" {
            return "Check the prompt. \(message)"
        }
        if let field = context.field, ["/width", "/height", "/size"].contains(where: field.hasSuffix) {
            return "Choose another image size. \(message)"
        }
        switch code {
        case .invalidInput, .unsupportedCapability, .unsupportedField, .sizeLimitExceeded: return message
        default: return nil
        }
    }

    public var cacheNotice: String {
        switch code {
        case .integrityFailed:
            guard let file = context.field, !message.contains(file) else { return message }
            return "\(file) — \(message)"
        case .permissionDenied, .unsafePath, .executionFailed:
            return "The Engine couldn’t read the cached model. Check access to the cache. \(message)"
        default: return message
        }
    }
}

public struct Artifact: Codable, Equatable, Sendable {
    public struct Image: Codable, Equatable, Sendable {
        public let width: Int
        public let height: Int
    }

    public let id: String
    public let mediaType: String
    public let sizeBytes: UInt64
    public let sha256: String
    public let image: Image?
}

public struct EffectiveSettings: Codable, Sendable {
    public struct ComponentPrecision: Codable, Sendable {
        public let component: String
        public let weights: String
        public let arithmetic: String
        public let accumulator: String?
    }

    public let model: String
    public let revision: String
    public let width: Int
    public let height: Int
    public let seed: String
    public let profile: String
    public let steps: Int
    public let guidance: Double
    public let scheduler: String
    public let hardwarePath: String
    public let precision: [ComponentPrecision]
    public let optimizations: [String: Bool]
}

public struct JobMeasurement: Codable, Sendable {
    public struct Observation: Codable, Sendable {
        public enum Availability: String, Codable, Sendable { case measured, estimated, unavailable }

        public let availability: Availability
        public let value: Double?
        public let reason: String?
    }

    public let metric: String
    public let stage: String?
    public let unit: String
    public let source: String
    public let observation: Observation
}

public struct GenerationResult: Codable, Sendable {
    public struct Outcome: Codable, Sendable {
        public let state: JobState
        public let outputs: [Artifact]?
        public let effectiveSettings: EffectiveSettings?
        public let warnings: [String]?
        public let measurements: [JobMeasurement]?
        public let error: StructuredError?

        public var reportableError: StructuredError? { state == .cancelled ? nil : error }

        func validate() throws {
            switch state {
            case .succeeded:
                guard outputs != nil, effectiveSettings != nil, warnings != nil, error == nil else {
                    throw EngineFailure.protocolError("Incomplete success result.")
                }
            case .failed, .cancelled, .interrupted:
                guard let error else { throw EngineFailure.protocolError("Missing terminal job error.") }
                try Wire.requireRevision(error.errorRevision)
                let validFailureCodes: Set<StructuredError.Code> = [
                    .executionFailed, .integrityFailed, .deadlineExceeded, .resourceRefused, .unavailable
                ]
                guard (state == .failed && validFailureCodes.contains(error.code)) ||
                      (state == .cancelled && error.code == .cancelled) ||
                      (state == .interrupted && error.code == .interrupted) else {
                    throw EngineFailure.protocolError("Job state and terminal error disagree.")
                }
            default:
                throw EngineFailure.protocolError("Expected a terminal job state.")
            }
        }
    }

    public let resultRevision: Int
    public let engine: BuildIdentity
    public let jobId: String
    public let outcome: Outcome
    public let exitCode: Int?
}

public struct JobEvent: Codable, Sendable {
    public struct Event: Codable, Sendable {
        public enum Kind: String, Codable, Sendable { case queued, transition, progress, result }
        public let type: Kind
        public let transition: Transition?
        public let stage: String?
        public let progress: Progress?
        public let result: GenerationResult?
    }

    public struct Transition: Codable, Sendable {
        public let from: JobState
        public let to: JobState
    }

    public struct Progress: Codable, Sendable {
        public enum Kind: String, Codable, Sendable { case indeterminate, steps }
        public let kind: Kind
        public let completed: Int?
        public let total: Int?
    }

    public let eventRevision: Int
    public let jobId: String
    public let sequence: UInt64
    public let timestampUnixMs: UInt64
    public let event: Event
}

public struct JobSnapshot: Codable, Sendable {
    public let jobId: String
    public let engine: BuildIdentity
    public let state: JobState
    public let request: GenerationRequest
    public let effectiveSettings: EffectiveSettings?
    public let outcome: GenerationResult.Outcome?

    public var result: GenerationResult? {
        outcome.map { GenerationResult(resultRevision: 1, engine: engine, jobId: jobId, outcome: $0, exitCode: nil) }
    }
}

struct JobSubmission: Codable {
    let jobId: String
    let acceptedAtUnixMs: UInt64
}

struct IPCResponse: Codable, Sendable {
    struct Reply: Codable, Sendable {
        enum Kind: String, Codable {
            case artifact, job, accepted, error, models, model
            case artifactExport = "artifact_export"
        }
        let kind: Kind
        let artifact: Artifact?
        let path: String?
        let job: JobSnapshot?
        let submission: JobSubmission?
        let error: StructuredError?
        let models: [StoreModel]?
        let model: StoreModel?
    }

    let ipcRevision: Int
    let reply: Reply
}
