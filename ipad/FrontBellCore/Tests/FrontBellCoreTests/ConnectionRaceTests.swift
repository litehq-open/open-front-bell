import Foundation
import Testing
@testable import FrontBellCore

private let raceConnectToken = String(repeating: "c", count: 32)
private let raceDeviceKey = String(repeating: "k", count: 32)
private let raceStartJSON = """
{"code":"123456","claim_token":"\(raceConnectToken)","expires_in":600,"interval_seconds":5}
"""
private let raceDoneJSON = #"{"device_key":"\#(raceDeviceKey)","door_name":"Front door"}"#

private func raceTemporaryDirectory() -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent("race-\(UUID().uuidString)", isDirectory: true)
}

/// A transport that records requests and holds each reply until the test releases it.
private actor RaceHeldTransport: HTTPTransport {
    private(set) var requests: [HTTPRequest] = []
    private var pending: [Int: CheckedContinuation<HTTPReply, Error>] = [:]
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func execute(_ request: HTTPRequest, timeout: TimeInterval) async throws -> HTTPReply {
        let index = requests.count
        requests.append(request)
        let waiting = waiters
        waiters.removeAll()
        for waiter in waiting { waiter.resume() }
        return try await withCheckedThrowingContinuation { continuation in
            pending[index] = continuation
        }
    }

    func waitForRequest(_ index: Int) async {
        while requests.count <= index {
            await withCheckedContinuation { continuation in
                waiters.append(continuation)
            }
        }
    }

    func release(_ index: Int, with reply: HTTPReply) {
        pending.removeValue(forKey: index)?.resume(returning: reply)
    }
}

@Test func settingsStoreDoesNotSaveSettingsArrivingAfterSwitchOff() async throws {
    let directory = raceTemporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let settingsFile = AppSupport.file(named: AppSupport.settingsFileName, directory: directory)
    try Data(sampleSettingsJSON.utf8).write(to: settingsFile)

    let storage = InMemoryKeyStorage()
    let link = DeviceLinkRecord(address: "system.example", doorName: "Front door", key: "key")
    try storage.save(try JSONEncoder().encode(link), for: .deviceLink)
    let store = SettingsStore(directory: directory)
    #expect(await store.settings?.buildingName == "Harbour House")
    let outbox = DetailsOutbox(keyStorage: storage, directory: directory, time: FakeTime())
    let cleanup = ConnectionCleanup(keyStorage: storage, settings: store, outbox: outbox)

    let transport = RaceHeldTransport()
    let client = try SystemClient(address: "system.example", key: "key", transport: transport)
    let refresh = Task { try await store.refresh(using: client) }
    await transport.waitForRequest(0)

    await cleanup.switchedOff()
    #expect(await store.settings == nil)
    #expect(!FileManager.default.fileExists(atPath: settingsFile.path))

    let updated = sampleSettingsJSON.replacingOccurrences(of: "Harbour House", with: "Harbour House East")
    await transport.release(0, with: reply(200, json: updated, headers: ["ETag": "\"two\""]))

    let result = try await refresh.value
    #expect(result == nil)
    #expect(await store.settings == nil)
    #expect(!FileManager.default.fileExists(atPath: settingsFile.path))
    #expect(await SettingsStore(directory: directory).settings == nil)
    #expect(try storage.load(.deviceLink) == nil)
}

@Test func deviceLinkDoesNotStoreKeyWhenCancelledWhileClaimIsWaiting() async throws {
    let transport = RaceHeldTransport()
    let storage = InMemoryKeyStorage()
    let link = DeviceLink(keyStorage: storage, time: FakeTime(), transport: transport)

    let connect = Task { try await link.connect(address: "system.example") }
    await transport.waitForRequest(0)
    await transport.release(0, with: reply(201, json: raceStartJSON))
    await transport.waitForRequest(1)

    await link.cancel()
    await transport.release(1, with: reply(200, json: raceDoneJSON))

    #expect(try await connect.value == .cancelled)
    #expect(try await link.stored() == nil)
    #expect(try storage.load(.deviceLink) == nil)
}

@Test func systemClientIgnoresAStaleSuccessAfterSwitchOff() async throws {
    let directory = raceTemporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let storage = InMemoryKeyStorage()
    let link = DeviceLinkRecord(address: "system.example", doorName: "Front door", key: "key")
    try storage.save(try JSONEncoder().encode(link), for: .deviceLink)
    let store = SettingsStore(directory: directory)
    let outbox = DetailsOutbox(keyStorage: storage, directory: directory, time: FakeTime())
    let cleanup = ConnectionCleanup(keyStorage: storage, settings: store, outbox: outbox)

    let transport = RaceHeldTransport()
    let client = try SystemClient(
        address: "system.example", key: "the-key", transport: transport,
        onSwitchedOff: { await cleanup.switchedOff() }
    )

    let staleSettings = Task { try await client.settings() }
    await transport.waitForRequest(0)
    let switchedOffCall = Task { try await client.health(HealthMessage(appVersion: "1.0", bells: [])) }
    await transport.waitForRequest(1)

    await transport.release(1, with: reply(401))
    await #expect(throws: SystemError.switchedOff) {
        _ = try await switchedOffCall.value
    }

    await transport.release(0, with: reply(200, json: sampleSettingsJSON))
    await #expect(throws: SystemError.switchedOff) {
        _ = try await staleSettings.value
    }
    #expect(try storage.load(.deviceLink) == nil)
    #expect(await store.settings == nil)
}
