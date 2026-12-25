import Foundation
import Testing
@testable import FrontBellCore

private func visitor(_ company: String, name: String = "Visitor Name") -> VisitorDetails {
    VisitorDetails(
        companyID: company, ringID: nil, leftAt: Date(timeIntervalSince1970: 0),
        name: name, phone: "555 0100", email: "visitor@example.test", message: "Hello"
    )
}

private func temporaryDirectory() -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent("outbox-\(UUID().uuidString)", isDirectory: true)
}

private func client(_ transport: FakeTransport) throws -> SystemClient {
    try SystemClient(address: "system.example", key: "key", transport: transport)
}

private final class FlakyKeyStorage: KeyStorage, @unchecked Sendable {
    private let inner: any KeyStorage
    private let lock = NSLock()
    private var failuresLeft: Int

    init(wrapping inner: any KeyStorage, failures: Int) {
        self.inner = inner
        self.failuresLeft = failures
    }

    func save(_ data: Data, for key: SecretKey) throws {
        try inner.save(data, for: key)
    }

    func load(_ key: SecretKey) throws -> Data? {
        let shouldFail = lock.withLock {
            if failuresLeft > 0 {
                failuresLeft -= 1
                return true
            }
            return false
        }
        if shouldFail { throw KeyStorageError.keychain(-25300) }
        return try inner.load(key)
    }

    func delete(_ key: SecretKey) throws {
        try inner.delete(key)
    }
}

@Test func outboxStoresDetailsEncryptedInOneFileExcludedFromBackup() async throws {
    let directory = temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let storage = InMemoryKeyStorage()
    let outbox = DetailsOutbox(keyStorage: storage, directory: directory, time: FakeTime())

    _ = try await outbox.add(visitor("company-1", name: "Harbour Visitor"))
    let count = await outbox.waitingCount
    #expect(count == 1)
    #expect(try storage.load(.outboxKey) != nil)

    let files = try FileManager.default.contentsOfDirectory(atPath: directory.path)
    #expect(files == ["details.outbox"])

    let raw = try Data(contentsOf: outbox.fileURL)
    #expect(raw.range(of: Data("Harbour Visitor".utf8)) == nil)
    #expect(raw.range(of: Data("visitor@example.test".utf8)) == nil)
    #expect(raw.range(of: Data("company-1".utf8)) == nil)

    let values = try outbox.fileURL.resourceValues(forKeys: [.isExcludedFromBackupKey])
    #expect(values.isExcludedFromBackup == true)
}

@Test func outboxSendsOldestFirstAndRepeatsTheSameID() async throws {
    let directory = temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let outbox = DetailsOutbox(keyStorage: InMemoryKeyStorage(), directory: directory, time: FakeTime())
    let firstID = try await outbox.add(visitor("company-1"))
    let secondID = try await outbox.add(visitor("company-2"))
    #expect(firstID != secondID)

    let transport = FakeTransport(handlers: [
        { _ in reply(503) },
        { _ in reply(204) },
        { _ in reply(204) }
    ])
    let result = try await outbox.flush(using: try client(transport))
    #expect(result == .sent)
    let remaining = await outbox.waitingCount
    #expect(remaining == 0)

    let requests = await transport.requests
    #expect(requests.count == 3)
    #expect(requests[0].url == requests[1].url)
    #expect(requests[0].url.absoluteString.hasSuffix("/details/\(firstID.uuidString)"))
    #expect(requests[1].url.absoluteString.hasSuffix("/details/\(firstID.uuidString)"))
    #expect(requests[2].url.absoluteString.hasSuffix("/details/\(secondID.uuidString)"))
    #expect(bodyJSON(requests[0])["company_id"] as? String == "company-1")
    #expect(bodyJSON(requests[1])["company_id"] as? String == "company-1")
    #expect(bodyJSON(requests[2])["company_id"] as? String == "company-2")
    #expect(requests[0].body == requests[1].body)
}

@Test func outboxDeletesAfterSuccessAndReportsGoneOrInvalidWithoutDetails() async throws {
    let directory = temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let outbox = DetailsOutbox(keyStorage: InMemoryKeyStorage(), directory: directory, time: FakeTime())
    let transport = FakeTransport(handlers: [
        { _ in reply(204) },
        { _ in reply(404) },
        { _ in reply(422) }
    ])
    let system = try client(transport)

    _ = try await outbox.add(visitor("company-1"))
    #expect(try await outbox.flush(using: system) == .sent)
    #expect(await outbox.waitingCount == 0)

    _ = try await outbox.add(visitor("company-2"))
    let gone = try await outbox.flush(using: system)
    #expect(gone == .companyGone)
    #expect(await outbox.waitingCount == 0)

    _ = try await outbox.add(visitor("company-3"))
    let invalid = try await outbox.flush(using: system)
    #expect(invalid == .invalid)
    #expect(await outbox.waitingCount == 0)

    let sent = await transport.requests
    #expect(sent.count == 3)
}

@Test func outboxWaitsFiveSecondsDoublingToFifteenMinutes() async throws {
    let directory = temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let time = FakeTime()
    let outbox = DetailsOutbox(keyStorage: InMemoryKeyStorage(), directory: directory, time: time)
    _ = try await outbox.add(visitor("company-1"))

    let failures = 11
    var handlers: [@Sendable (HTTPRequest) throws -> HTTPReply] = Array(
        repeating: { _ in reply(503) }, count: failures
    )
    handlers.append { _ in reply(204) }
    let result = try await outbox.flush(using: try client(FakeTransport(handlers: handlers)))
    #expect(result == .sent)

    let waits = time.sleeps.map(seconds)
    #expect(waits == [5, 10, 20, 40, 80, 160, 320, 640, 900, 900, 900])

    let retryDirectory = temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: retryDirectory) }
    let retryTime = FakeTime()
    let retryOutbox = DetailsOutbox(keyStorage: InMemoryKeyStorage(), directory: retryDirectory, time: retryTime)
    _ = try await retryOutbox.add(visitor("company-1"))
    let retryTransport = FakeTransport(handlers: [
        { _ in HTTPReply(status: 429, headers: ["Retry-After": "60"], body: Data()) },
        { _ in reply(429) },
        { _ in reply(204) }
    ])
    let retryResult = try await retryOutbox.flush(using: try client(retryTransport))
    #expect(retryResult == .sent)
    #expect(retryTime.sleeps.map(seconds) == [60, 10])
}

@Test func outboxDeletesDetailsOlderThanSevenDaysAndCountsThem() async throws {
    let directory = temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let time = FakeTime()
    let outbox = DetailsOutbox(keyStorage: InMemoryKeyStorage(), directory: directory, time: time)
    _ = try await outbox.add(visitor("company-old"))

    time.advance(by: 7 * 24 * 60 * 60)
    _ = try await outbox.add(visitor("company-new"))
    #expect(await outbox.waitingCount == 2)
    #expect(await outbox.expiredCount == 0)

    time.advance(by: 1)
    #expect(await outbox.waitingCount == 1)
    #expect(await outbox.expiredCount == 1)

    let transport = FakeTransport { _ in reply(204) }
    #expect(try await outbox.flush(using: try client(transport)) == .sent)
    let requests = await transport.requests
    #expect(requests.count == 1)
    #expect(bodyJSON(requests[0])["company_id"] as? String == "company-new")
}

@Test func outboxKeepsAtMostTwoHundredWaiting() async throws {
    let directory = temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let outbox = DetailsOutbox(keyStorage: InMemoryKeyStorage(), directory: directory, time: FakeTime())
    for index in 0..<200 {
        _ = try await outbox.add(visitor("company-\(index)"))
    }
    #expect(await outbox.waitingCount == 200)
    await #expect(throws: OutboxError.full) {
        _ = try await outbox.add(visitor("company-200"))
    }
    #expect(await outbox.waitingCount == 200)

    let transport = FakeTransport { _ in reply(204) }
    #expect(try await outbox.flush(using: try client(transport)) == .sent)
    let requests = await transport.requests
    #expect(requests.count == 200)
    #expect(bodyJSON(requests[0])["company_id"] as? String == "company-0")
    #expect(bodyJSON(requests[199])["company_id"] as? String == "company-199")
}

@Test func outboxRefusesWhenFullWithoutChangingStoredEntries() async throws {
    let directory = temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let storage = InMemoryKeyStorage()
    let outbox = DetailsOutbox(keyStorage: storage, directory: directory, time: FakeTime())
    var ids: [UUID] = []
    for index in 0..<200 {
        ids.append(try await outbox.add(visitor("company-\(index)")))
    }

    await #expect(throws: OutboxError.full) {
        _ = try await outbox.add(visitor("company-overflow"))
    }
    #expect(await outbox.waitingCount == 200)

    let reopened = DetailsOutbox(keyStorage: storage, directory: directory, time: FakeTime())
    #expect(await reopened.waitingCount == 200)
    let transport = FakeTransport { _ in reply(204) }
    #expect(try await reopened.flush(using: try client(transport)) == .sent)
    let requests = await transport.requests
    #expect(requests.count == 200)
    #expect(bodyJSON(requests[0])["company_id"] as? String == "company-0")
    #expect(bodyJSON(requests[199])["company_id"] as? String == "company-199")
    #expect(requests[0].url.absoluteString.hasSuffix("/details/\(ids[0].uuidString)"))
    #expect(requests[199].url.absoluteString.hasSuffix("/details/\(ids[199].uuidString)"))
}

@Test func outboxAddingAnAlreadyStoredIDDoesNotGrowTheList() async throws {
    let directory = temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let outbox = DetailsOutbox(keyStorage: InMemoryKeyStorage(), directory: directory, time: FakeTime())
    let id = UUID()
    #expect(try await outbox.add(visitor("company-1"), id: id) == id)
    #expect(try await outbox.add(visitor("company-1-again"), id: id) == id)
    #expect(await outbox.waitingCount == 1)

    for index in 1..<200 {
        _ = try await outbox.add(visitor("company-\(index)"))
    }
    #expect(await outbox.waitingCount == 200)
    #expect(try await outbox.add(visitor("company-1-again"), id: id) == id)
    #expect(await outbox.waitingCount == 200)

    let transport = FakeTransport { _ in reply(204) }
    #expect(try await outbox.flush(using: try client(transport)) == .sent)
    let requests = await transport.requests
    #expect(requests.count == 200)
    #expect(bodyJSON(requests[0])["company_id"] as? String == "company-1")
}

@Test func outboxSurvivesRestartAndUsesTheSameID() async throws {
    let directory = temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let storage = InMemoryKeyStorage()
    let first = DetailsOutbox(keyStorage: storage, directory: directory, time: FakeTime())
    let id = try await first.add(visitor("company-1"))

    let second = DetailsOutbox(keyStorage: storage, directory: directory, time: FakeTime())
    #expect(await second.waitingCount == 1)
    let transport = FakeTransport { _ in reply(204) }
    #expect(try await second.flush(using: try client(transport)) == .sent)
    let requests = await transport.requests
    #expect(requests.count == 1)
    #expect(requests[0].url.absoluteString.hasSuffix("/details/\(id.uuidString)"))
}

@Test func outboxDeletesUnreadableFileAndCarriesOn() async throws {
    let directory = temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let storage = InMemoryKeyStorage()
    let outbox = DetailsOutbox(keyStorage: storage, directory: directory, time: FakeTime())
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    try Data("not an outbox".utf8).write(to: outbox.fileURL)

    let reopened = DetailsOutbox(keyStorage: storage, directory: directory, time: FakeTime())
    #expect(await reopened.waitingCount == 0)
    #expect(!FileManager.default.fileExists(atPath: reopened.fileURL.path))

    _ = try await reopened.add(visitor("company-1"))
    let transport = FakeTransport { _ in reply(204) }
    #expect(try await reopened.flush(using: try client(transport)) == .sent)
    #expect(await transport.requests.count == 1)

    // A file whose key is gone cannot be read either, and is deleted.
    _ = try await reopened.add(visitor("company-2"))
    try storage.delete(.outboxKey)
    let keyless = DetailsOutbox(keyStorage: storage, directory: directory, time: FakeTime())
    #expect(await keyless.waitingCount == 0)
    #expect(!FileManager.default.fileExists(atPath: keyless.fileURL.path))
}

@Test func outboxKeepsFileWhenKeychainFailsAndSendsItOnTheNextTry() async throws {
    let directory = temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let storage = InMemoryKeyStorage()
    let first = DetailsOutbox(keyStorage: storage, directory: directory, time: FakeTime())
    let id = try await first.add(visitor("company-old"))
    let saved = try Data(contentsOf: first.fileURL)

    let flaky = FlakyKeyStorage(wrapping: storage, failures: 1)
    let reopened = DetailsOutbox(keyStorage: flaky, directory: directory, time: FakeTime())
    await #expect(throws: OutboxError.unreadable) {
        _ = try await reopened.add(visitor("company-new"))
    }
    #expect(FileManager.default.fileExists(atPath: reopened.fileURL.path))
    #expect(try Data(contentsOf: reopened.fileURL) == saved)

    let transport = FakeTransport { _ in reply(204) }
    #expect(try await reopened.flush(using: try client(transport)) == .sent)
    let requests = await transport.requests
    #expect(requests.count == 1)
    #expect(requests[0].url.absoluteString.hasSuffix("/details/\(id.uuidString)"))
    #expect(bodyJSON(requests[0])["company_id"] as? String == "company-old")
}

@Test func outboxFlushThrowsWhenKeychainFailsAndKeepsTheFile() async throws {
    let directory = temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let storage = InMemoryKeyStorage()
    let first = DetailsOutbox(keyStorage: storage, directory: directory, time: FakeTime())
    let id = try await first.add(visitor("company-old"))
    let saved = try Data(contentsOf: first.fileURL)

    let flaky = FlakyKeyStorage(wrapping: storage, failures: 1)
    let reopened = DetailsOutbox(keyStorage: flaky, directory: directory, time: FakeTime())
    let transport = FakeTransport { _ in reply(204) }
    await #expect(throws: OutboxError.unreadable) {
        _ = try await reopened.flush(using: try client(transport))
    }
    #expect(await transport.requests.count == 0)
    #expect(FileManager.default.fileExists(atPath: reopened.fileURL.path))
    #expect(try Data(contentsOf: reopened.fileURL) == saved)

    #expect(try await reopened.flush(using: try client(transport)) == .sent)
    let requests = await transport.requests
    #expect(requests.count == 1)
    #expect(requests[0].url.absoluteString.hasSuffix("/details/\(id.uuidString)"))
}

@Test func outboxCountsDoNotWriteWhenKeychainIsUnavailable() async throws {
    let directory = temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let storage = InMemoryKeyStorage()
    let first = DetailsOutbox(keyStorage: storage, directory: directory, time: FakeTime())
    _ = try await first.add(visitor("company-old"))
    let saved = try Data(contentsOf: first.fileURL)

    let flaky = FlakyKeyStorage(wrapping: storage, failures: 2)
    let reopened = DetailsOutbox(keyStorage: flaky, directory: directory, time: FakeTime())
    #expect(await reopened.waitingCount == 0)
    #expect(await reopened.expiredCount == 0)
    #expect(FileManager.default.fileExists(atPath: reopened.fileURL.path))
    #expect(try Data(contentsOf: reopened.fileURL) == saved)

    let transport = FakeTransport { _ in reply(204) }
    #expect(try await reopened.flush(using: try client(transport)) == .sent)
    #expect(await transport.requests.count == 1)
}

@Test func outboxLimitsHugeRetryAfterToAnHour() async throws {
    let directory = temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let time = FakeTime()
    let outbox = DetailsOutbox(keyStorage: InMemoryKeyStorage(), directory: directory, time: time)
    _ = try await outbox.add(visitor("company-1"))
    let transport = FakeTransport(handlers: [
        { _ in HTTPReply(status: 429, headers: ["Retry-After": String(repeating: "9", count: 30)], body: Data()) },
        { _ in reply(204) }
    ])
    #expect(try await outbox.flush(using: try client(transport)) == .sent)
    #expect(time.sleeps.map(seconds) == [3600])
}

@Test func outboxStopsWhenTheWaitIsCancelled() async throws {
    let directory = temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let time = FakeTime()
    time.setSleepError(CancellationError())
    let outbox = DetailsOutbox(keyStorage: InMemoryKeyStorage(), directory: directory, time: time)
    _ = try await outbox.add(visitor("company-1"))

    let transport = FakeTransport { _ in reply(503) }
    #expect(try await outbox.flush(using: try client(transport)) == .stopped)
    #expect(await outbox.waitingCount == 1)
}
