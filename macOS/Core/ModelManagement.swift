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
        case "tongyi-mai/z-image-turbo": "Z-Image Turbo"
        default: repository
        }
    }

    public static let flux3 = "black-forest-labs/flux-3-image-klein"
    public var isFlux3: Bool { model.lowercased() == Self.flux3 }

    public var summary: String {
        switch model.lowercased() {
        case Self.flux3: "Slower, with extra precision for detailed scenes and lettering. Uses about 20 GB of memory."
        case "black-forest-labs/flux.2-klein-4b": "Fastest in our tests. A good choice for QHD images."
        case "tongyi-mai/z-image-turbo": "Slower than FLUX.2 klein. At QHD, fine detail can break down near the edges."
        default: "Image model from \(model.split(separator: "/").first.map(String.init) ?? model)."
        }
    }

    public var installPrecisions: [String] { isFlux3 ? ["bf16"] : InstalledPrecision.choices }

    public static func isFlux3Source(_ source: String) -> Bool {
        let value = source.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if value == flux3 { return true }
        guard let url = URL(string: value), url.host == "huggingface.co" else { return false }
        return url.pathComponents.dropFirst().prefix(2).joined(separator: "/") == flux3
    }

    public static func catalog(inventory: [StoreModel]?, capabilities: [ModelCapability], planned: [Self] = []) -> [Self] {
        var catalog = inventory?.map(\.catalog) ?? []
        var ids = Set(catalog.map(\.id))
        for model in capabilities where model.tasks.contains("text_to_image") && ids.insert(model.id).inserted {
            catalog.append(Self(model: model.model, revision: model.revision))
        }
        for model in planned where ids.insert(model.id).inserted { catalog.append(model) }
        return catalog
    }
}

public struct InstalledPrecision: Codable, Identifiable, Sendable {
    public let precision: String
    public let profile: String
    public let state: String
    public let storeBytes: UInt64
    public let admissibleMaxSquare: Int?
    public var id: String { precision }
    public var usable: Bool { ["available", "resident", "loading", "unloading"].contains(state) }

    public static let choices = ["bf16", "u8", "u4"]

    public static func label(_ raw: String) -> String {
        switch raw {
        case "bf16": "Full quality"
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
    public let installedPrecisions: [InstalledPrecision]?
    public let originalBytes: UInt64?
    public let partialBytes: UInt64?

    public var catalog: CatalogModel { CatalogModel(model: model, revision: revision) }
    public var id: String { catalog.id }
    public var totalBytes: UInt64 { storeBytes + (partialBytes ?? 0) }
    public var ready: Bool {
        installedPrecisions?.contains(where: \.usable) ?? ["available", "resident", "loading", "unloading"].contains(state)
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
    public var localOnly: Bool { catalog.isFlux3 || !supported }
    public var canInstallFromCache: Bool { supported && transferBytes == 0 && cacheBytes > 0 }
    public var alreadyInstalled: Bool { supported && transferBytes == 0 && originalBytesNeeded == 0 && conversionBytesNeeded == 0 }
    public var hasSpace: Bool { requiredFreeBytes <= freeBytes }
    public var licenseLabel: String {
        let terms = license.lowercased().replacingOccurrences(of: "-", with: " ")
        return terms.contains("research only") || terms.contains("research use only")
            ? "Research only · \(license)" : license
    }

    public var modelPage: URL? { URL(string: "https://huggingface.co/\(model)") }

    public func precisionsToAdd(inventory: [StoreModel]) -> [String] {
        guard !alreadyInstalled else { return [] }
        let installed = inventory.first { $0.model == model && $0.revision == revision }?.installedPrecisions ?? []
        let missing = precisions.filter { value in !installed.contains { $0.precision == value && $0.usable } }
        return missing.isEmpty ? precisions : missing
    }

    public func matches(_ requestedPrecisions: [String]) -> Bool {
        !requestedPrecisions.isEmpty && Set(precisions) == Set(requestedPrecisions)
            && (!localOnly || transferBytes == 0)
            && (!catalog.isFlux3 || precisions == ["bf16"])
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
            case .import: "Installing originals"
            case .convert: "Creating conversion"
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
