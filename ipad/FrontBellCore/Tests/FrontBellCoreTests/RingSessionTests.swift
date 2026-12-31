import Foundation
import Testing
@testable import FrontBellCore

private func testStart() -> Date {
    ISO8601DateFormatter().date(from: "2026-01-05T00:00:00Z")!
}

private let marlow = Company(id: "marlow", name: "Marlow Law", whereToFind: "Suite 1", bellID: "bell-1")
private let kauri = Company(id: "kauri", name: "Kauri Accounting", whereToFind: "Suite 2")
private let harbour = Company(id: "harbour", name: "Harbour Legal", whereToFind: "Suite 3", bellID: "bell-2")

@Test @MainActor func cancelStopsAcceptedRingAndReturnsImmediately() async {
    let bell = FakeBell()
    let session = RingSession(bell: bell, system: FakeSystem(), time: FakeClock(testStart()))
    session.ring(marlow)
    await settle()
    session.cancel()
    #expect(session.state == .idle)
    await settle()
    #expect(await bell.stopCalls == ["bell-1"])
}

@Test @MainActor func cancelWaitsForInflightRingThenStopsIt() async {
    let clock = FakeClock(testStart())
    let bell = FakeBell(outcome: .rang, delay: .seconds(2), clock: clock)
    let session = RingSession(bell: bell, system: FakeSystem(), time: clock)
    session.ring(marlow)
    await settle()
    session.cancel()
    #expect(session.state == .idle)
    #expect(await bell.stopCalls.isEmpty)
    clock.advance(by: 2)
    await settle()
    #expect(await bell.stopCalls == ["bell-1"])
}

@Test @MainActor func neverAnswerTimesOutThenCancelStopsAndFreesBellQueue() async {
    let clock = FakeClock(testStart())
    let bell = FakeBell(neverAnswers: true)
    let session = RingSession(bell: bell, system: FakeSystem(), time: clock)
    session.ring(marlow)
    await settle()
    #expect(await bell.calls.count == 1)
    #expect(await bell.stopCalls.isEmpty)

    clock.advance(by: 3)
    await settle()
    #expect(await bell.stopCalls.isEmpty)
    session.cancel()
    #expect(session.state == .idle)
    await settle()
    #expect(await bell.stopCalls == ["bell-1"])

    await bell.setNeverAnswers(false)
    clock.advance(by: 2)
    session.ring(marlow)
    await settle()
    #expect(await bell.calls.count == 2)
    #expect(session.state == .ringing(marlow))
    session.cancel()
}

@Test @MainActor func cancelNeverAnswerBeforeLimitStopsWhenLimitExpires() async {
    let clock = FakeClock(testStart())
    let bell = FakeBell(neverAnswers: true)
    let session = RingSession(bell: bell, system: FakeSystem(), time: clock)
    session.ring(marlow)
    await settle()
    #expect(await bell.calls.count == 1)

    session.cancel()
    #expect(session.state == .idle)
    #expect(await bell.stopCalls.isEmpty)
    clock.advance(by: 3)
    await settle()
    #expect(await bell.stopCalls == ["bell-1"])
}

@Test @MainActor func cancelBeforeQueuedRingStartsSendsNothing() async {
    let bell = FakeBell()
    let session = RingSession(bell: bell, system: FakeSystem(), time: FakeClock(testStart()))
    session.ring(marlow)
    session.cancel()
    await settle()
    #expect(await bell.calls.isEmpty)
    #expect(await bell.stopCalls.isEmpty)
}

@Test @MainActor func cancelThenRingAgainKeepsOldStopBeforeNewPlay() async {
    let bell = FakeBell()
    let clock = FakeClock(testStart())
    let session = RingSession(bell: bell, system: FakeSystem(), time: clock)
    session.ring(marlow)
    await settle()
    session.cancel()
    clock.advance(by: 2)
    session.ring(marlow)
    await settle()
    #expect(session.state == .ringing(marlow))
    #expect(await bell.events == ["ring:bell-1", "stop:bell-1", "ring:bell-1"])
}

@Test @MainActor func cancelStopsOldBellWhileAnotherBellRings() async {
    let bell = FakeBell()
    let session = RingSession(bell: bell, system: FakeSystem(), time: FakeClock(testStart()))
    session.ring(marlow)
    await settle()
    session.cancel()
    session.ring(harbour)
    await settle()
    #expect(session.state == .ringing(harbour))
    #expect(await bell.stopCalls == ["bell-1"])
    #expect(await bell.calls.map(\.bellID) == ["bell-1", "bell-2"])
}

@Test @MainActor func failedStopRetriesOnceWithoutChangingIdleState() async {
    let bell = FakeBell(stopOutcomes: [false, false])
    let session = RingSession(bell: bell, system: FakeSystem(), time: FakeClock(testStart()))
    session.ring(marlow)
    await settle()
    session.cancel()
    await settle()
    #expect(session.state == .idle)
    #expect(await bell.stopCalls == ["bell-1", "bell-1"])
}

@Test @MainActor func resetStopsAcceptedRing() async {
    let bell = FakeBell()
    let session = RingSession(bell: bell, system: FakeSystem(), time: FakeClock(testStart()))
    session.ring(marlow)
    await settle()
    session.reset()
    await settle()
    #expect(session.state == .idle)
    #expect(await bell.stopCalls == ["bell-1"])
}

@Test @MainActor func returnToIdleStopsAcceptedRing() async {
    let clock = FakeClock(testStart())
    let bell = FakeBell()
    let session = RingSession(bell: bell, time: clock, waitSeconds: 10)
    session.ring(marlow)
    await settle()
    clock.advance(by: 10)
    await settle()
    #expect(session.state == .noAnswer(marlow))
    clock.advance(by: 60)
    await settle()
    #expect(session.state == .idle)
    #expect(await bell.stopCalls == ["bell-1"])
}

@Test @MainActor func ringSessionStartsIdleAndSendsBellOutcome() async throws {
    let start = testStart()
    let clock = FakeClock(start)
    let bell = FakeBell(outcome: .rang)
    let system = FakeSystem()
    let session = RingSession(bell: bell, system: system, time: clock)

    #expect(session.state == .idle)
    session.ring(marlow)
    #expect(session.state == .ringing(marlow))
    await settle()

    let calls = await bell.calls
    #expect(calls == [FakeBell.Call(bellID: "bell-1", timeout: .seconds(3))])
    let sends = await system.sends
    #expect(sends.count == 1)
    let send = try #require(sends.first)
    #expect(send.ring.companyID == "marlow")
    #expect(send.ring.bell == .rang)
    #expect(send.ring.again == false)
    #expect(send.ring.rangAt == start)
    #expect(session.state == .ringing(marlow))

    clock.advance(by: 2)
    await settle()
    let asked = await system.asked
    #expect(asked == [send.id])
    #expect(session.state == .ringing(marlow))
    session.cancel()
}

@Test @MainActor func ringSessionSendsAfterBellReturns() async throws {
    let start = testStart()
    let clock = FakeClock(start)
    let bell = FakeBell(outcome: .rang, delay: .seconds(2), clock: clock)
    let system = FakeSystem()
    await system.setSendResult(.success(.coming))
    let session = RingSession(bell: bell, system: system, time: clock, waitSeconds: 10)

    session.ring(marlow)
    await settle()
    var sends = await system.sends
    #expect(sends.isEmpty)

    clock.advance(by: 1)
    await settle()
    sends = await system.sends
    #expect(sends.isEmpty)

    clock.advance(by: 1)
    await settle()
    sends = await system.sends
    #expect(sends.count == 1)
    #expect(sends.first?.ring.bell == .rang)
    #expect(sends.first?.ring.rangAt == start)
    #expect(session.state == .coming(marlow))
    #expect(await bell.stopCalls == ["bell-1"])
    session.cancel()
}

@Test @MainActor func ringSessionSendsFailedWhenBellTakesOverThreeSeconds() async throws {
    let start = testStart()
    let clock = FakeClock(start)
    let bell = FakeBell(outcome: .rang, delay: .seconds(5), clock: clock)
    let system = FakeSystem()
    let session = RingSession(bell: bell, system: system, time: clock, waitSeconds: 10)

    session.ring(marlow)
    await settle()
    clock.advance(by: 3)
    await settle()

    let sends = await system.sends
    #expect(sends.count == 1)
    #expect(sends.first?.ring.bell == .failed)
    #expect(sends.first?.ring.rangAt == start)
    #expect(session.state == .ringing(marlow))

    clock.advance(by: 2)
    await settle()
    let stillOne = await system.sends
    #expect(stillOne.count == 1)
    #expect(session.state == .ringing(marlow))
    session.cancel()
}

@Test @MainActor func ringSessionNoBellUsesNoneAndNeedsSystem() async throws {
    let start = testStart()
    let clock = FakeClock(start)
    let bell = FakeBell(outcome: .rang)
    let system = FakeSystem()
    let session = RingSession(bell: bell, system: system, time: clock, waitSeconds: 10)

    session.ring(kauri)
    await settle()
    let calls = await bell.calls
    #expect(calls.isEmpty)
    let sends = await system.sends
    #expect(sends.count == 1)
    let send = try #require(sends.first)
    #expect(send.ring.bell == BellOutcome.none)
    #expect(session.state == .ringing(kauri))

    let aloneClock = FakeClock(start)
    let alone = RingSession(bell: bell, time: aloneClock, waitSeconds: 10)
    alone.ring(kauri)
    await settle()
    #expect(alone.state == .bellProblem(kauri))
    session.cancel()
    alone.cancel()
}

@Test @MainActor func ringSessionWithoutSystemShowsBellProblemOrWaitsThenNoAnswer() async throws {
    let start = testStart()

    let clock1 = FakeClock(start)
    let failed = RingSession(bell: FakeBell(outcome: .failed), time: clock1, waitSeconds: 10)
    failed.ring(marlow)
    await settle()
    #expect(failed.state == .bellProblem(marlow))
    clock1.advance(by: 59)
    await settle()
    #expect(failed.state == .bellProblem(marlow))
    clock1.advance(by: 1)
    await settle()
    #expect(failed.state == .idle)

    let clock2 = FakeClock(start)
    let rang = RingSession(bell: FakeBell(outcome: .rang), time: clock2, waitSeconds: 10)
    rang.ring(marlow)
    await settle()
    #expect(rang.state == .ringing(marlow))
    clock2.advance(by: 9)
    await settle()
    #expect(rang.state == .ringing(marlow))
    clock2.advance(by: 1)
    await settle()
    #expect(rang.state == .noAnswer(marlow))
    clock2.advance(by: 59)
    await settle()
    #expect(rang.state == .noAnswer(marlow))
    clock2.advance(by: 1)
    await settle()
    #expect(rang.state == .idle)
    failed.cancel()
    rang.cancel()
}

@Test @MainActor func ringSessionSendFailureRules() async throws {
    let start = testStart()

    let clock1 = FakeClock(start)
    let system1 = FakeSystem()
    await system1.setSendResult(.failure(.down))
    let rang = RingSession(bell: FakeBell(outcome: .rang), system: system1, time: clock1, waitSeconds: 10)
    rang.ring(marlow)
    await settle()
    #expect(rang.state == .ringing(marlow))
    clock1.advance(by: 10)
    await settle()
    #expect(rang.state == .noAnswer(marlow))

    let clock2 = FakeClock(start)
    let system2 = FakeSystem()
    await system2.setSendResult(.failure(.down))
    let failed = RingSession(bell: FakeBell(outcome: .failed), system: system2, time: clock2, waitSeconds: 10)
    failed.ring(marlow)
    await settle()
    #expect(failed.state == .bellProblem(marlow))

    let clock3 = FakeClock(start)
    let system3 = FakeSystem()
    await system3.setSendResult(.failure(.down))
    let none = RingSession(bell: FakeBell(), system: system3, time: clock3, waitSeconds: 10)
    none.ring(kauri)
    await settle()
    #expect(none.state == .bellProblem(kauri))
    rang.cancel()
    failed.cancel()
    none.cancel()
}

@Test @MainActor func ringSessionBellFailureWithSystemReceivingRingIsNotBellProblem() async throws {
    let start = testStart()

    let clock1 = FakeClock(start)
    let system1 = FakeSystem()
    await system1.setSendResult(.success(.coming))
    let answered = RingSession(bell: FakeBell(outcome: .failed), system: system1, time: clock1, waitSeconds: 10)
    answered.ring(marlow)
    await settle()
    #expect(answered.state == .coming(marlow))

    let clock2 = FakeClock(start)
    let system2 = FakeSystem()
    let waiting = RingSession(bell: FakeBell(outcome: .failed), system: system2, time: clock2, waitSeconds: 10)
    waiting.ring(marlow)
    await settle()
    #expect(waiting.state == .ringing(marlow))
    clock2.advance(by: 10)
    await settle()
    #expect(waiting.state == .noAnswer(marlow))
    answered.cancel()
    waiting.cancel()
}

@Test @MainActor func ringSessionPollsEveryTwoSecondsAndHandlesAnswers() async throws {
    let start = testStart()
    let clock = FakeClock(start)
    let system = FakeSystem()
    await system.setAnswers([.success(.waiting), .success(.coming)])
    let session = RingSession(bell: FakeBell(outcome: .rang), system: system, time: clock, waitSeconds: 10)

    session.ring(marlow)
    await settle()
    var asked = await system.asked
    #expect(asked.isEmpty)

    clock.advance(by: 1)
    await settle()
    asked = await system.asked
    #expect(asked.isEmpty)

    clock.advance(by: 1)
    await settle()
    asked = await system.asked
    #expect(asked.count == 1)
    #expect(session.state == .ringing(marlow))

    clock.advance(by: 1)
    await settle()
    asked = await system.asked
    #expect(asked.count == 1)

    clock.advance(by: 1)
    await settle()
    asked = await system.asked
    #expect(asked.count == 2)
    #expect(session.state == .coming(marlow))

    clock.advance(by: 19)
    await settle()
    #expect(session.state == .coming(marlow))
    clock.advance(by: 1)
    await settle()
    #expect(session.state == .idle)
    session.cancel()
}

@Test @MainActor func ringSessionSendAnswersComingOrCannotComeImmediately() async throws {
    let start = testStart()

    let clock1 = FakeClock(start)
    let system1 = FakeSystem()
    await system1.setSendResult(.success(.coming))
    let coming = RingSession(bell: FakeBell(), system: system1, time: clock1, waitSeconds: 10)
    coming.ring(marlow)
    await settle()
    #expect(coming.state == .coming(marlow))
    let asked1 = await system1.asked
    #expect(asked1.isEmpty)
    clock1.advance(by: 19)
    await settle()
    #expect(coming.state == .coming(marlow))
    clock1.advance(by: 1)
    await settle()
    #expect(coming.state == .idle)

    let clock2 = FakeClock(start)
    let system2 = FakeSystem()
    await system2.setSendResult(.success(.cannotCome))
    let noAnswer = RingSession(bell: FakeBell(), system: system2, time: clock2, waitSeconds: 10)
    noAnswer.ring(marlow)
    await settle()
    #expect(noAnswer.state == .noAnswer(marlow))
    let asked2 = await system2.asked
    #expect(asked2.isEmpty)
    clock2.advance(by: 59)
    await settle()
    #expect(noAnswer.state == .noAnswer(marlow))
    clock2.advance(by: 1)
    await settle()
    #expect(noAnswer.state == .idle)
    coming.cancel()
    noAnswer.cancel()
}

@Test @MainActor func ringSessionPollCannotComeShowsNoAnswerStraightAway() async throws {
    let start = testStart()
    let clock = FakeClock(start)
    let system = FakeSystem()
    await system.setAnswers([.success(.waiting), .success(.cannotCome)])
    let session = RingSession(bell: FakeBell(), system: system, time: clock, waitSeconds: 10)

    session.ring(marlow)
    await settle()
    clock.advance(by: 2)
    await settle()
    #expect(session.state == .ringing(marlow))
    clock.advance(by: 2)
    await settle()
    #expect(session.state == .noAnswer(marlow))
    clock.advance(by: 59)
    await settle()
    #expect(session.state == .noAnswer(marlow))
    clock.advance(by: 1)
    await settle()
    #expect(session.state == .idle)
    session.cancel()
}

@Test @MainActor func ringSessionIgnoresErrorsWhileAskingUntilWaitEnds() async throws {
    let start = testStart()

    let clock1 = FakeClock(start)
    let system1 = FakeSystem()
    await system1.setAnswers([.failure(.down), .failure(.down), .success(.coming)])
    let recovers = RingSession(bell: FakeBell(), system: system1, time: clock1, waitSeconds: 10)
    recovers.ring(marlow)
    await settle()
    clock1.advance(by: 2)
    await settle()
    #expect(recovers.state == .ringing(marlow))
    clock1.advance(by: 2)
    await settle()
    #expect(recovers.state == .ringing(marlow))
    clock1.advance(by: 2)
    await settle()
    #expect(recovers.state == .coming(marlow))

    let clock2 = FakeClock(start)
    let system2 = FakeSystem()
    await system2.setAnswers(Array(repeating: .failure(.down), count: 6))
    let failing = RingSession(bell: FakeBell(), system: system2, time: clock2, waitSeconds: 10)
    failing.ring(marlow)
    await settle()
    for _ in 0..<4 {
        clock2.advance(by: 2)
        await settle()
        #expect(failing.state == .ringing(marlow))
    }
    clock2.advance(by: 2)
    await settle()
    #expect(failing.state == .noAnswer(marlow))
    recovers.cancel()
    failing.cancel()
}

@Test @MainActor func ringSessionWaitsDefault45AndClampsWaitSeconds() async throws {
    let start = testStart()

    let clockDefault = FakeClock(start)
    let normal = RingSession(bell: FakeBell(), system: FakeSystem(), time: clockDefault)
    normal.ring(marlow)
    await settle()
    clockDefault.advance(by: 44)
    await settle()
    #expect(normal.state == .ringing(marlow))
    clockDefault.advance(by: 1)
    await settle()
    #expect(normal.state == .noAnswer(marlow))

    let clockLow = FakeClock(start)
    let low = RingSession(bell: FakeBell(), system: FakeSystem(), time: clockLow, waitSeconds: 5)
    low.ring(marlow)
    await settle()
    clockLow.advance(by: 9)
    await settle()
    #expect(low.state == .ringing(marlow))
    clockLow.advance(by: 1)
    await settle()
    #expect(low.state == .noAnswer(marlow))

    let clockHigh = FakeClock(start)
    let high = RingSession(bell: FakeBell(), system: FakeSystem(), time: clockHigh, waitSeconds: 500)
    high.ring(marlow)
    await settle()
    clockHigh.advance(by: 119)
    await settle()
    #expect(high.state == .ringing(marlow))
    clockHigh.advance(by: 1)
    await settle()
    #expect(high.state == .noAnswer(marlow))
    normal.cancel()
    low.cancel()
    high.cancel()
}

@Test @MainActor func ringSessionRingAgainUsesNewIDAndAgainFlag() async throws {
    let start = testStart()
    let clock = FakeClock(start)
    let bell = FakeBell(outcome: .rang)
    let system = FakeSystem()
    let session = RingSession(bell: bell, system: system, time: clock, waitSeconds: 10)

    session.ring(marlow)
    await settle()
    clock.advance(by: 10)
    await settle()
    #expect(session.state == .noAnswer(marlow))
    let firstSends = await system.sends
    let first = try #require(firstSends.first)

    session.ringAgain()
    await settle()
    let sends = await system.sends
    #expect(sends.count == 2)
    let second = sends[1]
    #expect(second.id != first.id)
    #expect(second.ring.companyID == "marlow")
    #expect(second.ring.again)
    #expect(second.ring.bell == .rang)
    #expect(second.ring.rangAt == start.addingTimeInterval(10))
    #expect(session.state == .ringing(marlow))
    let calls = await bell.calls
    #expect(calls.count == 2)
    #expect(await bell.stopCalls == ["bell-1"])

    session.cancel()
    session.ringAgain()
    await settle()
    #expect(session.state == .idle)
}

@Test @MainActor func ringSessionCancelStopsWorkAndIgnoresLateReplies() async throws {
    let start = testStart()

    let clock1 = FakeClock(start)
    let system1 = FakeSystem()
    await system1.setGateAnswer(true)
    let session = RingSession(bell: FakeBell(), system: system1, time: clock1, waitSeconds: 10)
    session.ring(marlow)
    await settle()
    clock1.advance(by: 2)
    await settle()
    var asked = await system1.asked
    #expect(asked.count == 1)
    #expect(session.state == .ringing(marlow))
    session.cancel()
    #expect(session.state == .idle)
    await system1.releaseAnswer(.success(.coming))
    await settle()
    #expect(session.state == .idle)
    clock1.advance(by: 10)
    await settle()
    #expect(session.state == .idle)
    asked = await system1.asked
    #expect(asked.count == 1)

    let clock2 = FakeClock(start)
    let system2 = FakeSystem()
    await system2.setGateSend(true)
    let sendLate = RingSession(bell: FakeBell(), system: system2, time: clock2, waitSeconds: 10)
    sendLate.ring(marlow)
    await settle()
    let sent = await system2.sends
    #expect(sent.count == 1)
    sendLate.cancel()
    await system2.releaseSend(.success(.coming))
    await settle()
    #expect(sendLate.state == .idle)

    let clock3 = FakeClock(start)
    let system3 = FakeSystem()
    let slowBell = FakeBell(outcome: .rang, delay: .seconds(2), clock: clock3)
    let bellPending = RingSession(bell: slowBell, system: system3, time: clock3, waitSeconds: 10)
    bellPending.ring(marlow)
    await settle()
    bellPending.cancel()
    clock3.advance(by: 2)
    await settle()
    let sends3 = await system3.sends
    #expect(sends3.isEmpty)
    #expect(bellPending.state == .idle)
}

@Test @MainActor func ringSessionResetStopsWorkAndIgnoresLateReplies() async throws {
    let start = testStart()
    let clock = FakeClock(start)
    let system = FakeSystem()
    await system.setGateAnswer(true)
    let session = RingSession(bell: FakeBell(), system: system, time: clock, waitSeconds: 10)

    session.ring(marlow)
    await settle()
    clock.advance(by: 2)
    await settle()
    let asked = await system.asked
    #expect(asked.count == 1)
    session.reset()
    #expect(session.state == .idle)
    await system.releaseAnswer(.success(.coming))
    await settle()
    #expect(session.state == .idle)
    clock.advance(by: 10)
    await settle()
    #expect(session.state == .idle)
}

@Test @MainActor func ringSessionLateReplyFromOldRingDoesNotChangeNewRing() async throws {
    let start = testStart()
    let clock = FakeClock(start)
    let system = FakeSystem()
    await system.setGateAnswer(true)
    let session = RingSession(bell: FakeBell(), system: system, time: clock, waitSeconds: 10)

    session.ring(marlow)
    await settle()
    clock.advance(by: 2)
    await settle()
    let asked = await system.asked
    #expect(asked.count == 1)

    session.ringAgain()
    await settle()
    #expect(session.state == .ringing(marlow))
    await system.releaseAnswer(.success(.coming))
    await settle()
    #expect(session.state == .ringing(marlow))

    clock.advance(by: 2)
    await settle()
    #expect(session.state == .ringing(marlow))
    session.cancel()
}

@Test @MainActor func ringSessionDoubleTapWithinTwoSecondsIsIgnored() async throws {
    let start = testStart()
    let clock = FakeClock(start)
    let bell = FakeBell(outcome: .rang)
    let system = FakeSystem()
    let session = RingSession(bell: bell, system: system, time: clock, waitSeconds: 10)

    session.ring(marlow)
    await settle()
    var calls = await bell.calls
    var sends = await system.sends
    #expect(calls.count == 1)
    #expect(sends.count == 1)

    clock.advance(by: 1)
    await settle()
    session.ring(marlow)
    await settle()
    session.ringAgain()
    await settle()
    calls = await bell.calls
    sends = await system.sends
    #expect(calls.count == 1)
    #expect(sends.count == 1)

    clock.advance(by: 1)
    await settle()
    session.ringAgain()
    await settle()
    calls = await bell.calls
    sends = await system.sends
    #expect(calls.count == 2)
    #expect(sends.count == 2)
    #expect(sends[1].ring.again)
    #expect(sends[1].id != sends[0].id)
    #expect(session.state == .ringing(marlow))
    session.cancel()
}

@Test @MainActor func ringSessionHangingSendStillEndsAtWaitSeconds() async throws {
    let start = testStart()

    let clock1 = FakeClock(start)
    let system1 = FakeSystem()
    await system1.setGateSend(true)
    let rang = RingSession(bell: FakeBell(outcome: .rang), system: system1, time: clock1, waitSeconds: 10)
    rang.ring(marlow)
    await settle()
    let sent1 = await system1.sends
    #expect(sent1.count == 1)
    #expect(rang.state == .ringing(marlow))
    clock1.advance(by: 10)
    await settle()
    #expect(rang.state == .noAnswer(marlow))
    await system1.releaseSend(.success(.coming))
    await settle()
    #expect(rang.state == .noAnswer(marlow))

    let clock2 = FakeClock(start)
    let system2 = FakeSystem()
    await system2.setGateSend(true)
    let failed = RingSession(bell: FakeBell(outcome: .failed), system: system2, time: clock2, waitSeconds: 10)
    failed.ring(marlow)
    await settle()
    let sent2 = await system2.sends
    #expect(sent2.count == 1)
    #expect(failed.state == .ringing(marlow))
    clock2.advance(by: 10)
    await settle()
    #expect(failed.state == .bellProblem(marlow))
    await system2.releaseSend(.success(.coming))
    await settle()
    #expect(failed.state == .bellProblem(marlow))
    rang.cancel()
    failed.cancel()
}

@Test @MainActor func ringSessionRingsTheRightCompanyStraightAfterCancel() async throws {
    let clock = FakeClock(testStart())
    let bell = FakeBell(outcome: .rang)
    let session = RingSession(bell: bell, system: FakeSystem(), time: clock, waitSeconds: 10)

    session.ring(marlow)
    await settle()
    session.cancel()
    session.ring(marlow)
    await settle()

    let calls = await bell.calls
    #expect(calls.count == 2)
    #expect(session.state == .ringing(marlow))
}

@Test @MainActor func ringAgainRightAfterAFastBellProblemReallyRings() async throws {
    let clock = FakeClock(testStart())
    let bell = FakeBell(outcome: .failed)
    let session = RingSession(bell: bell, time: clock, waitSeconds: 10)

    session.ring(marlow)
    await settle()
    #expect(session.state == .bellProblem(marlow))

    // The bell failed at once, so Ring again is on the screen well within two seconds.
    clock.advance(by: 1)
    await bell.setOutcome(.rang)
    session.ringAgain()
    await settle()
    #expect(await bell.calls.count == 2)
    #expect(session.state == .ringing(marlow))

    // A second tap while it rings is still one ring.
    session.ringAgain()
    await settle()
    #expect(await bell.calls.count == 2)
    session.cancel()
}
