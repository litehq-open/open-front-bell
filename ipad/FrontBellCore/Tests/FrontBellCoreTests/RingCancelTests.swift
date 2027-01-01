import Foundation
import Testing
@testable import FrontBellCore

private let start = Date(timeIntervalSince1970: 1_767_571_200)
private let marlow = Company(id: "marlow", name: "Marlow Law", whereToFind: "Suite 1", bellID: "bell-1")

@MainActor private func ringing(
    _ system: FakeSystem, bell: FakeBell = FakeBell(), clock: FakeClock = FakeClock(start)
) async -> RingSession {
    let session = RingSession(bell: bell, system: system, time: clock)
    session.ring(marlow)
    await settle()
    return session
}

@Test @MainActor func cancelAndChooseAnotherTellTheSystemOnceAfterAnAcceptedRing() async {
    for leave in [RingSession.cancel, RingSession.chooseAnother] {
        let system = FakeSystem()
        let session = await ringing(system)
        let id = session.currentRingID
        leave(session)()
        leave(session)()
        #expect(session.state == .idle)
        await settle()
        #expect(await system.cancelled == [id].compactMap { $0 })
        #expect(await system.sends.map(\.id) == [id].compactMap { $0 })
    }
}

@Test @MainActor func cancelTellsTheSystemWhenTheResultOfTheRingIsUnknown() async {
    let system = FakeSystem()
    await system.setSendResult(.failure(.down))
    let session = await ringing(system)
    let id = session.currentRingID
    #expect(session.state == .ringing(marlow))
    session.cancel()
    await settle()
    #expect(await system.cancelled == [id].compactMap { $0 })
}

@Test @MainActor func cancelWaitsUntilTheRingOnItsWayHasEnded() async {
    for result: Result<RingAnswer, FakeFailure> in [.success(.waiting), .failure(.down)] {
        let system = FakeSystem()
        await system.setGateSend(true)
        let session = await ringing(system)
        let id = session.currentRingID
        session.cancel()
        #expect(session.state == .idle)
        await settle()
        #expect(await system.cancelled.isEmpty)
        await system.releaseSend(result)
        await settle()
        #expect(await system.cancelled == [id].compactMap { $0 })
        #expect(session.state == .idle)
    }
}

@Test @MainActor func aRingOnItsWayThatIsAnsweredComingIsNotCancelled() async {
    let system = FakeSystem()
    await system.setGateSend(true)
    let session = await ringing(system)
    session.cancel()
    await system.releaseSend(.success(.coming))
    await settle()
    #expect(await system.cancelled.isEmpty)
}

@Test @MainActor func someoneComingIsNeverCancelled() async {
    let atOnce = FakeSystem()
    await atOnce.setSendResult(.success(.coming))
    let first = await ringing(atOnce)
    #expect(first.state == .coming(marlow))
    first.cancel()

    let later = FakeSystem()
    await later.setAnswers([.success(.coming)])
    let clock = FakeClock(start)
    let second = await ringing(later, clock: clock)
    clock.advance(by: 2)
    await settle()
    #expect(second.state == .coming(marlow))
    second.cancel()
    await settle()
    #expect(await atOnce.cancelled.isEmpty)
    #expect(await later.cancelled.isEmpty)
}

@Test @MainActor func chooseAnotherOnNoAnswerCancelsButGoingBackByItselfAndResetDoNot() async {
    for leaves in [true, false] {
        let system = FakeSystem()
        await system.setSendResult(.success(.cannotCome))
        let clock = FakeClock(start)
        let session = await ringing(system, clock: clock)
        #expect(session.state == .noAnswer(marlow))
        if leaves { session.chooseAnother() } else { clock.advance(by: 60) }
        await settle()
        #expect(session.state == .idle)
        #expect(await system.cancelled.count == (leaves ? 1 : 0))
    }
    let system = FakeSystem()
    let session = await ringing(system)
    session.reset()
    await settle()
    #expect(session.state == .idle)
    #expect(await system.cancelled.isEmpty)
}

@Test @MainActor func aRingThatNeverLeftIsNotCancelledAndAFailedCancelIsNotShown() async {
    let clock = FakeClock(start)
    let early = FakeSystem()
    let session = await ringing(early, bell: FakeBell(delay: .seconds(2), clock: clock), clock: clock)
    session.cancel()
    clock.advance(by: 2)
    await settle()
    #expect(await early.sends.isEmpty)
    #expect(await early.cancelled.isEmpty)

    let failing = FakeSystem()
    await failing.setCancelFails(true)
    let other = await ringing(failing)
    other.cancel()
    await settle()
    #expect(other.state == .idle)
    #expect(await failing.cancelled.count == 1)
}

@Test @MainActor func aRingTheSystemRefusedIsNotCancelled() async throws {
    let transport = FakeTransport { _ in reply(404) }
    let client = try SystemClient(address: "system.example", key: "key", transport: transport)
    let session = RingSession(bell: FakeBell(), system: client, time: FakeClock(start))
    session.ring(marlow)
    while await transport.requests.isEmpty { await Task.yield() }
    await settle()
    session.cancel()
    await settle()
    #expect(await transport.requests.map(\.method) == ["PUT"])
}

@Test func anOldSystemConfirmingACancelCountsAsContact() async throws {
    let clock = FakeClock(start)
    for status in [404, 405] {
        clock.advance(by: 30)
        let transport = FakeTransport { _ in reply(status) }
        let client = try SystemClient(address: "system.example", key: "key", transport: transport, time: clock)
        try await client.cancel(ringID: UUID())
        #expect(await client.lastContact == clock.now())
    }
}

@Test func deleteGoesToTheRingAndAnOlderSystemCountsAsReceived() async throws {
    let id = UUID()
    for status in [204, 404, 405] {
        let transport = FakeTransport { _ in reply(status) }
        let client = try SystemClient(address: "system.example", key: "key", transport: transport)
        try await client.cancel(ringID: id)
        let requests = await transport.requests
        #expect(requests.count == 1)
        #expect(requests[0].method == "DELETE")
        #expect(requests[0].url.path == "/front-bell/v1/rings/\(id.uuidString)")
        #expect(header(requests[0], "Authorization") == "Bearer key")
        #expect(requests[0].body == nil)
    }
    let down = try SystemClient(address: "system.example", key: "key", transport: FakeTransport { _ in reply(503) })
    await #expect(throws: SystemError.unavailable) { try await down.cancel(ringID: id) }
    let off = try SystemClient(address: "system.example", key: "key", transport: FakeTransport { _ in reply(401) })
    await #expect(throws: SystemError.switchedOff) { try await off.cancel(ringID: id) }
}
