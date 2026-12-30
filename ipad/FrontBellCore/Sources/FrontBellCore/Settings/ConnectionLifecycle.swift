import Foundation

public enum DisconnectStage: Equatable, Sendable {
    case setup(generation: Int)
}

/// Tracks connection work so an older async result cannot replace newer state.
@MainActor
public final class ConnectionLifecycle {
    public init() {}

    public private(set) var connectionGeneration = 0
    public private(set) var settingsRefreshSequence = 0

    @discardableResult
    public func beginConnection() -> Int {
        connectionGeneration += 1
        settingsRefreshSequence += 1
        return connectionGeneration
    }

    public func beginSettingsRefresh() -> (generation: Int, sequence: Int) {
        settingsRefreshSequence += 1
        return (connectionGeneration, settingsRefreshSequence)
    }

    public func isCurrent(generation: Int, refreshSequence: Int) -> Bool {
        generation == connectionGeneration && refreshSequence == settingsRefreshSequence
    }

    public func isCurrentConnection(_ generation: Int) -> Bool {
        generation == connectionGeneration
    }

    /// Starts a leave, then returns the post-leave generation only if no newer
    /// connection superseded it. The second increment invalidates refreshes
    /// started while `didLeaveSystem()` was awaiting.
    public func finishLeavingSystem(startedAt generation: Int) -> DisconnectStage? {
        guard isCurrentConnection(generation) else { return nil }
        return .setup(generation: beginConnection())
    }
}
