import Foundation
import os

/// One Create action owns preparation and submission until its outcome arrives.
public final class GenerationLaunch: Sendable {
    private enum State { case preparing, submitting, cancelled }
    private let state = OSAllocatedUnfairLock(initialState: State.preparing)

    public init() {}

    @discardableResult
    public func cancelBeforeSubmission() -> Bool {
        state.withLock {
            guard $0 != .submitting else { return false }
            $0 = .cancelled
            return true
        }
    }

    public func checkCancellation() throws {
        if state.withLock({ $0 == .cancelled }) { throw CancellationError() }
        try Task.checkCancellation()
    }

    func claimSubmission() throws {
        try state.withLock {
            guard $0 == .preparing else { throw CancellationError() }
            $0 = .submitting
        }
    }
}

public struct ImageSelection {
    public private(set) var historyID: UUID?
    public private(set) var revision = 0

    public init() {}

    public mutating func select(_ id: UUID?) {
        historyID = id
        revision += 1
    }

    public func showsNewImage(createdAt revision: Int) -> Bool {
        historyID == nil && self.revision == revision
    }
}

public func studioDuration(_ duration: Duration) -> String {
    let seconds = max(0, duration.components.seconds)
    let hours = seconds / 3600
    let minutes = seconds / 60 % 60
    return [
        hours > 0 ? "\(hours) h" : nil,
        minutes > 0 ? "\(minutes) min" : nil,
        "\(seconds % 60) s"
    ].compactMap { $0 }.joined(separator: " ")
}
