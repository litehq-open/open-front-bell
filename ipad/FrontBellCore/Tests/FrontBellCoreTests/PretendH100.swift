import CommonCrypto
import CryptoKit
import Darwin
import Foundation

@testable import FrontBellCore

/// A small local server that speaks the same KLAP login and encrypted
/// requests as a Tapo H100 in Third-Party Compatibility mode. It listens on a
/// loopback address and a port chosen by the system, so tests need no real
/// device and no account.
///
/// The crypto and the state machine here are written separately from the
/// app's, so a mistake on one side is not copied into the other.
final class PretendH100: @unchecked Sendable {
    enum Mode: Sendable {
        case klap
        case tpapOnly
        case notTapo
    }

    enum SessionEndStyle: Sendable {
        case http401
        case http403
        case encryptedError(Int)
    }

    struct PlayCall: Equatable, Sendable {
        let sound: String?
        let volume: String?
        let seconds: Int?
    }

    struct RecordedRequest: Sendable {
        let method: String
        let target: String
        let headers: [String: String]
        let body: Data
    }

    enum ServerError: Error, Equatable {
        case socket
        case bind(Int32)
        case listen(Int32)
    }

    static let defaultDeviceID = "00000000000000000000000000000001"
    static let standardSounds: [String] = [
        "Alarm 1", "Alarm 2", "Alarm 3", "Alarm 4", "Alarm 5",
        "Connection 1", "Connection 2",
        "Doorbell Ring 1", "Doorbell Ring 2", "Doorbell Ring 3", "Doorbell Ring 4",
        "Doorbell Ring 5", "Doorbell Ring 6", "Doorbell Ring 7", "Doorbell Ring 8",
        "Doorbell Ring 9", "Doorbell Ring 10",
        "Dripping Tap", "Phone Ring",
    ]

    let host: String
    let port: UInt16
    let deviceID: String
    let accountHash: Data

    private let listenFD: Int32
    private let lock = NSLock()
    private var stopped = false
    private var finishedAccepting = false
    private var mode: Mode
    private var deviceName: String
    private var model: String
    private var firmware: String
    private var signalLevel: Int
    private var rssi: Int
    private var sounds: [String]
    private var inAlarm = false

    private var sessions: [String: Session] = [:]
    private var unknownSessionStyle: SessionEndStyle = .http401
    private var timeoutSeconds = 1440
    private var rejectHandshake2 = false
    private var playDelay: TimeInterval = 0
    private var encryptedDelay: TimeInterval = 0
    private var playErrorCode: Int?
    private var stopErrorCode: Int?
    private var dropNextEncrypted = false
    private var damageNextResponse = false

    private var recorded: [RecordedRequest] = []
    private var handshake1Count = 0
    private var handshake2Count = 0
    private var discoverCount = 0
    private var encryptedRequestCount = 0
    private var decryptedMethods: [String] = []
    private var acceptedPlays: [PlayCall] = []
    private var playAttempts = 0
    private var activeEncrypted = 0
    private var maxActiveEncrypted = 0

    private struct Session {
        let localSeed: Data
        let remoteSeed: Data
        let cipher: ServerCipher
        var expectedSequence: Int32
        var confirmed: Bool
        var endedStyle: SessionEndStyle?
    }

    init(
        host: String = "127.0.0.1",
        port: UInt16 = 0,
        email: String = "bell@harbour.example",
        password: String = "only-for-the-test",
        deviceID: String = PretendH100.defaultDeviceID,
        name: String = "Front Desk",
        model: String = "H100(AU)",
        firmware: String = "1.7.10",
        signal: Int = 3,
        rssi: Int = -48,
        sounds: [String] = PretendH100.standardSounds,
        mode: Mode = .klap,
        timeoutSeconds: Int = 1440
    ) throws {
        self.host = host
        self.deviceID = deviceID
        self.accountHash = Self.authHash(email: email, password: password)
        self.mode = mode
        self.deviceName = name
        self.model = model
        self.firmware = firmware
        self.signalLevel = signal
        self.rssi = rssi
        self.sounds = sounds
        self.timeoutSeconds = timeoutSeconds

        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { throw ServerError.socket }
        var yes: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))
        let flags = fcntl(fd, F_GETFL, 0)
        _ = fcntl(fd, F_SETFL, flags | O_NONBLOCK)

        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = port.bigEndian
        address.sin_addr = in_addr(s_addr: inet_addr(host))
        let bindResult = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
                bind(fd, sockaddrPointer, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bindResult == 0 else {
            let code = errno
            close(fd)
            throw ServerError.bind(code)
        }
        guard listen(fd, 64) == 0 else {
            let code = errno
            close(fd)
            throw ServerError.listen(code)
        }

        var bound = sockaddr_in()
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let nameResult = withUnsafeMutablePointer(to: &bound) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
                getsockname(fd, sockaddrPointer, &length)
            }
        }
        guard nameResult == 0 else {
            close(fd)
            throw ServerError.socket
        }
        self.listenFD = fd
        self.port = UInt16(bigEndian: bound.sin_port)

        DispatchQueue.global(qos: .userInitiated).async { [self] in
            acceptLoop()
        }
    }

    deinit {
        stop()
    }

    var address: String { "\(host):\(port)" }

    var tapoAddress: TapoAddress? {
        TapoAddress(host: host, port: port)
    }

    // MARK: - Test controls

    func setMode(_ mode: Mode) {
        lock.withLock { self.mode = mode }
    }

    func setPlayDelay(_ delay: TimeInterval) {
        lock.withLock { playDelay = delay }
    }

    func setEncryptedDelay(_ delay: TimeInterval) {
        lock.withLock { encryptedDelay = delay }
    }

    func setPlayErrorCode(_ code: Int?) {
        lock.withLock { playErrorCode = code }
    }

    func setStopErrorCode(_ code: Int?) {
        lock.withLock { stopErrorCode = code }
    }

    func dropNextEncryptedResponse() {
        lock.withLock { dropNextEncrypted = true }
    }

    func damageNextResponseSignature() {
        lock.withLock { damageNextResponse = true }
    }

    func setRejectHandshake2(_ reject: Bool) {
        lock.withLock { rejectHandshake2 = reject }
    }

    /// The bell forgets every session, as if the cookie had timed out. The
    /// next request is answered in the chosen way.
    func endSessions(style: SessionEndStyle = .http401) {
        lock.withLock {
            for (key, session) in sessions {
                var updated = session
                updated.endedStyle = style
                sessions[key] = updated
            }
        }
    }

    /// The bell loses its sessions and stops ringing, as after a power cut.
    func restart() {
        lock.withLock {
            sessions.removeAll()
            inAlarm = false
            unknownSessionStyle = .http401
        }
    }

    func resetCounts() {
        lock.withLock {
            handshake1Count = 0
            handshake2Count = 0
            discoverCount = 0
            encryptedRequestCount = 0
            decryptedMethods = []
            playAttempts = 0
            maxActiveEncrypted = 0
            recorded = []
        }
    }

    // MARK: - Observed state

    var isInAlarm: Bool { lock.withLock { inAlarm } }
    var recordedRequests: [RecordedRequest] { lock.withLock { recorded } }
    var handshake1Requests: Int { lock.withLock { handshake1Count } }
    var handshake2Requests: Int { lock.withLock { handshake2Count } }
    var discoverRequests: Int { lock.withLock { discoverCount } }
    var encryptedRequests: Int { lock.withLock { encryptedRequestCount } }
    var methods: [String] { lock.withLock { decryptedMethods } }
    var plays: [PlayCall] { lock.withLock { acceptedPlays } }
    var playAttemptCount: Int { lock.withLock { playAttempts } }
    var maxConcurrentEncryptedRequests: Int { lock.withLock { maxActiveEncrypted } }

    func rawBodies() -> [Data] {
        lock.withLock { recorded.map(\.body) }
    }

    // MARK: - Listening

    private func acceptLoop() {
        defer {
            close(listenFD)
            lock.withLock { finishedAccepting = true }
        }
        while true {
            if lock.withLock({ stopped }) { return }
            var client = sockaddr_in()
            var length = socklen_t(MemoryLayout<sockaddr_in>.size)
            let clientFD = withUnsafeMutablePointer(to: &client) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPointer in
                    accept(listenFD, sockaddrPointer, &length)
                }
            }
            if clientFD < 0 {
                if errno == EINTR { continue }
                if errno == EAGAIN || errno == EWOULDBLOCK {
                    usleep(1000)
                    continue
                }
                return
            }
            DispatchQueue.global(qos: .userInitiated).async { [self] in
                serve(clientFD)
            }
        }
    }

    func stop() {
        lock.lock()
        if stopped {
            let finished = finishedAccepting
            lock.unlock()
            if !finished {
                var spins = 0
                while !lock.withLock({ finishedAccepting }) && spins < 200 {
                    usleep(1000)
                    spins += 1
                }
            }
            return
        }
        stopped = true
        lock.unlock()
        shutdown(listenFD, SHUT_RDWR)
        var spins = 0
        while !lock.withLock({ finishedAccepting }) && spins < 200 {
            usleep(1000)
            spins += 1
        }
    }

    private func serve(_ clientFD: Int32) {
        defer { close(clientFD) }
        // A socket accepted from a non-blocking listener can inherit that
        // flag; make the connection blocking so reads wait for the request.
        let flags = fcntl(clientFD, F_GETFL, 0)
        if flags >= 0 {
            _ = fcntl(clientFD, F_SETFL, flags & ~O_NONBLOCK)
        }
        var timeout = timeval(tv_sec: 10, tv_usec: 0)
        setsockopt(clientFD, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(clientFD, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))

        guard let request = readRequest(clientFD) else { return }
        guard let response = handle(request) else { return }
        _ = writeAll(clientFD, response.bytes)
    }

    // MARK: - HTTP

    struct ParsedRequest {
        let method: String
        let target: String
        let path: String
        let query: String?
        let headers: [String: String]
        let body: Data
    }

    private struct HTTPResponse {
        let status: Int
        let headers: [String: String]
        let body: Data

        var bytes: Data {
            let reason: String
            switch status {
            case 200: reason = "OK"
            case 400: reason = "Bad Request"
            case 401: reason = "Unauthorized"
            case 403: reason = "Forbidden"
            case 404: reason = "Not Found"
            default: reason = "Error"
            }
            var head = "HTTP/1.1 \(status) \(reason)\r\n"
            for (name, value) in headers {
                head += "\(name): \(value)\r\n"
            }
            head += "Content-Length: \(body.count)\r\nConnection: close\r\n\r\n"
            var data = Data(head.utf8)
            data.append(body)
            return data
        }
    }

    private func readRequest(_ fd: Int32) -> ParsedRequest? {
        var bytes: [UInt8] = []
        var headerEnd: Int?
        var contentLength = 0
        var sentContinue = false
        var headers: [String: String] = [:]

        while true {
            if headerEnd == nil, let marker = findHeaderEnd(bytes) {
                headerEnd = marker
                let headerData = Data(bytes[0..<marker])
                guard let headerText = String(data: headerData, encoding: .utf8) else { return nil }
                for line in headerText.components(separatedBy: "\r\n").dropFirst() {
                    guard let colon = line.firstIndex(of: ":") else { continue }
                    let name = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
                    let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                    headers[name] = value
                }
                contentLength = Int(headers["content-length"] ?? "0") ?? 0
                if headers["expect"]?.lowercased() == "100-continue", !sentContinue {
                    sentContinue = true
                    _ = writeAll(fd, Data("HTTP/1.1 100 Continue\r\n\r\n".utf8))
                }
            }
            if let headerEnd, bytes.count >= headerEnd + 4 + contentLength {
                guard let requestLine = String(data: Data(bytes[0..<headerEnd]), encoding: .utf8)?
                    .components(separatedBy: "\r\n").first else { return nil }
                let parts = requestLine.split(separator: " ")
                guard parts.count >= 2 else { return nil }
                let target = String(parts[1])
                let split = target.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)
                let path = String(split[0])
                let query = split.count > 1 ? String(split[1]) : nil
                let body = Data(bytes[(headerEnd + 4)..<(headerEnd + 4 + contentLength)])
                return ParsedRequest(
                    method: String(parts[0]), target: target, path: path, query: query,
                    headers: headers, body: body)
            }
            var buffer = [UInt8](repeating: 0, count: 4096)
            let count = recv(fd, &buffer, buffer.count, 0)
            if count > 0 {
                bytes.append(contentsOf: buffer[0..<count])
            } else if count == 0 {
                return nil
            } else if errno == EINTR {
                continue
            } else {
                return nil
            }
        }
    }

    private func findHeaderEnd(_ bytes: [UInt8]) -> Int? {
        guard bytes.count >= 4 else { return nil }
        for index in 0..<(bytes.count - 3) {
            if bytes[index] == 13, bytes[index + 1] == 10,
               bytes[index + 2] == 13, bytes[index + 3] == 10 {
                return index
            }
        }
        return nil
    }

    private func writeAll(_ fd: Int32, _ data: Data) -> Bool {
        data.withUnsafeBytes { raw in
            guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { return true }
            var sent = 0
            let total = raw.count
            while sent < total {
                let result = send(fd, base + sent, total - sent, 0)
                if result > 0 {
                    sent += result
                } else if result < 0 && errno == EINTR {
                    continue
                } else {
                    return false
                }
            }
            return true
        }
    }

    // MARK: - Protocol

    private func handle(_ request: ParsedRequest) -> HTTPResponse? {
        lock.withLock {
            recorded.append(RecordedRequest(
                method: request.method, target: request.target,
                headers: request.headers, body: request.body))
        }

        let currentMode = lock.withLock { mode }
        if request.path == "/" {
            lock.withLock { discoverCount += 1 }
            switch currentMode {
            case .tpapOnly:
                return jsonResponse([
                    "error_code": 0,
                    "result": [
                        "sub_method": "discover",
                        "tpap_preferred": true,
                        "mgt_encrypt_schm": [
                            "encrypt_type": "TPAP",
                            "http_port": port,
                            "is_support_https": false,
                        ],
                        "tpap": ["encrypt_type": "TPAP", "port": port],
                    ],
                ])
            case .klap:
                return jsonResponse([
                    "error_code": 0,
                    "result": [
                        "sub_method": "discover",
                        "tpap_preferred": false,
                        "mgt_encrypt_schm": [
                            "encrypt_type": "KLAP",
                            "http_port": port,
                            "is_support_https": false,
                            "lv": 2,
                        ],
                    ],
                ])
            case .notTapo:
                return jsonResponse(["hello": "not a Tapo device"])
            }
        }

        guard currentMode == .klap else {
            if request.path == "/app/handshake1" {
                lock.withLock { handshake1Count += 1 }
            }
            return HTTPResponse(status: 403, headers: [:], body: Data())
        }

        switch request.path {
        case "/app/handshake1":
            return handshake1(request)
        case "/app/handshake2":
            return handshake2(request)
        case "/app/request":
            return encrypted(request)
        default:
            return HTTPResponse(status: 404, headers: [:], body: Data())
        }
    }

    private func handshake1(_ request: ParsedRequest) -> HTTPResponse {
        guard request.body.count == 16 else {
            return HTTPResponse(status: 400, headers: [:], body: Data())
        }
        let localSeed = request.body
        let remoteSeed = randomBytes(16)
        let proof = Self.sha256(Self.concatenate([localSeed, remoteSeed, accountHash]))
        let cookie = randomBytes(16).map { String(format: "%02X", $0) }.joined()
        let cipher = ServerCipher(
            localSeed: localSeed, remoteSeed: remoteSeed, authHash: accountHash)
        let session = Session(
            localSeed: localSeed,
            remoteSeed: remoteSeed,
            cipher: cipher,
            expectedSequence: cipher.firstSequence,
            confirmed: false,
            endedStyle: nil)
        let timeout: Int
        lock.lock()
        handshake1Count += 1
        timeout = timeoutSeconds
        // A device holds one handshake at a time.
        sessions = sessions.filter { $0.value.confirmed }
        sessions[cookie] = session
        lock.unlock()

        var body = Data()
        body.append(remoteSeed)
        body.append(proof)
        return HTTPResponse(
            status: 200,
            headers: ["Set-Cookie": "TP_SESSIONID=\(cookie);TIMEOUT=\(timeout)"],
            body: body)
    }

    private func handshake2(_ request: ParsedRequest) -> HTTPResponse {
        guard let cookie = Self.sessionCookie(request.headers["cookie"]) else {
            return HTTPResponse(status: 403, headers: [:], body: Data())
        }
        let proof = request.body
        let accepted = lock.withLock { () -> Bool in
            handshake2Count += 1
            guard var session = sessions[cookie] else { return false }
            let expected = Self.sha256(
                PretendH100.concatenate([session.remoteSeed, session.localSeed, accountHash]))
            let forceReject = rejectHandshake2
            if !forceReject && expected == proof {
                session.confirmed = true
                sessions[cookie] = session
                return true
            }
            sessions.removeValue(forKey: cookie)
            return false
        }
        if !accepted {
            return HTTPResponse(status: 403, headers: [:], body: Data())
        }
        return HTTPResponse(status: 200, headers: [:], body: Data())
    }

    private struct PendingReply {
        let status: Int
        let body: Data?
        let headers: [String: String]
        let delay: TimeInterval
        let counted: Bool
    }

    private func reply(forUnknownSession style: SessionEndStyle) -> HTTPResponse {
        switch style {
        case .http401, .encryptedError:
            return HTTPResponse(status: 401, headers: [:], body: Data())
        case .http403:
            return HTTPResponse(status: 403, headers: [:], body: Data())
        }
    }

    private func encrypted(_ request: ParsedRequest) -> HTTPResponse? {
        let sequence = request.query.flatMap { query -> Int32? in
            guard query.hasPrefix("seq=") else { return nil }
            return Int32(query.dropFirst(4))
        }
        let cookie = Self.sessionCookie(request.headers["cookie"])

        var pending: PendingReply?

        lock.lock()
        guard let cookie, let sequence, let session = sessions[cookie] else {
            let style = unknownSessionStyle
            lock.unlock()
            return reply(forUnknownSession: style)
        }

        if let style = session.endedStyle {
            switch style {
            case .http401, .http403, .encryptedError:
                lock.unlock()
                if case .encryptedError(let code) = style {
                    let payload = Self.jsonString(["error_code": code, "result": [:]])
                    guard let body = session.cipher.encrypt(Data(payload.utf8), sequence: sequence) else {
                        return HTTPResponse(status: 500, headers: [:], body: Data())
                    }
                    return HTTPResponse(status: 200, headers: [:], body: body)
                }
                return reply(forUnknownSession: style)
            }
        }

        guard session.confirmed, sequence == session.expectedSequence else {
            lock.unlock()
            return HTTPResponse(status: 403, headers: [:], body: Data())
        }
        guard let plaintext = session.cipher.decrypt(request.body, sequence: sequence),
              let object = (try? JSONSerialization.jsonObject(with: plaintext)) as? [String: Any],
              let method = object["method"] as? String else {
            lock.unlock()
            return HTTPResponse(status: 400, headers: [:], body: Data())
        }
        let params = object["params"] as? [String: Any] ?? [:]

        if var current = sessions[cookie] {
            current.expectedSequence = sequence &+ 1
            sessions[cookie] = current
        }
        encryptedRequestCount += 1
        decryptedMethods.append(method)
        activeEncrypted += 1
        maxActiveEncrypted = max(maxActiveEncrypted, activeEncrypted)
        var delay = encryptedDelay

        var errorCode = 0
        var result: Any = [:]
        var dropped = false

        switch method {
        case "get_device_info":
            result = [
                "device_id": deviceID,
                "model": model,
                "fw_ver": firmware,
                "hw_ver": "1.0",
                "signal_level": signalLevel,
                "rssi": rssi,
                "in_alarm": inAlarm,
                "nickname": Data(deviceName.utf8).base64EncodedString(),
            ]
        case "get_support_alarm_type_list":
            result = ["alarm_type_list": sounds]
        case "play_alarm":
            playAttempts += 1
            if let configured = playErrorCode {
                errorCode = configured
            } else {
                let call = PlayCall(
                    sound: params["alarm_type"] as? String,
                    volume: params["alarm_volume"] as? String,
                    seconds: params["alarm_duration"] as? Int)
                acceptedPlays.append(call)
                inAlarm = true
                result = [:]
                delay = max(delay, playDelay)
            }
        case "stop_alarm":
            if let configured = stopErrorCode {
                errorCode = configured
            } else {
                inAlarm = false
                result = [:]
            }
        default:
            errorCode = -1001
        }

        let payload: Data
        if errorCode == 0 {
            guard let bytes = try? JSONSerialization.data(
                withJSONObject: ["error_code": 0, "result": result],
                options: [.sortedKeys]) else {
                activeEncrypted -= 1
                lock.unlock()
                return HTTPResponse(status: 500, headers: [:], body: Data())
            }
            payload = bytes
        } else {
            payload = Data(Self.jsonString(["error_code": errorCode, "result": [:]]).utf8)
        }

        guard var body = session.cipher.encrypt(payload, sequence: sequence) else {
            activeEncrypted -= 1
            lock.unlock()
            return HTTPResponse(status: 500, headers: [:], body: Data())
        }

        if dropNextEncrypted {
            dropNextEncrypted = false
            dropped = true
        } else if damageNextResponse {
            damageNextResponse = false
            body[0] ^= 0x01
        }

        pending = PendingReply(
            status: 200, body: body, headers: [:], delay: delay, counted: true)
        lock.unlock()

        guard let pending else { return nil }
        if pending.delay > 0 {
            usleep(UInt32(pending.delay * 1_000_000))
        }
        if pending.counted {
            lock.withLock {
                activeEncrypted -= 1
            }
        }
        if dropped { return nil }
        guard let body = pending.body else { return nil }
        return HTTPResponse(status: pending.status, headers: pending.headers, body: body)
    }

    private func jsonResponse(_ object: [String: Any]) -> HTTPResponse {
        let data = (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]))
            ?? Data("{}".utf8)
        return HTTPResponse(
            status: 200, headers: ["Content-Type": "application/json"], body: data)
    }

    private static func jsonString(_ object: [String: Any]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]),
              let text = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return text
    }

    private static func sessionCookie(_ header: String?) -> String? {
        guard let header else { return nil }
        for part in header.split(separator: ";") {
            let trimmed = part.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("TP_SESSIONID=") {
                let value = String(trimmed.dropFirst("TP_SESSIONID=".count))
                return value.isEmpty ? nil : value
            }
        }
        return nil
    }

    private func randomBytes(_ count: Int) -> Data {
        var generator = SystemRandomNumberGenerator()
        return Data((0..<count).map { _ in UInt8.random(in: 0...255, using: &generator) })
    }

    // MARK: - Separate KLAP crypto for the pretend bell

    static func sha1(_ data: Data) -> Data {
        Data(Insecure.SHA1.hash(data: data))
    }

    static func sha256(_ data: Data) -> Data {
        Data(SHA256.hash(data: data))
    }

    static func authHash(email: String, password: String) -> Data {
        sha256(concatenate([
            sha1(Data(email.utf8)),
            sha1(Data(password.utf8)),
        ]))
    }

    static func concatenate(_ parts: [Data]) -> Data {
        var result = Data()
        for part in parts { result.append(part) }
        return result
    }

    struct ServerCipher: Sendable {
        let key: Data
        let ivBytes: Data
        let signingKey: Data
        let startSequence: Int32

        init(localSeed: Data, remoteSeed: Data, authHash: Data) {
            let localHash = PretendH100.concatenate([localSeed, remoteSeed, authHash])
            let derive: (String) -> Data = { label in
                PretendH100.sha256(
                    PretendH100.concatenate([Data(label.utf8), localHash]))
            }
            key = Data(derive("lsk").prefix(16))
            let ivHash = derive("iv")
            ivBytes = Data(ivHash.prefix(12))
            let hashBytes = [UInt8](ivHash)
            let sequence = (UInt32(hashBytes[28]) << 24)
                | (UInt32(hashBytes[29]) << 16)
                | (UInt32(hashBytes[30]) << 8)
                | UInt32(hashBytes[31])
            startSequence = Int32(bitPattern: sequence)
            signingKey = Data(derive("ldk").prefix(28))
        }

        var firstSequence: Int32 { startSequence &+ 1 }

        private func iv(for sequence: Int32) -> Data {
            var number = UInt32(bitPattern: sequence).bigEndian
            let sequenceData = withUnsafeBytes(of: &number) { Data($0) }
            return PretendH100.concatenate([ivBytes, sequenceData])
        }

        private func signature(sequence: Int32, ciphertext: Data) -> Data {
            var number = UInt32(bitPattern: sequence).bigEndian
            let sequenceData = withUnsafeBytes(of: &number) { Data($0) }
            return PretendH100.sha256(
                PretendH100.concatenate([signingKey, sequenceData, ciphertext]))
        }

        func encrypt(_ plaintext: Data, sequence: Int32) -> Data? {
            guard let ciphertext = aes(plaintext, sequence: sequence, encrypt: true) else {
                return nil
            }
            return PretendH100.concatenate([signature(sequence: sequence, ciphertext: ciphertext), ciphertext])
        }

        func decrypt(_ body: Data, sequence: Int32) -> Data? {
            guard body.count > 32 else { return nil }
            let bytes = [UInt8](body)
            let received = Data(bytes[0..<32])
            let ciphertext = Data(bytes[32...])
            guard ciphertext.count % kCCBlockSizeAES128 == 0 else { return nil }
            guard received == signature(sequence: sequence, ciphertext: ciphertext) else {
                return nil
            }
            return aes(ciphertext, sequence: sequence, encrypt: false)
        }

        private func aes(_ input: Data, sequence: Int32, encrypt: Bool) -> Data? {
            let keyBytes = [UInt8](key)
            let ivForRequest = [UInt8](iv(for: sequence))
            let outputCapacity = input.count + kCCBlockSizeAES128
            var output = [UInt8](repeating: 0, count: outputCapacity)
            var outputLength = 0
            let status = CCCrypt(
                CCOperation(encrypt ? kCCEncrypt : kCCDecrypt),
                CCAlgorithm(kCCAlgorithmAES),
                CCOptions(kCCOptionPKCS7Padding),
                keyBytes, keyBytes.count,
                ivForRequest,
                [UInt8](input), input.count,
                &output, outputCapacity,
                &outputLength)
            guard status == kCCSuccess else { return nil }
            return Data(output[0..<outputLength])
        }
    }
}
