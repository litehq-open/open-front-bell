import Foundation
import Testing
@testable import FrontBellCore

/// The files and keys written by the app before the connection work. An iPad that
/// is already on a wall must open them after the update, so this text never changes.
private let ownSetupFile = ##"{"buildingName":"Harbour House","closedDates":["2026-12-25"],"color":"#0F6B4C","companies":[{"bell_id":"bell-1","id":"marlow","name":"Marlow Law","where":"Suite 1"},{"id":"kauri","name":"Kauri Accounting"}],"hours":[{"day":"mon","from":"08:00","to":"17:00"}],"logoFile":"logo.png","mostShown":12,"mostVisitedIDs":["marlow"],"notice":"Welcome","ringSeconds":10,"timeZone":"Pacific\/Auckland","version":1,"waitSeconds":45}"##
private let settingsFile = #"{"ask":{"email":"optional","enabled":true,"message":"off","phone":"required"},"building_name":"Harbour House","companies":[{"bell_id":"bell-1","id":"marlow","name":"Marlow Law","where":"Suite 1"}],"hours":[{"day":"mon","from":"08:00","to":"17:00"}],"time_zone":"Pacific\/Auckland","wait_seconds":45}"#
private let linkFile = #"{"address":"system.example","doorName":"Front door","key":"kkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkk"}"#
private let bellBookFile = #"[{"address":"10.0.0.10","id":"bell-1"}]"#

@Test func aSetupSavedBeforeThisUpdateStillOpens() async throws {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("saved-by-main-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    try Data(ownSetupFile.utf8).write(to: directory.appendingPathComponent("own-setup.json"))
    try Data(settingsFile.utf8).write(to: directory.appendingPathComponent("settings.json"))
    try Data("10".utf8).write(to: directory.appendingPathComponent("ring-length.json"))
    let storage = InMemoryKeyStorage()
    try storage.save(Data(linkFile.utf8), for: .deviceLink)
    try storage.save(Data(bellBookFile.utf8), for: .bellBook)
    try storage.save(Data(repeating: 7, count: 32), for: .bellAccount)

    let store = OwnSetupStore(directory: directory)
    let setup = try #require(await store.setup)
    #expect(setup.buildingName == "Harbour House")
    #expect(setup.logoFile == "logo.png")
    #expect(setup.companies.map(\.bellID) == ["bell-1", nil])
    #expect(setup.closedDates == ["2026-12-25"])
    #expect(!FileManager.default.fileExists(atPath: store.asideURL.path))
    #expect(try Data(contentsOf: store.fileURL) == Data(ownSetupFile.utf8))
    #expect(await RingLengthStore(directory: directory).seconds(migrating: 3) == 10)

    let settings = try #require(await SettingsStore(directory: directory).settings)
    #expect(settings.companies.first?.bellID == "bell-1")
    #expect(settings.ask?.phone == .required)

    #expect(try await DeviceLink(keyStorage: storage).stored()?.doorName == "Front door")
    let account = try #require(try TapoAccount.load(from: storage))
    let finder = BellFinder(account: account, keyStorage: storage)
    #expect(try await finder.savedBells().map(\.id) == ["bell-1"])
    // Names were not kept before: the bell has none yet, and that is no problem.
    #expect(await BellNames(directory: directory).name(for: "bell-1") == nil)
}

/// Going from on its own to connected: the account and the bells stay.
@Test func connectingKeepsTheBellAccountAndTheBells() async throws {
    let storage = InMemoryKeyStorage()
    try storage.save(Data(bellBookFile.utf8), for: .bellBook)
    try storage.save(Data(repeating: 7, count: 32), for: .bellAccount)
    let transport = FakeTransport { request in
        request.url.path.hasSuffix("/claim")
            ? reply(200, json: #"{"device_key":"\#(String(repeating: "k", count: 32))","door_name":"Front door"}"#)
            : reply(201, json: #"{"code":"731204","claim_token":"\#(String(repeating: "c", count: 32))","expires_in":600,"interval_seconds":2}"#)
    }
    let link = DeviceLink(keyStorage: storage, time: FakeTime(), transport: transport)
    #expect(try await link.connect(address: "system.example") == .approved(doorName: "Front door"))
    #expect(try storage.load(.bellBook) == Data(bellBookFile.utf8))
    #expect(try storage.load(.bellAccount) == Data(repeating: 7, count: 32))
    #expect(ConnectionWords.keepsBells == "This iPad keeps its bell account and its bells, and the companies will come from the system.")
}
