import Foundation

public struct Preferences {
    private struct Stored: Codable {
        let revision: Int
        let engine: EngineConfiguration
    }

    private static let revision = 2
    private static let key = "studioPreferences"
    private static let precisionKey = "modelPrecisions"
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func load() throws -> EngineConfiguration {
        guard let data = defaults.data(forKey: Self.key) else { return EngineConfiguration() }
        let stored = try JSONDecoder().decode(Stored.self, from: data)
        switch stored.revision {
        case 1:
            // Revision 1 permitted empty override entries. Revision 2 stores only explicit values.
            let engine = normalized(stored.engine)
            try store(engine)
            return engine
        case Self.revision:
            return stored.engine
        default:
            throw EngineFailure.input("This Studio preferences revision is unsupported.")
        }
    }

    public func save(_ engine: EngineConfiguration) throws {
        _ = try load()
        if !engine.cliPath.isEmpty { _ = try engine.selectionURL() }
        _ = try engine.environment()
        try store(normalized(engine))
    }

    public func modelPrecisions() -> [String: String] {
        guard let data = defaults.data(forKey: Self.precisionKey) else { return [:] }
        return (try? JSONDecoder().decode([String: String].self, from: data)) ?? [:]
    }

    public func saveModelPrecisions(_ values: [String: String]) {
        if let data = try? JSONEncoder().encode(values) { defaults.set(data, forKey: Self.precisionKey) }
    }

    private func normalized(_ engine: EngineConfiguration) -> EngineConfiguration {
        EngineConfiguration(cliPath: engine.cliPath, overrides: engine.overrides.filter { !$0.value.isEmpty })
    }

    private func store(_ engine: EngineConfiguration) throws {
        let stored = Stored(revision: Self.revision, engine: engine)
        defaults.set(try JSONEncoder().encode(stored), forKey: Self.key)
    }
}

/// Editable values stay as text until submission. Only settings belong to a model,
/// so switching models never rewrites the prompt.
public struct ModelSettings: Codable, Equatable, Sendable {
    public var width = "512"
    public var height = "512"
    public var steps = ""
    public var guidance = ""
    public var seed = GenerationRequest.randomSeed()
    public var lockSeed = false

    public init() {}

    /// Start at the large square preset where possible. Prefer the largest
    /// smaller square the model accepts before falling back to its grid.
    init(firstUse model: ModelCapability) {
        let squares = SizePreset.choices(for: model).filter { $0.width == $0.height && $0.width <= 1024 }
        if let size = squares.max(by: { $0.width < $1.width }) {
            width = String(size.width)
            height = String(size.height)
        } else if let x = model.width.nearest(to: 1024), let y = model.height.nearest(to: 1024),
                  model.allowsSize(width: x, height: y) {
            width = String(x)
            height = String(y)
        }
    }

    public init(_ entry: PromptHistoryEntry) {
        width = String(entry.width)
        height = String(entry.height)
        steps = entry.steps.map { String($0) } ?? ""
        guidance = entry.guidance.map { String($0) } ?? ""
        seed = entry.seed
        lockSeed = entry.lockSeed
    }

    /// Validate dimensions as a pair. Mixing one historical axis with a
    /// previous form value can exceed the current model's area limit.
    @discardableResult
    public mutating func reconcile(with model: ModelCapability, live: Bool) -> [String] {
        var changed: [String] = []
        if !GenerationRequest.isValidSeed(seed.lowercased()) {
            seed = GenerationRequest.randomSeed()
            lockSeed = false
            changed.append("seed")
        }
        guard live || model.isQwen else { return changed }
        if !model.allowsSize(width: Int(width) ?? 0, height: Int(height) ?? 0) {
            if let pair = model.fittedSize(width: Int(width) ?? 0, height: Int(height) ?? 0) {
                width = String(pair.width)
                height = String(pair.height)
            } else if let preset = SizePreset.choices(for: model).first {
                width = String(preset.width)
                height = String(preset.height)
            } else if let x = model.width.nearest(to: 1), let y = model.height.nearest(to: 1) {
                width = String(x)
                height = String(y)
            }
            changed.append("size")
        }
        if !steps.isEmpty, !validSteps(for: model) {
            changed.append("steps")
            steps = ""
        }
        if let fixed = model.fixedSteps { steps = String(fixed) }
        if !guidance.isEmpty, !validGuidance(for: model) {
            changed.append("guidance")
            guidance = ""
        }
        return changed
    }

    private func validSteps(for model: ModelCapability) -> Bool {
        guard let range = model.steps, let value = Int(steps) else { return false }
        return value >= range.min && value <= range.max
    }

    private func validGuidance(for model: ModelCapability) -> Bool {
        guard let range = model.guidance, let value = Double(guidance), value.isFinite else { return false }
        return value >= range.min && value <= range.max
    }
}

extension Preferences {
    public func settings(for model: ModelCapability, live: Bool) -> ModelSettings {
        selection(for: model, live: live).settings
    }

    /// Keep a revision's saved settings. When crossing grids for the first time,
    /// carry the current dimensions without inheriting steps, guidance or seed.
    public func selection(for model: ModelCapability, live: Bool, from previous: ModelSettings? = nil)
        -> (settings: ModelSettings, notice: String?) {
        let data = defaults.data(forKey: "settings.\(model.id)")
        let saved = data.flatMap { try? JSONDecoder().decode(ModelSettings.self, from: $0) }
        var values = saved ?? ModelSettings(firstUse: model)
        if saved == nil, let previous {
            values.width = previous.width
            values.height = previous.height
        }
        let original = values
        let changes = values.reconcile(with: model, live: live)
        let notice: String?
        if changes.contains("size") {
            notice = "Adjusted \(original.width) × \(original.height) to \(values.width) × \(values.height) for \(model.name)."
        } else if let previous, previous.width != values.width || previous.height != values.height {
            notice = "Restored \(model.name)’s saved size of \(values.width) × \(values.height)."
        } else {
            notice = nil
        }
        return (values, notice)
    }

    public func saveSettings(_ values: ModelSettings, for modelID: String) {
        if let data = try? JSONEncoder().encode(values) { defaults.set(data, forKey: "settings.\(modelID)") }
    }
}
