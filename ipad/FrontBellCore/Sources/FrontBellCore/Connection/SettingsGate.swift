import Foundation
import Observation

/// Holds new settings back while the door is in use: while a bell rings or
/// somebody types. They are applied as soon as the first screen is back.
@MainActor
public final class SettingsGate {
    private let isInUse: @MainActor () -> Bool
    private let apply: @MainActor (DoorSettings) -> Void
    private var waiting: DoorSettings?
    private var isWatching = false

    /// `isInUse` must read observable state, so its change is noticed.
    public init(isInUse: @escaping @MainActor () -> Bool, apply: @escaping @MainActor (DoorSettings) -> Void) {
        self.isInUse = isInUse
        self.apply = apply
    }

    /// Only the newest settings count.
    public func arrived(_ settings: DoorSettings) {
        waiting = settings
        applyWhenFree()
    }

    private func applyWhenFree() {
        guard !isWatching, waiting != nil else { return }
        let inUse = withObservationTracking {
            isInUse()
        } onChange: { [weak self] in
            // Called just before the change, so look again right after it.
            Task { @MainActor in
                self?.isWatching = false
                self?.applyWhenFree()
            }
        }
        if inUse {
            isWatching = true
        } else if let settings = waiting {
            waiting = nil
            apply(settings)
        }
    }
}
