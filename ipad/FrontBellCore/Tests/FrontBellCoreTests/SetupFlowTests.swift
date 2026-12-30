import Foundation
import Testing
@testable import FrontBellCore

private let accountEmail = "bells@example.com"
private let accountPassword = "sample-password"
private let goodPIN = "482913"

private func temporaryDirectory() -> URL {
    FileManager.default.temporaryDirectory
        .appendingPathComponent("setup-flow-\(UUID().uuidString)", isDirectory: true)
}

private struct FlowParts {
    let flow: SetupFlow
    let store: OwnSetupStore
    let keyStorage: InMemoryKeyStorage
    let pin: DoorPIN
}

@MainActor
private func makeFlow(
    directory: URL = temporaryDirectory(),
    keyStorage: InMemoryKeyStorage = InMemoryKeyStorage(),
    pin: DoorPIN? = nil,
    bells: [SetupBell] = [],
    findError: TapoBellError? = nil,
    testOutcome: BellOutcome = .rang,
    localNetworkDenied: Bool = false,
    finderCalls: LockedBox<Int> = LockedBox(0),
    tested: LockedBox<[String]> = LockedBox([])
) -> FlowParts {
    let store = OwnSetupStore(directory: directory)
    let pin = pin ?? DoorPIN(keyStorage: keyStorage, time: FakeTime())
    let flow = SetupFlow(
        store: store,
        pin: pin,
        keyStorage: keyStorage,
        findBells: { _ in
            finderCalls.update { $0 += 1 }
            if let findError { throw findError }
            return bells
        },
        testBell: { id in
            tested.update { $0.append(id) }
            return testOutcome
        },
        localNetworkDenied: { localNetworkDenied }
    )
    return FlowParts(flow: flow, store: store, keyStorage: keyStorage, pin: pin)
}

@MainActor
@Test func startOffersOnItsOwnOrConnectedAndNoticeGoesBack() async {
    let parts = makeFlow()
    await parts.flow.open()

    #expect(parts.flow.screen == .start)
    #expect(parts.flow.setup.timeZone == TimeZone.current.identifier)
    #expect(parts.flow.progress.nextStep == .nameAndLook)
    #expect(parts.flow.setup.hours.isEmpty)

    parts.flow.showConnectNotice()
    #expect(parts.flow.screen == .connectNotice)
    parts.flow.backFromConnectNotice()
    #expect(parts.flow.screen == .start)

    parts.flow.useOnItsOwn()
    #expect(parts.flow.screen == .step(.nameAndLook))
}

@MainActor
@Test func stepOneNeedsANameAndSavesEveryValidEditAtOnce() async throws {
    let parts = makeFlow()
    await parts.flow.open()
    parts.flow.useOnItsOwn()

    parts.flow.setWelcome("Welcome to Harbour House")
    await parts.flow.advance()
    #expect(parts.flow.screen == .step(.nameAndLook))
    await parts.flow.waitForPendingSaves()
    #expect(await parts.store.setup == nil)

    parts.flow.setBuildingName("Harbour House")
    await parts.flow.waitForPendingSaves()
    #expect(await parts.store.setup?.buildingName == "Harbour House")
    #expect(await parts.store.setup?.welcome == "Welcome to Harbour House")

    parts.flow.setColor("#123456")
    await parts.flow.waitForPendingSaves()
    #expect(await parts.store.setup?.color == "#123456")

    parts.flow.setWelcome("Hello")
    await parts.flow.waitForPendingSaves()
    #expect(await parts.store.setup?.welcome == "Hello")

    parts.flow.setNotice("Please sign in at reception.")
    await parts.flow.waitForPendingSaves()
    #expect(await parts.store.setup?.notice == "Please sign in at reception.")

    parts.flow.setTimeZone("Pacific/Auckland")
    await parts.flow.waitForPendingSaves()
    #expect(await parts.store.setup?.timeZone == "Pacific/Auckland")

    parts.flow.setTimeZone("Not/AZone")
    #expect(parts.flow.setup.timeZone == "Pacific/Auckland")

    parts.flow.setBuildingName(String(repeating: "a", count: 81))
    #expect(!parts.flow.canContinue(from: .nameAndLook))
    await parts.flow.waitForPendingSaves()
    #expect(await parts.store.setup?.buildingName == "Harbour House")
    parts.flow.setBuildingName("Harbour House")
    #expect(parts.flow.canContinue(from: .nameAndLook))

    await parts.flow.advance()
    #expect(parts.flow.screen == .step(.companiesAndBells))
}

@MainActor
@Test func advanceWaitsForQueuedSaveBeforeMovingOn() async throws {
    let parts = makeFlow()
    await parts.flow.open()
    parts.flow.useOnItsOwn()
    parts.flow.setBuildingName("Harbour House")

    await parts.flow.advance()
    #expect(parts.flow.screen == .step(.companiesAndBells))
    #expect(await parts.store.setup?.buildingName == "Harbour House")
}

private actor FailingSetupStore: SetupStoring {
    var setup: OwnSetup? { nil }

    func save(_ newSetup: OwnSetup) async throws {
        throw OwnSetupError.invalid
    }

    func forget() async {}
}

private actor GatedSetupStore: SetupStoring {
    private var saved: OwnSetup?
    private var waiting: CheckedContinuation<Void, Never>?
    private var isOpen = false

    var setup: OwnSetup? { saved }

    func save(_ newSetup: OwnSetup) async throws {
        if !isOpen {
            await withCheckedContinuation { continuation in
                waiting = continuation
            }
        }
        saved = newSetup
    }

    func open() {
        isOpen = true
        waiting?.resume()
        waiting = nil
    }

    func forget() async {
        saved = nil
    }
}

@MainActor
private func makeFlow(setupStore: any SetupStoring) -> SetupFlow {
    let keyStorage = InMemoryKeyStorage()
    let pin = DoorPIN(keyStorage: keyStorage, time: FakeTime())
    return SetupFlow(
        store: setupStore,
        pin: pin,
        keyStorage: keyStorage,
        findBells: { _ in [] },
        testBell: { _ in .rang }
    )
}

@MainActor
@Test func failedSaveStaysOnTheSameStepAndShowsTheSaveMessage() async {
    let flow = makeFlow(setupStore: FailingSetupStore())
    await flow.open()
    flow.useOnItsOwn()
    flow.setBuildingName("Harbour House")

    await flow.advance()

    #expect(flow.screen == .step(.nameAndLook))
    #expect(flow.saveProblem == "Your changes could not be saved. Try again.")
    #expect(flow.savedSetup == nil)
}

@MainActor
@Test func secondAdvanceWhileSaveIsPendingDoesNothing() async {
    let store = GatedSetupStore()
    let flow = makeFlow(setupStore: store)
    await flow.open()
    flow.useOnItsOwn()
    flow.setBuildingName("Harbour House")

    let first = Task { await flow.advance() }
    for _ in 0..<1000 {
        if flow.isAdvancing { break }
        await Task.yield()
    }
    #expect(flow.isAdvancing)

    await flow.advance()
    #expect(flow.screen == .step(.nameAndLook))
    #expect(flow.isAdvancing)

    await store.open()
    await first.value
    #expect(flow.screen == .step(.companiesAndBells))
    #expect(await store.setup?.buildingName == "Harbour House")
}

@Test func pickerValuesKeepTheStoredFormats() {
    let utc = TimeZone(identifier: "UTC")!
    let auckland = TimeZone(identifier: "Pacific/Auckland")!
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = utc
    let morning = calendar.date(
        from: DateComponents(year: 2026, month: 12, day: 26, hour: 9, minute: 5)
    )!
    let evening = calendar.date(
        from: DateComponents(year: 2026, month: 12, day: 26, hour: 17, minute: 0)
    )!
    let newYear = calendar.date(
        from: DateComponents(year: 2027, month: 1, day: 1, hour: 12, minute: 0)
    )!

    #expect(SetupFieldValues.timeText(from: morning, timeZone: utc) == "09:05")
    #expect(SetupFieldValues.timeText(from: evening, timeZone: utc) == "17:00")
    #expect(SetupFieldValues.timeText(from: morning, timeZone: auckland) == "22:05")
    #expect(SetupFieldValues.dateText(from: newYear, timeZone: utc) == "2027-01-01")
    #expect(SetupFieldValues.dateText(from: newYear, timeZone: auckland) == "2027-01-02")
}

@MainActor
@Test func launchContinuesAtTheNextStepOfASavedSetup() async throws {
    let nameOnly = OwnSetup(buildingName: "Harbour House", timeZone: "Pacific/Auckland")
    let nameStore = OwnSetupStore(directory: temporaryDirectory())
    try await nameStore.save(nameOnly)
    let nameFlow = makeFlow(directory: nameStore.fileURL.deletingLastPathComponent())
    await nameFlow.flow.open()
    #expect(nameFlow.flow.screen == .step(.companiesAndBells))

    var withCompany = nameOnly
    withCompany.companies = [Company(id: "c1", name: "Northwind Studio")]
    let companyStore = OwnSetupStore(directory: temporaryDirectory())
    try await companyStore.save(withCompany)
    let companyFlow = makeFlow(directory: companyStore.fileURL.deletingLastPathComponent())
    await companyFlow.flow.open()
    #expect(companyFlow.flow.screen == .step(.hoursAndPIN))

    var withHours = withCompany
    withHours.hours = [OpenHours(day: .mon, from: "09:00", to: "17:00")]
    let hoursStore = OwnSetupStore(directory: temporaryDirectory())
    try await hoursStore.save(withHours)
    let hoursFlow = makeFlow(directory: hoursStore.fileURL.deletingLastPathComponent())
    await hoursFlow.flow.open()
    #expect(hoursFlow.flow.screen == .step(.hoursAndPIN))
    #expect(!hoursFlow.flow.progress.isFinished)
}

@MainActor
@Test func finishedSetupOpensAtReadyAndTheFrontDoor() async throws {
    let parts = makeFlow()
    await parts.flow.open()
    parts.flow.setBuildingName("Harbour House")
    #expect(parts.flow.addCompany(name: "Northwind Studio") == nil)
    #expect(parts.flow.addOfferedHours(for: .mon) == nil)
    #expect(await parts.flow.setPIN(goodPIN, confirmation: goodPIN) == nil)
    await parts.flow.waitForPendingSaves()

    #expect(parts.flow.progress.isFinished)
    await parts.flow.advance()
    #expect(parts.flow.screen == .ready)
    await parts.flow.openFrontDoor()
    #expect(parts.flow.opensVisitor)

    let launchedAgain = makeFlow(
        directory: parts.store.fileURL.deletingLastPathComponent(),
        keyStorage: parts.keyStorage,
        pin: parts.pin
    )
    await launchedAgain.flow.open()
    #expect(launchedAgain.flow.screen == .ready)
    #expect(launchedAgain.flow.progress.isFinished)
    #expect(!launchedAgain.flow.opensVisitor)

    await launchedAgain.flow.openFrontDoor()
    #expect(launchedAgain.flow.opensVisitor)
    let saved = try #require(await launchedAgain.store.setup)
    #expect(saved.buildingName == "Harbour House")
    #expect(saved.companies.first?.name == "Northwind Studio")
    #expect(saved.hours == [OpenHours(day: .mon, from: "09:00", to: "17:00")])
}

@MainActor
@Test func findingBellsKeepsTheAccountForNextTimeAndListsThemByName() async throws {
    let parts = makeFlow(bells: [
        SetupBell(id: "bell-c", name: "Bell C"),
        SetupBell(id: "bell-a", name: "Bell A"),
        SetupBell(id: "bell-b", name: "Bell B"),
    ])
    await parts.flow.open()
    let account = TapoAccount(email: accountEmail, password: accountPassword)

    await parts.flow.findBells(account: account)

    #expect(parts.flow.bellProblem == nil)
    #expect(parts.flow.foundBells.map(\.name) == ["Bell A", "Bell B", "Bell C"])
    #expect(parts.flow.hasTriedFindingBells)

    let stored = try #require(try parts.keyStorage.load(.bellAccount))
    #expect(stored == account.storedHash)
    for key in SecretKey.allCases where key != .bellAccount {
        #expect(try parts.keyStorage.load(key) == nil, "\(key)")
    }
    await parts.flow.waitForPendingSaves()
    #expect(await parts.store.setup == nil)
    #expect(parts.flow.saveProblem == nil)
}

@MainActor
@Test func findingBellsExplainsEachPlainProblem() async {
    let account = TapoAccount(email: accountEmail, password: accountPassword)

    let wrong = makeFlow(findError: .wrongSignIn)
    await wrong.flow.findBells(account: account)
    #expect(wrong.flow.bellProblem == .wrongEmailOrPassword)
    #expect(wrong.flow.foundBells.isEmpty)
    #expect(SetupBellProblem.wrongEmailOrPassword.message == "Wrong email or password.")

    let locked = makeFlow(findError: .locked)
    await locked.flow.findBells(account: account)
    #expect(locked.flow.bellProblem == .locked)
    #expect(SetupBellProblem.locked.message
        == "Turn on Third-Party Compatibility in the Tapo app, then restart the bell.")

    let none = makeFlow(bells: [])
    await none.flow.findBells(account: account)
    #expect(none.flow.bellProblem == .noneFound)
    #expect(SetupBellProblem.noneFound.message
        == "Check the bells are plugged in and on the same Wi-Fi as this iPad.")

    let calls = LockedBox(0)
    let denied = makeFlow(localNetworkDenied: true, finderCalls: calls)
    await denied.flow.findBells(account: account)
    #expect(denied.flow.bellProblem == .localNetworkDenied)
    #expect(calls.get() == 0)
    #expect(SetupBellProblem.localNetworkDenied.message.contains("Settings"))
    #expect(SetupBellProblem.localNetworkDenied.message.contains("Local Network"))
}

@MainActor
@Test func testingABellRingsOnlyThatBellAndReportsItsOutcome() async {
    let tested = LockedBox<[String]>([])
    let parts = makeFlow(
        bells: [SetupBell(id: "bell-a", name: "Bell A")],
        testOutcome: .failed,
        tested: tested
    )
    await parts.flow.open()
    await parts.flow.findBells(
        account: TapoAccount(email: accountEmail, password: accountPassword)
    )

    let outcome = await parts.flow.testBell("bell-a")
    #expect(outcome == .failed)
    #expect(tested.get() == ["bell-a"])
    #expect(parts.flow.lastTestedBellID == "bell-a")
    #expect(parts.flow.lastTestOutcome == .failed)
    #expect(parts.flow.testingBellID == nil)
}

@MainActor
@Test func skippingBellsStillLetsTheOwnerAddCompanies() async {
    let parts = makeFlow()
    await parts.flow.open()
    parts.flow.setBuildingName("Harbour House")
    await parts.flow.advance()

    parts.flow.skipBellsForNow()
    #expect(parts.flow.bellsSkipped)
    #expect(parts.flow.bellProblem == nil)

    #expect(parts.flow.addCompany(name: "Northwind Studio", whereToFind: "Suite 2") == nil)
    let company = parts.flow.setup.companies[0]
    #expect(parts.flow.companyBellLabel(company) == "No bell yet")
    #expect(parts.flow.progress.companiesWithoutBell.map(\.id) == [company.id])
    #expect(parts.flow.canContinue(from: .companiesAndBells))
    await parts.flow.advance()
    #expect(parts.flow.screen == .step(.hoursAndPIN))
}

@MainActor
@Test func hoursStepCanReturnToCompaniesAndBellsWithoutLosingSavedSetup() async throws {
    let parts = makeFlow()
    await parts.flow.open()
    parts.flow.setBuildingName("Harbour House")
    await parts.flow.advance()
    parts.flow.skipBellsForNow()
    #expect(parts.flow.addCompany(name: "Northwind Studio", whereToFind: "Suite 2") == nil)
    await parts.flow.advance()
    #expect(parts.flow.screen == .step(.hoursAndPIN))
    #expect(parts.flow.progress.companiesWithoutBell.count == 1)

    #expect(parts.flow.addOfferedHours(for: .mon) == nil)
    await parts.flow.waitForPendingSaves()
    await parts.flow.goToCompaniesAndBells()

    #expect(parts.flow.screen == .step(.companiesAndBells))
    #expect(parts.flow.setup.buildingName == "Harbour House")
    #expect(parts.flow.setup.companies.map(\.name) == ["Northwind Studio"])
    #expect(parts.flow.setup.hours == [OpenHours(day: .mon, from: "09:00", to: "17:00")])
    #expect(await parts.store.setup == parts.flow.setup)
}

@MainActor
@Test func companiesAddRenameRemoveAndNameTheirBell() async throws {
    let parts = makeFlow(bells: [
        SetupBell(id: "bell-a", name: "Bell A"),
        SetupBell(id: "bell-b", name: "Bell B"),
    ])
    await parts.flow.open()
    parts.flow.setBuildingName("Harbour House")
    await parts.flow.findBells(
        account: TapoAccount(email: accountEmail, password: accountPassword)
    )

    #expect(parts.flow.addCompany(
        name: "Northwind Studio", whereToFind: "Suite 2", bellID: "bell-a"
    ) == nil)
    let first = parts.flow.setup.companies[0]
    #expect(parts.flow.companyBellLabel(first) == "Bell A")
    #expect(parts.flow.progress.companiesWithoutBell.isEmpty)

    #expect(parts.flow.addCompany(name: "northwind studio") == .duplicateCompanyName(
        existingID: first.id, existingName: "Northwind Studio"
    ))
    #expect(parts.flow.addCompany(name: "Harbour Legal", bellID: "bell-a")
        == .bellUsedBy(companyID: first.id, companyName: "Northwind Studio"))

    #expect(parts.flow.addCompany(name: "Harbour Legal", whereToFind: "Suite 4") == nil)
    let second = parts.flow.setup.companies[1]
    #expect(parts.flow.companyBellLabel(second) == "No bell yet")

    let firstChoices = parts.flow.bellChoices(for: first.id)
    #expect(firstChoices.first { $0.id == "bell-a" }?.isAvailable == true)
    #expect(firstChoices.first { $0.id == "bell-a" }?.usedByCompanyName == nil)
    let secondChoices = parts.flow.bellChoices(for: second.id)
    let used = secondChoices.first { $0.id == "bell-a" }
    #expect(used?.isAvailable == false)
    #expect(used?.usedByCompanyName == "Northwind Studio")
    #expect(secondChoices.first { $0.id == "bell-b" }?.isAvailable == true)

    #expect(parts.flow.assignBell("bell-a", to: second.id)
        == .bellUsedBy(companyID: first.id, companyName: "Northwind Studio"))
    #expect(parts.flow.assignBell("bell-b", to: second.id) == nil)
    #expect(parts.flow.companyBellLabel(parts.flow.setup.companies[1]) == "Bell B")

    #expect(parts.flow.renameCompany(id: first.id, to: "Northwind Studio Ltd") == nil)
    #expect(parts.flow.renameCompany(id: first.id, to: "Harbour Legal")
        == .duplicateCompanyName(existingID: second.id, existingName: "Harbour Legal"))
    await parts.flow.waitForPendingSaves()
    #expect(await parts.store.setup?.companies.first?.name == "Northwind Studio Ltd")

    #expect(parts.flow.removeCompany(id: first.id) == nil)
    #expect(parts.flow.setup.companies.map(\.id) == [second.id])
    #expect(parts.flow.removeCompany(id: first.id) == .companyNotFound(id: first.id))
    await parts.flow.waitForPendingSaves()
    #expect(await parts.store.setup?.companies.count == 1)
}

@MainActor
@Test func threeHundredCompaniesFitAndTheNextIsRefused() async throws {
    let parts = makeFlow()
    await parts.flow.open()
    parts.flow.setBuildingName("Harbour House")

    for number in 1...300 {
        #expect(parts.flow.addCompany(name: "Company \(number)") == nil)
    }
    #expect(parts.flow.setup.companies.count == 300)
    #expect(parts.flow.addCompany(name: "Company 301") == .tooManyCompanies)
    #expect(parts.flow.setup.companies.count == 300)
    await parts.flow.waitForPendingSaves()
    #expect(await parts.store.setup?.companies.count == 300)
}

@MainActor
@Test func offeredHoursAndClosedDatesWaitForATapAndSave() async throws {
    let parts = makeFlow()
    await parts.flow.open()
    parts.flow.setBuildingName("Harbour House")
    await parts.flow.advance()
    await parts.flow.advance()

    #expect(parts.flow.offeredHours == [
        OpenHours(day: .mon, from: "09:00", to: "17:00"),
        OpenHours(day: .tue, from: "09:00", to: "17:00"),
        OpenHours(day: .wed, from: "09:00", to: "17:00"),
        OpenHours(day: .thu, from: "09:00", to: "17:00"),
        OpenHours(day: .fri, from: "09:00", to: "17:00"),
    ])
    await parts.flow.waitForPendingSaves()
    #expect(await parts.store.setup?.hours == [])
    #expect(parts.flow.setup.hours.isEmpty)

    #expect(parts.flow.addOfferedHours(for: .mon) == nil)
    #expect(parts.flow.setup.hours == [OpenHours(day: .mon, from: "09:00", to: "17:00")])
    #expect(parts.flow.addOfferedHours(for: .mon) == .hoursOverlap(
        day: .mon, from: "09:00", to: "17:00"
    ))
    #expect(parts.flow.addHours(day: .sat, from: "10:00", to: "13:00") == nil)
    #expect(parts.flow.addHours(day: .sun, from: "17:00", to: "09:00")
        == .endNotAfterStart(from: "17:00", to: "09:00"))
    await parts.flow.waitForPendingSaves()
    #expect(await parts.store.setup?.hours.count == 2)

    #expect(parts.flow.addClosedDate("2026-12-25") == nil)
    #expect(parts.flow.addClosedDate("2026-12-25") == .duplicateClosedDate("2026-12-25"))
    #expect(parts.flow.addClosedDate("2026-02-30") == .invalidClosedDate("2026-02-30"))
    await parts.flow.waitForPendingSaves()
    #expect(await parts.store.setup?.closedDates == ["2026-12-25"])

    let saturdayIndex = try #require(parts.flow.setup.hours.firstIndex { $0.day == .sat })
    #expect(parts.flow.removeHours(at: saturdayIndex) == nil)
    #expect(parts.flow.removeClosedDate("2026-12-25") == nil)
    await parts.flow.waitForPendingSaves()
    #expect(await parts.store.setup?.hours == [OpenHours(day: .mon, from: "09:00", to: "17:00")])
    #expect(await parts.store.setup?.closedDates == [])
}

@MainActor
@Test func pinIsTypedTwiceAndMustBeStrongBeforeFinishing() async throws {
    let parts = makeFlow()
    await parts.flow.open()
    parts.flow.setBuildingName("Harbour House")
    #expect(parts.flow.addCompany(name: "Northwind Studio") == nil)
    #expect(parts.flow.addOfferedHours(for: .mon) == nil)
    await parts.flow.advance()
    await parts.flow.advance()
    #expect(parts.flow.screen == .step(.hoursAndPIN))

    let mismatch = await parts.flow.setPIN(goodPIN, confirmation: "482914")
    #expect(mismatch != nil)
    #expect(!parts.flow.hasPIN)
    #expect(!parts.flow.progress.isFinished)

    let weak = await parts.flow.setPIN("123456", confirmation: "123456")
    #expect(weak != nil)
    #expect(!parts.flow.hasPIN)

    #expect(await parts.flow.setPIN(goodPIN, confirmation: goodPIN) == nil)
    #expect(parts.flow.hasPIN)
    #expect(parts.flow.progress.isFinished)
    #expect(try await parts.pin.isSet())
    #expect(try await parts.pin.verify(goodPIN) == .correct)
    #expect(await parts.flow.setPIN("918273", confirmation: "918273") != nil)

    let refusesPIN = parts.flow.canContinue(from: .hoursAndPIN)
    #expect(refusesPIN)
    await parts.flow.advance()
    #expect(parts.flow.screen == .ready)

    let setupFile = try Data(contentsOf: parts.store.fileURL)
    #expect(setupFile.range(of: Data(goodPIN.utf8)) == nil)
}

@MainActor
@Test func hoursAndPINAreBothNeededToGoOn() async {
    let parts = makeFlow()
    await parts.flow.open()
    parts.flow.setBuildingName("Harbour House")
    #expect(parts.flow.addCompany(name: "Northwind Studio") == nil)
    await parts.flow.advance()
    await parts.flow.advance()
    #expect(parts.flow.screen == .step(.hoursAndPIN))
    #expect(!parts.flow.canContinue(from: .hoursAndPIN))

    #expect(parts.flow.addOfferedHours(for: .mon) == nil)
    #expect(!parts.flow.canContinue(from: .hoursAndPIN))
    await parts.flow.advance()
    #expect(parts.flow.screen == .step(.hoursAndPIN))
}
