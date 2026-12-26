import Foundation
import Testing
@testable import FrontBellCore

private func base(
    buildingName: String = "Harbour House",
    logoURL: URL? = nil,
    color: String? = nil,
    welcome: String? = nil,
    notice: String? = nil,
    timeZone: String = "Pacific/Auckland",
    hours: [OpenHours] = [OpenHours(day: .mon, from: "08:00", to: "17:00")],
    closedDates: [String]? = nil,
    waitSeconds: Int? = nil,
    privacyText: String? = nil,
    mostShown: Int? = nil,
    commonCompanyIDs: [String]? = nil,
    companies: [Company] = [Company(id: "1", name: "Marlow Law")]
) -> DoorSettings {
    DoorSettings(
        buildingName: buildingName, logoURL: logoURL, color: color, welcome: welcome, notice: notice,
        timeZone: timeZone, hours: hours, closedDates: closedDates, waitSeconds: waitSeconds,
        privacyText: privacyText, mostShown: mostShown, commonCompanyIDs: commonCompanyIDs,
        companies: companies
    )
}

private func valid(_ settings: DoorSettings) -> Bool {
    SettingsRules.isValid(settings)
}

private func text(_ length: Int) -> String {
    String(repeating: "a", count: length)
}

@Test func baseSettingsAreValid() {
    #expect(valid(base()))
}

@Test func buildingNameLimits() {
    #expect(valid(base(buildingName: text(1))))
    #expect(valid(base(buildingName: text(80))))
    #expect(!valid(base(buildingName: "")))
    #expect(!valid(base(buildingName: text(81))))
}

@Test func logoMustBeHTTPSWithHost() {
    #expect(valid(base(logoURL: URL(string: "https://system.example/logo.png")!)))
    #expect(!valid(base(logoURL: URL(string: "http://system.example/logo.png")!)))
    #expect(!valid(base(logoURL: URL(string: "file:///logo.png")!)))
}

@Test func colorPattern() {
    #expect(valid(base(color: "#00aB9F")))
    #expect(!valid(base(color: "00aB9F")))
    #expect(!valid(base(color: "#00aB9")))
    #expect(!valid(base(color: "#00aB9FF")))
    #expect(!valid(base(color: "#GGGGGG")))
}

@Test func welcomeAndNoticeLimits() {
    #expect(valid(base(welcome: text(80))))
    #expect(!valid(base(welcome: text(81))))
    #expect(valid(base(notice: text(200))))
    #expect(!valid(base(notice: text(201))))
}

@Test func timeZoneMustBeKnownIANA() {
    #expect(valid(base(timeZone: "Europe/London")))
    #expect(!valid(base(timeZone: "")))
    #expect(!valid(base(timeZone: "Mars/Olympus")))
}

@Test func hoursLimits() {
    #expect(valid(base(hours: [])))
    #expect(valid(base(hours: [OpenHours(day: .mon, from: "00:00", to: "24:00")])))
    #expect(valid(base(hours: [OpenHours(day: .mon, from: "08:00", to: "08:01")])))
    #expect(!valid(base(hours: [OpenHours(day: .mon, from: "08:00", to: "08:00")])))
    #expect(!valid(base(hours: [OpenHours(day: .mon, from: "17:00", to: "08:00")])))
    #expect(!valid(base(hours: [OpenHours(day: .mon, from: "8:00", to: "17:00")])))
    #expect(!valid(base(hours: [OpenHours(day: .mon, from: "24:00", to: "24:00")])))
    #expect(!valid(base(hours: [OpenHours(day: .mon, from: "08:00", to: "24:01")])))
    #expect(!valid(base(hours: [OpenHours(day: .mon, from: "08:60", to: "17:00")])))
    #expect(!valid(base(hours: [OpenHours(day: .mon, from: "08:00", to: "17:60")])))
}

@Test func closedDatesLimits() {
    #expect(valid(base(closedDates: Array(repeating: "2026-01-01", count: 100))))
    #expect(!valid(base(closedDates: Array(repeating: "2026-01-01", count: 101))))
    #expect(valid(base(closedDates: ["2026-12-25", "2028-02-29"])))
    #expect(!valid(base(closedDates: ["2026-02-30"])))
    #expect(!valid(base(closedDates: ["2027-02-29"])))
    #expect(!valid(base(closedDates: ["2026-13-01"])))
    #expect(!valid(base(closedDates: ["2026-1-1"])))
    #expect(!valid(base(closedDates: ["25/12/2026"])))
}

@Test func waitSecondsLimits() {
    #expect(valid(base(waitSeconds: 10)))
    #expect(valid(base(waitSeconds: 120)))
    #expect(!valid(base(waitSeconds: 9)))
    #expect(!valid(base(waitSeconds: 121)))
}

@Test func privacyTextLimit() {
    #expect(valid(base(privacyText: text(4000))))
    #expect(!valid(base(privacyText: text(4001))))
}

@Test func mostShownLimit() {
    for value in [4, 6, 8, 12] {
        #expect(valid(base(mostShown: value)), "\(value)")
        #expect(base(mostShown: value).shownLimit == value)
    }
    for value in [-1, 0, 3, 5, 7, 9, 13, 24] {
        let settings = base(mostShown: value)
        #expect(valid(settings), "\(value)")
        #expect(settings.shownLimit == 12, "\(value)")
    }
}

@Test func commonCompanyIdsLimit() {
    let eight = (1...8).map { "company-\($0)" }
    #expect(valid(base(commonCompanyIDs: eight)))
    #expect(valid(base(commonCompanyIDs: eight + ["company-9"])))
    #expect(valid(base(commonCompanyIDs: ["a", "b", "a"])))
    #expect(valid(base(commonCompanyIDs: [""])))
    #expect(valid(base(commonCompanyIDs: [text(81)])))
    #expect(valid(base(commonCompanyIDs: ["not-in-companies", text(80)])))
    #expect(valid(base(commonCompanyIDs: [])))
}

@Test func commonCompanyIdsDropRepeatsUnknownsAndKeepTheFirstEight() {
    let companies = (1...10).map { Company(id: "c\($0)", name: "Company \($0)") }
    let ids = ["c1", "missing", "c1", "", text(81)] + (2...10).map { "c\($0)" }
    let settings = base(commonCompanyIDs: ids, companies: companies)
    #expect(valid(settings))
    #expect(settings.commonCompanies.map(\.id) == ["c1", "c2", "c3", "c4", "c5", "c6", "c7", "c8"])
}

@Test func companyLimits() {
    let company = Company(id: "1", name: "Marlow Law")
    #expect(valid(base(companies: Array(repeating: company, count: 300))))
    #expect(!valid(base(companies: Array(repeating: company, count: 301))))
    #expect(valid(base(companies: [Company(id: text(80), name: text(80), whereToFind: text(80), bellID: text(80))])))
    #expect(!valid(base(companies: [Company(id: "", name: "Marlow Law")])))
    #expect(!valid(base(companies: [Company(id: text(81), name: "Marlow Law")])))
    #expect(!valid(base(companies: [Company(id: "1", name: "")])))
    #expect(!valid(base(companies: [Company(id: "1", name: text(81))])))
    #expect(!valid(base(companies: [Company(id: "1", name: "Marlow Law", whereToFind: text(81))])))
    #expect(!valid(base(companies: [Company(id: "1", name: "Marlow Law", bellID: text(81))])))
}
