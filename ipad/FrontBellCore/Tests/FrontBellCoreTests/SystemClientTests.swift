import Foundation
import Testing
@testable import FrontBellCore

private let ringID = UUID(uuidString: "11111111-1111-1111-1111-111111111111")!
private let detailsID = UUID(uuidString: "22222222-2222-2222-2222-222222222222")!

private func startJSON(
    code: String = "123456",
    token: String = String(repeating: "a", count: 32),
    expires: Int = 600,
    interval: Int = 5,
    approve: String? = nil
) -> String {
    var fields = [
        "\"code\":\"\(code)\"",
        "\"claim_token\":\"\(token)\"",
        "\"expires_in\":\(expires)",
        "\"interval_seconds\":\(interval)"
    ]
    if let approve { fields.append("\"approve_url\":\"\(approve)\"") }
    return "{\(fields.joined(separator: ","))}"
}

@Test func hostOrAddressGetsHTTPSAndGuidePath() async throws {
    for input in ["system.example", "https://system.example", "https://system.example/"] {
        let transport = FakeTransport { _ in reply(200, json: #"{"state":"waiting"}"#) }
        let client = try SystemClient(address: input, key: "the-key", transport: transport)
        let ring = RingMessage(companyID: "company-1", rangAt: Date(timeIntervalSince1970: 0), bell: .rang)
        #expect(try await client.send(ring: ring, id: ringID) == .waiting)
        let request = await transport.requests[0]
        let timeouts = await transport.timeouts
        #expect(request.url.absoluteString == "https://system.example/front-bell/v1/rings/\(ringID.uuidString)")
        #expect(request.method == "PUT")
        #expect(header(request, "Front-Bell-Guide") == "1")
        #expect(header(request, "Authorization") == "Bearer the-key")
        #expect(timeouts == [10])
    }
}

@Test func refusesUnsafeAddresses() {
    let transport = FakeTransport { _ in reply(200) }
    for address in ["", "   ", "http://system.example", "https://user@system.example", "https://user:pass@system.example"] {
        #expect(throws: SystemError.invalid) {
            _ = try SystemClient(address: address, transport: transport)
        }
    }
}

@Test func approveURLMustBeHTTPSOnTheSameHost() async throws {
    let sameHost = try SystemClient(address: "system.example", transport: FakeTransport { _ in
        reply(201, json: startJSON(approve: "https://SYSTEM.example/approve"))
    })
    let start = try await sameHost.startConnect()
    #expect(start.code == "123456")

    for approve in ["http://system.example/approve", "https://other.example/approve"] {
        let client = try SystemClient(address: "system.example", transport: FakeTransport { _ in
            reply(201, json: startJSON(approve: approve))
        })
        await #expect(throws: SystemError.invalid) { _ = try await client.startConnect() }
    }
}

@Test func connectStartLimitsAreEnforced() async throws {
    let badStarts = [
        startJSON(code: "12345"),
        startJSON(code: "abcdef"),
        startJSON(token: String(repeating: "a", count: 31)),
        startJSON(expires: 599),
        startJSON(interval: 1),
        startJSON(interval: 31)
    ]
    for json in badStarts {
        let client = try SystemClient(address: "system.example", transport: FakeTransport { _ in reply(201, json: json) })
        await #expect(throws: SystemError.invalid) { _ = try await client.startConnect() }
    }
}

@Test func claimReportsPendingApprovedAndExpired() async throws {
    let token = String(repeating: "c", count: 32)
    let transport = FakeTransport(handlers: [
        { _ in reply(202) },
        { _ in reply(200, json: #"{"device_key":"\#(String(repeating: "k", count: 32))","door_name":"Front door"}"#) }
    ])
    let client = try SystemClient(address: "system.example", transport: transport)
    #expect(try await client.claim(token) == nil)
    let done = try await client.claim(token)
    #expect(done?.deviceKey == String(repeating: "k", count: 32))
    #expect(done?.doorName == "Front door")
    let requests = await transport.requests
    #expect(requests[0].url.absoluteString == "https://system.example/front-bell/v1/connect/claim")
    #expect(requests[0].method == "POST")
    #expect(header(requests[0], "Authorization") == nil)
    #expect(header(requests[0], "Front-Bell-Guide") == "1")
    #expect(bodyJSON(requests[0])["claim_token"] as? String == token)

    let expired = try SystemClient(address: "system.example", transport: FakeTransport { _ in reply(410) })
    await #expect(throws: SystemError.gone) { _ = try await expired.claim(token) }
}

@Test func settingsUseETagAndRefuseUnsafeLogo() async throws {
    let transport = FakeTransport(handlers: [
        { _ in reply(200, json: sampleSettingsJSON, headers: ["ETag": "\"one\""]) },
        { _ in reply(304) },
        { _ in reply(200, json: sampleSettingsJSON, headers: ["etag": "\"two\""]) },
        { _ in reply(200, json: sampleSettingsJSON) }
    ])
    let client = try SystemClient(address: "system.example", key: "key", transport: transport)
    let first = try await client.settings()
    #expect(first?.buildingName == "Harbour House")
    #expect(try await client.settings() == nil)
    _ = try await client.settings()
    _ = try await client.settings()

    let requests = await transport.requests
    #expect(requests[0].url.absoluteString == "https://system.example/front-bell/v1/settings")
    #expect(requests[0].method == "GET")
    #expect(header(requests[0], "If-None-Match") == nil)
    #expect(header(requests[1], "If-None-Match") == "\"one\"")
    #expect(header(requests[2], "If-None-Match") == "\"one\"")
    #expect(header(requests[3], "If-None-Match") == "\"two\"")

    let httpLogo = sampleSettingsJSON.replacingOccurrences(
        of: #""companies""#, with: #""logo_url":"http://system.example/logo.png","companies"#
    )
    let bad = try SystemClient(address: "system.example", transport: FakeTransport { _ in reply(200, json: httpLogo) })
    await #expect(throws: SystemError.invalid) { _ = try await bad.settings() }
}

@Test func ringMessagesMatchTheGuide() async throws {
    let transport = FakeTransport(handlers: [
        { _ in reply(200, json: #"{"state":"coming"}"#) },
        { _ in reply(200, json: #"{"state":"cannot_come"}"#) }
    ])
    let client = try SystemClient(address: "system.example", key: "key", transport: transport)
    let date = Date(timeIntervalSince1970: 0)
    let ring = RingMessage(companyID: "company-1", rangAt: date, bell: .rang, again: true)
    #expect(try await client.send(ring: ring, id: ringID) == .coming)
    #expect(try await client.answer(ringID: ringID) == .cannotCome)

    let requests = await transport.requests
    #expect(requests[0].url.absoluteString == "https://system.example/front-bell/v1/rings/\(ringID.uuidString)")
    #expect(header(requests[0], "Authorization") == "Bearer key")
    #expect(header(requests[0], "Content-Type") == "application/json")
    let body = bodyJSON(requests[0])
    #expect(body["company_id"] as? String == "company-1")
    #expect(body["bell"] as? String == "rang")
    #expect(body["again"] as? Bool == true)
    let rangAt = body["rang_at"] as? String
    #expect(rangAt == "1970-01-01T00:00:00Z")

    #expect(requests[1].url.absoluteString == "https://system.example/front-bell/v1/rings/\(ringID.uuidString)")
    #expect(requests[1].method == "GET")
    #expect(requests[1].body == nil)
}

@Test func detailsAndHealthMatchTheGuide() async throws {
    let transport = FakeTransport { _ in reply(204) }
    let client = try SystemClient(address: "system.example", key: "key", transport: transport)
    let details = VisitorDetails(
        companyID: "company-1", ringID: ringID, leftAt: Date(timeIntervalSince1970: 60),
        name: "Visitor", phone: "555", email: "visitor@example.test", message: "Hello"
    )
    try await client.send(details: details, id: detailsID)
    let health = HealthMessage(
        appVersion: "1.0", waitingDetails: 2,
        bells: [BellHealth(bellID: "bell-1", name: "Front", reachable: true)]
    )
    try await client.health(health)

    let requests = await transport.requests
    #expect(requests[0].url.absoluteString == "https://system.example/front-bell/v1/details/\(detailsID.uuidString)")
    #expect(requests[0].method == "PUT")
    let detailsBody = bodyJSON(requests[0])
    #expect(detailsBody["company_id"] as? String == "company-1")
    #expect(detailsBody["ring_id"] as? String == ringID.uuidString)
    #expect(detailsBody["left_at"] as? String == "1970-01-01T00:01:00Z")
    #expect(detailsBody["name"] as? String == "Visitor")

    #expect(requests[1].url.absoluteString == "https://system.example/front-bell/v1/health")
    #expect(requests[1].method == "PUT")
    let healthBody = bodyJSON(requests[1])
    #expect(healthBody["app_version"] as? String == "1.0")
    #expect(healthBody["waiting_details"] as? Int == 2)
    let bells = healthBody["bells"] as? [[String: Any]]
    #expect(bells?.first?["bell_id"] as? String == "bell-1")
    #expect(bells?.first?["reachable"] as? Bool == true)
}

@Test func typedErrorsAndRetryAfter() async throws {
    let cases: [(Int, [String: String], SystemError)] = [
        (401, [:], .switchedOff),
        (404, [:], .gone),
        (410, [:], .gone),
        (422, [:], .invalid),
        (429, ["Retry-After": "17"], .tooMany(17)),
        (429, [:], .tooMany(nil)),
        (500, [:], .unavailable)
    ]
    for (status, headers, expected) in cases {
        let client = try SystemClient(address: "system.example", transport: FakeTransport { _ in
            HTTPReply(status: status, headers: headers, body: Data(#"{"code":"x","message":"y"}"#.utf8))
        })
        let ring = RingMessage(companyID: "c", rangAt: Date(), bell: .none)
        await #expect(throws: expected) { _ = try await client.send(ring: ring, id: ringID) }
    }

    let failing = try SystemClient(address: "system.example", transport: FakeTransport { _ in
        throw URLError(.notConnectedToInternet)
    })
    let ring = RingMessage(companyID: "c", rangAt: Date(), bell: .none)
    await #expect(throws: SystemError.unavailable) { _ = try await failing.send(ring: ring, id: ringID) }

    let oversized = try SystemClient(address: "system.example", transport: FakeTransport { _ in
        HTTPReply(status: 200, body: Data(count: 2 * 1024 * 1024 + 1))
    })
    await #expect(throws: SystemError.unavailable) { _ = try await oversized.send(ring: ring, id: ringID) }

    let malformed = try SystemClient(address: "system.example", transport: FakeTransport { _ in reply(200, json: "not json") })
    await #expect(throws: SystemError.invalid) { _ = try await malformed.send(ring: ring, id: ringID) }
}

@Test func retryAfterIsLimitedToOneHour() async throws {
    let ring = RingMessage(companyID: "c", rangAt: Date(), bell: .none)
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = TimeZone(secondsFromGMT: 0)
    formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
    let farFuture = formatter.string(from: Date().addingTimeInterval(5 * 365 * 24 * 60 * 60))
    let cases: [(String, SystemError)] = [
        (String(repeating: "9", count: 30), .tooMany(3600)),
        ("-30", .tooMany(0)),
        ("inf", .tooMany(3600)),
        ("-inf", .tooMany(0)),
        ("nan", .tooMany(0)),
        (farFuture, .tooMany(3600)),
        (formatter.string(from: Date().addingTimeInterval(-24 * 60 * 60)), .tooMany(0))
    ]
    for (headerValue, expected) in cases {
        let client = try SystemClient(address: "system.example", transport: FakeTransport { _ in
            HTTPReply(status: 429, headers: ["Retry-After": headerValue], body: Data())
        })
        await #expect(throws: expected) { _ = try await client.send(ring: ring, id: ringID) }
    }
}

@Test func switchedOffForgetsTheKey() async throws {
    let transport = FakeTransport(handlers: [
        { _ in reply(401) },
        { _ in reply(200, json: #"{"state":"waiting"}"#) }
    ])
    let client = try SystemClient(address: "system.example", key: "secret-key", transport: transport)
    let ring = RingMessage(companyID: "c", rangAt: Date(), bell: .none)
    await #expect(throws: SystemError.switchedOff) { _ = try await client.send(ring: ring, id: ringID) }
    _ = try await client.send(ring: ring, id: ringID)
    let requests = await transport.requests
    #expect(header(requests[0], "Authorization") == "Bearer secret-key")
    #expect(header(requests[1], "Authorization") == nil)
}

@Test func errorsAndDescriptionsHideSecrets() async throws {
    let token = String(repeating: "t", count: 32)
    let secret = String(repeating: "k", count: 32)
    let client = try SystemClient(address: "system.example", transport: FakeTransport { _ in
        reply(200, json: #"{"device_key":"\#(secret)","door_name":"Front"}"#)
    })
    let done = try await client.claim(token)
    #expect(done != nil)
    #expect(!String(describing: done!).contains(secret))

    let start = ConnectStart(
        code: "123456", claimToken: token, expiresIn: 600, intervalSeconds: 5, approveURL: nil
    )
    #expect(!String(describing: start).contains(token))

    let failing = try SystemClient(address: "system.example", transport: FakeTransport { _ in reply(429) })
    do {
        _ = try await failing.claim(token)
        Issue.record("expected tooMany")
    } catch {
        #expect(!String(describing: error).contains(token))
    }
}

@Test func redirectsStayOnTheSameHostOverHTTPS() {
    #expect(URLSessionTransport.allowsRedirect(to: URL(string: "https://system.example/a")!, allowedHost: "system.example"))
    #expect(URLSessionTransport.allowsRedirect(to: URL(string: "https://SYSTEM.example/a")!, allowedHost: "system.example"))
    #expect(!URLSessionTransport.allowsRedirect(to: URL(string: "https://other.example/a")!, allowedHost: "system.example"))
    #expect(!URLSessionTransport.allowsRedirect(to: URL(string: "http://system.example/a")!, allowedHost: "system.example"))
}

@Test func transportRefusesPlainHTTPWithoutNetwork() async {
    let request = HTTPRequest(url: URL(string: "http://system.example/x")!, method: "GET")
    await #expect(throws: SystemError.invalid) {
        _ = try await URLSessionTransport().execute(request, timeout: 10)
    }
}

@Test func datesAreISO8601WithTimeZone() {
    #expect(SystemClient.format(Date(timeIntervalSince1970: 0)) == "1970-01-01T00:00:00Z")
    let offset = SystemClient.parseDate("2026-12-26T10:00:00+13:00")
    #expect(offset == SystemClient.parseDate("2026-12-25T21:00:00Z"))
    #expect(SystemClient.parseDate("2026-12-25T21:00:00.500Z") != nil)
    #expect(SystemClient.parseDate("2026-12-25T21:00:00") == nil)
}
