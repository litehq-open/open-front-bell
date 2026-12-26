import Foundation

/// One KLAP session with one bell: sign in, keep the cookie, end time and
/// sequence number, and send encrypted requests one at a time.
///
/// `request` signs in again by itself when the bell says the session ended
/// (cookie timed out, or the bell restarted). Only a request whose outcome is
/// known not to have been accepted is sent again.
public actor TapoConnection {
    public nonisolated let address: TapoAddress

    private let account: TapoAccount
    private let transport: any TapoTransport
    private let time: any TimeSource

    private struct Session {
        let cookie: String
        let cipher: TapoCipher
        var nextSequence: Int32
        let expiresAt: Date?

        func isValid(at date: Date) -> Bool {
            guard let expiresAt else { return true }
            return date < expiresAt
        }
    }

    private var session: Session?
    private var busy = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    public init(
        address: TapoAddress,
        account: TapoAccount,
        transport: any TapoTransport = URLSessionTapoTransport(),
        time: any TimeSource = SystemTime()
    ) {
        self.address = address
        self.account = account
        self.transport = transport
        self.time = time
    }

    /// Makes sure there is a live session. If one is already ready this sends
    /// nothing, so a pre-warmed ringer rings with one request.
    public func signIn(timeout: TimeInterval = 5) async throws {
        await acquireGate()
        defer { releaseGate() }
        if Task.isCancelled { throw TapoBellError.noAnswer }
        let deadline = Date().addingTimeInterval(max(0, timeout))
        _ = try await ensureSession(deadline: deadline)
    }

    /// Sends one request, signing in first if needed. The returned data is the
    /// request's `result` as JSON (an object when the result was an object).
    public func request(_ request: TapoRequest, timeout: TimeInterval = 5) async throws -> Data {
        let payload: Data
        do {
            payload = try request.jsonData()
        } catch let error as TapoBellError {
            throw error
        } catch {
            throw TapoBellError.refused
        }

        await acquireGate()
        defer { releaseGate() }
        if Task.isCancelled { throw TapoBellError.noAnswer }
        let deadline = Date().addingTimeInterval(max(0, timeout))
        var triedAgain = false

        while true {
            if Task.isCancelled { throw TapoBellError.noAnswer }
            let active = try await ensureSession(deadline: deadline)
            do {
                return try await sendOnce(payload, session: active, deadline: deadline)
            } catch let error as TapoBellError where error == .sessionEnded {
                // The bell clearly said it did not accept the request because
                // the session is gone. Signing in again and sending once more
                // is safe: nothing rang the first time.
                if triedAgain || Task.isCancelled { throw error }
                triedAgain = true
                self.session = nil
            }
        }
    }

    /// True when a session is held and its end time has not passed.
    public func isSignedIn() -> Bool {
        guard let session else { return false }
        return session.isValid(at: time.now())
    }

    /// Forgets the session without telling the bell.
    public func signOut() {
        session = nil
    }

    // MARK: - One at a time

    private func acquireGate() async {
        if !busy {
            busy = true
            return
        }
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            waiters.append(continuation)
        }
    }

    private func releaseGate() {
        if waiters.isEmpty {
            busy = false
        } else {
            let next = waiters.removeFirst()
            next.resume()
        }
    }

    // MARK: - Session

    private func ensureSession(deadline: Date) async throws -> Session {
        if let session, session.isValid(at: time.now()) {
            return session
        }
        self.session = nil
        return try await performLogin(deadline: deadline)
    }

    private func performLogin(deadline: Date) async throws -> Session {
        let localSeed = TapoCrypto.randomBytes(16)
        var remaining = deadline.timeIntervalSinceNow
        guard remaining > 0 else { throw TapoBellError.noAnswer }

        // handshake1: send our seed; the bell answers with its seed and proof
        // that it knows the account hash.
        let firstReply = try await post(
            path: "/app/handshake1", headers: [:], body: localSeed, timeout: remaining)

        if [401, 403, 404].contains(firstReply.status) {
            throw TapoBellError.locked
        }
        guard (200...299).contains(firstReply.status) else {
            throw TapoBellError.refused
        }
        guard firstReply.body.count == 48 else {
            throw TapoBellError.badAnswer
        }
        let bodyBytes = [UInt8](firstReply.body)
        let remoteSeed = Data(bodyBytes[0..<16])
        let serverProof = Data(bodyBytes[16..<48])
        let expectedProof = TapoCrypto.sha256(
            TapoCrypto.joined([localSeed, remoteSeed, account.authHash]))
        guard TapoCrypto.constantTimeEqual(serverProof, expectedProof) else {
            throw TapoBellError.wrongSignIn
        }
        guard let cookie = Self.parseCookie(firstReply.header("Set-Cookie")) else {
            throw TapoBellError.badAnswer
        }

        // handshake2: prove we know the same account hash, under the cookie.
        remaining = deadline.timeIntervalSinceNow
        guard remaining > 0 else { throw TapoBellError.noAnswer }
        let proof = TapoCrypto.sha256(
            TapoCrypto.joined([remoteSeed, localSeed, account.authHash]))
        let cookieHeader = "TP_SESSIONID=\(cookie.value)"
        let secondReply = try await post(
            path: "/app/handshake2",
            headers: ["Cookie": cookieHeader],
            body: proof,
            timeout: remaining)

        if secondReply.status == 401 || secondReply.status == 403 {
            throw TapoBellError.wrongSignIn
        }
        guard (200...299).contains(secondReply.status) else {
            throw TapoBellError.refused
        }

        let cipher = TapoCipher(
            localSeed: localSeed, remoteSeed: remoteSeed, authHash: account.authHash)
        let newSession = Session(
            cookie: cookie.value,
            cipher: cipher,
            nextSequence: cipher.firstSequence,
            expiresAt: time.now().addingTimeInterval(TimeInterval(cookie.timeoutSeconds)))
        session = newSession
        return newSession
    }

    private func sendOnce(
        _ payload: Data, session: Session, deadline: Date
    ) async throws -> Data {
        let sequence = session.nextSequence
        let remaining = deadline.timeIntervalSinceNow
        guard remaining > 0 else { throw TapoBellError.noAnswer }

        let encrypted: Data
        do {
            encrypted = try session.cipher.encrypt(payload, sequence: sequence)
        } catch {
            throw TapoBellError.badAnswer
        }
        guard let url = address.url(path: "/app/request", query: "seq=\(sequence)") else {
            throw TapoBellError.badAnswer
        }
        let request = HTTPRequest(
            url: url,
            method: "POST",
            headers: ["Cookie": "TP_SESSIONID=\(session.cookie)"],
            body: encrypted)

        let reply: HTTPReply
        do {
            reply = try await transport.execute(request, timeout: remaining)
        } catch {
            let mapped = Self.mapTransport(error)
            if mapped == .noAnswer { self.session = nil }
            throw mapped
        }

        if reply.status == 401 || reply.status == 403 {
            self.session = nil
            throw TapoBellError.sessionEnded
        }
        guard (200...299).contains(reply.status) else {
            self.session = nil
            throw TapoBellError.refused
        }

        // The bell received this request and served it, so the next request
        // must use the next sequence number.
        if var current = self.session {
            current.nextSequence = sequence &+ 1
            self.session = current
        }

        let plaintext: Data
        do {
            plaintext = try session.cipher.decrypt(reply.body, sequence: sequence)
        } catch {
            throw TapoBellError.badAnswer
        }
        guard let text = String(data: plaintext, encoding: .utf8),
              let object = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any],
              let errorCode = Self.integer(object["error_code"]) else {
            throw TapoBellError.badAnswer
        }

        switch errorCode {
        case 0:
            guard let result = object["result"], !(result is NSNull) else {
                return Data("{}".utf8)
            }
            guard let data = try? JSONSerialization.data(
                withJSONObject: result, options: [.fragmentsAllowed]) else {
                throw TapoBellError.badAnswer
            }
            return data
        case -1501:
            self.session = nil
            throw TapoBellError.wrongSignIn
        case 9999, -40401:
            self.session = nil
            throw TapoBellError.sessionEnded
        case -2101, -2203, -2402:
            self.session = nil
            throw TapoBellError.locked
        default:
            throw TapoBellError.refused
        }
    }

    private func post(
        path: String, headers: [String: String], body: Data, timeout: TimeInterval
    ) async throws -> HTTPReply {
        guard let url = address.url(path: path) else { throw TapoBellError.badAnswer }
        let request = HTTPRequest(url: url, method: "POST", headers: headers, body: body)
        do {
            return try await transport.execute(request, timeout: timeout)
        } catch {
            throw Self.mapTransport(error)
        }
    }

    private static func mapTransport(_ error: Error) -> TapoBellError {
        if let tapo = error as? TapoTransportError {
            switch tapo {
            case .unreachable: return .notReachable
            case .noAnswer: return .noAnswer
            }
        }
        if error is CancellationError { return .noAnswer }
        return .noAnswer
    }

    private static func integer(_ value: Any?) -> Int? {
        if let number = value as? NSNumber, !(value is Bool) {
            return number.intValue
        }
        if let value = value as? Int { return value }
        return nil
    }

    static func parseCookie(_ header: String?) -> (value: String, timeoutSeconds: Int)? {
        guard let header else { return nil }
        var cookieValue: String?
        var timeout: Int?
        let parts = header.split(separator: ";", omittingEmptySubsequences: true)
        for part in parts {
            let trimmed = part.trimmingCharacters(in: .whitespaces)
            guard let equals = trimmed.firstIndex(of: "=") else { continue }
            let name = trimmed[..<equals].trimmingCharacters(in: .whitespaces)
            let value = trimmed[trimmed.index(after: equals)...].trimmingCharacters(in: .whitespaces)
            if name.caseInsensitiveCompare("TP_SESSIONID") == .orderedSame {
                cookieValue = value
            } else if name.caseInsensitiveCompare("TIMEOUT") == .orderedSame {
                if let seconds = Int(value), seconds > 0 { timeout = seconds }
            }
        }
        guard let cookieValue, !cookieValue.isEmpty else { return nil }
        // TIMEOUT is treated as seconds. If it is absent, a conservative
        // 24 minutes is used; an earlier end from the bell is still handled
        // by signing in again.
        return (cookieValue, timeout ?? 1440)
    }
}
