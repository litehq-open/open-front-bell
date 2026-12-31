import CoreFoundation
import Foundation
import Testing
@testable import FrontBellCore

private let start = Date(timeIntervalSince1970: 1_000_000)
private let marlow = Company(id: "marlow", name: "Marlow Law", whereToFind: "Suite 1", bellID: "bell-1")

@Test @MainActor func heldClockChangesTheRingScreenOnlyWhenItIsMoved() async {
    let time = HeldTime(start: start)
    let session = RingSession(bell: PretendBell(outcome: .rang), time: time, waitSeconds: 45)

    session.ring(marlow)
    await settle()
    #expect(session.state == .ringing(marlow))
    time.forward(by: 44)
    await settle()
    #expect(session.state == .ringing(marlow))
    time.forward(by: 1)
    await settle()
    #expect(session.state == .noAnswer(marlow))
    session.cancel()
}

@Test func heldClockEndsACanceledSleep() async {
    let time = HeldTime(start: start)
    let sleep = Task { try await time.sleep(for: .seconds(5)) }
    await Task.yield()
    sleep.cancel()
    await #expect(throws: CancellationError.self) { try await sleep.value }
}

@Test @MainActor func heldClockMovesWhenAStepIsPosted() async {
    let time = HeldTime(start: start)
    time.listenForSteps()
    CFNotificationCenterPostNotification(
        CFNotificationCenterGetDarwinNotifyCenter(),
        CFNotificationName("\(HeldTime.notificationPrefix)20" as CFString),
        nil, nil, true
    )
    // The notification arrives on the main run loop, as it does in the app.
    let limit = ContinuousClock.now + .seconds(20)
    while time.now() == start, ContinuousClock.now < limit {
        _ = pumpMainRunLoop()
        await Task.yield()
    }
    #expect(time.now() == start.addingTimeInterval(20))
}

private func pumpMainRunLoop() -> CFRunLoopRunResult { CFRunLoopRunInMode(.defaultMode, 0.05, true) }
