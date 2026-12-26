import Foundation
import Testing
@testable import FrontBellCore

@Suite("Finding H100 bells on the local network")
struct BellFinderTests {

    @Test("finds the H100, ignores other answers, and signs in only to Tapo")
    func discover() async throws {
        let h100 = try PretendH100(
            name: "Front Desk",
            sounds: ["Alarm 1", "Doorbell Ring 1"])
        let notTapo = try PretendH100(mode: .notTapo)
        let tpap = try PretendH100(mode: .tpapOnly)
        defer { h100.stop(); notTapo.stop(); tpap.stop() }

        let port: UInt16 = 8080
        let router = LoopbackRouterTransport(routes: [
            "127.11.0.1": h100.port,
            "127.11.0.3": notTapo.port,
            "127.11.0.5": tpap.port,
        ])
        let storage = InMemoryKeyStorage()
        let finder = BellFinder(
            account: TapoTestValues.account,
            keyStorage: storage,
            transport: router,
            localNetwork: FixedNetwork(address: "127.11.0.6", prefixLength: 29),
            port: port)
        let bells = try await finder.discover()
        #expect(bells.count == 1)
        let bell = try #require(bells.first)
        #expect(await bell.name == "Front Desk")
        #expect(await bell.id == h100.deviceID)
        #expect(await bell.model == "H100(AU)")
        #expect(await bell.sounds == ["Alarm 1", "Doorbell Ring 1"])

        #expect(h100.handshake1Requests == 1)
        #expect(h100.handshake2Requests == 1)
        #expect(notTapo.discoverRequests == 1)
        #expect(notTapo.handshake1Requests == 0)
        #expect(notTapo.handshake2Requests == 0)
        #expect(tpap.discoverRequests == 1)
        #expect(tpap.handshake1Requests == 0)
        #expect(tpap.handshake2Requests == 0)

        let saved = try await finder.savedBells()
        #expect(saved == [
            SavedBell(id: h100.deviceID, address: "127.11.0.1:\(port)"),
        ])
        #expect(try await finder.savedAddress(for: h100.deviceID)
            == TapoAddress(host: "127.11.0.1", port: port))
        #expect(try await finder.savedAddress(for: "missing") == nil)

        // The account is never sent anywhere. Neither the discovery body nor
        // any login body carries the email, password or stored hash.
        let secrets = [
            Data(TapoTestValues.email.utf8),
            Data(TapoTestValues.password.utf8),
            TapoTestValues.account.storedHash,
        ]
        for server in [h100, notTapo, tpap] {
            for body in server.rawBodies() {
                for secret in secrets {
                    #expect(!containsBytes(body, secret))
                }
            }
        }
        #expect(try storage.load(.bellAccount) == nil)
        let book = try #require(try storage.load(.bellBook))
        for secret in secrets {
            #expect(!containsBytes(book, secret))
        }
    }

    @Test("a TPAP-only bell is reported as locked, without signing in")
    func tpapOnly() async throws {
        let tpap = try PretendH100(mode: .tpapOnly)
        defer { tpap.stop() }
        let finder = BellFinder(
            account: TapoTestValues.account,
            keyStorage: InMemoryKeyStorage(),
            transport: URLSessionTapoTransport(),
            localNetwork: FixedNetwork(address: "127.0.0.2", prefixLength: 30),
            port: tpap.port)
        await expectTapoError(.locked) {
            _ = try await finder.discover()
        }
        #expect(tpap.handshake1Requests == 0)
        #expect(tpap.discoverRequests == 1)
    }

    @Test("wrong account stops discovery and saves nothing")
    func wrongAccount() async throws {
        let h100 = try PretendH100()
        defer { h100.stop() }
        let storage = InMemoryKeyStorage()
        let finder = BellFinder(
            account: TapoTestValues.wrongAccount,
            keyStorage: storage,
            transport: URLSessionTapoTransport(),
            localNetwork: FixedNetwork(address: "127.0.0.2", prefixLength: 30),
            port: h100.port)
        await expectTapoError(.wrongSignIn) {
            _ = try await finder.discover()
        }
        #expect(h100.handshake1Requests == 1)
        #expect(h100.handshake2Requests == 0)
        #expect(try await finder.savedBells().isEmpty)
    }

    @Test("other Tapo models are left alone")
    func otherModel() async throws {
        let other = try PretendH100(model: "P100")
        defer { other.stop() }
        let storage = InMemoryKeyStorage()
        let finder = BellFinder(
            account: TapoTestValues.account,
            keyStorage: storage,
            transport: URLSessionTapoTransport(),
            localNetwork: FixedNetwork(address: "127.0.0.2", prefixLength: 30),
            port: other.port)
        let bells = try await finder.discover()
        #expect(bells.isEmpty)
        #expect(other.handshake2Requests == 1)
        #expect(try await finder.savedBells().isEmpty)
    }

    @Test("the standard sounds are used when a found bell does not list any")
    func soundsFallback() async throws {
        let h100 = try PretendH100(sounds: [])
        defer { h100.stop() }
        let finder = BellFinder(
            account: TapoTestValues.account,
            keyStorage: InMemoryKeyStorage(),
            transport: URLSessionTapoTransport(),
            localNetwork: FixedNetwork(address: "127.0.0.2", prefixLength: 30),
            port: h100.port)
        let bells = try await finder.discover()
        let bell = try #require(bells.first)
        #expect(await bell.sounds == TapoBell.standardSounds)
        #expect(await bell.sounds.count == 19)
    }

    @Test("probing asks a /24 32 at a time, 400 ms each")
    func probeLimits() async throws {
        let transport = ProbeRecordingTransport(delay: 0.015)
        let finder = BellFinder(
            account: TapoTestValues.account,
            keyStorage: InMemoryKeyStorage(),
            transport: transport,
            localNetwork: FixedNetwork(address: "10.0.0.1", prefixLength: 24),
            port: 80)
        let bells = try await finder.discover()
        #expect(bells.isEmpty)
        let calls = transport.calls
        #expect(calls.count == 253)
        #expect(transport.maximumActive <= BellFinder.maximumConcurrentProbes)
        #expect(transport.maximumActive > 1)
        #expect(calls.allSatisfy { abs($0.timeout - 0.4) < 0.000_001 })
        #expect(calls.allSatisfy { URL(string: $0.url)?.host?.hasPrefix("10.0.0.") == true })
    }

    @Test("a past deadline stops probing")
    func pastDeadline() async throws {
        let transport = ProbeRecordingTransport(delay: 0)
        let time = FakeTime()
        let finder = BellFinder(
            account: TapoTestValues.account,
            keyStorage: InMemoryKeyStorage(),
            transport: transport,
            time: time,
            localNetwork: FixedNetwork(address: "10.0.1.1", prefixLength: 24),
            port: 80)
        let bells = try await finder.discover(
            deadline: time.now().addingTimeInterval(-1))
        #expect(bells.isEmpty)
        #expect(transport.calls.isEmpty)
    }

    @Test("the bell book saves ids and addresses only, and forgets them")
    func savedBook() async throws {
        let storage = InMemoryKeyStorage()
        let finder = BellFinder(
            account: TapoTestValues.account,
            keyStorage: storage,
            transport: ProbeRecordingTransport(delay: 0),
            localNetwork: FixedNetwork(address: "127.66.0.1", prefixLength: 30))
        let first = try #require(TapoAddress("127.66.0.2:8080"))
        let second = try #require(TapoAddress("127.66.0.3"))
        try await finder.remember(bellID: "bell-b", address: first)
        try await finder.remember(bellID: "bell-a", address: second)

        let saved = try await finder.savedBells()
        #expect(saved == [
            SavedBell(id: "bell-a", address: "127.66.0.3"),
            SavedBell(id: "bell-b", address: "127.66.0.2:8080"),
        ])
        #expect(try await finder.savedAddress(for: "bell-a") == second)

        let reopened = BellFinder(
            account: TapoTestValues.account,
            keyStorage: storage,
            transport: ProbeRecordingTransport(delay: 0),
            localNetwork: FixedNetwork(address: "127.66.0.1", prefixLength: 30))
        #expect(try await reopened.savedAddress(for: "bell-b") == first)

        let raw = try #require(try storage.load(.bellBook))
        #expect(containsBytes(raw, Data("bell-a".utf8)))
        #expect(!containsBytes(raw, TapoTestValues.account.storedHash))
        #expect(!containsBytes(raw, Data(TapoTestValues.email.utf8)))
        #expect(!containsBytes(raw, Data(TapoTestValues.password.utf8)))
        #expect(try storage.load(.bellAccount) == nil)

        try await reopened.forget(bellID: "bell-a")
        try await reopened.forget(bellID: "never-seen")
        let remaining = try await reopened.savedBells()
        #expect(remaining == [SavedBell(id: "bell-b", address: "127.66.0.2:8080")])
    }

    @Test("relocate searches once for the same id and saves the new address")
    func relocate() async throws {
        let old = try PretendH100(deviceID: "bell-that-moved")
        let port: UInt16 = 8080
        let router = LoopbackRouterTransport(routes: ["127.77.0.1": old.port])
        let storage = InMemoryKeyStorage()
        let finder = BellFinder(
            account: TapoTestValues.account,
            keyStorage: storage,
            transport: router,
            localNetwork: FixedNetwork(address: "127.77.0.6", prefixLength: 29),
            port: port)
        let found = try await finder.discover()
        #expect(found.count == 1)
        let oldAddress = try #require(TapoAddress(host: "127.77.0.1", port: port))
        #expect(try await finder.savedAddress(for: "bell-that-moved") == oldAddress)
        old.stop()
        router.remove(host: "127.77.0.1")

        let moved = try PretendH100(deviceID: "bell-that-moved")
        let stranger = try PretendH100(deviceID: "someone-else")
        defer { moved.stop(); stranger.stop() }
        router.setPort(moved.port, for: "127.77.0.2")
        router.setPort(stranger.port, for: "127.77.0.3")
        let movedAddress = try #require(TapoAddress(host: "127.77.0.2", port: port))

        let newAddress = try await finder.relocate(bellID: "bell-that-moved")
        #expect(newAddress == movedAddress)
        #expect(try await finder.savedAddress(for: "bell-that-moved") == movedAddress)
        #expect(moved.handshake1Requests == 1)
        #expect(await moved.isInAlarm == false)

        let missing = try await finder.relocate(bellID: "not-here")
        #expect(missing == nil)
    }
}

private func containsBytes(_ haystack: Data, _ needle: Data) -> Bool {
    guard !needle.isEmpty, haystack.count >= needle.count else { return false }
    let h = [UInt8](haystack)
    let n = [UInt8](needle)
    for start in 0...(h.count - n.count) {
        if Array(h[start..<(start + n.count)]) == n { return true }
    }
    return false
}
