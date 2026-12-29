import Foundation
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
