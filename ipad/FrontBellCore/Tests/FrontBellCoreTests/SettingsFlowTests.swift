import Foundation
import Observation
import Testing
@testable import FrontBellCore

private actor SettingsTestStore: SetupStoring {
    var setup: OwnSetup?
    var fails = false
    init(_ setup: OwnSetup, fails: Bool = false) { self.setup = setup; self.fails = fails }
    func save(_ newSetup: OwnSetup) throws { if fails { throw OwnSetupError.invalid }; setup = newSetup }
    func forget() {}
}

@MainActor
@Test func settingsNotifiesObserversWhenAFoundAccountStopsShowingFields() async {
    let key = InMemoryKeyStorage()
    let setup = OwnSetup(buildingName: "Harbour House")
    let flow = SettingsFlow(
        setup: setup,
        store: SettingsTestStore(setup),
        pin: DoorPIN(keyStorage: key),
        keyStorage: key,
        findBells: { _ in [SetupBell(id: "bell-a", name: "Bell A")] }
    )
    let changed = LockedBox(false)

    withObservationTracking {
        _ = flow.showsBellAccountFields
    } onChange: {
        changed.set(true)
    }

    await flow.findBells(account: TapoAccount(email: "bells@example.com", password: "sample-password"))

    #expect(changed.get())
    #expect(!flow.showsBellAccountFields)
}

@MainActor
@Test func settingsFindsWithTypedAccountSavesOnlyItsHashAndAllowsAnotherAccount() async throws {
    let key = InMemoryKeyStorage()
    let setup = OwnSetup(buildingName: "Harbour House")
    let requested = LockedBox<TapoAccount?>(nil)
    let flow = SettingsFlow(
        setup: setup,
        store: SettingsTestStore(setup),
        pin: DoorPIN(keyStorage: key),
        keyStorage: key,
        findBells: { account in
            requested.set(account)
            return [SetupBell(id: "bell-a", name: "Bell A")]
        }
    )
    #expect(!flow.hasBellAccount)
    #expect(flow.showsBellAccountFields)

    let account = TapoAccount(email: "bells@example.com", password: "sample-password")
    await flow.findBells(account: account)

    #expect(flow.foundBells == [SetupBell(id: "bell-a", name: "Bell A")])
    #expect(requested.get() == account)
    #expect(try key.load(.bellAccount) == account.storedHash)
    #expect(flow.hasBellAccount)
    #expect(!flow.showsBellAccountFields)

    flow.useAnotherBellAccount()
    #expect(flow.showsBellAccountFields)
    let other = TapoAccount(email: "other@example.com", password: "another-sample-password")
    await flow.findBells(account: other)
    #expect(requested.get() == other)
    #expect(try key.load(.bellAccount) == other.storedHash)
    #expect(!flow.showsBellAccountFields)
}

@MainActor
@Test func settingsWrongTypedAccountKeepsSavedAccount() async throws {
    let key = InMemoryKeyStorage()
    let oldAccount = TapoAccount(email: "old@example.com", password: "old-sample-password")
    try oldAccount.save(to: key)
    let setup = OwnSetup(buildingName: "Harbour House")
    let flow = SettingsFlow(
        setup: setup,
        store: SettingsTestStore(setup),
        pin: DoorPIN(keyStorage: key),
        keyStorage: key,
        findBells: { _ in throw TapoBellError.wrongSignIn }
    )

    await flow.findBells(account: TapoAccount(email: "bells@example.com", password: "sample-password"))

    #expect(try TapoAccount.load(from: key) == oldAccount)
    #expect(flow.hasBellAccount)
    #expect(flow.showsBellAccountFields)
    #expect(flow.bellProblem == .wrongEmailOrPassword)
    #expect(flow.bellAccountKeptMessage == "The bells keep using the saved bell account.")
}

@MainActor
@Test func settingsNoBellsFoundKeepsSavedAccount() async throws {
    let key = InMemoryKeyStorage()
    let oldAccount = TapoAccount(email: "old@example.com", password: "old-sample-password")
    try oldAccount.save(to: key)
    let setup = OwnSetup(buildingName: "Harbour House")
    let flow = SettingsFlow(
        setup: setup,
        store: SettingsTestStore(setup),
        pin: DoorPIN(keyStorage: key),
        keyStorage: key,
        findBells: { _ in [] }
    )

    flow.useAnotherBellAccount()
    await flow.findBells(account: TapoAccount(email: "bells@example.com", password: "sample-password"))

    #expect(try TapoAccount.load(from: key) == oldAccount)
    #expect(flow.hasBellAccount)
    #expect(flow.bellProblem == .noneFound)
    #expect(flow.bellAccountKeptMessage == "The bells keep using the saved bell account.")
    #expect(flow.isEnteringAnotherBellAccount)
    #expect(flow.showsBellAccountFields)
    #expect(flow.foundBells.isEmpty)
}

@MainActor
@Test func settingsFirstAccountWithNoBellsFoundStoresNothing() async throws {
    let key = InMemoryKeyStorage()
    let setup = OwnSetup(buildingName: "Harbour House")
    let flow = SettingsFlow(
        setup: setup,
        store: SettingsTestStore(setup),
        pin: DoorPIN(keyStorage: key),
        keyStorage: key,
        findBells: { _ in [] }
    )

    await flow.findBells(account: TapoAccount(email: "bells@example.com", password: "sample-password"))

    #expect(try key.load(.bellAccount) == nil)
    #expect(!flow.hasBellAccount)
    #expect(flow.showsBellAccountFields)
    #expect(flow.bellProblem == .noneFound)
    #expect(flow.bellAccountKeptMessage == nil)
    #expect(flow.foundBells.isEmpty)
}

@MainActor
@Test func settingsNetworkFailureKeepsSavedAccount() async throws {
    let key = InMemoryKeyStorage()
    let oldAccount = TapoAccount(email: "old@example.com", password: "old-sample-password")
    try oldAccount.save(to: key)
    let setup = OwnSetup(buildingName: "Harbour House")
    let flow = SettingsFlow(
        setup: setup,
        store: SettingsTestStore(setup),
        pin: DoorPIN(keyStorage: key),
        keyStorage: key,
        findBells: { _ in throw URLError(.notConnectedToInternet) }
    )

    await flow.findBells(account: TapoAccount(email: "bells@example.com", password: "sample-password"))

    #expect(try TapoAccount.load(from: key) == oldAccount)
    #expect(flow.hasBellAccount)
    #expect(flow.bellProblem == .failed)
    #expect(flow.bellAccountKeptMessage == "The bells keep using the saved bell account.")
}

@MainActor
@Test func settingsSuccessfulTypedAccountReplacesSavedAccount() async throws {
    let key = InMemoryKeyStorage()
    try TapoAccount(email: "old@example.com", password: "old-sample-password").save(to: key)
    let setup = OwnSetup(buildingName: "Harbour House")
    let flow = SettingsFlow(
        setup: setup,
        store: SettingsTestStore(setup),
        pin: DoorPIN(keyStorage: key),
        keyStorage: key,
        findBells: { _ in [SetupBell(id: "bell-a", name: "Bell A")] }
    )
    let newAccount = TapoAccount(email: "bells@example.com", password: "sample-password")

    await flow.findBells(account: newAccount)

    #expect(try key.load(.bellAccount) == newAccount.storedHash)
    #expect(flow.hasBellAccount)
    #expect(!flow.showsBellAccountFields)
    #expect(flow.bellAccountKeptMessage == nil)
    #expect(flow.foundBells == [SetupBell(id: "bell-a", name: "Bell A")])
}

@MainActor
@Test func settingsFirstWrongTypedAccountStoresNothing() async throws {
    let key = InMemoryKeyStorage()
    let setup = OwnSetup(buildingName: "Harbour House")
    let flow = SettingsFlow(
        setup: setup,
        store: SettingsTestStore(setup),
        pin: DoorPIN(keyStorage: key),
        keyStorage: key,
        findBells: { _ in throw TapoBellError.wrongSignIn }
    )

    await flow.findBells(account: TapoAccount(email: "bells@example.com", password: "sample-password"))

    #expect(try key.load(.bellAccount) == nil)
    #expect(!flow.hasBellAccount)
    #expect(flow.showsBellAccountFields)
    #expect(flow.bellAccountKeptMessage == nil)
}

@MainActor
@Test func settingsShowsAccountFieldsAfterRefusedSavedAccountAndWithoutAnAccountReportsProblem() async throws {
    let key = InMemoryKeyStorage()
    let setup = OwnSetup(buildingName: "Harbour House")
    let wrong = SettingsFlow(
        setup: setup,
        store: SettingsTestStore(setup),
        pin: DoorPIN(keyStorage: key),
        keyStorage: key,
        findBells: { _ in throw TapoBellError.wrongSignIn }
    )
    await wrong.findBells(account: TapoAccount(email: "bells@example.com", password: "sample-password"))
    #expect(wrong.bellProblem == .wrongEmailOrPassword)
    #expect(wrong.showsBellAccountFields)

    let locked = SettingsFlow(
        setup: setup,
        store: SettingsTestStore(setup),
        pin: DoorPIN(keyStorage: key),
        keyStorage: key,
        findBells: { _ in throw TapoBellError.locked }
    )
    await locked.findBells(account: TapoAccount(email: "bells@example.com", password: "sample-password"))
    #expect(locked.bellProblem == .locked)
    #expect(locked.showsBellAccountFields)

    let empty = SettingsFlow(setup: setup, store: SettingsTestStore(setup), pin: DoorPIN(keyStorage: key))
    try TapoAccount.remove(from: key)
    await empty.findBells()
    #expect(empty.bellProblem == .failed)
    #expect(empty.showsBellAccountFields)
}

/// Holds every save until the test lets it go, like a slow disk.
private actor SlowSettingsStore: SetupStoring {
    private(set) var setup: OwnSetup?
    private var held: [CheckedContinuation<Void, Never>] = []
    private var isOpen = false

    init(_ setup: OwnSetup) { self.setup = setup }

    var waitingSaves: Int { held.count }

    func save(_ newSetup: OwnSetup) async throws {
        if !isOpen { await withCheckedContinuation { held.append($0) } }
        setup = newSetup
    }

    func letSavesGo() {
        isOpen = true
        for save in held { save.resume() }
        held = []
    }

    func forget() { setup = nil }
}

/// Holds the first save until a second edit is queued, then refuses it.
private actor FirstSaveFailsSettingsStore: SetupStoring {
    private(set) var setup: OwnSetup?
    private(set) var attempts: [OwnSetup] = []
    private var firstSave: CheckedContinuation<Void, Never>?

    init(_ setup: OwnSetup) { self.setup = setup }

    func save(_ newSetup: OwnSetup) async throws {
        attempts.append(newSetup)
        if attempts.count == 1 {
            await withCheckedContinuation { firstSave = $0 }
            throw OwnSetupError.invalid
        }
        setup = newSetup
    }

    var isHoldingFirstSave: Bool { firstSave != nil }
    func refuseFirstSave() { firstSave?.resume(); firstSave = nil }
    func forget() async { setup = nil }
}

@MainActor
@Test func settingsKeepsBothCompaniesWhenTheSecondIsAddedBeforeTheFirstIsSaved() async throws {
    let pin = DoorPIN(keyStorage: InMemoryKeyStorage(), time: FakeTime())
    try await pin.set("482913")
    let initial = OwnSetup(buildingName: "Harbour House", companies: [Company(id: "one", name: "Marlow Law")])
    let store = SlowSettingsStore(initial)
    let flow = SettingsFlow(setup: initial, store: store, pin: pin)
    #expect(await flow.unlock("482913") == .open)

    let first = Task { await flow.edit(SetupEditing.addCompany(id: "two", name: "Kauri Accounting", to: flow.setup)) }
    while await store.waitingSaves == 0 { await Task.yield() }
    let second = Task { await flow.edit(SetupEditing.addCompany(id: "three", name: "Bridge Physio", to: flow.setup)) }
    await settle()
    // Done, or the idle limit, may close Settings while the edits wait. They still count.
    flow.close()
    await store.letSavesGo()

    #expect(await first.value == nil)
    #expect(await second.value == nil)
    await flow.waitForEdits()
    #expect(flow.setup.companies.map(\.id) == ["one", "two", "three"])
    #expect(await store.setup?.companies.map(\.id) == ["one", "two", "three"])
}

@MainActor
@Test func settingsRunsQueuedEditAfterFirstSaveFails() async throws {
    let pin = DoorPIN(keyStorage: InMemoryKeyStorage(), time: FakeTime())
    try await pin.set("482913")
    let initial = OwnSetup(buildingName: "Harbour House")
    let store = FirstSaveFailsSettingsStore(initial)
    let flow = SettingsFlow(setup: initial, store: store, pin: pin)
    #expect(await flow.unlock("482913") == .open)

    let first = Task { await flow.edit { $0.buildingName = "Harbour House East" } }
    while !(await store.isHoldingFirstSave) { await Task.yield() }
    let second = Task {
        await flow.edit(SetupEditing.addCompany(id: "one", name: "Marlow Law", to: flow.setup))
    }
    await settle()
    #expect(await store.attempts.count == 1)
    await store.refuseFirstSave()

    #expect(await first.value == false)
    #expect(await second.value == nil)
    await flow.waitForEdits()
    #expect(await store.attempts.map(\.buildingName) == ["Harbour House East", "Harbour House"])
    #expect(flow.setup.buildingName == "Harbour House")
    #expect(flow.setup.companies.map(\.id) == ["one"])
    #expect(await store.setup?.companies.map(\.id) == ["one"])
}

@MainActor
@Test func settingsGateLockoutReopenEditsAndPinChange() async throws {
    let key = InMemoryKeyStorage()
    let time = FakeTime()
    let doorPIN = DoorPIN(keyStorage: key, time: time)
    try await doorPIN.set("482913")
    let initial = OwnSetup(buildingName: "Harbour House", companies: [Company(id: "one", name: "Northlight Studio")])
    let store = SettingsTestStore(initial)
    let flow = SettingsFlow(setup: initial, store: store, pin: doorPIN)
    #expect(await flow.unlock("111111") == .wrong(triesLeft: 4))
    #expect(flow.message == "Wrong PIN. 4 tries left.")
    #expect(await flow.unlock("482913") == .open)
    #expect(await flow.edit { $0.buildingName = "Harbour House East" })
    #expect(await store.setup?.buildingName == "Harbour House East")
    #expect(await flow.changePIN("395827", confirmation: "395827") == nil)
    #expect(try await doorPIN.verify("395827") == .correct)
}

@MainActor
@Test func lockoutSurvivesSettingsReopenAndFailedSaveIsNotApplied() async throws {
    let key = InMemoryKeyStorage()
    let time = FakeTime()
    let doorPIN = DoorPIN(keyStorage: key, time: time)
    try await doorPIN.set("482913")
    let initial = OwnSetup(buildingName: "Harbour House")
    let store = SettingsTestStore(initial, fails: true)
    let first = SettingsFlow(setup: initial, store: store, pin: doorPIN)
    for _ in 0..<5 { _ = await first.unlock("111111") }
    #expect(first.gate == .waiting(seconds: 60))
    let reopened = SettingsFlow(setup: initial, store: store, pin: DoorPIN(keyStorage: key, time: time))
    await reopened.refreshWait()
    #expect(reopened.gate == .waiting(seconds: 60))
    time.advance(by: 60)
    await reopened.refreshWait()
    #expect(reopened.gate == .locked)
    #expect(await reopened.unlock("482913") == .open)
    #expect(!(await reopened.edit { $0.buildingName = "Harbour House East" }))
    #expect(reopened.message == "Your changes could not be saved. Try again.")
    #expect(reopened.setup.buildingName == "Harbour House")
}

@MainActor
@Test func settingsPinChangeUsesSetupRules() async throws {
    let key = InMemoryKeyStorage()
    let doorPIN = DoorPIN(keyStorage: key, time: FakeTime())
    try await doorPIN.set("482913")
    let setup = OwnSetup(buildingName: "Harbour House")
    let flow = SettingsFlow(setup: setup, store: SettingsTestStore(setup), pin: doorPIN)
    _ = await flow.unlock("482913")
    #expect(await flow.changePIN("111111", confirmation: "111111") == "Choose 6 numbers that are harder to guess.")
    #expect(await flow.changePIN("395827", confirmation: "395826") == "The two PINs do not match. Type the same 6 numbers twice.")
}

@MainActor
@Test func settingsCanChangePINtwiceWithoutUsingATry() async throws {
    let key = InMemoryKeyStorage()
    let doorPIN = DoorPIN(keyStorage: key, time: FakeTime())
    try await doorPIN.set("482913")
    let setup = OwnSetup(buildingName: "Harbour House")
    let flow = SettingsFlow(setup: setup, store: SettingsTestStore(setup), pin: doorPIN)
    #expect(await flow.unlock("482913") == .open)

    #expect(await flow.changePIN("395827", confirmation: "395827") == nil)
    #expect(await flow.changePIN("746205", confirmation: "746205") == nil)
    #expect(try await doorPIN.verify("746205") == .correct)
    #expect(try await doorPIN.verify("111111") == .wrong(remainingTries: 4))
}

@MainActor
@Test func connectedSettingsAreReadOnly() async throws {
    let key = InMemoryKeyStorage()
    let doorPIN = DoorPIN(keyStorage: key, time: FakeTime())
    try await doorPIN.set("482913")
    let setup = OwnSetup(buildingName: "Harbour House")
    let flow = SettingsFlow(setup: setup, store: SettingsTestStore(setup), pin: doorPIN, mode: .connected)
    _ = await flow.unlock("482913")
    #expect(!(await flow.edit { $0.buildingName = "Harbour House East" }))
    #expect(flow.setup.buildingName == "Harbour House")
}

@MainActor
@Test func connectedSettingsCanSaveOnlyTheLocalRingLength() async throws {
    let key = InMemoryKeyStorage()
    let pin = DoorPIN(keyStorage: key, time: FakeTime())
    try await pin.set("482913")
    let initial = OwnSetup(buildingName: "Harbour House", ringSeconds: 5)
    let store = SettingsTestStore(initial)
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("ring-flow-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: directory) }
    let ringStore = RingLengthStore(directory: directory)
    let flow = SettingsFlow(setup: initial, store: store, pin: pin, mode: .connected, ringLengthStore: ringStore)
    _ = await flow.unlock("482913")

    #expect(await flow.setRingSeconds(10))
    #expect(flow.setup.ringSeconds == 10)
    #expect(await ringStore.seconds() == 10)
    #expect(!(await flow.edit { $0.buildingName = "Harbour House East" }))
    #expect(!(await flow.edit { $0.companies.append(Company(id: "one", name: "Northlight Studio")) }))
    #expect(flow.setup.buildingName == "Harbour House")
    #expect(flow.setup.companies.isEmpty)
    #expect(await store.setup?.buildingName == "Harbour House")
    #expect(await store.setup?.companies.isEmpty == true)
}

@MainActor
@Test func settingsCanSaveAnOfferedRingLength() async throws {
    let time = FakeTime()
    let pin = DoorPIN(keyStorage: InMemoryKeyStorage(), time: time)
    try await pin.set("482913")
    let initial = OwnSetup(buildingName: "Harbour House", ringSeconds: 5)
    let store = SettingsTestStore(initial)
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent("ring-flow-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: directory) }
    let ringStore = RingLengthStore(directory: directory)
    let flow = SettingsFlow(setup: initial, store: store, pin: pin, time: time, ringLengthStore: ringStore)
    #expect(await flow.unlock("482913") == .open)

    #expect(await flow.setRingSeconds(10))
    #expect(flow.setup.ringSeconds == 10)
    #expect(await ringStore.seconds() == 10)
}

@MainActor
@Test func settingsIdleClosesPINAndTouchResetsThirtySeconds() async throws {
    let time = FakeTime()
    let setup = OwnSetup(buildingName: "Harbour House")
    let pin = DoorPIN(keyStorage: InMemoryKeyStorage(), time: time)
    try await pin.set("482913")
    let flow = SettingsFlow(setup: setup, store: SettingsTestStore(setup), pin: pin, time: time)
    time.advance(by: 29)
    #expect(!flow.checkIdle())
    flow.touch()
    time.advance(by: 29)
    #expect(!flow.checkIdle())
    time.advance(by: 1)
    #expect(flow.checkIdle())
    #expect(flow.isClosed)
}

@MainActor
@Test func settingsIdleClosesOpenSettingsAndTouchResetsTwoMinutes() async throws {
    let time = FakeTime()
    let setup = OwnSetup(buildingName: "Harbour House")
    let pin = DoorPIN(keyStorage: InMemoryKeyStorage(), time: time)
    try await pin.set("482913")
    let flow = SettingsFlow(setup: setup, store: SettingsTestStore(setup), pin: pin, time: time)
    #expect(await flow.unlock("482913") == .open)
    time.advance(by: 119)
    #expect(!flow.checkIdle())
    flow.touch()
    time.advance(by: 119)
    #expect(!flow.checkIdle())
    time.advance(by: 1)
    #expect(flow.checkIdle())
    #expect(flow.isClosed)
}

@MainActor
@Test func backgroundCloseWorksFromPINAndSettings() async throws {
    let time = FakeTime()
    let setup = OwnSetup(buildingName: "Harbour House")
    let pin = DoorPIN(keyStorage: InMemoryKeyStorage(), time: time)
    try await pin.set("482913")
    let locked = SettingsFlow(setup: setup, store: SettingsTestStore(setup), pin: pin, time: time)
    locked.close()
    #expect(locked.isClosed)
    #expect(locked.gate == .locked)
    let open = SettingsFlow(setup: setup, store: SettingsTestStore(setup), pin: pin, time: time)
    #expect(await open.unlock("482913") == .open)
    open.close()
    #expect(open.isClosed)
    #expect(open.gate == .locked)
}

@MainActor
@Test func combinedCompanyEditSavesTogetherAndRefusalLeavesBothFieldsUnchanged() async throws {
    let time = FakeTime()
    let pin = DoorPIN(keyStorage: InMemoryKeyStorage(), time: time)
    try await pin.set("482913")
    let initial = OwnSetup(buildingName: "Harbour House", companies: [Company(id: "one", name: "Northlight Studio", whereToFind: "Suite 1")])
    let flow = SettingsFlow(setup: initial, store: SettingsTestStore(initial), pin: pin, time: time)
    #expect(await flow.unlock("482913") == .open)
    #expect(await flow.edit(SetupEditing.editCompany(id: "one", name: "Northlight Workshop", whereToFind: "Suite 2", in: flow.setup)) == nil)
    #expect(flow.setup.companies[0].name == "Northlight Workshop")
    #expect(flow.setup.companies[0].whereToFind == "Suite 2")
    let refused = await flow.edit(SetupEditing.editCompany(id: "one", name: "Northlight Studio East", whereToFind: String(repeating: "w", count: 81), in: flow.setup))
    #expect(refused == SetupProblem.whereTooLong.message)
    #expect(flow.setup.companies[0].name == "Northlight Workshop")
    #expect(flow.setup.companies[0].whereToFind == "Suite 2")
}
