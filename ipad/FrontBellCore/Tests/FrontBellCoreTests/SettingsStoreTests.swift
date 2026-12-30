import Foundation
import Testing
@testable import FrontBellCore

private func temporaryDirectory() -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent("settings-\(UUID().uuidString)", isDirectory: true)
}

private func settingsClient(_ transport: any HTTPTransport, key: String? = "key") throws -> SystemClient {
    try SystemClient(address: "system.example", key: key, transport: transport)
}

private func badSettings() -> [String] {
    let base = sampleSettingsJSON
    return [
        base.replacingOccurrences(of: #""companies""#, with: #""color":"red","companies""#),
        base.replacingOccurrences(of: #""companies""#, with: #""logo_url":"http://system.example/logo.png","companies""#),
        base.replacingOccurrences(of: #""companies""#, with: #""wait_seconds":5,"companies""#),
        base.replacingOccurrences(of: "Pacific/Auckland", with: "Mars/Olympus"),
        base.replacingOccurrences(of: "Marlow Law", with: String(repeating: "A", count: 81)),
        base.replacingOccurrences(of: #""companies""#, with: #""closed_dates":["2026-02-30"],"companies""#),
        base.replacingOccurrences(of: #""from":"08:00","to":"17:00""#, with: #""from":"17:00","to":"08:00""#),
        base.replacingOccurrences(of: "Harbour House", with: "")
    ]
}

private actor HeldFirstSettingsTransport: HTTPTransport {
    private let older: HTTPReply
    private let newer: HTTPReply
    private var calls = 0
    private var firstStarted: CheckedContinuation<Void, Never>?
    private var firstReply: CheckedContinuation<HTTPReply, Never>?

    init(older: HTTPReply, newer: HTTPReply) {
        self.older = older
        self.newer = newer
    }

    func execute(_ request: HTTPRequest, timeout: TimeInterval) async throws -> HTTPReply {
        calls += 1
        if calls == 1 {
            firstStarted?.resume()
            firstStarted = nil
            return await withCheckedContinuation { firstReply = $0 }
        }
        return newer
    }

    func waitForFirstRequest() async {
        guard calls == 0 else { return }
        await withCheckedContinuation { firstStarted = $0 }
    }

    func releaseFirstRequest() {
        firstReply?.resume(returning: older)
        firstReply = nil
    }
}

@Test func settingsStoreAcceptsUnknownMostShownAndBadCommonCompanyIds() async throws {
    let directory = temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = SettingsStore(directory: directory)
    let companies = (1...10).map { #"{"id":"c\#($0)","name":"Company \#($0)"}"# }.joined(separator: ",")
    let json = """
    {"building_name":"Harbour House","time_zone":"Pacific/Auckland","hours":[{"day":"mon","from":"08:00","to":"17:00"}],
     "most_shown":5,"common_company_ids":["c1","missing","c1","c2","c3","c4","c5","c6","c7","c8","c9",""],
     "companies":[\(companies)]}
    """
    let client = try settingsClient(FakeTransport { _ in reply(200, json: json) })
    let loaded = try await store.refresh(using: client)
    #expect(loaded?.buildingName == "Harbour House")
    #expect(loaded?.shownLimit == 12)
    #expect(loaded?.commonCompanies.map(\.id) == ["c1", "c2", "c3", "c4", "c5", "c6", "c7", "c8"])
}

@Test func settingsStoreKeepsLastGoodCopyOnDisk() async throws {
    let directory = temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = SettingsStore(directory: directory)
    let first = sampleSettingsJSON
    let second = sampleSettingsJSON.replacingOccurrences(of: "Harbour House", with: "Harbour House East")
    let transport = FakeTransport(handlers: [
        { _ in reply(200, json: first, headers: ["ETag": "\"one\""]) },
        { _ in reply(200, json: second, headers: ["ETag": "\"two\""]) }
    ])
    let client = try settingsClient(transport)

    let loaded = try await store.refresh(using: client)
    #expect(loaded?.buildingName == "Harbour House")
    #expect(await store.settings == loaded)

    let reopened = SettingsStore(directory: directory)
    #expect(await reopened.settings?.buildingName == "Harbour House")

    let changed = try await reopened.refresh(using: client)
    #expect(changed?.buildingName == "Harbour House East")
    #expect(await reopened.settings?.buildingName == "Harbour House East")

    let afterRestart = SettingsStore(directory: directory)
    #expect(await afterRestart.settings?.buildingName == "Harbour House East")
}

@Test func settingsStoreIgnoresOlderRefreshThatFinishesLast() async throws {
    let directory = temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let older = sampleSettingsJSON
    let newer = sampleSettingsJSON.replacingOccurrences(of: "Harbour House", with: "Harbour House East")
    let transport = HeldFirstSettingsTransport(older: reply(200, json: older), newer: reply(200, json: newer))
    let client = try settingsClient(transport)
    let store = SettingsStore(directory: directory)

    let firstRefresh = Task { try await store.refresh(using: client) }
    await transport.waitForFirstRequest()
    let second = try await store.refresh(using: client)
    #expect(second?.buildingName == "Harbour House East")

    await transport.releaseFirstRequest()
    let lateFirst = try await firstRefresh.value
    #expect(lateFirst?.buildingName == "Harbour House East")
    #expect(await store.settings?.buildingName == "Harbour House East")
    #expect(await SettingsStore(directory: directory).settings?.buildingName == "Harbour House East")
}

@Test func settingsStoreFallsBackWhenConnectionIsDown() async throws {
    let directory = temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = SettingsStore(directory: directory)
    let transport = FakeTransport(handlers: [
        { _ in reply(200, json: sampleSettingsJSON) },
        { _ in throw URLError(.notConnectedToInternet) },
        { _ in reply(429, headers: ["Retry-After": "30"]) }
    ])
    let client = try settingsClient(transport)

    let good = try await store.refresh(using: client)
    #expect(good?.buildingName == "Harbour House")
    #expect(try await store.refresh(using: client) == good)
    #expect(try await store.refresh(using: client) == good)
    #expect(await transport.requests.count == 3)

    let emptyDirectory = temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: emptyDirectory) }
    let emptyStore = SettingsStore(directory: emptyDirectory)
    let offline = try settingsClient(FakeTransport { _ in throw URLError(.notConnectedToInternet) })
    #expect(try await emptyStore.refresh(using: offline) == nil)
}

@Test func settingsStoreRejectsSettingsThatBreakGuideLimitsAndKeepsOldCopy() async throws {
    let directory = temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = SettingsStore(directory: directory)
    let goodClient = try settingsClient(FakeTransport { _ in reply(200, json: sampleSettingsJSON) })
    let good = try await store.refresh(using: goodClient)
    #expect(good?.buildingName == "Harbour House")

    for json in badSettings() {
        let client = try settingsClient(FakeTransport { _ in reply(200, json: json) })
        await #expect(throws: SystemError.invalid) {
            _ = try await store.refresh(using: client)
        }
        #expect(await store.settings?.buildingName == "Harbour House")
        let reopened = SettingsStore(directory: directory)
        #expect(await reopened.settings?.buildingName == "Harbour House")
    }
}

@Test func settingsStoreKeepsCopyWhenNothingChanged() async throws {
    let directory = temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = SettingsStore(directory: directory)
    let transport = FakeTransport(handlers: [
        { _ in reply(200, json: sampleSettingsJSON, headers: ["ETag": "\"one\""]) },
        { _ in reply(304) }
    ])
    let client = try settingsClient(transport)
    let first = try await store.refresh(using: client)
    let second = try await store.refresh(using: client)
    #expect(first?.buildingName == "Harbour House")
    #expect(second == first)
}

@Test func settingsStoreDeletesUnreadableOrInvalidFileAndCarriesOn() async throws {
    let directory = temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let file = AppSupport.file(named: AppSupport.settingsFileName, directory: directory)

    try Data("not json".utf8).write(to: file)
    let corrupt = SettingsStore(directory: directory)
    #expect(await corrupt.settings == nil)
    #expect(!FileManager.default.fileExists(atPath: file.path))

    let invalid = sampleSettingsJSON.replacingOccurrences(of: #""companies""#, with: #""color":"red","companies""#)
    try Data(invalid.utf8).write(to: file)
    let outOfLimits = SettingsStore(directory: directory)
    #expect(await outOfLimits.settings == nil)
    #expect(!FileManager.default.fileExists(atPath: file.path))

    let client = try settingsClient(FakeTransport { _ in reply(200, json: sampleSettingsJSON) })
    #expect(try await outOfLimits.refresh(using: client)?.buildingName == "Harbour House")
}

@Test func settingsStoreForgetsCopy() async throws {
    let directory = temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = SettingsStore(directory: directory)
    let client = try settingsClient(FakeTransport { _ in reply(200, json: sampleSettingsJSON) })
    _ = try await store.refresh(using: client)

    await store.forget()
    #expect(await store.settings == nil)
    #expect(!FileManager.default.fileExists(atPath: AppSupport.file(named: AppSupport.settingsFileName, directory: directory).path))
    #expect(await SettingsStore(directory: directory).settings == nil)
}

@Test func settingsStoreIsClearedWhenSwitchedOffDuringRefresh() async throws {
    let directory = temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = SettingsStore(directory: directory)
    let goodClient = try settingsClient(FakeTransport { _ in reply(200, json: sampleSettingsJSON) })
    _ = try await store.refresh(using: goodClient)
    #expect(await store.settings != nil)

    let storage = InMemoryKeyStorage()
    try storage.save(Data("link".utf8), for: .deviceLink)
    let outbox = DetailsOutbox(keyStorage: storage, directory: directory, time: FakeTime())
    let cleanup = ConnectionCleanup(keyStorage: storage, settings: store, outbox: outbox)
    let transport = FakeTransport { _ in reply(401) }
    let client = try SystemClient(
        address: "system.example", key: "the-key", transport: transport,
        onSwitchedOff: { await cleanup.switchedOff() }
    )
    await #expect(throws: SystemError.switchedOff) {
        _ = try await store.refresh(using: client)
    }
    #expect(await store.settings == nil)
    #expect(!FileManager.default.fileExists(atPath: AppSupport.file(named: AppSupport.settingsFileName, directory: directory).path))
    #expect(try storage.load(.deviceLink) == nil)
}
