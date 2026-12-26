import Foundation
import Testing
@testable import FrontBellCore

private func baseSetup() -> OwnSetup {
    OwnSetup(
        buildingName: "Harbour House",
        timeZone: "Pacific/Auckland",
        companies: [
            Company(id: "c1", name: "Marlow Law", whereToFind: "Suite 4", bellID: "bell-1"),
            Company(id: "c2", name: "Café Kauri", bellID: "bell-2"),
        ],
        hours: [OpenHours(day: .mon, from: "08:00", to: "12:00")],
        closedDates: ["2026-12-25"],
        mostVisitedIDs: ["c1", "c2"]
    )
}

private func done(_ result: SetupEditResult) -> OwnSetup? {
    if case .done(let value) = result { return value }
    return nil
}

private func refused(_ result: SetupEditResult) -> SetupProblem? {
    if case .refused(let problem) = result { return problem }
    return nil
}

@Test func addCompanyTrimsAndChecksNameAndLength() {
    let setup = baseSetup()
    let added = SetupEditing.addCompany(
        id: " c3 ", name: "  Bridge Physio ", whereToFind: " Suite 7 ", bellID: " bell-3 ", to: setup
    )
    #expect(done(added)?.companies.last == Company(
        id: "c3", name: "Bridge Physio", whereToFind: "Suite 7", bellID: "bell-3"
    ))

    let noExtras = SetupEditing.addCompany(id: "c4", name: "Northlight Studio", whereToFind: "  ", bellID: " ", to: setup)
    #expect(done(noExtras)?.companies.last == Company(id: "c4", name: "Northlight Studio"))

    #expect(refused(SetupEditing.addCompany(id: "c5", name: "   ", to: setup)) == .emptyCompanyName)
    #expect(refused(SetupEditing.addCompany(id: "c5", name: String(repeating: "a", count: 81), to: setup)) == .companyNameTooLong)
    #expect(done(SetupEditing.addCompany(id: "c5", name: String(repeating: "a", count: 80), to: setup)) != nil)
    #expect(refused(SetupEditing.addCompany(id: "  ", name: "Harbour Legal", to: setup)) == .emptyCompanyID)
    #expect(refused(SetupEditing.addCompany(id: String(repeating: "i", count: 81), name: "Harbour Legal", to: setup)) == .companyIDTooLong)
    #expect(refused(SetupEditing.addCompany(id: "c1", name: "Harbour Legal", to: setup)) == .duplicateCompanyID("c1"))
    #expect(refused(SetupEditing.addCompany(id: "c5", name: "Harbour Legal", whereToFind: String(repeating: "w", count: 81), to: setup)) == .whereTooLong)
    #expect(refused(SetupEditing.addCompany(id: "c5", name: "Harbour Legal", bellID: String(repeating: "b", count: 81), to: setup)) == .bellIDTooLong)
}

@Test func companyNamesAreNotRepeatedIgnoringCapitalsAndAccents() {
    let setup = baseSetup()
    for name in ["marlow law", "MARLOW LAW", "  Marlow Law  ", "cafe kauri", "CAFÉ KAURI"] {
        let result = SetupEditing.addCompany(id: "new", name: name, to: setup)
        let expected = name.lowercased().contains("marlow")
            ? SetupProblem.duplicateCompanyName(existingID: "c1", existingName: "Marlow Law")
            : SetupProblem.duplicateCompanyName(existingID: "c2", existingName: "Café Kauri")
        #expect(refused(result) == expected, "\(name)")
    }
}

@Test func atMostThreeHundredCompaniesCanBeAdded() {
    var setup = baseSetup()
    setup.companies = (1...299).map { Company(id: "c\($0)", name: "Company \($0)") }
    let atLimit = done(SetupEditing.addCompany(id: "new", name: "New Company", to: setup))
    #expect(atLimit?.companies.count == 300)

    setup.companies = (1...300).map { Company(id: "c\($0)", name: "Company \($0)") }
    #expect(refused(SetupEditing.addCompany(id: "new", name: "New Company", to: setup)) == .tooManyCompanies)
}

@Test func oneBellMayBelongToOnlyOneCompanyAndSaysWhich() {
    let setup = baseSetup()
    #expect(refused(SetupEditing.addCompany(id: "c3", name: "Bridge Physio", bellID: " bell-1 ", to: setup))
        == .bellUsedBy(companyID: "c1", companyName: "Marlow Law"))
    #expect(refused(SetupEditing.assignBell("bell-1", to: "c2", in: setup))
        == .bellUsedBy(companyID: "c1", companyName: "Marlow Law"))
    #expect(refused(SetupEditing.assignBell("bell-2", to: "c2", in: setup)) == nil)
    #expect(done(SetupEditing.assignBell("bell-2", to: "c2", in: setup)) == setup)

    let assigned = SetupEditing.assignBell("bell-3", to: "c2", in: setup)
    #expect(done(assigned)?.companies[1].bellID == "bell-3")

    let cleared = SetupEditing.assignBell(nil, to: "c1", in: setup)
    #expect(done(cleared)?.companies[0].bellID == nil)
    let clearedBlank = SetupEditing.assignBell("   ", to: "c1", in: setup)
    #expect(done(clearedBlank)?.companies[0].bellID == nil)

    #expect(refused(SetupEditing.assignBell("bell-9", to: "missing", in: setup)) == .companyNotFound(id: "missing"))
    #expect(refused(SetupEditing.assignBell(String(repeating: "b", count: 81), to: "c1", in: setup)) == .bellIDTooLong)
}

@Test func renameKeepsOtherFieldsAndRefusesRepeats() {
    let setup = baseSetup()
    let renamed = SetupEditing.renameCompany(id: "c1", to: "  Marlow & Co ", in: setup)
    #expect(done(renamed)?.companies[0] == Company(
        id: "c1", name: "Marlow & Co", whereToFind: "Suite 4", bellID: "bell-1"
    ))
    #expect(refused(SetupEditing.renameCompany(id: "c1", to: "cafe kauri", in: setup))
        == .duplicateCompanyName(existingID: "c2", existingName: "Café Kauri"))
    #expect(refused(SetupEditing.renameCompany(id: "c1", to: "  ", in: setup)) == .emptyCompanyName)
    #expect(refused(SetupEditing.renameCompany(id: "c1", to: String(repeating: "a", count: 81), in: setup)) == .companyNameTooLong)
    #expect(refused(SetupEditing.renameCompany(id: "missing", to: "Legal", in: setup)) == .companyNotFound(id: "missing"))
    #expect(done(SetupEditing.renameCompany(id: "c2", to: "CAFE KAURI", in: setup))?.companies[1].name == "CAFE KAURI")
}

@Test func removingACompanyAlsoRemovesItFromMostVisited() {
    var setup = baseSetup()
    setup.mostVisitedIDs = ["c1", "c2", "c1", "unknown"]
    let removed = SetupEditing.removeCompany(id: "c1", from: setup)
    #expect(done(removed)?.companies.map(\.id) == ["c2"])
    #expect(done(removed)?.mostVisitedIDs == ["c2", "unknown"])
    #expect(refused(SetupEditing.removeCompany(id: "missing", from: setup)) == .companyNotFound(id: "missing"))
}

@Test func hoursNeedValidOrderNoOverlapAndAllowSeveralPerDay() {
    let setup = baseSetup()
    let added = done(SetupEditing.addHours(day: .mon, from: "13:00", to: "17:00", to: setup))
    #expect(added?.hours == [
        OpenHours(day: .mon, from: "08:00", to: "12:00"),
        OpenHours(day: .mon, from: "13:00", to: "17:00"),
    ])
    #expect(done(SetupEditing.addHours(day: .mon, from: "12:00", to: "13:00", to: setup)) != nil)
    #expect(done(SetupEditing.addHours(day: .tue, from: "08:00", to: "17:00", to: setup)) != nil)
    #expect(done(SetupEditing.addHours(day: .mon, from: "18:00", to: "24:00", to: setup)) != nil)

    #expect(refused(SetupEditing.addHours(day: .mon, from: "08:00", to: "08:00", to: setup))
        == .endNotAfterStart(from: "08:00", to: "08:00"))
    #expect(refused(SetupEditing.addHours(day: .mon, from: "17:00", to: "08:00", to: setup))
        == .endNotAfterStart(from: "17:00", to: "08:00"))
    #expect(refused(SetupEditing.addHours(day: .mon, from: "8:00", to: "17:00", to: setup))
        == .invalidTime(from: "8:00", to: "17:00"))
    #expect(refused(SetupEditing.addHours(day: .mon, from: "08:60", to: "17:00", to: setup))
        == .invalidTime(from: "08:60", to: "17:00"))
    #expect(refused(SetupEditing.addHours(day: .mon, from: "24:00", to: "24:01", to: setup))
        == .invalidTime(from: "24:00", to: "24:01"))
    #expect(refused(SetupEditing.addHours(day: .mon, from: "08:00", to: "24:01", to: setup))
        == .invalidTime(from: "08:00", to: "24:01"))
    #expect(refused(SetupEditing.addHours(day: .mon, from: "11:00", to: "13:00", to: setup))
        == .hoursOverlap(day: .mon, from: "08:00", to: "12:00"))
    #expect(refused(SetupEditing.addHours(day: .mon, from: "08:00", to: "12:00", to: setup))
        == .hoursOverlap(day: .mon, from: "08:00", to: "12:00"))

    let removed = SetupEditing.removeHours(at: 0, from: setup)
    #expect(done(removed)?.hours.isEmpty == true)
    #expect(refused(SetupEditing.removeHours(at: 3, from: setup)) == .hourNotFound(index: 3))
}

@Test func closedDatesMustBeRealAndNotRepeated() {
    let setup = baseSetup()
    let added = SetupEditing.addClosedDate("2028-02-29", to: setup)
    #expect(done(added)?.closedDates == ["2026-12-25", "2028-02-29"])

    #expect(refused(SetupEditing.addClosedDate("2026-12-25", to: setup)) == .duplicateClosedDate("2026-12-25"))
    for bad in ["2026-02-29", "2026-02-30", "2027-02-29", "2026-13-01", "2026-1-1", "25/12/2026", ""] {
        #expect(refused(SetupEditing.addClosedDate(bad, to: setup)) == .invalidClosedDate(bad), "\(bad)")
    }

    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    let start = calendar.date(from: DateComponents(year: 2026, month: 1, day: 1))!
    let hundred = (0..<100).compactMap { offset -> String? in
        guard let date = calendar.date(byAdding: .day, value: offset, to: start) else { return nil }
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        guard let year = parts.year, let month = parts.month, let day = parts.day else { return nil }
        return String(format: "%04d-%02d-%02d", year, month, day)
    }
    var full = setup
    full.closedDates = hundred
    #expect(refused(SetupEditing.addClosedDate("2030-01-01", to: full)) == .tooManyClosedDates)

    let removed = SetupEditing.removeClosedDate("2026-12-25", from: setup)
    #expect(done(removed)?.closedDates.isEmpty == true)
    #expect(refused(SetupEditing.removeClosedDate("2026-01-01", from: setup)) == .closedDateNotFound("2026-01-01"))
}
