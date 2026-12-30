import Foundation
import Testing
@testable import FrontBellCore

@Test func bellHealthUsesPreparationSuccessAsReachable() async {
    let reachable = await HealthScheduler.bellHealth(bellID: "bell-one", name: "Bell A") {}
    let offline = await HealthScheduler.bellHealth(bellID: "bell-two", name: "Bell B") {
        throw SystemError.unavailable
    }
    #expect(reachable.reachable)
    #expect(!offline.reachable)
}

@Test func healthTickReportsWaitingDetailsAndReachableBellsThenFlushesOutbox() async throws {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("health-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: directory) }

    let time = FakeTime()
    let transport = FakeTransport { request in
        if request.url.path.hasSuffix("/health") { return reply(204) }
        if request.url.path.contains("/details/") { return reply(204) }
        return reply(404)
    }
    let storage = InMemoryKeyStorage()
    let client = try SystemClient(address: "system.example", key: "test-device-key", transport: transport)
    let outbox = DetailsOutbox(keyStorage: storage, directory: directory, time: time)
    _ = try await outbox.add(VisitorDetails(
        companyID: "company-one", leftAt: time.now(), name: "Visitor"
    ))
    let bells = [BellHealth(bellID: "bell-one", name: "Bell A", reachable: true),
                 BellHealth(bellID: "bell-two", name: "Bell B", reachable: false)]
    let scheduler = HealthScheduler(
        client: client, outbox: outbox, time: time, appVersion: "1.2",
        bells: { bells }
    )

    await scheduler.tick()
    let requests = await transport.requests
    #expect(requests.count == 2)
    #expect(requests[0].url.path.hasSuffix("/health"))
    let health = bodyJSON(requests[0])
    #expect(health["app_version"] as? String == "1.2")
    #expect(health["waiting_details"] as? Int == 1)
    let reported = health["bells"] as? [[String: Any]] ?? []
    #expect(reported.count == 2)
    #expect(reported[0]["bell_id"] as? String == "bell-one")
    #expect(reported[0]["reachable"] as? Bool == true)
    #expect(reported[1]["bell_id"] as? String == "bell-two")
    #expect(reported[1]["reachable"] as? Bool == false)
    #expect(await outbox.waitingCount == 0)

    #expect(await scheduler.waitAndTick())
    #expect(time.sleeps.map(seconds) == [300])
    #expect(await transport.requests.count == 3)
}

@Test func detailsOutageDoesNotDelayTheNextHealthTick() async throws {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("health-offline-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let time = FakeTime()
    let transport = FakeTransport(handlers: [
        { _ in reply(204) },
        { _ in throw URLError(.notConnectedToInternet) },
        { _ in reply(204) },
        { _ in throw URLError(.notConnectedToInternet) }
    ])
    let outbox = DetailsOutbox(keyStorage: InMemoryKeyStorage(), directory: directory, time: time)
    _ = try await outbox.add(VisitorDetails(companyID: "company-one", leftAt: time.now(), name: "Visitor"))
    let scheduler = HealthScheduler(
        client: try SystemClient(address: "system.example", key: "test-device-key", transport: transport),
        outbox: outbox,
        time: time,
        appVersion: "1",
        bells: { [] }
    )

    await scheduler.tick()
    #expect(await scheduler.waitAndTick())
    let requests = await transport.requests
    #expect(requests.filter { $0.url.path.hasSuffix("/health") }.count == 2)
    #expect(time.sleeps.map(seconds) == [300])
    #expect(await outbox.waitingCount == 1)
}

@Test func overlappingHealthTicksAreSerializedAndBothComplete() async throws {
    let transport = SlowHealthTransport()
    let scheduler = HealthScheduler(
        client: try SystemClient(address: "system.example", key: "test-device-key", transport: transport),
        outbox: DetailsOutbox(keyStorage: InMemoryKeyStorage()),
        appVersion: "1",
        bells: { [] }
    )

    let first = Task { await scheduler.tick() }
    while !(await transport.hasStarted) { await Task.yield() }
    let second = Task { await scheduler.tick() }
    await first.value
    await second.value

    #expect(await transport.requestCount == 2)
    #expect(await transport.maximumInFlight == 1)
    #expect(await transport.inFlight == 0)
}

private actor SlowHealthTransport: HTTPTransport {
    private(set) var hasStarted = false
    private(set) var requestCount = 0
    private(set) var inFlight = 0
    private(set) var maximumInFlight = 0

    func execute(_ request: HTTPRequest, timeout: TimeInterval) async throws -> HTTPReply {
        requestCount += 1
        inFlight += 1
        maximumInFlight = max(maximumInFlight, inFlight)
        hasStarted = true
        try await Task.sleep(for: .milliseconds(20))
        inFlight -= 1
        return reply(204)
    }
}
