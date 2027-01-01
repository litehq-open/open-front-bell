import Foundation

/// Remembers when a connected system last gave a good answer.
public final class SystemContact: @unchecked Sendable {
    private let lock = NSLock()
    private var latest: Date?

    public init() {}

    public var last: Date? { lock.withLock { latest } }

    func note(_ date: Date) { lock.withLock { latest = date } }
}

/// Passes every request and reply on unchanged and notes the time of a good answer.
public struct ContactNotingTransport: HTTPTransport {
    private let base: any HTTPTransport
    private let contact: SystemContact
    private let time: any TimeSource

    public init(base: any HTTPTransport, contact: SystemContact, time: any TimeSource = SystemTime()) {
        self.base = base
        self.contact = contact
        self.time = time
    }

    public func execute(_ request: HTTPRequest, timeout: TimeInterval) async throws -> HTTPReply {
        let reply = try await base.execute(request, timeout: timeout)
        if (200..<300).contains(reply.status) || reply.status == 304 { contact.note(time.now()) }
        return reply
    }
}
