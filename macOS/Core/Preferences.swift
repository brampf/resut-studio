import Foundation

public struct Preferences {
    private struct Stored: Codable {
        let revision: Int
        let engine: EngineConfiguration
    }

    private static let key = "studioPreferences"
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func load() throws -> EngineConfiguration {
        guard let data = defaults.data(forKey: Self.key) else { return EngineConfiguration() }
        let stored = try JSONDecoder().decode(Stored.self, from: data)
        guard stored.revision == 1 else {
            throw EngineFailure.input("This Studio preferences revision is unsupported.")
        }
        return stored.engine
    }

    public func save(_ engine: EngineConfiguration) throws {
        if !engine.cliPath.isEmpty { _ = try engine.resolve() }
        let stored = Stored(revision: 1, engine: engine)
        defaults.set(try JSONEncoder().encode(stored), forKey: Self.key)
    }
}
