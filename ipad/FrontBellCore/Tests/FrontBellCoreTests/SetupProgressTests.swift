import Foundation
import Testing
@testable import FrontBellCore

@Test func setupProgressStartsAtNameAndLook() {
    let progress = SetupProgress(setup: nil, hasPIN: false)
    #expect(progress.nextStep == .nameAndLook)
    #expect(!progress.hasName)
    #expect(!progress.hasCompany)
    #expect(!progress.hasHours)
    #expect(!progress.hasPIN)
    #expect(!progress.isFinished)
    #expect(progress.companiesWithoutBell.isEmpty)
}

@Test func setupProgressMovesThroughTheThreeSteps() {
    var setup = OwnSetup(buildingName: "Harbour House", timeZone: "Pacific/Auckland")
    var progress = SetupProgress(setup: setup, hasPIN: false)
    #expect(progress.hasName)
    #expect(progress.nextStep == .companiesAndBells)
    #expect(!progress.isFinished)

    setup.companies = [Company(id: "c1", name: "Marlow Law", bellID: "bell-1")]
    progress = SetupProgress(setup: setup, hasPIN: false)
    #expect(progress.hasCompany)
    #expect(progress.nextStep == .hoursAndPIN)

    setup.hours = [OpenHours(day: .mon, from: "08:00", to: "17:00")]
    progress = SetupProgress(setup: setup, hasPIN: false)
    #expect(progress.hasHours)
    #expect(progress.nextStep == .hoursAndPIN)
    #expect(!progress.isFinished)

    progress = SetupProgress(setup: setup, hasPIN: true)
    #expect(progress.hasPIN)
    #expect(progress.nextStep == nil)
    #expect(progress.isFinished)
}

@Test func setupProgressRequiresANameEvenWhenLaterStepsAreFilled() {
    var setup = OwnSetup(
        buildingName: "   ",
        timeZone: "Pacific/Auckland",
        companies: [Company(id: "c1", name: "Marlow Law", bellID: "bell-1")],
        hours: [OpenHours(day: .mon, from: "08:00", to: "17:00")]
    )
    let progress = SetupProgress(setup: setup, hasPIN: true)
    #expect(!progress.hasName)
    #expect(progress.nextStep == .nameAndLook)
    #expect(!progress.isFinished)

    setup.buildingName = "Harbour House"
    let named = SetupProgress(setup: setup, hasPIN: true)
    #expect(named.isFinished)
}

@Test func setupProgressRequiresHoursAndPIN() {
    let setup = OwnSetup(
        buildingName: "Harbour House",
        timeZone: "Pacific/Auckland",
        companies: [Company(id: "c1", name: "Marlow Law", bellID: "bell-1")],
        hours: []
    )
    let noHours = SetupProgress(setup: setup, hasPIN: true)
    #expect(!noHours.hasHours)
    #expect(noHours.nextStep == .hoursAndPIN)
    #expect(!noHours.isFinished)

    var withHours = setup
    withHours.hours = [OpenHours(day: .mon, from: "08:00", to: "17:00")]
    let noPIN = SetupProgress(setup: withHours, hasPIN: false)
    #expect(noPIN.hasHours)
    #expect(noPIN.nextStep == .hoursAndPIN)
    #expect(!noPIN.isFinished)
}

@Test func setupProgressAllowsACompanyWithoutABellButListsIt() {
    let setup = OwnSetup(
        buildingName: "Harbour House",
        timeZone: "Pacific/Auckland",
        companies: [
            Company(id: "c1", name: "Marlow Law", bellID: "bell-1"),
            Company(id: "c2", name: "Kauri Accounting"),
            Company(id: "c3", name: "Harbour Legal", bellID: "  "),
            Company(id: "c4", name: "Bridge Physio", bellID: "bell-4"),
        ],
        hours: [OpenHours(day: .mon, from: "08:00", to: "17:00")]
    )
    let progress = SetupProgress(setup: setup, hasPIN: true)
    #expect(progress.isFinished)
    #expect(progress.nextStep == nil)
    #expect(progress.companiesWithoutBell.map(\.id) == ["c2", "c3"])
}

@Test func setupProgressDescribesCompaniesWithoutBells() {
    let noCompanies = SetupProgress(setup: nil, hasPIN: false)
    #expect(noCompanies.missingBellMessage == nil)

    let oneWithoutBell = OwnSetup(
        buildingName: "Harbour House",
        timeZone: "Pacific/Auckland",
        companies: [
            Company(id: "c1", name: "Marlow Law"),
            Company(id: "c2", name: "Kauri Accounting", bellID: "bell-2"),
            Company(id: "c3", name: "Harbour Legal", bellID: "bell-3"),
        ]
    )
    #expect(SetupProgress(setup: oneWithoutBell, hasPIN: false).missingBellMessage == "1 company has no bell yet.")

    var twoWithoutBell = oneWithoutBell
    twoWithoutBell.companies[1].bellID = nil
    #expect(SetupProgress(setup: twoWithoutBell, hasPIN: false).missingBellMessage == "2 companies have no bell yet.")

    var allWithoutBells = twoWithoutBell
    allWithoutBells.companies[2].bellID = nil
    #expect(SetupProgress(setup: allWithoutBells, hasPIN: false).missingBellMessage == "No company has a bell yet.")

    let allHaveBells = OwnSetup(
        buildingName: "Harbour House",
        timeZone: "Pacific/Auckland",
        companies: [Company(id: "c1", name: "Marlow Law", bellID: "bell-1")]
    )
    #expect(SetupProgress(setup: allHaveBells, hasPIN: false).missingBellMessage == nil)
}
