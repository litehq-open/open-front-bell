import Foundation
import Testing
@testable import FrontBellCore

/// A fixed local network for finder tests.
struct FixedNetwork: LocalNetworkProviding {
    let subnetList: [LocalSubnet]

    init(_ subnetList: [LocalSubnet]) {
        self.subnetList = subnetList
    }

    init(address: String, prefixLength: Int) {
        subnetList = [LocalSubnet(address: address, prefixLength: prefixLength)]
    }

    func subnets() -> [LocalSubnet] { subnetList }
}

/// A transport that records how many probes run at once and with what timeout,
/// then reports every address as unreachable.
final class ProbeRecordingTransport: TapoTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var active = 0
    private var maximum = 0
    private var recorded: [(url: String, timeout: TimeInterval)] = []
    private let delay: TimeInterval

    init(delay: TimeInterval = 0.015) {
        self.delay = delay
    }

    func execute(_ request: HTTPRequest, timeout: TimeInterval) async throws -> HTTPReply {
        lock.withLock {
            active += 1
            maximum = max(maximum, active)
            recorded.append((request.url.absoluteString, timeout))
        }
        defer {
            lock.withLock { active -= 1 }
        }
        if delay > 0 {
            try? await Task.sleep(for: .milliseconds(Int(delay * 1000)))
        }
        throw TapoTransportError.unreachable
    }

    var calls: [(url: String, timeout: TimeInterval)] {
        lock.withLock { recorded }
    }

    var maximumActive: Int {
        lock.withLock { maximum }
    }
}

/// A transport driven by test closures, one per request. The last closure is
/// reused when the list runs out.
final class ScriptedTapoTransport: TapoTransport, @unchecked Sendable {
    typealias Handler = @Sendable (HTTPRequest, TimeInterval) async throws -> HTTPReply

    private let lock = NSLock()
    private var handlers: [Handler]
    private var recorded: [HTTPRequest] = []
    private var recordedTimeouts: [TimeInterval] = []

    init(_ handler: @escaping Handler) {
        handlers = [handler]
    }

    init(handlers: [Handler]) {
        self.handlers = handlers
    }

    func execute(_ request: HTTPRequest, timeout: TimeInterval) async throws -> HTTPReply {
        let handler = lock.withLock {
            recorded.append(request)
            recordedTimeouts.append(timeout)
            return handlers.count > 1 ? handlers.removeFirst() : handlers[0]
        }
        return try await handler(request, timeout)
    }

    var requests: [HTTPRequest] {
        lock.withLock { recorded }
    }

    var timeouts: [TimeInterval] {
        lock.withLock { recordedTimeouts }
    }
}


/// Routes simulated local addresses to real loopback servers on chosen ports.
/// The test machines only bind 127.0.0.1, so a finder test that needs several
/// bells at one port uses this to give each a distinct local address while
/// still speaking real HTTP to a separate pretend bell.
final class LoopbackRouterTransport: TapoTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var routes: [String: UInt16]
    private let real = URLSessionTapoTransport()

    init(routes: [String: UInt16] = [:]) {
        self.routes = routes
    }

    func setPort(_ port: UInt16, for host: String) {
        lock.withLock { routes[host] = port }
    }

    func remove(host: String) {
        lock.withLock { _ = routes.removeValue(forKey: host) }
    }

    func execute(_ request: HTTPRequest, timeout: TimeInterval) async throws -> HTTPReply {
        guard let host = request.url.host, let port = lock.withLock({ routes[host] }),
              var components = URLComponents(url: request.url, resolvingAgainstBaseURL: false)
        else {
            throw TapoTransportError.unreachable
        }
        components.host = "127.0.0.1"
        components.port = Int(port)
        guard let url = components.url else {
            throw TapoTransportError.unreachable
        }
        var mapped = request
        mapped.url = url
        return try await real.execute(mapped, timeout: timeout)
    }
}

/// Wraps the account and server addresses used in tests.
enum TapoTestValues {
    static let email = "bell@harbour.example"
    static let password = "only-for-the-test"
    static let accountHashHex =
        "cf7d27666dabe7c2fdc90ce0997cfeab1bc40f6ad7515dee394be9e0cd96ad3e"

    static var account: TapoAccount {
        TapoAccount(email: email, password: password)
    }

    static var wrongAccount: TapoAccount {
        TapoAccount(email: email, password: "not-the-password")
    }
}

func waitFor(_ condition: @escaping @Sendable () -> Bool, timeout: TimeInterval = 2) async -> Bool {
    let deadline = Date().addingTimeInterval(timeout)
    while Date() < deadline {
        if condition() { return true }
        try? await Task.sleep(for: .milliseconds(10))
    }
    return condition()
}

func expectTapoError(
    _ expected: TapoBellError,
    sourceLocation: SourceLocation = #_sourceLocation,
    _ body: () async throws -> Void
) async {
    do {
        try await body()
        Issue.record("Expected \(expected), but nothing was thrown", sourceLocation: sourceLocation)
    } catch let error as TapoBellError {
        #expect(error == expected, sourceLocation: sourceLocation)
    } catch {
        Issue.record(
            "Expected \(expected), but got \(error)", sourceLocation: sourceLocation)
    }
}
