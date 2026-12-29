import Foundation
import os

public enum ModelInventoryCheck: Equatable, Sendable {
    case idle, pending, checking, failed

    public static let revealDelay = Duration.milliseconds(500)

    public var isRunning: Bool { self == .pending || self == .checking }

    public mutating func begin() { self = .pending }

    public mutating func reveal() {
        if self == .pending { self = .checking }
    }

    public mutating func finish(succeeded: Bool) {
        if isRunning { self = succeeded ? .idle : .failed }
    }

    public func initialStatus(hasInventory: Bool) -> Self {
        hasInventory ? .idle : self
    }
}

public struct CatalogModel: Codable, Identifiable, Equatable, Sendable {
    public let model: String
    public let revision: String
    public var id: String { "\(model)@\(revision)" }
    public var name: String { Self.displayName(of: model) }

    public static func displayName(of repository: String) -> String {
        switch repository.lowercased() {
        case "black-forest-labs/flux.2-klein-4b": "FLUX.2 klein"
        case flux3: "FLUX 3 Image Klein"
        case qwenTurbo.lowercased(): "Qwen-Image-2.1 Turbo"
        case qwen.lowercased(): "Qwen-Image-2.1"
        case "tongyi-mai/z-image-turbo": "Z-Image Turbo"
        default: repository
        }
    }

    public static let flux3 = "black-forest-labs/flux-3-image-klein"
    public static let qwen = "Qwen/Qwen-Image-2.1"
    public static let qwenTurbo = "Qwen/Qwen-Image-2.1-Turbo"
    public var requiresLocalSnapshot: Bool { isFlux3 || isQwenRepository }
    public var isFlux3: Bool { model.lowercased() == Self.flux3 }
    public var isQwenRepository: Bool { Self.isQwenRepository(model) }

    public static func isQwenRepository(_ repository: String) -> Bool {
        repository.caseInsensitiveCompare(qwen) == .orderedSame ||
            repository.caseInsensitiveCompare(qwenTurbo) == .orderedSame
    }

    /// Honor the recommendation without changing the order of other Engine rows.
    public static func qwenTurboFirst<Row>(_ rows: [Row], by model: KeyPath<Row, String>) -> [Row] {
        guard let base = rows.firstIndex(where: { $0[keyPath: model] == qwen }),
              let turbo = rows.firstIndex(where: { $0[keyPath: model] == qwenTurbo }),
              base < turbo else { return rows }
        var ordered = rows
        ordered.swapAt(base, turbo)
        return ordered
    }

    public var information: ModelInformation? { ModelInformation(rawValue: id) }

    public var highlights: String {
        information?.highlights ?? "Image model from \(model.split(separator: "/").first.map(String.init) ?? model)."
    }

    public func promptLimit(reportedTokens: Int?, locale: Locale = .autoupdatingCurrent) -> String? {
        let format = IntegerFormatStyle<Int>.number.locale(locale)
        if information?.isQwen == true {
            // The Engine advertises the complete rendering, including 14 system tokens.
            let retained = max(0, (reportedTokens ?? ModelInformation.qwenRenderedTokenLimit) - 14)
            return "\(retained.formatted(format)) tokens"
        }
        if let tokens = reportedTokens ?? (information == .flux3 ? 8_192 : nil) {
            let estimate = information == .flux3 && tokens == 8_192 ? ", roughly \(6_000.formatted(format)) words" : ""
            return "\(tokens.formatted(format)) tokens\(estimate)"
        }
        guard information == .klein || information == .zImage else { return nil }
        return "\(16_384.formatted(format)) characters"
    }

    public var modelPage: URL? { URL(string: "https://huggingface.co/\(model)") }

    public var flux3DownloadCommand: String? {
        guard isFlux3, Wire.matches(revision, #"\A[0-9a-f]{40}\z"#) else { return nil }
        return "hf download \(Self.flux3) --revision \(revision) --exclude \"variants/*\""
    }

    public var localDownloadCommand: String? {
        guard let information, information.isQwen else { return flux3DownloadCommand }
        let exclude = information == .qwenTurbo ? " --exclude 'assets/*'" : ""
        return "hf download \(model) --revision \(revision)\(exclude)"
    }

    // Full snapshots from Engine E5 and the pinned Qwen inspection.
    // Managed downloads use the plan for the actual transfer.
    public var snapshotBytes: UInt64? {
        switch information {
        case .klein: 15_980_131_745
        case .zImage: 32_848_305_533
        case .qwen: 33_131_616_761
        case .qwenTurbo: 32_451_624_677
        default: nil
        }
    }
}

/// Observations and terms apply to these exact releases. See S14, S15 and S17
/// for the matched sizes, timing boundaries and publisher records.
public enum ModelInformation: String, Sendable {
    case klein = "black-forest-labs/FLUX.2-klein-4B@e7b7dc27f91deacad38e78976d1f2b499d76a294"
    case zImage = "Tongyi-MAI/Z-Image-Turbo@f332072aa78be7aecdf3ee76d5c247082da564a6"
    case flux3 = "black-forest-labs/flux-3-image-klein@3b767ff9b5261d71645e2ec49d87d298d955238d"
    case qwen = "Qwen/Qwen-Image-2.1@d26bb61231c349cf6b7896fa83353113880e1ba3"
    case qwenTurbo = "Qwen/Qwen-Image-2.1-Turbo@fc13ba1986fcb905854dc8de2f52eee395f49b5b"

    public var isQwen: Bool { qwenSteps != nil }
    public var qwenSteps: Int? {
        switch self {
        case .qwenTurbo: 8
        case .qwen: 40
        default: nil
        }
    }

    static let qwenRenderedTokenLimit = 8_205

    public struct Timing: Hashable, Sendable {
        let width: Int
        let height: Int
        let seconds: Int
        var earlierLoader = false

        public var size: String { "\(width) × \(height)" }

        public func time(locale: Locale = .autoupdatingCurrent) -> String {
            let duration = studioDuration(.seconds(seconds), locale: locale)
            return earlierLoader ? "up to \(duration)" : duration
        }

        fileprivate func measurement(locale: Locale) -> String {
            "\(size) in \(time(locale: locale))"
        }
    }

    // Reference observations only. Add larger measured sizes here.
    static let qwenTimings: [Timing] = [
        Timing(width: 256, height: 256, seconds: 16),
        Timing(width: 1280, height: 736, seconds: 160),
        Timing(width: 1024, height: 1024, seconds: 172),
        Timing(width: 1536, height: 1024, seconds: 262),
        Timing(width: 1920, height: 1088, seconds: 359),
        Timing(width: 1440, height: 2560, seconds: 721),
        Timing(width: 2560, height: 1440, seconds: 723),
        Timing(width: 2048, height: 2048, seconds: 853)
    ]

    static let qwenTurboTimings: [Timing] = [
        Timing(width: 640, height: 640, seconds: 14),
        Timing(width: 1280, height: 736, seconds: 37, earlierLoader: true),
        Timing(width: 1024, height: 1024, seconds: 37),
        Timing(width: 1536, height: 1024, seconds: 61, earlierLoader: true),
        Timing(width: 1920, height: 1088, seconds: 80, earlierLoader: true),
        Timing(width: 2560, height: 1440, seconds: 154, earlierLoader: true),
        Timing(width: 2048, height: 2048, seconds: 174)
    ]

    private var qwenMeasurements: [Timing] {
        switch self {
        case .qwen: Self.qwenTimings
        case .qwenTurbo: Self.qwenTurboTimings
        default: []
        }
    }

    public var representativeTimings: [Timing] {
        // The small, medium and largest measured squares.
        qwenMeasurements.filter { $0.width == $0.height }
    }

    public var highlights: String {
        switch self {
        case .qwen: "Slow (\(40.formatted()) steps). Choose Turbo for everyday use."
        case .qwenTurbo: "Recommended Qwen model (\(8.formatted()) steps). Good at lettering, portraits and hands."
        case .klein: "Scenes held together across the frame at QHD in our tests."
        case .zImage: "Fine detail can break down near the edges at QHD."
        case .flux3: "Try it for lettering and detailed scenes. Describe the whole scene."
        }
    }

    public func speedAccessibilityText(locale: Locale = .autoupdatingCurrent) -> String {
        let examples = representativeTimings
        let lines = examples.map { $0.measurement(locale: locale) }
        return (["Speed in tests"] + lines + [speed(locale: locale, excluding: examples)]).joined(separator: "\n")
    }

    public func speed(locale: Locale = .autoupdatingCurrent) -> String {
        speed(locale: locale, excluding: [])
    }

    private func speed(locale: Locale, excluding shown: [Timing]) -> String {
        switch self {
        case .qwen, .qwenTurbo:
            let times = qwenMeasurements.filter { !shown.contains($0) }.map { $0.measurement(locale: locale) }
            return (["Measured on a reference Mac. Times vary by Mac and prompt."] + times).joined(separator: "\n")
        case .klein:
            return "Faster than Z-Image Turbo and FLUX 3"
        case .zImage, .flux3:
            let factor = self == .zImage ? 3 : 10
            return "About \(factor.formatted(.number.locale(locale))) times as long as FLUX.2 klein"
        }
    }

    public var imageUse: String {
        switch self {
        case .qwen, .qwenTurbo: "Research and evaluation use only."
        case .klein, .zImage: "Commercial use allowed."
        case .flux3: "Mostly non-commercial. Commercial images require annual revenue under US$\(5.formatted()) million."
        }
    }

    public var licenseTitle: String {
        switch self {
        case .qwen, .qwenTurbo: "Read the Qwen Research License Agreement"
        case .flux3: "Read the FLUX Kommunity License"
        case .klein, .zImage: "Apache 2.0"
        }
    }

    public var licenseURL: URL {
        switch self {
        case .zImage:
            // The pinned card declares Apache 2.0 but contains no separate license file.
            URL(string: "https://www.apache.org/licenses/LICENSE-2.0")!
        case .qwen, .qwenTurbo:
            URL(string: "https://huggingface.co/" + rawValue.replacingOccurrences(of: "@", with: "/blob/") + "/LICENSE")!
        case .klein, .flux3:
            URL(string: "https://huggingface.co/" + rawValue.replacingOccurrences(of: "@", with: "/blob/") + "/LICENSE.md")!
        }
    }
}

public struct InstalledPrecision: Codable, Identifiable, Sendable {
    public enum Source: String, Codable, Sendable {
        case store = "engine_store"
        case cache = "hugging_face_cache"
    }

    public let source: Source?
    public let precision: String
    public let profile: String
    public let state: String
    public let storeBytes: UInt64
    public let admissibleMaxSquare: Int?
    public var id: String { precision }
    public var usable: Bool { ["available", "resident", "loading", "unloading"].contains(state) }

    public static func label(_ raw: String) -> String {
        switch raw {
        case "bf16": "BF16"
        case "u8": "8-bit"
        case "u4": "4-bit"
        default: raw
        }
    }
}

public struct StoreModel: Codable, Identifiable, Sendable {
    public let model: String
    public let revision: String
    public let state: String
    public let storeBytes: UInt64
    public let cacheBytes: UInt64?
    public let installedPrecisions: [InstalledPrecision]?
    public let originalBytes: UInt64?
    public let partialBytes: UInt64?
    public let license: String?

    public var catalog: CatalogModel { CatalogModel(model: model, revision: revision) }
    public var id: String { catalog.id }
    public var totalBytes: UInt64 { storeBytes + min(partialBytes ?? 0, UInt64.max - storeBytes) }
    public var ready: Bool { bf16 != nil }
    public var bf16: InstalledPrecision? {
        installedPrecisions?.first { $0.precision == "bf16" && $0.usable }
    }
    public var privateVersions: [InstalledPrecision] {
        (installedPrecisions ?? []).filter { $0.source == .store }
    }
    public var reportsOwnership: Bool {
        cacheBytes != nil || installedPrecisions?.contains { $0.source != nil } == true
    }

    public enum Availability: Equatable, Sendable {
        case ready, missing, incomplete, unknown
    }

    public var availability: Availability {
        if ready { return .ready }
        // Later Engines report legacy versions as errors. They remain removable,
        // and a row containing only those versions needs the normal setup flow.
        if let installedPrecisions, !installedPrecisions.isEmpty,
           installedPrecisions.allSatisfy({ $0.precision != "bf16" }) { return .missing }
        switch state {
        case "absent": return .missing
        case "error": return .incomplete
        default: return .unknown
        }
    }

    public var removalNotice: String {
        if bf16?.source == .cache {
            return "The model stays available in the shared Hugging Face cache."
        }
        // The Engine skips cache inspection when a private BF16 conversion wins.
        return "Studio will check whether a complete copy is available in the shared Hugging Face cache."
    }

    public var afterRemoval: String {
        if bf16?.source == .cache { return "\(catalog.name) is still ready from the shared Hugging Face cache." }
        if ready { return "\(catalog.name) is still ready in the Resut store." }
        return "See Models to set up \(catalog.name)."
    }
}

public struct ModelInventory: Sendable {
    public let status: DaemonStatus
    public let capabilities: Capabilities?
    public let rows: [StoreModel]

    public var reportsOwnership: Bool { rows.contains(where: \.reportsOwnership) }
}

/// Keep the picker's entire source stable during creation. Replacing just the
/// capabilities can change the computed precision even when the ID is unchanged.
public struct ModelInventoryUpdates: Sendable {
    public typealias Snapshot = (capabilities: Capabilities?, rows: [StoreModel])
    public private(set) var generating = false
    private var pending: Snapshot?

    public init() {}

    public mutating func beginGeneration() { generating = true }

    public mutating func receive(_ capabilities: Capabilities?, rows: [StoreModel]) -> Snapshot? {
        guard generating else { return (capabilities, rows) }
        pending = (capabilities, rows)
        return nil
    }

    public mutating func endGeneration() -> Snapshot? {
        generating = false
        defer { pending = nil }
        return pending
    }
}

public struct ModelSelection: Equatable, Sendable {
    public let id: String?
    public let notice: String?

    public init(previousID: String?, models: [ModelCapability]) {
        let current = models.first { $0.id == previousID && $0.canGenerate }
        let selected = current ?? models.first(where: \.canGenerate)
        id = selected?.id
        if let previousID, current == nil {
            let name = CatalogModel.displayName(of: String(previousID.prefix { $0 != "@" }))
            notice = "\(name) is no longer available. " + (selected.map { "\($0.name) is now selected." } ?? "Choose a model in Models.")
        } else {
            notice = nil
        }
    }

    public struct Startup {
        private var rememberedID: String?

        public init(rememberedID: String?) {
            self.rememberedID = rememberedID
        }

        public mutating func cancel() {
            rememberedID = nil
        }

        public mutating func resolve(previousID: String?, models: [ModelCapability]) -> ModelSelection {
            let readyRememberedID = rememberedID.flatMap { id in
                models.first { $0.id == id && $0.canGenerate }?.id
            }
            let selection = ModelSelection(previousID: previousID ?? readyRememberedID, models: models)
            // An empty or entirely unready inventory leaves startup restoration pending.
            if selection.id != nil { cancel() }
            return selection
        }
    }
}

public enum ModelRemoval: Sendable {
    case precision(String), originals, partial, everything

    var arguments: [String] {
        switch self {
        case .precision(let value): ["--precision", value]
        case .originals: ["--originals"]
        case .partial: ["--partial"]
        case .everything: []
        }
    }
}

public struct ModelDownloadPlan: Decodable, Sendable, ContractDocument {
    public struct File: Decodable, Sendable {
        public let file: String
        public let transferBytes: UInt64
        public let stagedBytes: UInt64
        public let cacheBytes: UInt64
    }

    static let schemaName = "model-download-plan"
    public let supported: Bool
    public let model: String
    public let revision: String
    public let license: String
    public let precisions: [String]
    public let files: [File]
    public let transferBytes: UInt64
    public let cacheBytes: UInt64
    public let stagedBytes: UInt64
    public let originalBytesNeeded: UInt64
    public let conversionBytesNeeded: UInt64
    public let requiredFreeBytes: UInt64
    public let freeBytes: UInt64

    public var catalog: CatalogModel { CatalogModel(model: model, revision: revision) }
    public var localOnly: Bool { catalog.requiresLocalSnapshot || !supported }

    // A zero-byte plan can still need to publish snapshot links from loose blobs.
    public func alreadyReady(in inventory: [StoreModel]) -> Bool {
        inventory.contains { $0.id == catalog.id && $0.ready }
    }
    public var hasSpace: Bool { requiredFreeBytes <= freeBytes }
    public var licenseLabel: String {
        let terms = license.lowercased().replacingOccurrences(of: "-", with: " ")
        return terms.contains("research only") || terms.contains("research use only")
            ? "Research only · \(license)" : license
    }

    var isBF16Plan: Bool {
        precisions == ["bf16"] && (!localOnly || transferBytes == 0)
    }
}

struct ModelDownloadResult: Decodable, ContractDocument {
    static let schemaName = "model-download-result"
    let download: ModelDownloadPlan
    let response: IPCResponse
}

public struct ModelOperationEvent: Decodable, Sendable, ContractDocument {
    public enum Phase: String, Decodable, Sendable {
        case download, `import`, convert, rehash

        public var label: String {
            switch self {
            case .download: "Downloading"
            case .import, .convert: "Preparing files"
            case .rehash: "Verifying files"
            }
        }
    }

    public struct Event: Decodable, Sendable {
        public enum Kind: String, Decodable, Sendable { case progress, result }
        public let type: Kind
        public let phase: Phase?
        public let file: String?
        public let completedBytes: UInt64?
        public let totalBytes: UInt64?
        let result: Result?
    }

    struct Result: Decodable, Sendable {
        enum Output: Decodable, Sendable {
            case download(ModelDownloadPlan, IPCResponse)
            case plan(ModelDownloadPlan)
            case reply(IPCResponse)

            private enum CodingKeys: String, CodingKey { case download, response, ipcRevision }

            init(from decoder: Decoder) throws {
                let values = try decoder.container(keyedBy: CodingKeys.self)
                if values.contains(.download) {
                    self = .download(try values.decode(ModelDownloadPlan.self, forKey: .download),
                                     try values.decode(IPCResponse.self, forKey: .response))
                } else if values.contains(.ipcRevision) {
                    self = .reply(try IPCResponse(from: decoder))
                } else {
                    self = .plan(try ModelDownloadPlan(from: decoder))
                }
            }
        }
        let status: String
        let error: StructuredError?
        let output: Output?
    }

    static let schemaName = "model-operation-event"
    let eventRevision: Int
    public let event: Event
}

public struct ModelTransferProgress {
    private let files: [String: ModelDownloadPlan.File]
    private var transferred: [String: UInt64] = [:]
    private var previous: String?
    public let total: UInt64

    public init(plan: ModelDownloadPlan) {
        files = Dictionary(plan.files.map { ($0.file, $0) }, uniquingKeysWith: { first, _ in first })
        total = plan.transferBytes
    }

    public mutating func update(_ event: ModelOperationEvent.Event) -> UInt64 {
        // Wire counters include a resumed prefix. Credit it only once, and retain
        // earlier file progress when the CLI switches to the next file.
        if event.phase == .download, let name = event.file, let file = files[name], let count = event.completedBytes {
            if let previous, previous != name { transferred[previous] = files[previous]?.transferBytes }
            previous = name
            transferred[name] = max(transferred[name] ?? 0,
                                    min(file.transferBytes, count - min(count, file.stagedBytes)))
        }
        return transferred.values.reduce(0) { $0 + min($1, total - $0) }
    }
}

// Sending an interrupt does not cancel the output reader. The Engine reports
// its terminal result after it has dealt with the transfer and its own child.
public final class ModelTransferCancellation: Sendable {
    private struct State {
        var requested = false
        var process: Process?
    }
    private let state = OSAllocatedUnfairLock(initialState: State())

    public init() {}

    public var isRequested: Bool { state.withLock { $0.requested } }

    public func interrupt() {
        state.withLock {
            guard !$0.requested else { return }
            $0.requested = true
            if let process = $0.process, process.isRunning { process.interrupt() }
        }
    }

    func attach(_ process: Process) {
        state.withLock {
            $0.process = process
            if $0.requested, process.isRunning { process.interrupt() }
        }
    }

    func detach() { state.withLock { $0.process = nil } }
}
