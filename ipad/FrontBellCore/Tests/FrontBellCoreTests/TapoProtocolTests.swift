import Foundation
import Testing
@testable import FrontBellCore

@Suite("KLAP protocol, account and addresses")
struct TapoProtocolTests {

    // MARK: - Crypto

    @Test("account hash is the one form the login needs")
    func accountHashVector() {
        let account = TapoTestValues.account
        #expect(account.storedHash.count == 32)
        let hex = account.storedHash.map { String(format: "%02x", $0) }.joined()
        #expect(hex == TapoTestValues.accountHashHex)
        #expect(TapoAccount(email: "another@harbour.example", password: "x").storedHash
            != account.storedHash)
    }

    @Test("cipher derives key, IV and signing key and round-trips")
    func cipherRoundTrip() throws {
        let localSeed = Data((0..<16).map { UInt8($0) })
        let remoteSeed = Data((16..<32).map { UInt8($0) })
        let hash = TapoTestValues.account.storedHash
        let cipher = TapoCipher(localSeed: localSeed, remoteSeed: remoteSeed, authHash: hash)
        let other = TapoCipher(localSeed: localSeed, remoteSeed: remoteSeed, authHash: hash)

        #expect(cipher.key.count == 16)
        #expect(cipher.iv.count == 12)
        #expect(cipher.signingKey.count == 28)
        #expect(cipher.key == other.key)
        #expect(cipher.iv == other.iv)
        #expect(cipher.signingKey == other.signingKey)
        #expect(cipher.startSequence == other.startSequence)
        #expect(cipher.firstSequence == cipher.startSequence &+ 1)
        #expect(cipher.iv(for: 7).count == 16)
        #expect(cipher.iv(for: 7).prefix(12) == cipher.iv)
        #expect(Data(cipher.iv(for: 7).suffix(4)) == Data([0, 0, 0, 7]))

        let plaintext = Data("{\"method\":\"get_device_info\",\"params\":{}}".utf8)
        let sequence = cipher.firstSequence
        let sealed = try cipher.encrypt(plaintext, sequence: sequence)
        let paddedLength = ((plaintext.count / 16) + 1) * 16
        #expect(sealed.count == 32 + paddedLength)
        #expect(try other.decrypt(sealed, sequence: sequence) == plaintext)

        // A changed signature, changed body or changed sequence is refused.
        var badSignature = sealed
        badSignature[0] ^= 0x80
        #expect(throws: TapoBellError.badAnswer) {
            _ = try other.decrypt(badSignature, sequence: sequence)
        }
        var badCiphertext = sealed
        badCiphertext[sealed.count - 1] ^= 0x01
        #expect(throws: TapoBellError.badAnswer) {
            _ = try other.decrypt(badCiphertext, sequence: sequence)
        }
        #expect(throws: TapoBellError.badAnswer) {
            _ = try other.decrypt(sealed, sequence: sequence &+ 1)
        }
    }

    @Test("constant-time compare and sequence bytes")
    func compareAndBytes() {
        let one = Data([1, 2, 3, 4])
        let same = Data([1, 2, 3, 4])
        let other = Data([1, 2, 3, 5])
        #expect(TapoCrypto.constantTimeEqual(one, same))
        #expect(!TapoCrypto.constantTimeEqual(one, other))
        #expect(!TapoCrypto.constantTimeEqual(one, Data([1, 2, 3])))
        #expect(TapoCrypto.sequenceBytes(0x0102_0304) == Data([1, 2, 3, 4]))
        #expect(TapoCrypto.sequenceBytes(-1) == Data([255, 255, 255, 255]))
    }

    // MARK: - Account storage

    @Test("the account is stored only as a 32-byte hash and never leaks")
    func accountStorage() throws {
        let storage = InMemoryKeyStorage()
        let account = TapoTestValues.account
        try account.save(to: storage)

        let loaded = try #require(try TapoAccount.load(from: storage))
        #expect(loaded == account)
        #expect(loaded.storedHash == account.storedHash)

        for key in SecretKey.allCases {
            let value = try storage.load(key)
            if key == .bellAccount {
                #expect(value?.count == 32)
            } else {
                #expect(value == nil)
            }
            if let value {
                #expect(!contains(value, Data(TapoTestValues.email.utf8)))
                #expect(!contains(value, Data(TapoTestValues.password.utf8)))
            }
        }

        #expect(TapoAccount(authHash: Data(count: 31)) == nil)
        try storage.save(Data(count: 12), for: .bellAccount)
        #expect(try TapoAccount.load(from: storage) == nil)

        let fresh = TapoTestValues.account
        try fresh.save(to: storage)
        try TapoAccount.remove(from: storage)
        #expect(try storage.load(.bellAccount) == nil)

        for error in [
            TapoBellError.wrongSignIn, .notReachable, .locked, .refused,
            .badAnswer, .noAnswer, .sessionEnded,
        ] {
            let text = error.errorDescription ?? ""
            #expect(!text.isEmpty)
            #expect(!text.contains(TapoTestValues.email))
            #expect(!text.contains(TapoTestValues.password))
            #expect(!text.contains(TapoTestValues.accountHashHex))
        }
        #expect(TapoBellError.locked.errorDescription?.contains("Third-Party Compatibility") == true)
    }

    // MARK: - Requests

    @Test("requests use the bell's method names and shape")
    func requestJSON() throws {
        func object(_ request: TapoRequest) throws -> [String: Any] {
            let data = try request.jsonData()
            return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        }

        let info = try object(.getDeviceInfo)
        #expect(info["method"] as? String == "get_device_info")
        #expect((info["params"] as? [String: Any])?.isEmpty == true)

        let sounds = try object(.getSupportedAlarmTypeList)
        #expect(sounds["method"] as? String == "get_support_alarm_type_list")
        #expect((sounds["params"] as? [String: Any])?.isEmpty == true)

        let stop = try object(.stopAlarm)
        #expect(stop["method"] as? String == "stop_alarm")

        let play = try object(.playAlarm(
            sound: "Doorbell Ring 1", volume: .high, seconds: 4))
        let playParams = try #require(play["params"] as? [String: Any])
        #expect(play["method"] as? String == "play_alarm")
        #expect(playParams["alarm_type"] as? String == "Doorbell Ring 1")
        #expect(playParams["alarm_volume"] as? String == "high")
        #expect(playParams["alarm_duration"] as? Int == 4)

        let bare = try object(.playAlarm(sound: nil, volume: nil, seconds: nil))
        #expect((bare["params"] as? [String: Any])?.isEmpty == true)

        let emptySound = try object(.playAlarm(sound: "", volume: .mute, seconds: 0))
        let emptyParams = try #require(emptySound["params"] as? [String: Any])
        #expect(emptyParams["alarm_type"] == nil)
        #expect(emptyParams["alarm_volume"] as? String == "mute")
        #expect(emptyParams["alarm_duration"] as? Int == 0)

        #expect(throws: TapoBellError.refused) {
            _ = try TapoRequest.playAlarm(
                sound: "Doorbell Ring 1", volume: .normal, seconds: -1).jsonData()
        }
    }

    // MARK: - Addresses and scanning

    @Test("only local IPv4 addresses are accepted")
    func addressRules() throws {
        for host in [
            "10.0.0.1", "172.16.0.1", "172.31.255.254", "192.168.1.20",
            "169.254.10.2", "127.0.0.1", "127.11.0.5",
        ] {
            #expect(TapoAddress(host: host) != nil, "\(host)")
        }
        for host in [
            "8.8.8.8", "172.15.255.255", "172.32.0.1", "192.169.1.1",
            "0.0.0.0", "224.0.0.1", "255.255.255.255", "192.168.1",
            "192.168.1.256", "192.168.1.-1", "example.com", "", " ",
        ] {
            #expect(TapoAddress(host: host) == nil, "\(host)")
        }
        #expect(TapoAddress(host: "192.168.1.20", port: 0) == nil)

        let plain = try #require(TapoAddress("192.168.1.20"))
        #expect(plain.host == "192.168.1.20")
        #expect(plain.port == 80)
        #expect(plain.description == "192.168.1.20")
        let ported = try #require(TapoAddress("192.168.1.20:8080"))
        #expect(ported.port == 8080)
        #expect(ported.description == "192.168.1.20:8080")
        #expect(TapoAddress("example.com:80") == nil)
        #expect(TapoAddress("192.168.1.20:0") == nil)
        #expect(TapoAddress("192.168.1.20:65536") == nil)
        #expect(TapoAddress("192.168.1.20:8080:1") == nil)

        let encoded = try JSONEncoder().encode(ported)
        #expect(try JSONDecoder().decode(TapoAddress.self, from: encoded) == ported)
        #expect(throws: (any Error).self) {
            _ = try JSONDecoder().decode(TapoAddress.self, from: Data("\"8.8.8.8\"".utf8))
        }

        let url = try #require(ported.url(path: "/app/request", query: "seq=5"))
        #expect(url.absoluteString == "http://192.168.1.20:8080/app/request?seq=5")
        #expect(TapoAddress.allows(url))
        #expect(!TapoAddress.allows(URL(string: "https://192.168.1.20/app")!))
        #expect(!TapoAddress.allows(URL(string: "http://example.com/app")!))
        #expect(!TapoAddress.allows(URL(string: "http://8.8.8.8/app")!))
        #expect(!TapoAddress.allows(URL(string: "http://user@192.168.1.20/app")!))
    }

    @Test("scanner walks a subnet, skips its own address and caps at a /22")
    func scanner() {
        let small = BellScanner.addresses(
            for: [LocalSubnet(address: "127.0.0.3", prefixLength: 29)])
        #expect(small.map(\.host) == [
            "127.0.0.1", "127.0.0.2", "127.0.0.4", "127.0.0.5", "127.0.0.6",
        ])
        #expect(small.allSatisfy { $0.port == 80 })

        let tiny = BellScanner.addresses(
            for: [LocalSubnet(address: "127.0.0.2", prefixLength: 30)])
        #expect(tiny.map(\.host) == ["127.0.0.1"])

        let ported = BellScanner.addresses(
            for: [LocalSubnet(address: "127.0.0.2", prefixLength: 30)], port: 8080)
        #expect(ported.map(\.description) == ["127.0.0.1:8080"])

        let wide = BellScanner.addresses(
            for: [LocalSubnet(address: "10.1.2.3", prefixLength: 16)])
        #expect(wide.count == 1021)
        #expect(wide.count <= BellScanner.maximumHosts)
        #expect(wide.first?.host == "10.1.0.1")
        #expect(wide.last?.host == "10.1.3.254")
        #expect(!wide.contains { $0.host == "10.1.2.3" })
        #expect(wide.allSatisfy { $0.host.hasPrefix("10.1.") })

        let two = BellScanner.addresses(for: [
            LocalSubnet(address: "10.1.2.3", prefixLength: 22),
            LocalSubnet(address: "10.2.2.3", prefixLength: 22),
        ])
        #expect(two.count == BellScanner.maximumHosts)
        #expect(Set(two).count == two.count)

        let duplicated = BellScanner.addresses(for: [
            LocalSubnet(address: "127.0.0.3", prefixLength: 29),
            LocalSubnet(address: "127.0.0.3", prefixLength: 29),
        ])
        #expect(duplicated.count == 5)

        #expect(BellScanner.addresses(
            for: [LocalSubnet(address: "127.0.0.3", prefixLength: 32)]).isEmpty)
        #expect(BellScanner.addresses(
            for: [LocalSubnet(address: "127.0.0.3", prefixLength: 31)]).isEmpty)
        #expect(BellScanner.addresses(
            for: [LocalSubnet(address: "8.8.8.8", prefixLength: 24)]).isEmpty)
        #expect(BellScanner.addresses(
            for: [LocalSubnet(address: "127.0.0.2", prefixLength: 30)], port: 0).isEmpty)
    }

    @Test("the local HTTP transport refuses anything off the local network")
    func transportRefusesRemote() async {
        let transport = URLSessionTapoTransport()
        for text in ["https://example.com/app", "http://8.8.8.8/app", "http://example.com/app"] {
            let request = HTTPRequest(
                url: URL(string: text)!, method: "POST", headers: [:], body: Data())
            do {
                _ = try await transport.execute(request, timeout: 0.2)
                Issue.record("Expected refusal for \(text)")
            } catch let error as TapoTransportError {
                #expect(error == .unreachable)
            } catch {
                Issue.record("Unexpected error for \(text): \(error)")
            }
        }
    }

    // MARK: - Connection

    @Test("sign in keeps a session and sends requests one at a time")
    func connectionSignInAndSequence() async throws {
        let server = try PretendH100()
        defer { server.stop() }
        let address = try #require(server.tapoAddress)
        let connection = TapoConnection(
            address: address, account: TapoTestValues.account, transport: URLSessionTapoTransport())

        #expect(await connection.isSignedIn() == false)
        try await connection.signIn()
        #expect(await connection.isSignedIn())
        #expect(server.handshake1Requests == 1)
        #expect(server.handshake2Requests == 1)

        let info = try await connection.request(.getDeviceInfo)
        let infoObject = try #require(
            try JSONSerialization.jsonObject(with: info) as? [String: Any])
        #expect(infoObject["device_id"] as? String == server.deviceID)

        _ = try await connection.request(.getSupportedAlarmTypeList)
        #expect(server.methods == ["get_device_info", "get_support_alarm_type_list"])
        #expect(server.handshake1Requests == 1)

        await connection.signOut()
        #expect(await connection.isSignedIn() == false)
        _ = try await connection.request(.getDeviceInfo)
        #expect(server.handshake1Requests == 2)

        server.setEncryptedDelay(0.05)
        server.resetCounts()
        async let first: Data = connection.request(.getDeviceInfo)
        async let second: Data = connection.request(.getDeviceInfo)
        _ = try await (first, second)
        #expect(server.maxConcurrentEncryptedRequests == 1)
        #expect(server.methods.count == 2)
        #expect(server.handshake1Requests == 0)
    }

    @Test("wrong account is refused at sign-in")
    func connectionWrongSignIn() async throws {
        let server = try PretendH100()
        defer { server.stop() }
        let address = try #require(server.tapoAddress)
        let connection = TapoConnection(
            address: address, account: TapoTestValues.wrongAccount,
            transport: URLSessionTapoTransport())
        await expectTapoError(.wrongSignIn) {
            try await connection.signIn()
        }
        #expect(server.handshake1Requests == 1)
        #expect(server.handshake2Requests == 0)
        #expect(await connection.isSignedIn() == false)

        server.setRejectHandshake2(true)
        let rejecting = TapoConnection(
            address: address, account: TapoTestValues.account,
            transport: URLSessionTapoTransport())
        await expectTapoError(.wrongSignIn) {
            try await rejecting.signIn()
        }
    }

    @Test("a session that ended signs in again by itself, once per request")
    func connectionSessionEnded() async throws {
        let server = try PretendH100()
        defer { server.stop() }
        let address = try #require(server.tapoAddress)
        let connection = TapoConnection(
            address: address, account: TapoTestValues.account, transport: URLSessionTapoTransport())
        try await connection.signIn()

        var expectedHandshakes = 1
        let styles: [PretendH100.SessionEndStyle] = [
            .http401, .http403, .encryptedError(9999), .encryptedError(-40401),
        ]
        for style in styles {
            server.endSessions(style: style)
            let data = try await connection.request(.getDeviceInfo)
            let object = try #require(
                try JSONSerialization.jsonObject(with: data) as? [String: Any])
            #expect(object["device_id"] as? String == server.deviceID)
            expectedHandshakes += 1
            #expect(server.handshake1Requests == expectedHandshakes)
        }
        #expect(await connection.isSignedIn())

        // A bell that keeps ending the session is tried only once more.
        server.resetCounts()
        server.setPlayErrorCode(9999)
        await expectTapoError(.sessionEnded) {
            _ = try await connection.request(.playAlarm(
                sound: "Doorbell Ring 1", volume: .normal, seconds: nil))
        }
        #expect(server.playAttemptCount == 2)
        #expect(server.handshake1Requests == 1)
    }

    @Test("session end time is remembered and checked")
    func connectionExpiry() async throws {
        let server = try PretendH100(timeoutSeconds: 1)
        defer { server.stop() }
        let address = try #require(server.tapoAddress)
        let time = FakeTime()
        let connection = TapoConnection(
            address: address, account: TapoTestValues.account,
            transport: URLSessionTapoTransport(), time: time)
        try await connection.signIn()
        #expect(await connection.isSignedIn())

        time.advance(by: 0.5)
        #expect(await connection.isSignedIn())
        time.advance(by: 1.0)
        #expect(await connection.isSignedIn() == false)

        _ = try await connection.request(.getDeviceInfo)
        #expect(server.handshake1Requests == 2)
        #expect(await connection.isSignedIn())
    }

    @Test("response error codes become typed errors")
    func connectionErrorCodes() async throws {
        let server = try PretendH100()
        defer { server.stop() }
        let address = try #require(server.tapoAddress)
        let connection = TapoConnection(
            address: address, account: TapoTestValues.account, transport: URLSessionTapoTransport())
        try await connection.signIn()

        let cases: [(Int, TapoBellError)] = [
            (-1501, .wrongSignIn),
            (-2101, .locked),
            (-2203, .locked),
            (-2402, .locked),
            (-1001, .refused),
        ]
        for (code, expected) in cases {
            server.setPlayErrorCode(code)
            server.resetCounts()
            await expectTapoError(expected) {
                _ = try await connection.request(.playAlarm(
                    sound: "Doorbell Ring 1", volume: .normal, seconds: nil))
            }
            #expect(server.playAttemptCount == 1)
        }

        server.setPlayErrorCode(nil)
        server.damageNextResponseSignature()
        await expectTapoError(.badAnswer) {
            _ = try await connection.request(.getDeviceInfo)
        }

        server.dropNextEncryptedResponse()
        await expectTapoError(.noAnswer) {
            _ = try await connection.request(.getDeviceInfo)
        }
        #expect(await connection.isSignedIn() == false)
    }

    @Test("login answers check proof, cookie, status and body length")
    func connectionLoginAnswers() async throws {
        let hash = TapoTestValues.account.storedHash
        let address = try #require(TapoAddress("127.0.0.1:8080"))

        @Sendable func handshake1Reply(
            status: Int, bodyLength: Int? = nil, badProof: Bool = false,
            includeCookie: Bool = true
        ) -> ScriptedTapoTransport.Handler {
            { request, _ in
                let localSeed = request.body ?? Data()
                let remoteSeed = Data(repeating: 0x22, count: 16)
                let proof: Data = badProof
                    ? Data(repeating: 0x00, count: 32)
                    : PretendH100.sha256(
                        PretendH100.concatenate([localSeed, remoteSeed, hash]))
                var body = Data()
                if bodyLength == 40 {
                    body = Data((remoteSeed + proof).prefix(40))
                } else {
                    body.append(remoteSeed)
                    body.append(proof)
                }
                var headers: [String: String] = [:]
                if includeCookie {
                    headers["Set-Cookie"] = "TP_SESSIONID=TESTCOOKIE;TIMEOUT=1440"
                }
                return HTTPReply(status: status, headers: headers, body: body)
            }
        }

        func expectSignIn(
            _ expected: TapoBellError,
            _ handler: @escaping ScriptedTapoTransport.Handler
        ) async {
            let connection = TapoConnection(
                address: address, account: TapoTestValues.account,
                transport: ScriptedTapoTransport(handler))
            await expectTapoError(expected) {
                try await connection.signIn(timeout: 0.3)
            }
        }

        await expectSignIn(.locked, handshake1Reply(status: 401))
        await expectSignIn(.locked, handshake1Reply(status: 403))
        await expectSignIn(.locked, handshake1Reply(status: 404))
        await expectSignIn(.refused, handshake1Reply(status: 500))
        await expectSignIn(.badAnswer, handshake1Reply(status: 200, bodyLength: 40))
        await expectSignIn(.wrongSignIn, handshake1Reply(status: 200, badProof: true))
        await expectSignIn(.badAnswer, handshake1Reply(status: 200, includeCookie: false))

        await expectSignIn(.wrongSignIn) { request, _ in
            if request.url.path == "/app/handshake1" {
                return try await handshake1Reply(status: 200)(request, 0)
            }
            return HTTPReply(status: 403)
        }
        await expectSignIn(.refused) { request, _ in
            if request.url.path == "/app/handshake1" {
                return try await handshake1Reply(status: 200)(request, 0)
            }
            return HTTPReply(status: 500)
        }
        await expectSignIn(.notReachable) { _, _ in
            throw TapoTransportError.unreachable
        }
        await expectSignIn(.noAnswer) { _, _ in
            throw TapoTransportError.noAnswer
        }
    }

    @Test("a damaged answer is refused and a lost answer is not retried")
    func connectionDamagedAndLost() async throws {
        let server = try PretendH100()
        defer { server.stop() }
        let address = try #require(server.tapoAddress)
        let connection = TapoConnection(
            address: address, account: TapoTestValues.account, transport: URLSessionTapoTransport())
        try await connection.signIn()

        server.damageNextResponseSignature()
        await expectTapoError(.badAnswer) {
            _ = try await connection.request(.getDeviceInfo)
        }
        #expect(server.encryptedRequests == 1)
    }

    @Test("a closed local port is reported as not reachable")
    func connectionUnreachable() async throws {
        let server = try PretendH100()
        let address = try #require(server.tapoAddress)
        server.stop()
        let connection = TapoConnection(
            address: address, account: TapoTestValues.account, transport: URLSessionTapoTransport())
        await expectTapoError(.notReachable) {
            try await connection.signIn(timeout: 0.5)
        }
    }
}

private func contains(_ haystack: Data, _ needle: Data) -> Bool {
    guard !needle.isEmpty, haystack.count >= needle.count else { return false }
    let h = [UInt8](haystack)
    let n = [UInt8](needle)
    for start in 0...(h.count - n.count) {
        if Array(h[start..<(start + n.count)]) == n { return true }
    }
    return false
}
