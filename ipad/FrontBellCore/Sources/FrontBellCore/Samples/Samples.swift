#if DEBUG
import Foundation

/// A made-up building for trying the app without a real door.
///
/// Only debug builds contain these samples. The app uses them when it starts
/// with `--samples`, and a release build has no way to reach them.
public enum Samples {
    public static let buildingName = "Harbour House"
    public static let defaultColor = "#0F6B4C"
    public static let notice = "Please sign in at reception."
    public static let timeZone = "Pacific/Auckland"
    public static let waitSeconds = 45

    public static let companies: [Company] = [
        Company(id: "marlow-law", name: "Marlow Law", whereToFind: "Level 1, Suite 2", bellID: "bell-marlow-law"),
        Company(id: "kauri-accounting", name: "Kauri Accounting", whereToFind: "Level 1, Suite 4", bellID: "bell-kauri-accounting"),
        Company(id: "harbour-legal", name: "Harbour Legal", whereToFind: "Level 2, Suite 5", bellID: "bell-harbour-legal"),
        Company(id: "bridge-physio", name: "Bridge Physio", whereToFind: "Level 2, Suite 6", bellID: "bell-bridge-physio"),
        Company(id: "mason-lee", name: "Mason & Lee", whereToFind: "Level 3, Suite 7", bellID: "bell-mason-lee"),
        Company(id: "northlight-studio", name: "Northlight Studio", whereToFind: "Level 3, Suite 8", bellID: "bell-northlight-studio"),
    ]

    public static let hours: [OpenHours] = [
        OpenHours(day: .mon, from: "08:00", to: "17:00"),
        OpenHours(day: .tue, from: "08:00", to: "17:00"),
        OpenHours(day: .wed, from: "08:00", to: "17:00"),
        OpenHours(day: .thu, from: "08:00", to: "17:00"),
        OpenHours(day: .fri, from: "08:00", to: "17:00"),
    ]

    public static let settings = DoorSettings(
        buildingName: buildingName,
        logoURL: nil,
        color: defaultColor,
        welcome: nil,
        notice: notice,
        timeZone: timeZone,
        hours: hours,
        closedDates: nil,
        waitSeconds: waitSeconds,
        ask: nil,
        privacyText: nil,
        companies: companies
    )
}

/// A bell that gives the same answer every time, for samples and tests.
public struct PretendBell: BellRinging, Sendable {
    public let outcome: BellOutcome

    public init(outcome: BellOutcome = .rang) {
        self.outcome = outcome
    }

    public func ring(bellID: String, timeout: Duration) async -> BellOutcome {
        outcome
    }
}

/// A connected system that gives the same answer every time, for samples and tests.
public struct PretendSystem: ConnectedSystem, Sendable {
    public let answer: RingAnswer

    public init(answer: RingAnswer) {
        self.answer = answer
    }

    public func send(ring: RingMessage, id: UUID) async throws -> RingAnswer {
        answer
    }

    public func answer(ringID: UUID) async throws -> RingAnswer {
        answer
    }
}
#endif
