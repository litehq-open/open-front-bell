#if DEBUG
import CoreFoundation
import Foundation

/// A clock that stands still until it is told to move, for the interface tests.
///
/// The screens that change by themselves (Ringing to No answer, Coming to First, the
/// idle limits) wait on this clock, so a slow test Mac can never change the screen under
/// a test. The test moves it from its own process with a Darwin notification named
/// `notificationPrefix` and a number of seconds.
public final class HeldTime: TimeSource, @unchecked Sendable {
    public static let notificationPrefix = "org.example.openfrontbell.clock.forward."
    /// A bell that takes a second, the Coming screen, and the samples' ring wait.
    public static let steps = [1, 20, 45]

    private struct Sleeper {
        let deadline: Date
        let continuation: CheckedContinuation<Void, Error>
    }

    private let lock = NSLock()
    private var current: Date
    private var sleepers: [UUID: Sleeper] = [:]

    public init(start: Date) { current = start }

    public func now() -> Date { lock.withLock { current } }

    public func sleep(for duration: Duration) async throws {
        let parts = duration.components
        let seconds = TimeInterval(parts.seconds) + TimeInterval(parts.attoseconds) / 1e18
        guard seconds > 0 else { return }
        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                let cancelled = lock.withLock {
                    if Task.isCancelled { return true }
                    sleepers[id] = Sleeper(deadline: current.addingTimeInterval(seconds), continuation: continuation)
                    return false
                }
                if cancelled { continuation.resume(throwing: CancellationError()) }
            }
        } onCancel: {
            lock.withLock { sleepers.removeValue(forKey: id) }?.continuation.resume(throwing: CancellationError())
        }
    }

    public func forward(by seconds: TimeInterval) {
        let due = lock.withLock {
            current = current.addingTimeInterval(seconds)
            let due = sleepers.filter { $0.value.deadline <= current }
            for id in due.keys { sleepers.removeValue(forKey: id) }
            return due.values.sorted { $0.deadline < $1.deadline }
        }
        for sleeper in due { sleeper.continuation.resume() }
    }

    /// Moves when another process posts one of the steps. The clock then lives as long as the app.
    public func listenForSteps() {
        let observer = Unmanaged.passRetained(self).toOpaque()
        for step in Self.steps {
            CFNotificationCenterAddObserver(
                CFNotificationCenterGetDarwinNotifyCenter(),
                observer,
                { _, observer, name, _, _ in
                    guard let observer, let name = name?.rawValue as String?,
                          let seconds = TimeInterval(name.dropFirst(HeldTime.notificationPrefix.count)) else { return }
                    Unmanaged<HeldTime>.fromOpaque(observer).takeUnretainedValue().forward(by: seconds)
                },
                "\(Self.notificationPrefix)\(step)" as CFString,
                nil,
                .deliverImmediately
            )
        }
    }
}
#endif
