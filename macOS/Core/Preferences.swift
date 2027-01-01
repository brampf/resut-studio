import Foundation

public struct Preferences {
    private struct Stored: Codable {
        let revision: Int
        let engine: EngineConfiguration
    }

    private static let revision = 2
    private static let key = "studioPreferences"
    private static let lastModelKey = "lastChosenModelID"
    private static let estimatesKey = "modelMemoryEstimates"
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public var lastChosenModelID: String? {
        defaults.data(forKey: Self.lastModelKey).flatMap { String(data: $0, encoding: .utf8) }
    }

    public func saveModelChoice(_ id: String) {
        defaults.set(Data(id.utf8), forKey: Self.lastModelKey)
    }

    private struct MemoryEstimates: Codable {
        let build: BuildIdentity
        let budget: String?
        let sides: [String: Int]
    }

    /// Keep a single inventory, keyed by repository@revision. A different running
    /// build can supply live warnings but cannot predict the next selected launch.
    public func memoryEstimates(for rows: [StoreModel], live: Capabilities?, chosen: BuildIdentity,
                                configuration: EngineConfiguration) -> [String: Int] {
        let budget = configuration.overrides[EngineConfiguration.Override.memoryBudget.rawValue]
        var sides: [String: Int] = [:]
        if let live {
            if live.engine.matchesBuild(chosen) {
                for model in live.models { sides[model.id] = model.admissibleMaxSquare }
            }
        } else if let data = defaults.data(forKey: Self.estimatesKey),
                  let saved = try? JSONDecoder().decode(MemoryEstimates.self, from: data),
                  saved.build == chosen, saved.budget == budget {
            for row in rows { sides[row.id] = saved.sides[row.id] }
            if sides == saved.sides { return sides }
        }
        let value = MemoryEstimates(build: chosen, budget: budget, sides: sides)
        defaults.set(sides.isEmpty ? nil : try? JSONEncoder().encode(value), forKey: Self.estimatesKey)
        return sides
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
        let previous = try load()
        if !engine.cliPath.isEmpty { _ = try engine.selectionURL() }
        _ = try engine.environment()
        let updated = normalized(engine)
        try store(updated)
        let budget = EngineConfiguration.Override.memoryBudget.rawValue
        if previous.overrides[budget] != updated.overrides[budget] {
            defaults.set(nil, forKey: Self.estimatesKey)
        }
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

    public func exceedsMemoryEstimate(for model: ModelCapability) -> Bool {
        guard let width = Int(width), let height = Int(height) else { return false }
        return model.exceedsAdmissibleSquare(width: width, height: height)
    }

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
    public mutating func reconcile(with model: ModelCapability, live: Bool, editing: Bool = false) -> [String] {
        var changed: [String] = []
        if !editing && !GenerationRequest.isValidSeed(seed.lowercased()) {
            seed = GenerationRequest.randomSeed()
            lockSeed = false
            changed.append("seed")
        }
        guard live || model.isQwen else { return changed }
        let x = Int(width) ?? 0, y = Int(height) ?? 0
        // Leave unfinished fields in the editor for validation at submission.
        if (!editing || (x > 0 && y > 0)) && !model.allowsSize(width: x, height: y) {
            if let pair = model.fittedSize(width: x, height: y) {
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

    /// Restore the saved size at launch. On a model switch only the dimensions carry over.
    public func selection(for model: ModelCapability, live: Bool, from previous: ModelSettings? = nil)
        -> (settings: ModelSettings, notice: String?) {
        let data = defaults.data(forKey: "settings.\(model.id)")
        let saved = data.flatMap { try? JSONDecoder().decode(ModelSettings.self, from: $0) }
        var values = saved ?? ModelSettings(firstUse: model)
        if let previous {
            values.width = previous.width
            values.height = previous.height
        }
        let original = values
        let changes = values.reconcile(with: model, live: live, editing: previous != nil)
        let notice: String?
        if changes.contains("size") {
            notice = "Adjusted \(original.width) × \(original.height) to \(values.width) × \(values.height) for \(model.name)."
        } else {
            notice = nil
        }
        return (values, notice)
    }

    public func saveSettings(_ values: ModelSettings, for modelID: String) {
        if let data = try? JSONEncoder().encode(values) { defaults.set(data, forKey: "settings.\(modelID)") }
    }
}
