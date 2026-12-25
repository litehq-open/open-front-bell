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

private func outboxClient(_ transport: HeldTransport) throws -> SystemClient {
    try SystemClient(address: "system.example", key: "key", transport: transport)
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
