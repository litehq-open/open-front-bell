import Foundation
import FrontBellCore
import Observation

/// Everything the app starts with. A release build only ever has `.setupOnly`.
struct AppConfiguration: Sendable {
    var settings: DoorSettings?
    var bell: (any BellRinging)?
    var system: (any ConnectedSystem)?
    var time: any TimeSource
    var waitSeconds: Int

    static let setupOnly = AppConfiguration(
        settings: nil,
        bell: nil,
        system: nil,
        time: SystemTime(),
        waitSeconds: 45
    )
}

/// The app's state: the door's settings, the ring session, and the clock behind the
/// header time and the closed check.
@MainActor @Observable
final class AppModel {
    let settings: DoorSettings?
    let session: RingSession?
    let theme: Theme
    let time: any TimeSource
    private(set) var now: Date
    private(set) var doorHours: DoorHours?

    @ObservationIgnored private var clockTask: Task<Void, Never>?

    init(configuration: AppConfiguration) {
        settings = configuration.settings
        theme = Theme(hex: configuration.settings?.color)
        time = configuration.time
        now = configuration.time.now()
        if let settings = configuration.settings, let bell = configuration.bell {
            session = RingSession(
                bell: bell,
                system: configuration.system,
                time: configuration.time,
                waitSeconds: configuration.waitSeconds
            )
            doorHours = DoorHours(settings: settings, at: now)
        } else {
            session = nil
            doorHours = nil
        }
    }

    var isOpen: Bool {
        doorHours?.mayRing ?? false
    }

    /// The bell hours line shown inside the owner-colour header, in the door's time zone.
    var bellHoursLine: String? {
        guard let settings else { return nil }
        return BellHoursLine.text(settings: settings, at: now)
    }

    /// The door's time zone, used for the header time and the next opening time.
    var timeZone: TimeZone {
        Formatting.timeZone(settings?.timeZone ?? "")
    }

    /// Reads the clock again and checks the door hours.
    func refresh() {
        now = time.now()
        if let settings {
            doorHours = DoorHours(settings: settings, at: now)
        }
    }

    /// Keeps the header time and the closed check current. Wakes at each minute boundary.
    func startClock() {
        guard clockTask == nil, settings != nil else { return }
        clockTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                self.refresh()
                let seconds = self.secondsUntilNextMinute()
                do {
                    try await self.time.sleep(for: .seconds(seconds))
                } catch {
                    return
                }
            }
        }
    }

    private func secondsUntilNextMinute() -> Double {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let second = calendar.component(.second, from: now)
        return Double(max(1, 60 - second))
    }
}
