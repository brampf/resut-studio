import Foundation
import Observation

public struct PromptCount: ContractDocument, Sendable {
    static let schemaName = "prompt-count"
    static let exactIntegers = true

    enum Policy: String, Decodable, Sendable {
        case ignored, refused

        var explanation: String {
            switch self {
            case .ignored: "This model ignores everything beyond the limit."
            case .refused: "This model refuses longer descriptions."
            }
        }
    }

    let model: String
    let revision: String
    let tokens: Int
    let maxTokens: Int
    let overLimit: Policy

    public var exceeded: Bool { tokens > maxTokens }
    public var help: String {
        "Tokens are pieces of words. English text has about 4 tokens for every 3 words. " + overLimit.explanation
    }

    public func caption(compact: Bool = false, locale: Locale = .autoupdatingCurrent) -> String {
        let format = IntegerFormatStyle<Int>.number.locale(locale)
        let used = tokens.formatted(format)
        let maximum = maxTokens.formatted(format)
        if compact { return "\(used) / \(maximum)" }
        let count = "\(used) of \(maximum) tokens"
        guard exceeded else { return count }
        return count + (overLimit == .ignored ? " · the end will be ignored" : " · too long")
    }

    func blocker(locale: Locale = .autoupdatingCurrent) -> String? {
        guard exceeded, overLimit == .refused else { return nil }
        return "Shorten your description. This model reads at most \(maxTokens.formatted(.number.locale(locale))) tokens."
    }

    public func fact(locale: Locale = .autoupdatingCurrent) -> (value: String, label: String, help: String) {
        let format = IntegerFormatStyle<Int>.number.locale(locale)
        let words = Int((Double(maxTokens) * 0.75 / 50).rounded()) * 50
        return (maxTokens.formatted(format), "tokens per description",
                "About \(words.formatted(format)) English words. " + overLimit.explanation)
    }
}

@Observable @MainActor
public final class PromptCounter {
    public struct Request: Equatable, Sendable {
        let client: EngineClient
        struct Engine: Equatable, Sendable {
            let stamp: ExecutableStamp
            let service: BuildIdentity?
        }
        let engine: Engine
        let model: CatalogModel
        let input: Data

        public init(client: EngineClient, service: BuildIdentity?, model: CatalogModel, prompt: String) {
            self.client = client
            engine = Engine(stamp: client.executableStamp, service: service)
            self.model = model
            input = Data(prompt.utf8)
        }

        public static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.engine == rhs.engine && lhs.model == rhs.model && lhs.input == rhs.input
        }

        // A service change refreshes the count, but the same CLI and model can keep showing it.
        fileprivate func sharesDisplay(with other: Self?) -> Bool {
            model == other?.model && engine.stamp == other?.engine.stamp
        }
    }

    @ObservationIgnored private var running: Task<PromptCount?, Never>?
    @ObservationIgnored private var latest: Request?
    @ObservationIgnored private var nextStart: ContinuousClock.Instant?
    @ObservationIgnored var sleep: @MainActor (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    private var unsupported: ExecutableStamp?
    private var counted: Request?
    public private(set) var display: PromptCount?
    private var limits: [String: PromptCount] = [:]
    private var limitSource: Request.Engine?

    public init() {}

    public func canCount(_ request: Request?) -> Bool {
        guard let request else { return false }
        return unsupported != request.engine.stamp
    }

    public func display(for request: Request?) -> PromptCount? {
        counted?.sharesDisplay(with: request) == true ? display : nil
    }

    public func blocker(for request: Request?) -> String? {
        guard let request, request == counted else { return nil }
        return display?.blocker()
    }

    public func limit(for request: Request?) -> PromptCount? {
        guard let request, limitSource == request.engine else { return nil }
        return limits[request.model.id]
    }

    public func update(_ request: Request?) async {
        guard !Task.isCancelled else { return }
        if request?.sharesDisplay(with: latest) != true {
            nextStart = nil
            counted = nil
            display = nil
        }
        latest = request
        guard let request else { return }
        // Edits share a deadline measured from the last start, never from the last keystroke.
        let now = ContinuousClock.now
        if let nextStart, nextStart > now {
            do { try await sleep(nextStart - now) } catch { return }
        }
        await count(request, forPrompt: true)
    }

    public func loadLimit(_ request: Request?) async {
        guard let request, limit(for: request) == nil else { return }
        await count(request, forPrompt: false)
    }

    private func count(_ request: Request, forPrompt: Bool) async {
        func needed() -> Bool {
            !Task.isCancelled && canCount(request) && (forPrompt ? latest == request : limit(for: request) == nil)
        }
        for delay in [Duration.zero, .seconds(2), .seconds(5)] {
            guard needed() else { return }
            if delay > .zero {
                do { try await sleep(delay) } catch { return }
            }
            while let running {
                guard needed() else { return }
                _ = await running.value
            }
            guard needed() else { return }
            if forPrompt { nextStart = .now + .milliseconds(400) }
            guard let answer = await attempt(request) else {
                if forPrompt { nextStart = nil }
                continue
            }
            if forPrompt {
                // SwiftUI cancels the old task on each edit. Its count still belongs to this model.
                guard request.sharesDisplay(with: latest),
                      !Task.isCancelled || latest != request else { return }
                counted = request
                display = answer
            } else if Task.isCancelled { return }
            if limitSource != request.engine { limits.removeAll() }
            limitSource = request.engine
            limits[request.model.id] = answer
            return
        }
    }

    // Let a child finish before another starts, even if its caller was cancelled.
    private func attempt(_ request: Request) async -> PromptCount? {
        let task = Task {
            defer { running = nil }
            do {
                let answer = try await request.client.promptCount(request.input, model: request.model)
                if answer == nil { unsupported = request.engine.stamp }
                return answer
            } catch { return nil }
        }
        running = task
        return await task.value
    }
}
