#if DEBUG
import Foundation
import Testing
@testable import FrontBellCore

@Test func samplesHaveHarbourHouseAndTheSixCompanies() {
    let settings = Samples.settings
    #expect(settings.buildingName == "Harbour House")
    #expect(settings.companies.map(\.name) == [
        "Marlow Law",
        "Kauri Accounting",
        "Harbour Legal",
        "Bridge Physio",
        "Mason & Lee",
        "Northlight Studio",
    ])
    #expect(settings.companies.first?.whereToFind == "Level 1, Suite 2")
    #expect(settings.companies.allSatisfy { !($0.bellID ?? "").isEmpty })
    #expect(settings.notice == nil)
    #expect(settings.color == "#0F6B4C")
    #expect(settings.timeZone == "Pacific/Auckland")
    #expect(settings.waitSeconds == 45)
}

@Test func samplesOfferOneToThirtyCompanies() {
    #expect(Samples.allCompanies.count == 30)
    #expect(Set(Samples.allCompanies.map(\.id)).count == 30)
    #expect(Set(Samples.allCompanies.map(\.name)).count == 30)
    #expect(Samples.allCompanies.allSatisfy { !($0.name.isEmpty) && !($0.id.isEmpty) && $0.bellID == "bell-\($0.id)" })

    let one = Samples.settings(companyCount: 1)
    #expect(one.companies.map(\.id) == ["marlow-law"])
    #expect(one.mostShown == 12)
    #expect(one.commonCompanyIDs == ["marlow-law"])

    let four = Samples.settings(companyCount: 4)
    #expect(four.companies.count == 4)

    let thirty = Samples.settings(companyCount: 30)
    #expect(thirty.companies.count == 30)
    #expect(thirty.commonCompanyIDs == Samples.mostVisitedIDs)
    #expect(thirty.commonCompanies.map(\.name) == [
        "Marlow Law", "Kauri Accounting", "Harbour Legal", "Bridge Physio",
        "Mason & Lee", "Northlight Studio", "Alder & Co", "Beacon Travel",
    ])

    #expect(Samples.settings(companyCount: 0).companies.count == 1)
    #expect(Samples.settings(companyCount: 99).companies.count == 30)
    #expect(Samples.settings(companyCount: 6).companies.map(\.name) == Samples.companies.map(\.name))
}

@Test func samplesOpenMondayToFridayInAuckland() {
    let mondayMorning = ISO8601DateFormatter().date(from: "2026-01-04T20:41:00Z")! // Monday 09:41 NZDT
    let mondayEvening = ISO8601DateFormatter().date(from: "2026-01-05T06:00:00Z")! // Monday 19:00 NZDT
    let sundayEvening = ISO8601DateFormatter().date(from: "2026-01-04T06:00:00Z")! // Sunday 19:00 NZDT

    let open = DoorHours(settings: Samples.settings, at: mondayMorning)
    #expect(open.mayRing)
    #expect(open.nextOpen == nil)

    #expect(!DoorHours(settings: Samples.settings, at: mondayEvening).mayRing)
    let closed = DoorHours(settings: Samples.settings, at: sundayEvening)
    #expect(!closed.mayRing)
    #expect(closed.nextOpen == ISO8601DateFormatter().date(from: "2026-01-04T19:00:00Z")) // Monday 08:00 NZDT
}

@Test func pretendBellReturnsItsOutcome() async {
    let rang = PretendBell(outcome: .rang)
    let failed = PretendBell(outcome: .failed)
    let none = PretendBell(outcome: .none)
    #expect(await rang.ring(bellID: "bell-1", timeout: .seconds(3)) == .rang)
    #expect(await failed.ring(bellID: "bell-1", timeout: .seconds(3)) == .failed)
    #expect(await none.ring(bellID: "bell-1", timeout: .seconds(3)) == .none)
}

@Test func pretendSystemAnswersItsAnswer() async throws {
    let message = RingMessage(companyID: "marlow-law", rangAt: Date(), bell: .rang)
    for answer in [RingAnswer.waiting, .coming, .cannotCome] {
        let system = PretendSystem(answer: answer)
        #expect(try await system.send(ring: message, id: UUID()) == answer)
        #expect(try await system.answer(ringID: UUID()) == answer)
    }
}
#endif
