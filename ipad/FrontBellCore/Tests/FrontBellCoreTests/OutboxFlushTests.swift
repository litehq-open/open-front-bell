import Foundation
import Testing
@testable import FrontBellCore

private func outboxVisitor(_ company: String) -> VisitorDetails {
    VisitorDetails(
        companyID: company, ringID: nil, leftAt: Date(timeIntervalSince1970: 0),
        name: "Visitor Name", phone: "555 0100", email: "visitor@example.test", message: "Hello"
    )
}

private func outboxTemporaryDirectory() -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent("outbox-flush-\(UUID().uuidString)", isDirectory: true)
}

/// A transport that records requests and holds each reply until the test releases it.
private actor HeldTransport: HTTPTransport {
    private(set) var requests: [HTTPRequest] = []
    private var pending: [Int: CheckedContinuation<HTTPReply, Error>] = [:]
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func execute(_ request: HTTPRequest, timeout: TimeInterval) async throws -> HTTPReply {
        let index = requests.count
        requests.append(request)
        let waiting = waiters
        waiters.removeAll()
        for waiter in waiting { waiter.resume() }
        return try await withCheckedThrowingContinuation { continuation in
            pending[index] = continuation
        }
    }

    func waitForRequest(_ index: Int) async {
        while requests.count <= index {
            await withCheckedContinuation { continuation in
                waiters.append(continuation)
            }
        }
    }

    func release(_ index: Int, with reply: HTTPReply) {
        pending.removeValue(forKey: index)?.resume(returning: reply)
    }
}

private final class SuspendingTime: TimeSource, @unchecked Sendable {
    private let lock = NSLock()
    private var current = Date(timeIntervalSince1970: 1_000_000)
    private var sleepWaiters: [CheckedContinuation<Void, Never>] = []
    private var observers: [CheckedContinuation<Void, Never>] = []
    private var sleepCount = 0
    private var pendingResume = false

    func now() -> Date {
        lock.lock(); defer { lock.unlock() }
        return current
    }

    func sleep(for duration: Duration) async throws {
        let waiting: [CheckedContinuation<Void, Never>] = lock.withLock {
            sleepCount += 1
            let waiting = observers
            observers.removeAll()
            return waiting
        }
        for waiter in waiting { waiter.resume() }
        let shouldWait: Bool = lock.withLock {
            if pendingResume {
                pendingResume = false
                return false
            }
            return true
        }
        if !shouldWait { return }
        await withCheckedContinuation { continuation in
            var resumeNow = false
            lock.lock()
            if pendingResume {
                pendingResume = false
                resumeNow = true
            } else {
                sleepWaiters.append(continuation)
            }
            lock.unlock()
            if resumeNow { continuation.resume() }
        }
    }

    func waitForSleep(_ count: Int) async {
        while true {
            let ready: Bool = lock.withLock { sleepCount >= count }
            if ready { return }
            await withCheckedContinuation { continuation in
                var resumeNow = false
                lock.lock()
                if sleepCount >= count {
                    resumeNow = true
                } else {
                    observers.append(continuation)
                }
                lock.unlock()
                if resumeNow { continuation.resume() }
            }
        }
    }

    func resumeSleep() {
        let waiting: [CheckedContinuation<Void, Never>] = lock.withLock {
            if sleepWaiters.isEmpty {
                pendingResume = true
                return []
            }
            let waiting = sleepWaiters
            sleepWaiters.removeAll()
            return waiting
        }
        for waiter in waiting { waiter.resume() }
    }
}

private func outboxClient(_ transport: HeldTransport) throws -> SystemClient {
    try SystemClient(address: "system.example", key: "key", transport: transport)
}

@Test func outboxClearFreesTheOutboxWhileAFlushIsSleeping() async throws {
    let directory = outboxTemporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let time = SuspendingTime()
    let outbox = DetailsOutbox(keyStorage: InMemoryKeyStorage(), directory: directory, time: time)
    _ = try await outbox.add(outboxVisitor("company-old"))

    let oldTransport = FakeTransport { _ in reply(503) }
    let oldClient = try SystemClient(address: "system.example", key: "key", transport: oldTransport)
    let oldFlush = Task { try await outbox.flush(using: oldClient) }
    await time.waitForSleep(1)

    await outbox.clear()
    #expect(await outbox.waitingCount == 0)

    _ = try await outbox.add(outboxVisitor("company-new"))
    let newTransport = HeldTransport()
    let newClient = try outboxClient(newTransport)
    let newFlush = Task { try await outbox.flush(using: newClient) }
    await newTransport.waitForRequest(0)

    // The old flush wakes after the clear; it must stop without disturbing the new flush.
    await time.resumeSleep()
    #expect(try await oldFlush.value == .stopped)

    let third = try await outbox.flush(using: newClient)
    #expect(third == .busy)
    #expect(await newTransport.requests.count == 1)

    await newTransport.release(0, with: reply(204))
    #expect(try await newFlush.value == .sent)
    #expect(await outbox.waitingCount == 0)
    let requests = await newTransport.requests
    #expect(requests.count == 1)
    #expect(bodyJSON(requests[0])["company_id"] as? String == "company-new")
}

@Test func outboxOnlyRunsOneFlushAtATime() async throws {
    let directory = outboxTemporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let outbox = DetailsOutbox(keyStorage: InMemoryKeyStorage(), directory: directory, time: FakeTime())
    _ = try await outbox.add(outboxVisitor("company-1"))
    let transport = HeldTransport()
    let system = try outboxClient(transport)

    let first = Task { try await outbox.flush(using: system) }
    await transport.waitForRequest(0)

    let second = try await outbox.flush(using: system)
    #expect(second == .busy)
    #expect(await transport.requests.count == 1)

    await transport.release(0, with: reply(204))
    #expect(try await first.value == .sent)
    #expect(await transport.requests.count == 1)
    #expect(await outbox.waitingCount == 0)
}

@Test func outboxKeepsDetailsAddedDuringAFlushInPlace() async throws {
    let directory = outboxTemporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let storage = InMemoryKeyStorage()
    let outbox = DetailsOutbox(keyStorage: storage, directory: directory, time: FakeTime())
    let firstID = try await outbox.add(outboxVisitor("company-a"))
    let secondID = try await outbox.add(outboxVisitor("company-b"))
    let transport = HeldTransport()
    let system = try outboxClient(transport)

    let flush = Task { try await outbox.flush(using: system) }
    await transport.waitForRequest(0)

    let thirdID = try await outbox.add(outboxVisitor("company-c"))
    #expect(await outbox.waitingCount == 3)

    await transport.release(0, with: reply(204))
    await transport.waitForRequest(1)

    // The accepted first entry is gone on disk too, while the two newer ones remain in order.
    #expect(await outbox.waitingCount == 2)
    let reopened = DetailsOutbox(keyStorage: storage, directory: directory, time: FakeTime())
    #expect(await reopened.waitingCount == 2)

    await transport.release(1, with: reply(204))
    await transport.waitForRequest(2)
    await transport.release(2, with: reply(204))

    #expect(try await flush.value == .sent)
    #expect(await outbox.waitingCount == 0)
    let requests = await transport.requests
    #expect(requests.count == 3)
    #expect(requests.map { bodyJSON($0)["company_id"] as? String } == ["company-a", "company-b", "company-c"])
    #expect(requests[0].url.absoluteString.hasSuffix("/details/\(firstID.uuidString)"))
    #expect(requests[1].url.absoluteString.hasSuffix("/details/\(secondID.uuidString)"))
    #expect(requests[2].url.absoluteString.hasSuffix("/details/\(thirdID.uuidString)"))
}

@Test func outboxSwitchOffDuringSendIgnoresALateSuccess() async throws {
    let directory = outboxTemporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let storage = InMemoryKeyStorage()
    let link = DeviceLinkRecord(address: "system.example", doorName: "Front door", key: "key")
    try storage.save(try JSONEncoder().encode(link), for: .deviceLink)
    let outbox = DetailsOutbox(keyStorage: storage, directory: directory, time: FakeTime())
    _ = try await outbox.add(outboxVisitor("company-1"))
    let settings = SettingsStore(directory: directory)
    let cleanup = ConnectionCleanup(keyStorage: storage, settings: settings, outbox: outbox)
    let transport = HeldTransport()
    let system = try outboxClient(transport)

    let flush = Task { try await outbox.flush(using: system) }
    await transport.waitForRequest(0)

    await cleanup.switchedOff()
    #expect(await outbox.waitingCount == 0)
    #expect(!FileManager.default.fileExists(atPath: outbox.fileURL.path))
    #expect(try storage.load(.outboxKey) == nil)
    #expect(try storage.load(.deviceLink) == nil)
    #expect(await settings.settings == nil)

    // The server accepted the old send after the switch-off; nothing may come back.
    await transport.release(0, with: reply(204))
    #expect(try await flush.value == .stopped)
    #expect(await outbox.waitingCount == 0)
    #expect(!FileManager.default.fileExists(atPath: outbox.fileURL.path))
    #expect(try storage.load(.outboxKey) == nil)
    #expect(try storage.load(.deviceLink) == nil)

    let reopened = DetailsOutbox(keyStorage: storage, directory: directory, time: FakeTime())
    #expect(await reopened.waitingCount == 0)
    #expect(!FileManager.default.fileExists(atPath: reopened.fileURL.path))
    #expect(await transport.requests.count == 1)
}
