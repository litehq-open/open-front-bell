import Foundation
import Testing
@testable import FrontBellCore

private func settingsJSON(_ companies: [String]) -> String {
    let list = companies.map { #"{"id":"\#($0)","name":"\#($0)"}"# }.joined(separator: ",")
    return #"{"building_name":"Harbour House","time_zone":"Pacific/Auckland","hours":[],"companies":[\#(list)]}"#
}

/// A small connected system: answers 304 for a known ETag, and can be offline.
private actor PretendDoorSystem: HTTPTransport {
    private(set) var requests: [HTTPRequest] = []
    private var version = 1
    private var companies = ["Marlow Law"]
    private var status: Int?
    private var offline = false

    func setCompanies(_ names: [String]) { companies = names; version += 1 }
    func setOffline(_ offline: Bool) { self.offline = offline }
    func setStatus(_ status: Int?) { self.status = status }
    func clear() { requests = [] }
    var calls: [String] { requests.map { "\($0.method) \($0.url.pathComponents[3])" } }

    func execute(_ request: HTTPRequest, timeout: TimeInterval) async throws -> HTTPReply {
        requests.append(request)
        if offline { throw URLError(.notConnectedToInternet) }
        if let status { return reply(status) }
        if request.url.path.hasSuffix("/settings") {
            let etag = "\"\(version)\""
            if header(request, "If-None-Match") == etag { return reply(304, headers: ["ETag": etag]) }
            return reply(200, json: settingsJSON(companies), headers: ["ETag": etag])
        }
        if request.url.path.contains("/rings/"), request.method != "DELETE" {
            return reply(200, json: #"{"state":"waiting"}"#)
        }
        return reply(204)
    }
}

@MainActor private final class Door {
    let system = PretendDoorSystem()
    let time = FakeTime()
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("door-connection-\(UUID().uuidString)", isDirectory: true)
    let client: SystemClient
    let settings: SettingsStore
    let outbox: DetailsOutbox
    let connection: DoorConnection
    var shown: [DoorSettings] = []

    init(bells: [BellHealth] = []) throws {
        client = try SystemClient(address: "https://system.example/", key: "key", transport: system, time: time)
        settings = SettingsStore(directory: directory)
        outbox = DetailsOutbox(keyStorage: InMemoryKeyStorage(), directory: directory, time: time)
        connection = DoorConnection(
            address: "https://system.example/", doorName: "Front door", client: client,
            settings: settings, outbox: outbox, time: time, appVersion: "1", lookAtBells: { bells }
        )
        connection.onSettings = { [weak self] in self?.shown.append($0) }
    }

    func leaveDetails() async throws {
        try await outbox.add(VisitorDetails(companyID: "Marlow Law", leftAt: time.now(), name: "Alex Reed"))
    }

    func remove() { try? FileManager.default.removeItem(at: directory) }
}

@Test @MainActor func everyTickAsksForSettingsThenSendsHealthThenDetails() async throws {
    let door = try Door()
    defer { door.remove() }
    try await door.leaveDetails()
    await door.connection.updateNow()
    #expect(await door.system.calls == ["GET settings", "PUT health", "PUT details"])
    #expect(header(await door.system.requests[0], "If-None-Match") == nil)
    #expect(door.shown.last?.companies.map(\.name) == ["Marlow Law"])

    await door.system.clear()
    try await door.leaveDetails()
    await door.connection.waitAndTick()
    #expect(await door.system.calls == ["GET settings", "PUT health", "PUT details"])
    #expect(header(await door.system.requests[0], "If-None-Match") == "\"1\"")
    #expect(door.shown.last?.companies.map(\.name) == ["Marlow Law"])
    #expect(door.time.sleeps.map(seconds) == [300])

    await door.system.setCompanies(["Marlow Law", "Bridge Physio"])
    await door.connection.waitAndTick()
    #expect(door.shown.last?.companies.map(\.name) == ["Marlow Law", "Bridge Physio"])
}

@Test @MainActor func aFailingPartOfTheTickDoesNotStopTheNextButASwitchedOffKeyDoes() async throws {
    let door = try Door()
    defer { door.remove() }
    try await door.leaveDetails()
    await door.system.setStatus(503)
    await door.connection.updateNow()
    #expect(await door.system.calls == ["GET settings", "PUT health", "PUT details"])
    #expect(door.connection.waitingDetails == 1)
    #expect(door.connection.lastContact == nil)

    await door.system.clear()
    await door.system.setStatus(401)
    await door.connection.updateNow()
    #expect(await door.system.calls == ["GET settings"])
}

@Test @MainActor func aDayWithoutNetworkKeepsTheDoorWorkingFromTheSavedSettings() async throws {
    let door = try Door(bells: [BellHealth(bellID: "bell-1", name: "Bell A", reachable: true)])
    defer { door.remove() }
    await door.connection.updateNow()
    let before = try #require(door.shown.last)
    let contact = door.connection.lastContact

    await door.system.setOffline(true)
    try await door.leaveDetails()
    for _ in 0..<288 { await door.connection.waitAndTick() }
    #expect(door.shown.allSatisfy { $0 == before })
    #expect(door.connection.lastContact == contact)
    #expect(ConnectionWords.lastContact(door.connection.lastContact, now: door.time.now()) == "1 day ago")
    #expect(door.connection.waitingDetails == 1)
    // After a restart without network the same settings come from disk, and a bell still rings.
    #expect(await SettingsStore(directory: door.directory).settings == before)
    let bell = FakeBell()
    let session = RingSession(bell: bell, system: door.client, time: FakeClock(door.time.now()))
    session.ring(Company(id: "Marlow Law", name: "Marlow Law", bellID: "bell-1"))
    await settle()
    #expect(await bell.calls.map(\.bellID) == ["bell-1"])
    session.reset()

    await door.system.setCompanies(["Marlow Law", "Mason & Lee"])
    await door.system.setOffline(false)
    await door.system.clear()
    await door.connection.waitAndTick()
    #expect(door.shown.last?.companies.map(\.name) == ["Marlow Law", "Mason & Lee"])
    #expect(door.connection.lastContact == door.time.now())
    #expect(door.connection.waitingDetails == 0)
}

@Test @MainActor func settingsThatArriveWhileRingingWaitForTheFirstScreen() async throws {
    let clock = FakeClock(Date(timeIntervalSince1970: 1_767_571_200))
    let system = FakeSystem()
    await system.setSendResult(.success(.cannotCome))
    let session = RingSession(bell: FakeBell(), system: system, time: clock)
    var applied: [DoorSettings] = []
    let gate = SettingsGate(isInUse: { session.state != .idle }, apply: { applied.append($0) })
    var newer = Samples.settings
    newer.companies = Array(newer.companies.prefix(2))
    var newest = newer
    newest.companies = Array(newer.companies.prefix(1))

    gate.arrived(Samples.settings)
    #expect(applied == [Samples.settings])

    session.ring(Samples.companies[0])
    gate.arrived(newer)
    await settle()
    #expect(session.state == .noAnswer(Samples.companies[0]))
    gate.arrived(newest)
    await settle()
    #expect(applied.count == 1)

    clock.advance(by: 60)
    await settle()
    #expect(session.state == .idle)
    #expect(applied == [Samples.settings, newest])
}

@Test @MainActor func firstSettingsAreAskedAgainAfter5And15And60SecondsThenEveryFiveMinutes() async {
    let time = FakeTime()
    var asked = 0
    let wait = FirstSettingsWait(time: time) { asked += 1; return asked == 6 }
    await wait.run()
    #expect(time.sleeps.map(seconds) == [5, 15, 60, 300, 300, 300])
    #expect(asked == 6)
    await wait.tryAgain()
    #expect(asked == 6)
}

@Test @MainActor func tryAgainAsksAtOnceAndEndsTheWait() async {
    let clock = FakeClock(Date(timeIntervalSince1970: 0))
    var asked = 0
    let wait = FirstSettingsWait(time: clock) { asked += 1; return true }
    let running = Task { await wait.run() }
    await settle()
    #expect(asked == 0)
    await wait.tryAgain()
    #expect(asked == 1)
    #expect(!wait.isAsking)
    clock.advance(by: 5)
    await running.value
    #expect(asked == 1)
}

@Test func healthCarriesTheSavedNameAndAsksABellWithoutOneOnlyOnce() async throws {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("bell-names-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let names = BellNames(directory: directory)
    await names.remember([SetupBell(id: "bell-1", name: "Bell A")])
    let asked = LockedBox<[String]>([])
    for _ in 0..<2 {
        let health = await HealthScheduler.report(
            bellIDs: ["bell-1", "bell-2"], names: names,
            askName: { id in asked.update { $0.append(id) }; return String(repeating: "b", count: 90) },
            prepare: { if $0 == "bell-1" { throw TapoBellError.notReachable } }
        )
        #expect(health == [
            BellHealth(bellID: "bell-1", name: "Bell A", reachable: false),
            BellHealth(bellID: "bell-2", name: String(repeating: "b", count: 80), reachable: true),
        ])
    }
    #expect(asked.get() == ["bell-2"])
    #expect(await BellNames(directory: directory).name(for: "bell-1") == "Bell A")

    let transport = FakeTransport { _ in reply(204) }
    let client = try SystemClient(address: "system.example", key: "key", transport: transport)
    try await client.health(HealthMessage(appVersion: "1", bells: [BellHealth(bellID: "bell-1", name: "Bell A", reachable: true)]))
    let bells = bodyJSON(await transport.requests[0])["bells"] as? [[String: Any]]
    #expect(bells?.first?["name"] as? String == "Bell A")
}

@Test @MainActor func theConnectionBlockSaysSystemDoorContactBellsAndDetails() async throws {
    let door = try Door(bells: [
        BellHealth(bellID: "bell-1", name: "Bell A", reachable: true),
        BellHealth(bellID: "bell-2", name: "Bell B", reachable: false),
    ])
    defer { door.remove() }
    let connection = door.connection
    #expect(connection.systemName == "system.example")
    #expect(connection.doorName == "Front door")
    #expect(ConnectionWords.bells(connection.bells) == "Checking the bells")
    #expect(ConnectionWords.lastContact(connection.lastContact, now: door.time.now()) == "No contact yet since the app was opened")

    await connection.updateNow()
    #expect(!connection.isUpdating)
    #expect(ConnectionWords.bells(connection.bells) == "1 of 2 can be reached. Not reached: Bell B")
    door.time.advance(by: 125)
    #expect(ConnectionWords.lastContact(connection.lastContact, now: door.time.now()) == "2 minutes ago")
    try await door.leaveDetails()
    await connection.refreshStatus()
    #expect(ConnectionWords.waitingDetails(connection.waitingDetails) == "1 waiting to be sent")
}

@Test func connectionWordsArePlain() {
    let now = Date(timeIntervalSince1970: 1_000_000)
    let words = [30, 60, 3_600, 7_300, 86_400, 200_000].map {
        ConnectionWords.lastContact(now.addingTimeInterval(-TimeInterval($0)), now: now)
    }
    #expect(words == ["Just now", "1 minute ago", "1 hour ago", "2 hours ago", "1 day ago", "2 days ago"])
    #expect(ConnectionWords.lastContact(now.addingTimeInterval(60), now: now) == "Just now")
    let one = BellHealth(bellID: "bell-1", reachable: true)
    #expect(ConnectionWords.bells([]) == "No bells found yet")
    #expect(ConnectionWords.bells([one]) == "The bell can be reached")
    #expect(ConnectionWords.bells([one, BellHealth(bellID: "bell-2", reachable: true)]) == "All 2 bells can be reached")
    #expect(ConnectionWords.waitingDetails(0) == "None waiting")
}

@Test @MainActor func connectedSettingsFindBellsWithoutTouchingTheOwnSetup() async throws {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("connected-find-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let storage = InMemoryKeyStorage()
    let store = OwnSetupStore(directory: directory)
    let flow = SettingsFlow(
        setup: OwnSetup.connected(from: Samples.settings), store: store,
        pin: DoorPIN(keyStorage: storage), keyStorage: storage, mode: .connected,
        findBells: { _ in [SetupBell(id: "bell-1", name: "Bell A")] }
    )
    var found = 0
    flow.onBellsFound = {
        found += 1
        #expect((try? TapoAccount.load(from: storage)) != nil)
    }
    #expect(flow.showsBellAccountFields)
    await flow.findBells(account: TapoAccount(email: "bells@example.com", password: "sample"))
    #expect(found == 1)
    #expect(flow.foundBells.map(\.name) == ["Bell A"])
    #expect(await store.setup == nil)

    var newer = Samples.settings
    newer.companies = Array(newer.companies.prefix(1))
    flow.showFromSystem(newer)
    #expect(flow.setup.companies == newer.companies)
}
