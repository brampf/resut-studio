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
