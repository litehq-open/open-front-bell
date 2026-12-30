import Foundation
import Testing
@testable import FrontBellCore

@Suite("Ringing through the BellRinging seam")
struct TapoRingerTests {

    private func makeFinder(
        account: TapoAccount = TapoTestValues.account,
        storage: InMemoryKeyStorage,
        network: FixedNetwork = FixedNetwork(address: "127.120.0.2", prefixLength: 30)
    ) -> BellFinder {
        BellFinder(
            account: account,
            keyStorage: storage,
            transport: URLSessionTapoTransport(),
            localNetwork: network)
    }

    @Test("a pre-warmed ring is one request and finishes under a second")
    func prewarmedRing() async throws {
        let server = try PretendH100(name: "Front Desk")
        defer { server.stop() }
        let storage = InMemoryKeyStorage()
        let finder = makeFinder(storage: storage)
        let address = try #require(server.tapoAddress)
        try await finder.remember(bellID: server.deviceID, address: address)
        let ringer = TapoRinger(
            account: TapoTestValues.account, finder: finder,
            transport: URLSessionTapoTransport())

        try await ringer.prepare(bellID: server.deviceID)
        #expect(server.handshake1Requests == 1)
        #expect(server.handshake2Requests == 1)

        server.resetCounts()
        let ringable: any BellRinging = ringer
        let start = Date()
        let outcome = await ringable.ring(bellID: server.deviceID, timeout: .seconds(10))
        let elapsed = Date().timeIntervalSince(start)

        #expect(outcome == .rang)
        #expect(elapsed < 1.5)
        #expect(server.handshake1Requests == 0)
        #expect(server.handshake2Requests == 0)
        #expect(server.encryptedRequests == 1)
        #expect(server.playAttemptCount == 1)
        #expect(server.plays == [
            PretendH100.PlayCall(sound: "Doorbell Ring 1", volume: "normal", seconds: 5),
        ])
        #expect(server.isInAlarm)
    }

    @Test("stop uses the signed-in bell connection and sends one stop request")
    func stopUsesCachedConnection() async throws {
        let server = try PretendH100(name: "Front Desk")
        defer { server.stop() }
        let storage = InMemoryKeyStorage()
        let finder = makeFinder(storage: storage)
        try await finder.remember(
            bellID: server.deviceID, address: try #require(server.tapoAddress))
        let ringer = TapoRinger(
            account: TapoTestValues.account, finder: finder,
            transport: URLSessionTapoTransport())

        try await ringer.prepare(bellID: server.deviceID)
        #expect(await ringer.ring(bellID: server.deviceID, timeout: .seconds(10)) == .rang)
        server.resetCounts()
        #expect(await ringer.stop(bellID: server.deviceID))
        #expect(server.handshake1Requests == 0)
        #expect(server.handshake2Requests == 0)
        #expect(server.encryptedRequests == 1)
        #expect(server.methods == ["stop_alarm"])
        #expect(server.isInAlarm == false)
        #expect(server.plays.count == 1)
    }

    @Test("stop reports missing and unreachable bells as false")
    func stopFailure() async throws {
        let server = try PretendH100()
        let storage = InMemoryKeyStorage()
        let finder = makeFinder(storage: storage)
        try await finder.remember(
            bellID: server.deviceID, address: try #require(server.tapoAddress))
        let ringer = TapoRinger(
            account: TapoTestValues.account, finder: finder,
            transport: URLSessionTapoTransport())
        #expect(await ringer.stop(bellID: "missing-bell") == false)
        server.stop()
        #expect(await ringer.stop(bellID: server.deviceID) == false)
    }

    @Test("a bell refusal makes stop return false without retrying")
    func stopRefused() async throws {
        let server = try PretendH100(name: "Front Desk")
        defer { server.stop() }
        let storage = InMemoryKeyStorage()
        let finder = makeFinder(storage: storage)
        try await finder.remember(
            bellID: server.deviceID, address: try #require(server.tapoAddress))
        let ringer = TapoRinger(
            account: TapoTestValues.account, finder: finder,
            transport: URLSessionTapoTransport())
        try await ringer.prepare(bellID: server.deviceID)
        server.resetCounts()
        server.setStopErrorCode(1234)

        #expect(await ringer.stop(bellID: server.deviceID) == false)
        #expect(server.methods == ["stop_alarm"])
        #expect(server.encryptedRequests == 1)
    }

    @Test("ring settings choose the sound, volume and seconds")
    func settings() async throws {
        let server = try PretendH100()
        defer { server.stop() }
        let storage = InMemoryKeyStorage()
        let finder = makeFinder(storage: storage)
        try await finder.remember(
            bellID: server.deviceID, address: try #require(server.tapoAddress))
        let ringer = TapoRinger(
            account: TapoTestValues.account, finder: finder,
            transport: URLSessionTapoTransport())
        let settings = TapoRinger.RingSettings(
            sound: "Doorbell Ring 3", volume: .high, seconds: 5)
        await ringer.setSettings(settings)
        #expect(await ringer.currentSettings() == settings)

        let outcome = await ringer.ring(bellID: server.deviceID, timeout: .seconds(10))
        #expect(outcome == .rang)
        #expect(server.plays == [
            PretendH100.PlayCall(sound: "Doorbell Ring 3", volume: "high", seconds: 5),
        ])
    }

    @Test("saved setup lengths reach the bell and settings tests stay three seconds")
    func setupAndSettingsTestRingLengths() async throws {
        let server = try PretendH100()
        defer { server.stop() }
        let storage = InMemoryKeyStorage()
        let finder = makeFinder(storage: storage)
        try await finder.remember(bellID: server.deviceID, address: try #require(server.tapoAddress))

        let remote = OwnSetup(buildingName: "Harbour House Remote").doorSettings()
        for seconds in [3, 5, 10] {
            let setup = OwnSetup.connected(from: remote, ringSeconds: seconds)
            let ringer = TapoRinger(
                account: TapoTestValues.account, finder: finder,
                transport: URLSessionTapoTransport(),
                settings: TapoRinger.RingSettings(ownSetup: setup))
            #expect(await ringer.ring(bellID: server.deviceID, timeout: .seconds(2)) == .rang)
        }
        #expect(server.plays.map(\.seconds) == [3, 5, 10])

        for savedSeconds in [5, 10] {
            let setup = OwnSetup.connected(from: remote, ringSeconds: savedSeconds)
            let ringer = TapoRinger(
                account: TapoTestValues.account, finder: finder,
                transport: URLSessionTapoTransport(),
                settings: .settingsTest)
            #expect(TapoRinger.RingSettings(ownSetup: setup).seconds == savedSeconds)
            #expect(await ringer.ring(bellID: server.deviceID, timeout: .seconds(2)) == .rang)
        }
        #expect(server.plays.map(\.seconds) == [3, 5, 10, 3, 3])
    }

    @Test("connected settings keep the local ring length")
    func connectedSettingsPreserveLocalRingLength() {
        let remote = OwnSetup(
            buildingName: "Harbour House Remote",
            companies: [Company(id: "one", name: "Northlight Studio")]
        ).doorSettings()

        for seconds in [3, 5, 10] {
            let local = OwnSetup.connected(from: remote, ringSeconds: seconds)
            #expect(local.ringSeconds == seconds)
            #expect(TapoRinger.RingSettings(ownSetup: local).seconds == seconds)
            #expect(local.buildingName == remote.buildingName)
            #expect(local.companies == remote.companies)
        }
        #expect(OwnSetup.connected(from: remote).ringSeconds == OwnSetup.defaultRingSeconds)
    }

    @Test("a session that ended signs in again by itself")
    func sessionEnded() async throws {
        let server = try PretendH100()
        defer { server.stop() }
        let storage = InMemoryKeyStorage()
        let finder = makeFinder(storage: storage)
        try await finder.remember(
            bellID: server.deviceID, address: try #require(server.tapoAddress))
        let ringer = TapoRinger(
            account: TapoTestValues.account, finder: finder,
            transport: URLSessionTapoTransport())
        try await ringer.prepare(bellID: server.deviceID)

        let styles: [PretendH100.SessionEndStyle] = [
            .http401, .http403, .encryptedError(9999), .encryptedError(-40401),
        ]
        for style in styles {
            server.endSessions(style: style)
            let before = server.handshake1Requests
            let outcome = await ringer.ring(bellID: server.deviceID, timeout: .seconds(10))
            #expect(outcome == .rang)
            #expect(server.handshake1Requests == before + 1)
        }
        #expect(server.plays.count == styles.count)
        #expect(server.playAttemptCount == styles.count)
        #expect(server.isInAlarm)
    }

    @Test("a restarted bell is signed in to again and rung once")
    func bellRestarted() async throws {
        let server = try PretendH100()
        defer { server.stop() }
        let storage = InMemoryKeyStorage()
        let finder = makeFinder(storage: storage)
        try await finder.remember(
            bellID: server.deviceID, address: try #require(server.tapoAddress))
        let ringer = TapoRinger(
            account: TapoTestValues.account, finder: finder,
            transport: URLSessionTapoTransport())
        try await ringer.prepare(bellID: server.deviceID)
        #expect(server.handshake1Requests == 1)

        server.restart()
        let outcome = await ringer.ring(bellID: server.deviceID, timeout: .seconds(10))
        #expect(outcome == .rang)
        #expect(server.handshake1Requests == 2)
        #expect(server.playAttemptCount == 1)
        #expect(server.plays.count == 1)
        #expect(server.isInAlarm)
    }

    @Test("when the bell's address changed it searches once and uses the new address")
    func addressChanged() async throws {
        let old = try PretendH100(deviceID: "bell-that-moved", name: "Front Desk")
        let port: UInt16 = 8080
        let router = LoopbackRouterTransport(routes: ["127.88.0.1": old.port])
        let storage = InMemoryKeyStorage()
        let network = FixedNetwork(address: "127.88.0.6", prefixLength: 29)
        let finder = BellFinder(
            account: TapoTestValues.account,
            keyStorage: storage,
            transport: router,
            localNetwork: network,
            port: port)
        let found = try await finder.discover()
        #expect(found.count == 1)
        let oldAddress = try #require(TapoAddress(host: "127.88.0.1", port: port))
        #expect(try await finder.savedAddress(for: "bell-that-moved") == oldAddress)
        let ringer = TapoRinger(
            account: TapoTestValues.account, finder: finder, transport: router)
        try await ringer.prepare(bellID: "bell-that-moved")
        old.stop()
        router.remove(host: "127.88.0.1")

        let moved = try PretendH100(deviceID: "bell-that-moved", name: "Front Desk")
        defer { moved.stop() }
        router.setPort(moved.port, for: "127.88.0.2")
        let movedAddress = try #require(TapoAddress(host: "127.88.0.2", port: port))

        let outcome = await ringer.ring(bellID: "bell-that-moved", timeout: .seconds(10))
        #expect(outcome == .rang)
        #expect(try await finder.savedAddress(for: "bell-that-moved") == movedAddress)
        #expect(moved.handshake1Requests >= 1)
        #expect(moved.playAttemptCount == 1)
        #expect(moved.plays.count == 1)
        #expect(moved.isInAlarm)
    }

    @Test("two bells ring at once without waiting for each other")
    func twoBellsAtOnce() async throws {
        let slow = try PretendH100(
            deviceID: "0000000000000000000000000000000a", name: "Front Desk")
        let fast = try PretendH100(
            deviceID: "0000000000000000000000000000000b", name: "Back Office")
        defer { slow.stop(); fast.stop() }
        let storage = InMemoryKeyStorage()
        let finder = makeFinder(storage: storage)
        try await finder.remember(
            bellID: slow.deviceID, address: try #require(slow.tapoAddress))
        try await finder.remember(
            bellID: fast.deviceID, address: try #require(fast.tapoAddress))
        let ringer = TapoRinger(
            account: TapoTestValues.account, finder: finder,
            transport: URLSessionTapoTransport())
        await ringer.prepareAll()
        #expect(slow.handshake1Requests == 1)
        #expect(fast.handshake1Requests == 1)

        slow.setPlayDelay(2.0)
        let slowStart = Date()
        async let slowOutcome = ringer.ring(bellID: slow.deviceID, timeout: .seconds(5))
        let slowPlayDeadline = Date().addingTimeInterval(3)
        while slow.playAttemptCount < 1 && Date() < slowPlayDeadline {
            try? await Task.sleep(for: .milliseconds(10))
        }
        let slowReachedPlay = slow.playAttemptCount >= 1
        #expect(slowReachedPlay)

        let fastStart = Date()
        let fastOutcome = await ringer.ring(bellID: fast.deviceID, timeout: .seconds(5))
        let fastElapsed = Date().timeIntervalSince(fastStart)
        let first = await slowOutcome
        let slowElapsed = Date().timeIntervalSince(slowStart)

        #expect(fastOutcome == .rang)
        #expect(fastElapsed < 1.0)
        #expect(first == .rang)
        #expect(slowElapsed >= 0.3)
        #expect(slow.isInAlarm)
        #expect(fast.isInAlarm)
        #expect(slow.plays.count == 1)
        #expect(fast.plays.count == 1)
        #expect(slow.maxConcurrentEncryptedRequests == 1)
        #expect(fast.maxConcurrentEncryptedRequests == 1)
    }

    @Test("a refused ring is failed and never tried twice")
    func refusedRing() async throws {
        let server = try PretendH100()
        defer { server.stop() }
        let storage = InMemoryKeyStorage()
        let finder = makeFinder(storage: storage)
        try await finder.remember(
            bellID: server.deviceID, address: try #require(server.tapoAddress))
        let ringer = TapoRinger(
            account: TapoTestValues.account, finder: finder,
            transport: URLSessionTapoTransport())
        try await ringer.prepare(bellID: server.deviceID)

        server.setPlayErrorCode(-1001)
        let outcome = await ringer.ring(bellID: server.deviceID, timeout: .seconds(10))
        #expect(outcome == .failed)
        #expect(server.playAttemptCount == 1)
        #expect(server.plays.isEmpty)
        #expect(!server.isInAlarm)

        server.setPlayErrorCode(-1501)
        server.resetCounts()
        let second = await ringer.ring(bellID: server.deviceID, timeout: .seconds(10))
        #expect(second == .failed)
        #expect(server.playAttemptCount == 1)
        #expect(server.plays.isEmpty)
    }

    @Test("a damaged answer is failed, never retried and never called rang")
    func damagedAnswer() async throws {
        let server = try PretendH100()
        defer { server.stop() }
        let storage = InMemoryKeyStorage()
        let finder = makeFinder(storage: storage)
        try await finder.remember(
            bellID: server.deviceID, address: try #require(server.tapoAddress))
        let ringer = TapoRinger(
            account: TapoTestValues.account, finder: finder,
            transport: URLSessionTapoTransport())
        try await ringer.prepare(bellID: server.deviceID)

        server.damageNextResponseSignature()
        let outcome = await ringer.ring(bellID: server.deviceID, timeout: .seconds(10))
        #expect(outcome == .failed)
        #expect(server.playAttemptCount == 1)
        #expect(server.plays.count == 1)
    }

    @Test("no answer is failed and never tried twice")
    func noAnswer() async throws {
        let server = try PretendH100()
        defer { server.stop() }
        let storage = InMemoryKeyStorage()
        let finder = makeFinder(storage: storage)
        try await finder.remember(
            bellID: server.deviceID, address: try #require(server.tapoAddress))
        let ringer = TapoRinger(
            account: TapoTestValues.account, finder: finder,
            transport: URLSessionTapoTransport())
        try await ringer.prepare(bellID: server.deviceID)

        server.dropNextEncryptedResponse()
        let outcome = await ringer.ring(bellID: server.deviceID, timeout: .seconds(10))
        #expect(outcome == .failed)
        #expect(server.playAttemptCount == 1)
        #expect(server.plays.count == 1)
    }

    @Test("a slow bell fails within the given timeout and is not retried")
    func slowRing() async throws {
        let server = try PretendH100()
        defer { server.stop() }
        let storage = InMemoryKeyStorage()
        let finder = makeFinder(storage: storage)
        try await finder.remember(
            bellID: server.deviceID, address: try #require(server.tapoAddress))
        let ringer = TapoRinger(
            account: TapoTestValues.account, finder: finder,
            transport: URLSessionTapoTransport())
        try await ringer.prepare(bellID: server.deviceID)

        server.setPlayDelay(4)
        let start = Date()
        let outcome = await ringer.ring(
            bellID: server.deviceID, timeout: .milliseconds(150))
        let elapsed = Date().timeIntervalSince(start)
        #expect(outcome == .failed)
        #expect(elapsed < 3.0)
        try? await Task.sleep(for: .milliseconds(250))
        #expect(server.playAttemptCount <= 1)
    }

    @Test("a locked bell and a wrong account fail without ringing")
    func lockedAndWrongAccount() async throws {
        let locked = try PretendH100(mode: .tpapOnly)
        defer { locked.stop() }
        let storage = InMemoryKeyStorage()
        let finder = makeFinder(storage: storage)
        try await finder.remember(
            bellID: locked.deviceID, address: try #require(locked.tapoAddress))
        let ringer = TapoRinger(
            account: TapoTestValues.account, finder: finder,
            transport: URLSessionTapoTransport())
        let lockedOutcome = await ringer.ring(
            bellID: locked.deviceID, timeout: .seconds(10))
        #expect(lockedOutcome == .failed)
        #expect(locked.handshake1Requests == 1)
        #expect(locked.handshake2Requests == 0)
        #expect(locked.playAttemptCount == 0)

        let server = try PretendH100()
        defer { server.stop() }
        let wrongStorage = InMemoryKeyStorage()
        let wrongFinder = makeFinder(
            account: TapoTestValues.wrongAccount, storage: wrongStorage)
        try await wrongFinder.remember(
            bellID: server.deviceID, address: try #require(server.tapoAddress))
        let wrongRinger = TapoRinger(
            account: TapoTestValues.wrongAccount, finder: wrongFinder,
            transport: URLSessionTapoTransport())
        let wrongOutcome = await wrongRinger.ring(
            bellID: server.deviceID, timeout: .seconds(10))
        #expect(wrongOutcome == .failed)
        #expect(server.handshake1Requests == 1)
        #expect(server.handshake2Requests == 0)
        #expect(server.playAttemptCount == 0)
    }

    @Test("a bell whose saved address is gone and cannot be found fails cleanly")
    func unreachableAndNotFound() async throws {
        let gone = try PretendH100()
        let address = try #require(gone.tapoAddress)
        let port = gone.port
        gone.stop()

        let storage = InMemoryKeyStorage()
        let transport = ScriptedTapoTransport { _, _ in
            try? await Task.sleep(for: .seconds(5))
            throw TapoTransportError.unreachable
        }
        let finder = BellFinder(
            account: TapoTestValues.account,
            keyStorage: storage,
            transport: transport,
            localNetwork: FixedNetwork(address: "127.0.0.2", prefixLength: 20),
            port: port)
        try await finder.remember(bellID: "missing-bell", address: address)
        let ringer = TapoRinger(
            account: TapoTestValues.account, finder: finder,
            transport: transport)
        let start = Date()
        let outcome = await ringer.ring(
            bellID: "missing-bell", timeout: .milliseconds(150))
        let elapsed = Date().timeIntervalSince(start)
        #expect(outcome == .failed)
        #expect(elapsed < 3.0)
        #expect(!transport.requests.contains { $0.url.path == "/app/request" })

        let prepareTransport = ScriptedTapoTransport { _, _ in
            throw TapoTransportError.unreachable
        }
        let prepareRinger = TapoRinger(
            account: TapoTestValues.account, finder: finder,
            transport: prepareTransport)
        await expectTapoError(.notReachable) {
            try await prepareRinger.prepare(bellID: "missing-bell", timeout: 0.5)
        }
    }
}

@Test func ringSettingsNeverRingWithoutAnEnd() {
    #expect(TapoRinger.RingSettings().seconds == 5)
    #expect(TapoRinger.RingSettings(seconds: 0).seconds == 1)
    #expect(TapoRinger.RingSettings(seconds: 600).seconds == 60)
    var settings = TapoRinger.RingSettings()
    settings.seconds = -5
    #expect(settings.seconds == 1)
}

/// A caller that gave up while it waited its turn must not reach the bell afterwards.
@Test func aCallerThatGaveUpWhileWaitingSendsNothing() async throws {
    let address = try #require(TapoAddress("192.168.1.20"))
    let (gate, open) = AsyncStream.makeStream(of: Void.self)
    let transport = ScriptedTapoTransport { _, _ in
        for await _ in gate { break }
        throw TapoTransportError.noAnswer
    }
    let connection = TapoConnection(
        address: address, account: TapoTestValues.account, transport: transport)
    let first = Task { try await connection.signIn(timeout: 5) }
    #expect(await waitFor { transport.requests.count == 1 })

    let second = Task {
        try await connection.request(
            .playAlarm(sound: nil, volume: nil, seconds: 1), timeout: 5)
    }
    try await Task.sleep(for: .milliseconds(50))
    second.cancel()
    open.yield()
    open.finish()

    _ = await first.result
    await expectTapoError(.noAnswer) { _ = try await second.value }
    #expect(transport.requests.count == 1)
}

/// The account's proof goes only to a device that has already proved it knows the same account.
@Test func aStrangerThatAnswersTheSearchNeverGetsTheAccountsProof() async throws {
    let address = try #require(TapoAddress("192.168.1.21"))
    let transport = ScriptedTapoTransport { _, _ in
        HTTPReply(
            status: 200, headers: ["set-cookie": "TP_SESSIONID=ABC;TIMEOUT=1440"],
            body: Data(repeating: 7, count: 48))
    }
    let connection = TapoConnection(
        address: address, account: TapoTestValues.account, transport: transport)
    await expectTapoError(.wrongSignIn) { try await connection.signIn(timeout: 2) }
    #expect(transport.requests.count == 1)
    #expect(transport.requests.first?.url.path == "/app/handshake1")
    #expect(transport.requests.first?.body?.count == 16)
}
