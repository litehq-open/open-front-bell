#if DEBUG
import Foundation

/// A made-up building for trying the app without a real door.
///
/// Only debug builds contain these samples. The app uses them when it starts
/// with `--samples`, and a release build has no way to reach them.
public enum Samples {
    public static let buildingName = "Harbour House"
    public static let defaultColor = "#0F6B4C"
    public static let timeZone = "Pacific/Auckland"
    public static let waitSeconds = 45

    /// The one made-up visitor used by the sample details and tests.
    public static let sampleVisitorName = "Alex Reed"
    public static let sampleVisitorPhone = "021 000 0000"
    public static let sampleVisitorEmail = "alex@example.com"

    /// The one made-up business number, for trying `--company-phones`.
    public static let companyPhone = "555 0100"

    /// Details questions for trying the app connected with details on.
    public static let detailsQuestions = DetailsQuestions(
        enabled: true,
        phone: .optional,
        email: .optional,
        message: .optional
    )

    public static let privacyText = "Your details go only to the company you chose, so they can reply to you. They are not kept on this iPad after they are sent."

    public static let companies: [Company] = [
        Company(id: "marlow-law", name: "Marlow Law", whereToFind: "Level 1, Suite 2", bellID: "bell-marlow-law"),
        Company(id: "kauri-accounting", name: "Kauri Accounting", whereToFind: "Level 1, Suite 4", bellID: "bell-kauri-accounting"),
        Company(id: "harbour-legal", name: "Harbour Legal", whereToFind: "Level 2, Suite 5", bellID: "bell-harbour-legal"),
        Company(id: "bridge-physio", name: "Bridge Physio", whereToFind: "Level 2, Suite 6", bellID: "bell-bridge-physio"),
        Company(id: "mason-lee", name: "Mason & Lee", whereToFind: "Level 3, Suite 7", bellID: "bell-mason-lee"),
        Company(id: "northlight-studio", name: "Northlight Studio", whereToFind: "Level 3, Suite 8", bellID: "bell-northlight-studio"),
    ]

    /// Thirty made-up companies for trying `--companies N`, most visited first.
    public static let allCompanies: [Company] = [
        Company(id: "marlow-law", name: "Marlow Law", whereToFind: "Suite 1", bellID: "bell-marlow-law"),
        Company(id: "kauri-accounting", name: "Kauri Accounting", whereToFind: "Suite 2", bellID: "bell-kauri-accounting"),
        Company(id: "harbour-legal", name: "Harbour Legal", whereToFind: "Suite 3", bellID: "bell-harbour-legal"),
        Company(id: "bridge-physio", name: "Bridge Physio", whereToFind: "Suite 4", bellID: "bell-bridge-physio"),
        Company(id: "mason-lee", name: "Mason & Lee", whereToFind: "Suite 5", bellID: "bell-mason-lee"),
        Company(id: "northlight-studio", name: "Northlight Studio", whereToFind: "Suite 6", bellID: "bell-northlight-studio"),
        Company(id: "alder-co", name: "Alder & Co", whereToFind: "Suite 7", bellID: "bell-alder-co"),
        Company(id: "beacon-travel", name: "Beacon Travel", whereToFind: "Suite 8", bellID: "bell-beacon-travel"),
        Company(id: "blue-door-design", name: "Blue Door Design", whereToFind: "Suite 9", bellID: "bell-blue-door-design"),
        Company(id: "cedar-finance", name: "Cedar Finance", whereToFind: "Suite 10", bellID: "bell-cedar-finance"),
        Company(id: "coastline-media", name: "Coastline Media", whereToFind: "Suite 11", bellID: "bell-coastline-media"),
        Company(id: "copper-lane", name: "Copper Lane", whereToFind: "Suite 12", bellID: "bell-copper-lane"),
        Company(id: "dale-sons", name: "Dale & Sons", whereToFind: "Suite 13", bellID: "bell-dale-sons"),
        Company(id: "eastgate-homes", name: "Eastgate Homes", whereToFind: "Suite 14", bellID: "bell-eastgate-homes"),
        Company(id: "ironbark-legal", name: "Ironbark Legal", whereToFind: "Suite 15", bellID: "bell-ironbark-legal"),
        Company(id: "maple-payroll", name: "Maple Payroll", whereToFind: "Suite 16", bellID: "bell-maple-payroll"),
        Company(id: "westside-legal", name: "Westside Legal", whereToFind: "Suite 17", bellID: "bell-westside-legal"),
        Company(id: "fern-field", name: "Fern & Field", whereToFind: "Suite 18", bellID: "bell-fern-field"),
        Company(id: "granite-works", name: "Granite Works", whereToFind: "Suite 19", bellID: "bell-granite-works"),
        Company(id: "hilltop-dental", name: "Hilltop Dental", whereToFind: "Suite 20", bellID: "bell-hilltop-dental"),
        Company(id: "ivy-lane-studio", name: "Ivy Lane Studio", whereToFind: "Suite 21", bellID: "bell-ivy-lane-studio"),
        Company(id: "juniper-books", name: "Juniper Books", whereToFind: "Suite 22", bellID: "bell-juniper-books"),
        Company(id: "kea-consulting", name: "Kea Consulting", whereToFind: "Suite 23", bellID: "bell-kea-consulting"),
        Company(id: "lantern-interiors", name: "Lantern Interiors", whereToFind: "Suite 24", bellID: "bell-lantern-interiors"),
        Company(id: "moss-stone", name: "Moss & Stone", whereToFind: "Suite 25", bellID: "bell-moss-stone"),
        Company(id: "orchard-tax", name: "Orchard Tax", whereToFind: "Suite 26", bellID: "bell-orchard-tax"),
        Company(id: "pinecrest-care", name: "Pinecrest Care", whereToFind: "Suite 27", bellID: "bell-pinecrest-care"),
        Company(id: "quarry-coffee", name: "Quarry Coffee", whereToFind: "Suite 28", bellID: "bell-quarry-coffee"),
        Company(id: "riverbend-print", name: "Riverbend Print", whereToFind: "Suite 29", bellID: "bell-riverbend-print"),
        Company(id: "silver-birch-spa", name: "Silver Birch Spa", whereToFind: "Suite 30", bellID: "bell-silver-birch-spa"),
    ]

    /// The eight most visited companies, in order, when trying more than the shown limit.
    public static let mostVisitedIDs: [String] = [
        "marlow-law", "kauri-accounting", "harbour-legal", "bridge-physio",
        "mason-lee", "northlight-studio", "alder-co", "beacon-travel",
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
        notice: nil,
        timeZone: timeZone,
        hours: hours,
        closedDates: nil,
        waitSeconds: waitSeconds,
        ask: nil,
        privacyText: nil,
        companies: companies
    )

    /// Harbour House with between one and thirty companies, for `--companies N`.
    /// Above the shown limit it uses the eight most visited companies and a "See all" button.
    public static func settings(companyCount: Int) -> DoorSettings {
        let count = min(allCompanies.count, max(1, companyCount))
        let chosen = Array(allCompanies.prefix(count))
        let ids = mostVisitedIDs.filter { id in chosen.contains { $0.id == id } }
        return DoorSettings(
            buildingName: buildingName,
            logoURL: nil,
            color: defaultColor,
            welcome: nil,
            notice: nil,
            timeZone: timeZone,
            hours: hours,
            closedDates: nil,
            waitSeconds: waitSeconds,
            ask: nil,
            privacyText: nil,
            mostShown: DoorSettings.defaultMostShown,
            commonCompanyIDs: ids,
            companies: chosen
        )
    }
}

/// A bell that gives the same answer every time, for samples and tests.
public struct PretendBell: BellRinging, Sendable {
    public let outcome: BellOutcome
    /// How long the bell takes to answer, on `time`.
    public let delay: Duration
    private let time: any TimeSource

    public init(outcome: BellOutcome = .rang, delay: Duration = .zero, time: any TimeSource = SystemTime()) {
        self.outcome = outcome
        self.delay = delay
        self.time = time
    }

    public func ring(bellID: String, timeout: Duration) async -> BellOutcome {
        if delay > .zero { try? await time.sleep(for: delay) }
        return outcome
    }

    public func stop(bellID: String) async -> Bool { true }
}

/// A connected system that gives the same answer every time, for samples and tests.
public struct PretendSystem: ConnectedSystem, Sendable {
    public let answer: RingAnswer
    /// When true, the bell must have really rung before a ring is accepted.
    public let failsWhenBellNotRang: Bool

    public init(answer: RingAnswer, failsWhenBellNotRang: Bool = false) {
        self.answer = answer
        self.failsWhenBellNotRang = failsWhenBellNotRang
    }

    public func send(ring: RingMessage, id: UUID) async throws -> RingAnswer {
        if failsWhenBellNotRang, ring.bell != .rang { throw SystemError.unavailable }
        return answer
    }

    public func answer(ringID: UUID) async throws -> RingAnswer {
        answer
    }

    public func cancel(ringID: UUID) async throws {}
}
#endif
