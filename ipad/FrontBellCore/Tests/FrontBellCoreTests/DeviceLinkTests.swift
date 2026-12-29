import Foundation
import Testing
@testable import FrontBellCore

private let connectToken = String(repeating: "c", count: 32)
private let deviceKey = String(repeating: "k", count: 32)

private func connectStartJSON(interval: Int = 5, expires: Int = 600) -> String {
    """
    {"code":"123456","claim_token":"\(connectToken)","expires_in":\(expires),"interval_seconds":\(interval)}
    """
}

private let connectDoneJSON = #"{"device_key":"\#(deviceKey)","door_name":"Front door"}"#

@Test func inMemoryKeyStorageKeepsKeysApart() throws {
    let storage = InMemoryKeyStorage()
    #expect(try storage.load(.deviceLink) == nil)
    try storage.save(Data("link".utf8), for: .deviceLink)
    try storage.save(Data("outbox".utf8), for: .outboxKey)
    #expect(try storage.load(.deviceLink) == Data("link".utf8))
    #expect(try storage.load(.outboxKey) == Data("outbox".utf8))
    try storage.save(Data("new".utf8), for: .deviceLink)
    #expect(try storage.load(.deviceLink) == Data("new".utf8))
    try storage.delete(.deviceLink)
    #expect(try storage.load(.deviceLink) == nil)
    #expect(try storage.load(.outboxKey) == Data("outbox".utf8))
}

@Test func connectPollsAtIntervalThenStoresTheLink() async throws {
    let transport = FakeTransport(handlers: [
        { _ in reply(201, json: connectStartJSON(interval: 5)) },
        { _ in reply(202) },
        { _ in reply(200, json: connectDoneJSON) }
    ])
    let time = FakeTime()
    let storage = InMemoryKeyStorage()
    let link = DeviceLink(keyStorage: storage, time: time, transport: transport)
    let codes = LockedBox<[ConnectStart]>([])
    let outcome = try await link.connect(address: "system.example") { start in
        codes.update { $0.append(start) }
    }
    #expect(outcome == .approved(doorName: "Front door"))
    #expect(codes.get().map(\.code) == ["123456"])
    #expect(time.sleeps.map(seconds) == [5, 5])

    let requests = await transport.requests
    #expect(requests.map(\.method) == ["POST", "POST", "POST"])
    #expect(requests[0].url.absoluteString == "https://system.example/front-bell/v1/connect")
    #expect(requests[1].url.absoluteString == "https://system.example/front-bell/v1/connect/claim")
    #expect(bodyJSON(requests[1])["claim_token"] as? String == connectToken)

    let record = try await link.stored()
    #expect(record == DeviceLinkRecord(address: "system.example", doorName: "Front door", key: deviceKey))
    #expect(!String(describing: outcome).contains(deviceKey))
    #expect(!String(describing: record).contains(deviceKey))
}

@Test func connectExpiresWhenTheCodeRunsOut() async throws {
    let transport = FakeTransport(handlers: [
        { _ in reply(201, json: connectStartJSON(interval: 5)) },
        { _ in reply(410) }
    ])
    let storage = InMemoryKeyStorage()
    let link = DeviceLink(keyStorage: storage, time: FakeTime(), transport: transport)
    #expect(try await link.connect(address: "system.example") == .expired)
    #expect(try await link.stored() == nil)
}

@Test func connectExpiresAfterExpiresIn() async throws {
    let transport = FakeTransport(handlers: [
        { _ in reply(201, json: connectStartJSON(interval: 30, expires: 600)) },
        { _ in reply(202) }
    ])
    let time = FakeTime()
    let link = DeviceLink(keyStorage: InMemoryKeyStorage(), time: time, transport: transport)
    #expect(try await link.connect(address: "system.example") == .expired)
    #expect(time.sleeps.map(seconds) == Array(repeating: 30, count: 20))
}

@Test func connectCanBeCancelledFromTheCodeCallback() async throws {
    let transport = FakeTransport { _ in reply(201, json: connectStartJSON()) }
    let storage = InMemoryKeyStorage()
    let link = DeviceLink(keyStorage: storage, time: FakeTime(), transport: transport)
    let outcome = try await link.connect(address: "system.example") { _ in
        await link.cancel()
    }
    #expect(outcome == .cancelled)
    #expect(await transport.requests.count == 1)
    #expect(try await link.stored() == nil)
}

@Test func connectCanBeCancelledWhileWaiting() async throws {
    let transport = FakeTransport { _ in reply(201, json: connectStartJSON()) }
    let time = FakeTime()
    time.setSleepError(CancellationError())
    let link = DeviceLink(keyStorage: InMemoryKeyStorage(), time: time, transport: transport)
    #expect(try await link.connect(address: "system.example") == .cancelled)
    #expect(await transport.requests.count == 1)
    #expect(try await link.stored() == nil)
}

@Test func connectHonoursRetryAfterAndUnavailable() async throws {
    let transport = FakeTransport(handlers: [
        { _ in reply(201, json: connectStartJSON(interval: 5)) },
        { _ in reply(429, headers: ["Retry-After": "20"]) },
        { _ in throw URLError(.notConnectedToInternet) },
        { _ in reply(200, json: connectDoneJSON) }
    ])
    let time = FakeTime()
    let link = DeviceLink(keyStorage: InMemoryKeyStorage(), time: time, transport: transport)
    #expect(try await link.connect(address: "system.example") == .approved(doorName: "Front door"))
    #expect(time.sleeps.map(seconds) == [5, 20, 5])
}

@Test func connectRefusesUnsafeAddress() async {
    let link = DeviceLink(keyStorage: InMemoryKeyStorage(), time: FakeTime(), transport: FakeTransport { _ in reply(201) })
    await #expect(throws: SystemError.invalid) {
        _ = try await link.connect(address: "http://system.example")
    }
}

@Test func storedLinkSurvivesAFreshDeviceLinkAndCanBeForgotten() async throws {
    let storage = InMemoryKeyStorage()
    let transport = FakeTransport(handlers: [
        { _ in reply(201, json: connectStartJSON()) },
        { _ in reply(200, json: connectDoneJSON) }
    ])
    let first = DeviceLink(keyStorage: storage, time: FakeTime(), transport: transport)
    _ = try await first.connect(address: "https://system.example/")

    let second = DeviceLink(keyStorage: storage, time: FakeTime(), transport: FakeTransport { _ in reply(204) })
    #expect(try await second.stored()?.doorName == "Front door")
    #expect(try await second.stored()?.address == "https://system.example/")
    try await second.forget()
    #expect(try await second.stored() == nil)

    try storage.save(Data("not json".utf8), for: .deviceLink)
    #expect(try await second.stored() == nil)
    #expect(try storage.load(.deviceLink) == nil)
}

@Test func modeAtStartUsesStoredLink() async throws {
    let storage = InMemoryKeyStorage()
    let link = DeviceLink(keyStorage: storage, time: FakeTime(), transport: FakeTransport { _ in reply(204) })
    #expect(try await link.modeAtStart() == .onItsOwn)
    try storage.save(try JSONEncoder().encode(DeviceLinkRecord(
        address: "system.example", doorName: "Harbour House", key: String(repeating: "k", count: 32)
    )), for: .deviceLink)
    #expect(try await link.modeAtStart() == .connected)
}
