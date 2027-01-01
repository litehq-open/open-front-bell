import Foundation
import CryptoKit
import Security

public enum SystemError: Error, Equatable, Sendable {
    case switchedOff, gone, invalid, tooMany(TimeInterval?), unavailable
}

public struct HTTPRequest: Sendable {
    public var url: URL
    public var method: String
    public var headers: [String: String]
    public var body: Data?
    public init(url: URL, method: String, headers: [String: String] = [:], body: Data? = nil) {
        self.url = url; self.method = method; self.headers = headers; self.body = body
    }
}

public struct HTTPReply: Sendable {
    public let status: Int
    public let headers: [String: String]
    public let body: Data
    public init(status: Int, headers: [String: String] = [:], body: Data = Data()) {
        self.status = status; self.headers = headers; self.body = body
    }

    func header(_ name: String) -> String? {
        headers.first { $0.key.caseInsensitiveCompare(name) == .orderedSame }?.value
    }
}

/// The one place HTTP happens. Tests use a fake so they need no network.
public protocol HTTPTransport: Sendable {
    func execute(_ request: HTTPRequest, timeout: TimeInterval) async throws -> HTTPReply
}

public struct URLSessionTransport: HTTPTransport {
    public static let maxReplyBytes = 2 * 1024 * 1024
    public init() {}

    static func allowsRedirect(to url: URL, allowedHost: String) -> Bool {
        url.scheme?.lowercased() == "https"
            && url.host?.caseInsensitiveCompare(allowedHost) == .orderedSame
    }

    public func execute(_ request: HTTPRequest, timeout: TimeInterval) async throws -> HTTPReply {
        guard request.url.scheme?.lowercased() == "https",
              let host = request.url.host, !host.isEmpty else { throw SystemError.invalid }
        var urlRequest = URLRequest(url: request.url, timeoutInterval: timeout)
        urlRequest.httpMethod = request.method
        urlRequest.httpBody = request.body
        for (name, value) in request.headers { urlRequest.setValue(value, forHTTPHeaderField: name) }

        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = timeout
        configuration.timeoutIntervalForResource = timeout
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        let delegate = TransportDelegate(allowedHost: host, maxBytes: Self.maxReplyBytes)
        let session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        return try await withCheckedThrowingContinuation { continuation in
            delegate.setContinuation(continuation)
            let task = session.dataTask(with: urlRequest)
            task.resume()
        }
    }
}

private final class TransportDelegate: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let allowedHost: String
    private let maxBytes: Int
    private let lock = NSLock()
    private var continuation: CheckedContinuation<HTTPReply, Error>?
    private var response: HTTPURLResponse?
    private var data = Data()
    private var stopped = false

    init(allowedHost: String, maxBytes: Int) {
        self.allowedHost = allowedHost
        self.maxBytes = maxBytes
    }

    func setContinuation(_ continuation: CheckedContinuation<HTTPReply, Error>) {
        lock.lock(); self.continuation = continuation; lock.unlock()
    }

    func urlSession(
        _ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        if let http = response as? HTTPURLResponse {
            lock.lock(); self.response = http; lock.unlock()
            if http.expectedContentLength > Int64(maxBytes) {
                lock.lock(); stopped = true; lock.unlock()
                completionHandler(.cancel)
                finish(.failure(SystemError.unavailable))
                return
            }
        }
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        lock.lock()
        if stopped { lock.unlock(); return }
        if self.data.count + data.count > maxBytes {
            stopped = true
            lock.unlock()
            dataTask.cancel()
            finish(.failure(SystemError.unavailable))
            return
        }
        self.data.append(data)
        lock.unlock()
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard error == nil else { finish(.failure(SystemError.unavailable)); return }
        lock.lock()
        let response = self.response
        let body = self.data
        lock.unlock()
        guard let http = response else { finish(.failure(SystemError.unavailable)); return }
        var headers: [String: String] = [:]
        for (name, value) in http.allHeaderFields {
            guard let name = name as? String else { continue }
            headers[name.lowercased()] = String(describing: value)
        }
        finish(.success(HTTPReply(status: http.statusCode, headers: headers, body: body)))
    }

    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
    ) {
        guard let url = request.url, URLSessionTransport.allowsRedirect(to: url, allowedHost: allowedHost) else {
            completionHandler(nil)
            return
        }
        completionHandler(request)
    }

    private func finish(_ result: Result<HTTPReply, Error>) {
        lock.lock()
        let continuation = self.continuation
        self.continuation = nil
        lock.unlock()
        continuation?.resume(with: result)
    }
}

public actor SystemClient: ConnectedSystem {
    public static let timeout: TimeInterval = 10
    public static let maxReplyBytes = URLSessionTransport.maxReplyBytes

    private let root: URL
    private let transport: any HTTPTransport
    private let onSwitchedOff: (@Sendable () async -> Void)?
    private var key: String?
    private var etag: String?
    private var authGeneration = 0
    private let time: any TimeSource
    /// When the system last answered with success.
    public private(set) var lastContact: Date?
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    public init(
        address: String,
        key: String? = nil,
        transport: any HTTPTransport = URLSessionTransport(),
        time: any TimeSource = SystemTime(),
        onSwitchedOff: (@Sendable () async -> Void)? = nil
    ) throws {
        self.time = time
        root = try Self.rootURL(from: address)
        self.key = key
        self.transport = transport
        self.onSwitchedOff = onSwitchedOff
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(Self.format(date))
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let text = try container.decode(String.self)
            guard let date = Self.parseDate(text) else {
                throw DecodingError.dataCorruptedError(in: container, debugDescription: "Not an ISO 8601 date with time zone")
            }
            return date
        }
        self.encoder = encoder
        self.decoder = decoder
    }

    private static func rootURL(from address: String) throws -> URL {
        let trimmed = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw SystemError.invalid }
        let text = trimmed.contains("://") ? trimmed : "https://" + trimmed
        guard var components = URLComponents(string: text),
              components.scheme?.lowercased() == "https",
              let host = components.host, !host.isEmpty,
              components.user == nil, components.password == nil else { throw SystemError.invalid }
        components.scheme = "https"
        components.query = nil
        components.fragment = nil
        var path = components.path
        while path.hasSuffix("/") { path.removeLast() }
        if !path.hasSuffix("/front-bell/v1") { path += "/front-bell/v1" }
        components.path = path
        guard let url = components.url else { throw SystemError.invalid }
        return url
    }

    static func format(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        return formatter.string(from: date)
    }

    static func parseDate(_ text: String) -> Date? {
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        if let date = plain.date(from: text) { return date }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fractional.date(from: text)
    }

    private func call(
        _ path: String, method: String, body: (any Encodable)? = nil, auth: Bool = true,
        extra: [String: String] = [:], alsoReceived: Set<Int> = []
    ) async throws -> HTTPReply {
        guard let url = URL(string: root.absoluteString + "/" + path),
              url.scheme?.lowercased() == "https",
              let host = url.host, host.caseInsensitiveCompare(root.host ?? "") == .orderedSame else {
            throw SystemError.invalid
        }
        var headers = extra
        headers["Front-Bell-Guide"] = "1"
        headers["Accept"] = "application/json"
        if auth, let key { headers["Authorization"] = "Bearer \(key)" }
        let data: Data?
        if let body {
            do { data = try encoder.encode(AnyEncodable(body)) } catch { throw SystemError.invalid }
            headers["Content-Type"] = "application/json"
        } else {
            data = nil
        }
        let callGeneration = authGeneration
        let reply: HTTPReply
        do {
            reply = try await transport.execute(HTTPRequest(url: url, method: method, headers: headers, body: data), timeout: Self.timeout)
        } catch {
            throw SystemError.unavailable
        }
        if authGeneration != callGeneration { throw SystemError.switchedOff }
        guard reply.body.count <= Self.maxReplyBytes else { throw SystemError.unavailable }
        if alsoReceived.contains(reply.status) {
            lastContact = time.now()
            return reply
        }
        switch reply.status {
        case 401:
            key = nil
            etag = nil
            authGeneration += 1
            await onSwitchedOff?()
            throw SystemError.switchedOff
        case 404, 410:
            throw SystemError.gone
        case 422:
            throw SystemError.invalid
        case 429:
            throw SystemError.tooMany(Self.retryAfter(reply))
        case 200...299, 304:
            lastContact = time.now()
            return reply
        default:
            throw SystemError.unavailable
        }
    }

    private static let maxRetryAfter: TimeInterval = 3600

    private static func retryAfter(_ reply: HTTPReply) -> TimeInterval? {
        guard let raw = reply.header("retry-after") else { return nil }
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let seconds = TimeInterval(text) { return limitedRetryAfter(seconds) }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        guard let date = formatter.date(from: text) else { return nil }
        return limitedRetryAfter(date.timeIntervalSinceNow)
    }

    private static func limitedRetryAfter(_ seconds: TimeInterval) -> TimeInterval {
        guard !seconds.isNaN else { return 0 }
        return min(max(0, seconds), maxRetryAfter)
    }

    private func decode<T: Decodable>(_ type: T.Type, from reply: HTTPReply) throws -> T {
        do { return try decoder.decode(type, from: reply.body) } catch { throw SystemError.invalid }
    }

    private func ringAnswer(from reply: HTTPReply) throws -> RingAnswer {
        let state = try decode(RingState.self, from: reply)
        guard let answer = RingAnswer(rawValue: state.state) else { throw SystemError.invalid }
        return answer
    }

    public func send(ring: RingMessage, id: UUID) async throws -> RingAnswer {
        let reply = try await call("rings/\(id.uuidString)", method: "PUT", body: ring)
        return try ringAnswer(from: reply)
    }

    public func answer(ringID: UUID) async throws -> RingAnswer {
        let reply = try await call("rings/\(ringID.uuidString)", method: "GET")
        return try ringAnswer(from: reply)
    }

    /// A system from before this message answers 404 or 405. That counts as received.
    public func cancel(ringID: UUID) async throws {
        // A cancel can come late. Without a key it has nobody to go to.
        if key == nil, authGeneration > 0 { throw SystemError.switchedOff }
        _ = try await call("rings/\(ringID.uuidString)", method: "DELETE", alsoReceived: [404, 405])
    }

    public func settings() async throws -> DoorSettings? {
        let reply = try await call("settings", method: "GET", extra: etag.map { ["If-None-Match": $0] } ?? [:])
        if reply.status == 304 {
            if let newETag = reply.header("etag") { etag = newETag }
            return nil
        }
        let settings = try decode(DoorSettings.self, from: reply)
        guard SettingsRules.isValid(settings) else { throw SystemError.invalid }
        etag = reply.header("etag")
        return settings
    }

    public func startConnect() async throws -> ConnectStart {
        let reply = try await call("connect", method: "POST", auth: false)
        let start = try decode(ConnectStart.self, from: reply)
        guard Self.valid(start, rootHost: root.host ?? "") else { throw SystemError.invalid }
        return start
    }

    public func claim(_ token: String) async throws -> ConnectDone? {
        let reply = try await call("connect/claim", method: "POST", body: Claim(token: token), auth: false)
        if reply.status == 202 { return nil }
        let done = try decode(ConnectDone.self, from: reply)
        guard done.deviceKey.count >= 32, done.doorName.count <= 80 else { throw SystemError.invalid }
        return done
    }

    public func send(details: VisitorDetails, id: UUID) async throws {
        _ = try await call("details/\(id.uuidString)", method: "PUT", body: details)
    }

    public func health(_ health: HealthMessage) async throws {
        _ = try await call("health", method: "PUT", body: health)
    }

    public func forgetKey() {
        key = nil
        etag = nil
        authGeneration += 1
    }

    private static func valid(_ start: ConnectStart, rootHost: String) -> Bool {
        guard start.code.range(of: "^[0-9]{6}$", options: .regularExpression) != nil,
              start.claimToken.count >= 32,
              start.expiresIn == 600,
              (2...30).contains(start.intervalSeconds) else { return false }
        if let approve = start.approveURL {
            guard approve.scheme?.lowercased() == "https",
                  let host = approve.host, host.caseInsensitiveCompare(rootHost) == .orderedSame,
                  approve.user == nil, approve.password == nil else { return false }
        }
        return true
    }
}

private struct AnyEncodable: Encodable {
    let encodeIt: (Encoder) throws -> Void
    init(_ value: any Encodable) { encodeIt = value.encode }
    func encode(to encoder: Encoder) throws { try encodeIt(encoder) }
}

private struct RingState: Decodable { let state: String }
private struct Claim: Encodable { let claim_token: String; init(token: String) { claim_token = token } }

public struct ConnectStart: Decodable, Equatable, Sendable, CustomStringConvertible {
    public let code: String
    public let claimToken: String
    public let expiresIn: Int
    public let intervalSeconds: Int
    public let approveURL: URL?
    enum CodingKeys: String, CodingKey {
        case code, claimToken = "claim_token", expiresIn = "expires_in"
        case intervalSeconds = "interval_seconds", approveURL = "approve_url"
    }
    public var description: String { "ConnectStart(code: \(code), expiresIn: \(expiresIn), intervalSeconds: \(intervalSeconds))" }
}

public struct ConnectDone: Decodable, Equatable, Sendable, CustomStringConvertible {
    public let deviceKey: String
    public let doorName: String
    enum CodingKeys: String, CodingKey { case deviceKey = "device_key", doorName = "door_name" }
    public var description: String { "ConnectDone(doorName: \(doorName))" }
}

public struct HealthMessage: Encodable, Sendable {
    public let appVersion: String
    public let waitingDetails: Int?
    public let bells: [BellHealth]
    public init(appVersion: String, waitingDetails: Int? = nil, bells: [BellHealth]) {
        self.appVersion = appVersion; self.waitingDetails = waitingDetails; self.bells = bells
    }
    enum CodingKeys: String, CodingKey { case appVersion = "app_version", waitingDetails = "waiting_details", bells }
}

public struct BellHealth: Encodable, Equatable, Sendable {
    public let bellID: String
    public let name: String?
    public let reachable: Bool
    public init(bellID: String, name: String? = nil, reachable: Bool) {
        self.bellID = bellID; self.name = name; self.reachable = reachable
    }
    enum CodingKeys: String, CodingKey { case bellID = "bell_id", name, reachable }
}
