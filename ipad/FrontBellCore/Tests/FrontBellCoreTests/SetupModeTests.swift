import Foundation
import Testing
@testable import FrontBellCore

private func modeDirectory() -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent("modes-\(UUID().uuidString)", isDirectory: true)
}

@Test func connectedCompaniesHoursAndLookAreReadOnly() {
    #expect(SettingsArea.allCases.map(\.rawValue) == ["companies", "hours", "look"])
    for area in SettingsArea.allCases {
        #expect(SetupMode.connected.isReadOnly(area))
        #expect(!SetupMode.connected.canEdit(area))
        #expect(!SetupMode.onItsOwn.isReadOnly(area))
        #expect(SetupMode.onItsOwn.canEdit(area))
    }
}

@Test func connectingKeepsOwnSetupLeavingClearsSystemDataAndShowsOwnSetupAgain() async throws {
    let directory = modeDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }

    let storage = InMemoryKeyStorage()
    let time = FakeTime()
    let pin = DoorPIN(keyStorage: storage, time: time)
    try await pin.set("482913")

    let ownStore = OwnSetupStore(directory: directory)
    let ownSetup = OwnSetup(
        buildingName: "Harbour House",
        logoFile: "logo.png",
        timeZone: "Pacific/Auckland",
        companies: [Company(id: "1", name: "Marlow Law", bellID: "bell-1")],
        hours: [OpenHours(day: .mon, from: "08:00", to: "17:00")]
    )
    try await ownStore.save(ownSetup)
    let logoURL = ownStore.fileURL.deletingLastPathComponent().appendingPathComponent("logo.png")
    try Data("picture".utf8).write(to: logoURL)

    let settingsStore = SettingsStore(directory: directory)
    let outbox = DetailsOutbox(keyStorage: storage, directory: directory, time: time)
    let switcher = SetupModeSwitcher(
        keyStorage: storage, ownSetup: ownStore, settings: settingsStore, outbox: outbox
    )

    await switcher.didConnectToSystem()
    #expect(await ownStore.setup == ownSetup)
    #expect(FileManager.default.fileExists(atPath: ownStore.fileURL.path))
    #expect(FileManager.default.fileExists(atPath: logoURL.path))
    #expect(try await pin.isSet())
    #expect(try await pin.verify("482913") == .correct)

    let link = DeviceLinkRecord(address: "system.example", doorName: "Front door", key: "the-key")
    try storage.save(try JSONEncoder().encode(link), for: .deviceLink)
    let client = try SystemClient(
        address: "system.example", key: "the-key",
        transport: FakeTransport { _ in reply(200, json: sampleSettingsJSON) }
    )
    #expect(try await settingsStore.refresh(using: client)?.buildingName == "Harbour House")
    _ = try await outbox.add(VisitorDetails(
        companyID: "1", leftAt: Date(timeIntervalSince1970: 0), name: "Visitor"
    ))
    #expect(await outbox.waitingCount == 1)

    try await switcher.didLeaveSystem()
    #expect(try storage.load(.deviceLink) == nil)
    #expect(await settingsStore.settings == nil)
    #expect(!FileManager.default.fileExists(atPath: AppSupport.file(named: AppSupport.settingsFileName, directory: directory).path))
    #expect(await outbox.waitingCount == 0)
    #expect(try storage.load(.outboxKey) == nil)
    #expect(await ownStore.setup == ownSetup)
    #expect(FileManager.default.fileExists(atPath: ownStore.fileURL.path))
    #expect(FileManager.default.fileExists(atPath: logoURL.path))
    #expect(try await pin.isSet())
    #expect(try await pin.verify("482913") == .correct)
}

@Test func modeSwitcherWorksWithoutAnOutbox() async throws {
    let directory = modeDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let storage = InMemoryKeyStorage()
    let pin = DoorPIN(keyStorage: storage, time: FakeTime())
    try await pin.set("482913")
    let ownStore = OwnSetupStore(directory: directory)
    try await ownStore.save(OwnSetup(buildingName: "Harbour House", timeZone: "Pacific/Auckland"))
    let switcher = SetupModeSwitcher(
        keyStorage: storage, ownSetup: ownStore, settings: SettingsStore(directory: directory), outbox: nil
    )
    await switcher.didConnectToSystem()
    #expect(await ownStore.setup != nil)
    try await switcher.didLeaveSystem()
    #expect(try await pin.verify("482913") == .correct)
}

@MainActor
@Test func successfulDisconnectReturnsSetupAndInvalidatesOldWork() async throws {
    let directory = modeDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let storage = InMemoryKeyStorage()
    let pin = DoorPIN(keyStorage: storage, time: FakeTime())
    try await pin.set("482913")
    let ownStore = OwnSetupStore(directory: directory)
    try await ownStore.save(OwnSetup(buildingName: "Harbour House"))
    let settings = SettingsStore(directory: directory)
    let outbox = DetailsOutbox(keyStorage: storage, directory: directory, time: FakeTime())
    try storage.save(try JSONEncoder().encode(DeviceLinkRecord(address: "system.example", doorName: "Front door", key: "the-key")), for: .deviceLink)
    _ = try await settings.refresh(using: SystemClient(
        address: "system.example", key: "the-key",
        transport: FakeTransport { _ in reply(200, json: sampleSettingsJSON) }
    ))
    _ = try await outbox.add(VisitorDetails(companyID: "1", leftAt: Date(timeIntervalSince1970: 0), name: "Visitor"))

    let lifecycle = ConnectionLifecycle()
    let startedAt = lifecycle.beginConnection()
    let switcher = SetupModeSwitcher(keyStorage: storage, ownSetup: ownStore, settings: settings, outbox: outbox)
    try await switcher.didLeaveSystem()
    let destination = lifecycle.finishLeavingSystem(startedAt: startedAt)

    #expect(destination == .setup(generation: lifecycle.connectionGeneration))
    #expect(try storage.load(.deviceLink) == nil)
    #expect(await settings.settings == nil)
    #expect(await outbox.waitingCount == 0)
    #expect(try await pin.isSet())

    let leaveWithRefresh = lifecycle.beginConnection()
    let refresh = lifecycle.beginSettingsRefresh()
    try await switcher.didLeaveSystem()
    #expect(lifecycle.finishLeavingSystem(startedAt: leaveWithRefresh) == .setup(generation: lifecycle.connectionGeneration))
    #expect(!lifecycle.isCurrent(generation: refresh.generation, refreshSequence: refresh.sequence))

    let staleLeave = lifecycle.beginConnection()
    _ = lifecycle.beginConnection()
    #expect(lifecycle.finishLeavingSystem(startedAt: staleLeave) == nil)
}

/// Key storage whose door link cannot be deleted until it is allowed.
private final class StuckLinkStorage: KeyStorage, @unchecked Sendable {
    private let inner = InMemoryKeyStorage()
    var isStuck = true
    func save(_ data: Data, for key: SecretKey) throws { try inner.save(data, for: key) }
    func load(_ key: SecretKey) throws -> Data? { try inner.load(key) }
    func delete(_ key: SecretKey) throws {
        if isStuck, key == .deviceLink { throw KeyStorageError.keychain(-1) }
        try inner.delete(key)
    }
}

@Test func leavingCanBeRepeatedWhenTheLinkCouldNotBeDeleted() async throws {
    let directory = modeDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let storage = StuckLinkStorage()
    try storage.save(Data("link".utf8), for: .deviceLink)
    let outbox = DetailsOutbox(keyStorage: storage, directory: directory, time: FakeTime())
    _ = try await outbox.add(VisitorDetails(companyID: "1", leftAt: Date(timeIntervalSince1970: 0), name: "Visitor"))
    let switcher = SetupModeSwitcher(
        keyStorage: storage, ownSetup: OwnSetupStore(directory: directory),
        settings: SettingsStore(directory: directory), outbox: outbox
    )
    await #expect(throws: KeyStorageError.self) { try await switcher.didLeaveSystem() }
    #expect(await outbox.waitingCount == 0, "nothing private stays behind without its link")
    #expect(try storage.load(.deviceLink) != nil, "still connected, so leaving can be tried again")
    storage.isStuck = false
    try await switcher.didLeaveSystem()
    #expect(try storage.load(.deviceLink) == nil)
}
