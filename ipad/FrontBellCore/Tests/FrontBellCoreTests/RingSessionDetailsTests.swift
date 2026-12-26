import Foundation
import Testing
@testable import FrontBellCore

private func ringStart() -> Date {
    ISO8601DateFormatter().date(from: "2026-01-05T00:00:00Z")!
}

private let ringMarlow = Company(id: "marlow", name: "Marlow Law", whereToFind: "Suite 1", bellID: "bell-1")

@Test @MainActor func ringSessionExposesTheCurrentRingID() async throws {
    let clock = FakeClock(ringStart())
    let system = FakeSystem()
    let session = RingSession(bell: FakeBell(), system: system, time: clock, waitSeconds: 10)

    #expect(session.currentRingID == nil)
    session.ring(ringMarlow)
    let firstID = try #require(session.currentRingID)
    await settle()
    let firstSends = await system.sends
    #expect(firstSends.count == 1)
    #expect(firstSends.first?.id == firstID)

    clock.advance(by: 10)
    await settle()
    #expect(session.state == .noAnswer(ringMarlow))
    #expect(session.currentRingID == firstID)

    session.ringAgain()
    let secondID = try #require(session.currentRingID)
    #expect(secondID != firstID)
    await settle()
    let sends = await system.sends
    #expect(sends.count == 2)
    #expect(sends[1].id == secondID)

    session.cancel()
    #expect(session.state == .idle)
    #expect(session.currentRingID == nil)
}

@Test @MainActor func ringSessionClearsTheRingIDWhenItReturnsToFirst() async throws {
    let clock = FakeClock(ringStart())
    let session = RingSession(bell: FakeBell(), time: clock, waitSeconds: 10)

    session.ring(ringMarlow)
    #expect(session.currentRingID != nil)
    clock.advance(by: 10)
    await settle()
    #expect(session.state == .noAnswer(ringMarlow))
    #expect(session.currentRingID != nil)
    clock.advance(by: 60)
    await settle()
    #expect(session.state == .idle)
    #expect(session.currentRingID == nil)
}

@Test @MainActor func ringSessionHoldsAutoReturnWhileAskedTo() async throws {
    let clock = FakeClock(ringStart())
    let session = RingSession(bell: FakeBell(), time: clock, waitSeconds: 10)
    var hold = false
    session.shouldHoldReturn = { hold }

    session.ring(ringMarlow)
    clock.advance(by: 10)
    await settle()
    #expect(session.state == .noAnswer(ringMarlow))

    hold = true
    clock.advance(by: 60)
    await settle()
    #expect(session.state == .noAnswer(ringMarlow))
    #expect(session.currentRingID != nil)

    clock.advance(by: 5)
    await settle()
    #expect(session.state == .noAnswer(ringMarlow))

    hold = false
    clock.advance(by: 1)
    await settle()
    #expect(session.state == .idle)
    #expect(session.currentRingID == nil)
}

@Test @MainActor func ringSessionHoldingAutoReturnStillLetsCancelWork() async throws {
    let clock = FakeClock(ringStart())
    let session = RingSession(bell: FakeBell(), time: clock, waitSeconds: 10)
    session.shouldHoldReturn = { true }

    session.ring(ringMarlow)
    clock.advance(by: 10)
    await settle()
    #expect(session.state == .noAnswer(ringMarlow))
    clock.advance(by: 60)
    await settle()
    #expect(session.state == .noAnswer(ringMarlow))

    session.cancel()
    #expect(session.state == .idle)
    #expect(session.currentRingID == nil)
    clock.advance(by: 1)
    await settle()
    #expect(session.state == .idle)
}

@Test @MainActor func ringSessionBellProblemHoldsAutoReturnWhileAskedTo() async throws {
    let clock = FakeClock(ringStart())
    let session = RingSession(bell: FakeBell(outcome: .failed), time: clock, waitSeconds: 10)
    var hold = true
    session.shouldHoldReturn = { hold }

    session.ring(ringMarlow)
    await settle()
    #expect(session.state == .bellProblem(ringMarlow))
    clock.advance(by: 60)
    await settle()
    #expect(session.state == .bellProblem(ringMarlow))
    hold = false
    clock.advance(by: 1)
    await settle()
    #expect(session.state == .idle)
    #expect(session.currentRingID == nil)
}
