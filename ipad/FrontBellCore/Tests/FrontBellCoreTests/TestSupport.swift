import Foundation
@testable import FrontBellCore

actor FakeTransport: HTTPTransport {
    private var handlers: [@Sendable (HTTPRequest) throws -> HTTPReply]
    private(set) var requests: [HTTPRequest] = []
    private(set) var timeouts: [TimeInterval] = []

    init(_ handler: @escaping @Sendable (HTTPRequest) throws -> HTTPReply) {
        handlers = [handler]
    }

    init(handlers: [@Sendable (HTTPRequest) throws -> HTTPReply]) {
        self.handlers = handlers
    }

    func execute(_ request: HTTPRequest, timeout: TimeInterval) async throws -> HTTPReply {
        requests.append(request)
        timeouts.append(timeout)
        guard !handlers.isEmpty else { throw SystemError.unavailable }
        let handler = handlers.count > 1 ? handlers.removeFirst() : handlers[0]
        return try handler(request)
    }
}

final class LockedBox<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var value: T
    init(_ value: T) { self.value = value }
    func get() -> T { lock.lock(); defer { lock.unlock() }; return value }
    func set(_ newValue: T) { lock.lock(); value = newValue; lock.unlock() }
    func update(_ body: (inout T) -> Void) { lock.lock(); body(&value); lock.unlock() }
}

final class FakeTime: TimeSource, @unchecked Sendable {
    private let lock = NSLock()
    private var current: Date
    private var recorded: [Duration] = []
    private var sleepError: Error?

    init(start: Date = Date(timeIntervalSince1970: 1_000_000)) { current = start }

    func now() -> Date {
        lock.lock(); defer { lock.unlock() }
        return current
    }

    func sleep(for duration: Duration) async throws {
        if let error = lock.withLock({ sleepError }) { throw error }
        lock.withLock {
            recorded.append(duration)
            current = current.addingTimeInterval(seconds(duration))
        }
    }

    func setSleepError(_ error: Error?) {
        lock.lock(); sleepError = error; lock.unlock()
    }

    func advance(by interval: TimeInterval) {
        lock.lock(); current = current.addingTimeInterval(interval); lock.unlock()
    }

    var sleeps: [Duration] {
        lock.lock(); defer { lock.unlock() }
        return recorded
    }
}

func seconds(_ duration: Duration) -> Double {
    Double(duration.components.seconds) + Double(duration.components.attoseconds) / 1e18
}

func reply(_ status: Int, json: String = "", headers: [String: String] = [:]) -> HTTPReply {
    HTTPReply(status: status, headers: headers, body: Data(json.utf8))
}

func bodyJSON(_ request: HTTPRequest) -> [String: Any] {
    guard let body = request.body,
          let object = try? JSONSerialization.jsonObject(with: body) as? [String: Any] else { return [:] }
    return object
}

func header(_ request: HTTPRequest, _ name: String) -> String? {
    request.headers.first { $0.key.caseInsensitiveCompare(name) == .orderedSame }?.value
}

let sampleSettingsJSON = """
{"building_name":"Harbour House","time_zone":"Pacific/Auckland","hours":[{"day":"mon","from":"08:00","to":"17:00"}],
 "companies":[{"id":"1","name":"Marlow Law"}]}
"""
