import Foundation
import FrontBellCore
import Testing
@testable import OpenFrontBell

private enum TestReply: Sendable {
    case status(Int)
    case unavailable
}

private final class ScriptedTransport: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var replies: [TestReply]
    private var recorded: [HTTPRequest] = []

    init(_ replies: [TestReply] = []) {
        self.replies = replies
    }

    func execute(_ request: HTTPRequest, timeout: TimeInterval) async throws -> HTTPReply {
        let reply = lock.withLock {
            let reply = replies.isEmpty ? TestReply.status(204) : replies.removeFirst()
            recorded.append(request)
            return reply
        }
        switch reply {
        case .status(let code):
            return HTTPReply(status: code)
        case .unavailable:
            throw SystemError.unavailable
        }
    }

    var requests: [HTTPRequest] {
        lock.lock()
        defer { lock.unlock() }
        return recorded
    }
}

private func sampleDetails(ringID: UUID = UUID(), companyID: String = "marlow-law") -> VisitorDetails {
    VisitorDetails(
        companyID: companyID,
        ringID: ringID,
        leftAt: Date(timeIntervalSince1970: 1_767_600_000),
        name: Samples.sampleVisitorName,
        phone: Samples.sampleVisitorPhone,
        email: Samples.sampleVisitorEmail
    )
}

private func temporaryDirectory() -> URL {
    FileManager.default.temporaryDirectory
        .appendingPathComponent("front-bell-details-\(UUID().uuidString)", isDirectory: true)
}

private func makeService(
    transport: ScriptedTransport,
    directory: URL,
    keyStorage: InMemoryKeyStorage = InMemoryKeyStorage(),
    prefill: [VisitorDetails] = [],
    isCurrentConnection: @escaping @Sendable () -> Bool = { true }
) throws -> DetailsSendingService {
    let client = try SystemClient(
        address: "https://samples.invalid",
        key: String(repeating: "s", count: 32),
        transport: transport
    )
    return DetailsSendingService(
        client: client,
        keyStorage: keyStorage,
        directory: directory,
        time: SystemTime(),
        prefill: prefill,
        isCurrentConnection: isCurrentConnection
    )
}

private func encodedObject(_ request: HTTPRequest) -> [String: Any] {
    guard let body = request.body,
          let object = try? JSONSerialization.jsonObject(with: body) as? [String: Any] else {
        return [:]
    }
    return object
}

@Test func sendingDetailsStoresAndSendThemOnceWithTheirRingID() async throws {
    let directory = temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let transport = ScriptedTransport()
    let service = try makeService(transport: transport, directory: directory)
    let ringID = UUID()
    let details = sampleDetails(ringID: ringID)

    let result = await service.save(details)

    #expect(result == .sent)
    #expect(await service.waitingCount == 0)
    let requests = transport.requests
    #expect(requests.count == 1)
    let request = try #require(requests.first)
    #expect(request.method == "PUT")
    #expect(request.url.path.contains("/front-bell/v1/details/"))
    let body = encodedObject(request)
    let sentRingID = body["ring_id"] as? String
    #expect(sentRingID?.caseInsensitiveCompare(ringID.uuidString) == .orderedSame)
    #expect(body["name"] as? String == Samples.sampleVisitorName)
}

@Test func connectionDownKeepsDetailsAndDoesNotWaitForTheLongRetry() async throws {
    let directory = temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let transport = ScriptedTransport([.unavailable])
    let service = try makeService(transport: transport, directory: directory)

    let started = ContinuousClock.now
    let result = await service.save(sampleDetails())
    let elapsed = started.duration(to: ContinuousClock.now)

    #expect(result == .waiting)
    #expect(await service.waitingCount == 1)
    #expect(elapsed < .seconds(2))
    #expect(transport.requests.count == 1)
}

@Test func waitingDetailsAreSentOldestFirstWhenTheConnectionComesBack() async throws {
    let directory = temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let transport = ScriptedTransport([.unavailable])
    let service = try makeService(transport: transport, directory: directory)
    let first = sampleDetails()
    let second = sampleDetails(companyID: "kauri-accounting")

    #expect(await service.save(first) == .waiting)
    #expect(await service.waitingCount == 1)
    #expect(await service.save(second) == .sent)

    #expect(await service.waitingCount == 0)
    let requests = transport.requests
    #expect(requests.count == 3)
    #expect(encodedObject(requests[0])["name"] as? String == Samples.sampleVisitorName)
    #expect(encodedObject(requests[1])["company_id"] as? String == "marlow-law")
    #expect(encodedObject(requests[2])["company_id"] as? String == "kauri-accounting")
}

@Test func fullQueueDoesNotKeepOrSendTheNewDetails() async throws {
    let directory = temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let transport = ScriptedTransport()
    let service = try makeService(
        transport: transport,
        directory: directory,
        prefill: Array(repeating: sampleDetails(), count: 200)
    )

    let result = await service.save(sampleDetails())

    #expect(result == .failed)
    #expect(await service.waitingCount == 200)
    #expect(transport.requests.isEmpty)
}

@Test func goneCompanyIsNotReportedAsSent() async throws {
    let directory = temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let transport = ScriptedTransport([.status(404)])
    let service = try makeService(transport: transport, directory: directory)

    let result = await service.save(sampleDetails())

    #expect(result == .failed)
    #expect(await service.waitingCount == 0)
    #expect(transport.requests.count == 1)
}

@Test func invalidDetailsAreNotReportedAsSent() async throws {
    let directory = temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let transport = ScriptedTransport([.status(422)])
    let service = try makeService(transport: transport, directory: directory)

    let result = await service.save(sampleDetails())

    #expect(result == .failed)
    #expect(await service.waitingCount == 0)
}

@Test func anEarlierGoneEntryLeavesTheNewDetailsWaiting() async throws {
    let directory = temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let transport = ScriptedTransport([.status(404)])
    let service = try makeService(
        transport: transport,
        directory: directory,
        prefill: [sampleDetails(companyID: "old-company")]
    )

    let result = await service.save(sampleDetails())

    #expect(result == .waiting)
    #expect(await service.waitingCount == 1)
    #expect(transport.requests.count == 1)
}

@Test func switchedOffClearsWaitingDetailsAndReportsFailure() async throws {
    let directory = temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let transport = ScriptedTransport([.status(401)])
    let service = try makeService(transport: transport, directory: directory)

    let result = await service.save(sampleDetails())

    #expect(result == .failed)
    #expect(await service.waitingCount == 0)
}

@Test func switchedOffFromAnOldConnectionLeavesTheOutboxAlone() async throws {
    let directory = temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let storage = InMemoryKeyStorage()
    let currentTransport = ScriptedTransport([.unavailable])
    let current = try makeService(transport: currentTransport, directory: directory, keyStorage: storage)
    #expect(await current.save(sampleDetails(companyID: "kauri-accounting")) == .waiting)
    #expect(await current.waitingCount == 1)

    let staleTransport = ScriptedTransport([.status(401)])
    let stale = try makeService(
        transport: staleTransport,
        directory: directory,
        keyStorage: storage,
        isCurrentConnection: { false }
    )

    let result = await stale.save(sampleDetails())

    #expect(result == .failed)
    #expect(await stale.waitingCount == 1)
    #expect(staleTransport.requests.isEmpty)
    #expect(currentTransport.requests.count == 1)
}
