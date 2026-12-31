import Foundation

/// Rings one bell on the local network. Must return within `timeout`, and must never throw away a failure.
public protocol BellRinging: Sendable {
    func ring(bellID: String, timeout: Duration) async -> BellOutcome
    func stop(bellID: String) async -> Bool
}

/// A connected system. The app works without one.
public protocol ConnectedSystem: Sendable {
    func send(ring: RingMessage, id: UUID) async throws -> RingAnswer
    func answer(ringID: UUID) async throws -> RingAnswer
    /// The visitor cancelled or chose another company. Safe to repeat.
    func cancel(ringID: UUID) async throws
}

/// The time, replaceable in tests.
public protocol TimeSource: Sendable {
    func now() -> Date
    func sleep(for duration: Duration) async throws
}

public struct SystemTime: TimeSource {
    public init() {}
    public func now() -> Date { Date() }
    public func sleep(for duration: Duration) async throws { try await Task.sleep(for: duration) }
}
