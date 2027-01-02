import Foundation
import FrontBellCore
import Testing
@testable import OpenFrontBell

final class ModelTestClock: TimeSource, @unchecked Sendable {
    private struct Sleeper {
        let id: UUID
        let deadline: Date
        let continuation: CheckedContinuation<Void, Error>
    }

    private let lock = NSLock()
    private var current: Date
    private var sleepers: [Sleeper] = []

    init(_ start: Date) { current = start }

    func now() -> Date {
        lock.withLock { current }
    }

    func sleep(for duration: Duration) async throws {
        let interval = TimeInterval(duration.components.seconds)
            + TimeInterval(duration.components.attoseconds) / 1e18
        guard interval > 0 else { return }
        let id = UUID()
        let deadline = now().addingTimeInterval(interval)
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                lock.lock()
                if Task.isCancelled {
                    lock.unlock()
                    continuation.resume(throwing: CancellationError())
                    return
                }
                sleepers.append(Sleeper(id: id, deadline: deadline, continuation: continuation))
                lock.unlock()
            }
        } onCancel: {
            self.cancel(id)
        }
    }

    private func cancel(_ id: UUID) {
        let sleeper: Sleeper? = lock.withLock {
            guard let index = sleepers.firstIndex(where: { $0.id == id }) else { return nil }
            return sleepers.remove(at: index)
        }
        sleeper?.continuation.resume(throwing: CancellationError())
    }

    func advance(by interval: TimeInterval) {
        let due: [Sleeper] = lock.withLock {
            current = current.addingTimeInterval(interval)
            let now = current
            let due = sleepers.filter { $0.deadline <= now }
            sleepers.removeAll { $0.deadline <= now }
            return due
        }
        for sleeper in due { sleeper.continuation.resume() }
    }
}

actor RecordingSender: DetailsSending {
    private(set) var saved: [VisitorDetails] = []
    private let result: DetailsSaveResult

    init(result: DetailsSaveResult = .sent) {
        self.result = result
    }

    func save(_ details: VisitorDetails) async -> DetailsSaveResult {
        saved.append(details)
        return result
    }
}

actor RecordedBell: BellRinging {
    private(set) var calls: [String] = []

    func ring(bellID: String, timeout: Duration) async -> BellOutcome {
        calls.append(bellID)
        return .rang
    }

    func stop(bellID: String) async -> Bool { true }
}

private let openDate = ISO8601DateFormatter().date(from: "2026-01-04T20:41:00Z")!
private let closedDate = ISO8601DateFormatter().date(from: "2026-01-04T06:00:00Z")!
private let nextOpenDate = ISO8601DateFormatter().date(from: "2026-01-04T19:00:00Z")!

private func marlowLaw() -> Company {
    Samples.settings.companies.first { $0.name == "Marlow Law" }!
}

private func sampleVisitor(ringID: UUID? = nil) -> VisitorDetails {
    VisitorDetails(
        companyID: "marlow-law",
        ringID: ringID,
        leftAt: openDate,
        name: Samples.sampleVisitorName,
        phone: Samples.sampleVisitorPhone,
        email: Samples.sampleVisitorEmail
    )
}

@MainActor
private func makeModel(
    closed: Bool = false,
    ask: DetailsQuestions? = Samples.detailsQuestions,
    connected: Bool = true,
    sender: (any DetailsSending)?,
    response: RingAnswer = .waiting,
    clock: ModelTestClock? = nil,
    waitSeconds: Int = 30
) -> (model: AppModel, clock: ModelTestClock) {
    let clock = clock ?? ModelTestClock(closed ? closedDate : openDate)
    var settings = Samples.settings
    settings.ask = ask
    settings.privacyText = Samples.privacyText
    let configuration = AppConfiguration(
        settings: settings,
        bell: RecordedBell(),
        system: connected ? PretendSystem(answer: response) : nil,
        details: sender,
        time: clock,
        waitSeconds: waitSeconds
    )
    return (AppModel(configuration: configuration), clock)
}

@MainActor
private func settle() async {
    for _ in 0..<60 { await Task.yield() }
}

@MainActor
private func waitForState(_ model: AppModel, _ matches: (RingSession.State) -> Bool) async {
    for _ in 0..<200 {
        if let state = model.session?.state, matches(state) { return }
        await Task.yield()
    }
}

struct DetailsModelTests {
    // MARK: Launch arguments and sample sending

    @Test func detailsLaunchArgumentsAreParsed() {
        let plain = LaunchOptions.parse(["--details"])
        #expect(plain.details)
        #expect(plain.detailsSender == .ok)
        #expect(!plain.detailsQueueFull)

        let slow = LaunchOptions.parse(["--details-sender", "slow"])
        #expect(slow.details)
        #expect(slow.detailsSender == .slow)

        let down = LaunchOptions.parse(["--details-sender", "down"])
        #expect(down.details)
        #expect(down.detailsSender == .down)

        let full = LaunchOptions.parse(["--details-queue", "full"])
        #expect(full.details)
        #expect(full.detailsQueueFull)

        let bogusSender = LaunchOptions.parse(["--details-sender", "bogus"])
        #expect(!bogusSender.details)
        #expect(bogusSender.detailsSender == .ok)

        let bogusQueue = LaunchOptions.parse(["--details-queue", "half"])
        #expect(!bogusQueue.details)
        #expect(!bogusQueue.detailsQueueFull)
    }

    @Test func samplesWithoutDetailsStayAsBefore() {
        let configuration = LaunchOptions.parse(["--samples"]).configuration
        #expect(configuration.settings?.ask == nil)
        #expect(configuration.settings?.privacyText == nil)
        #expect(configuration.system == nil)
        #expect(configuration.details == nil)
    }

    @Test @MainActor func samplesWithDetailsAreConnectedAndAskForDetails() {
        let configuration = LaunchOptions.parse(["--samples", "--details", "--time", "2026-01-04T20:41:00Z"]).configuration
        #expect(configuration.settings?.ask == Samples.detailsQuestions)
        #expect(configuration.settings?.privacyText == Samples.privacyText)
        #expect(configuration.settings?.companies.count == 6)
        #expect(configuration.system != nil)
        #expect(configuration.details != nil)
        let model = AppModel(configuration: configuration)
        #expect(model.showsDetails)
    }

    @Test func sampleSenderReportsWhatReallyHappened() async throws {
        let ok = LaunchOptions.parse(["--samples", "--details"]).configuration
        #expect(await ok.details?.save(sampleVisitor()) == .sent)

        let down = LaunchOptions.parse(["--samples", "--details-sender", "down"]).configuration
        #expect(await down.details?.save(sampleVisitor()) == .waiting)

        let full = LaunchOptions.parse(["--samples", "--details-queue", "full"]).configuration
        #expect(await full.details?.save(sampleVisitor()) == .failed)
    }

    @Test func slowSenderStillReportsSent() async {
        let configuration = LaunchOptions.parse(["--samples", "--details-sender", "slow"]).configuration
        #expect(await configuration.details?.save(sampleVisitor()) == .sent)
    }

    // MARK: When the details area shows

    @Test @MainActor func detailsShowOnlyWhenConnectedAndEnabled() {
        let enabled = makeModel(sender: RecordingSender())
        #expect(enabled.model.showsDetails)

        let standalone = makeModel(connected: false, sender: RecordingSender())
        #expect(!standalone.model.showsDetails)

        let noAsk = makeModel(ask: nil, sender: RecordingSender())
        #expect(!noAsk.model.showsDetails)

        let turnedOff = makeModel(ask: DetailsQuestions(enabled: false), sender: RecordingSender())
        #expect(!turnedOff.model.showsDetails)

        let noSender = makeModel(sender: nil)
        #expect(!noSender.model.showsDetails)
    }

    @Test @MainActor func hiddenDetailsCreateNoFormAndKeepTheOldScreens() {
        let standalone = makeModel(connected: false, sender: RecordingSender())
        standalone.model.ring(marlowLaw())
        #expect(standalone.model.ringDetailsForm == nil)
        standalone.model.cancelRing()

        let off = makeModel(ask: DetailsQuestions(enabled: false), sender: RecordingSender())
        off.model.ring(marlowLaw())
        #expect(off.model.ringDetailsForm == nil)
    }

    // MARK: Ringing, No answer and Ring again

    @Test @MainActor func ringingStartsWithAFormCarryingTheRingID() {
        let sender = RecordingSender()
        let setup = makeModel(sender: sender)
        setup.model.ring(marlowLaw())
        let form = setup.model.ringDetailsForm
        #expect(form != nil)
        #expect(form?.companyID == "marlow-law")
        #expect(form?.context == .whileRinging)
        #expect(form?.ringID != nil)
        #expect(form?.ringID == setup.model.session?.currentRingID)
        #expect(form?.isShown(.message) == true)
        #expect(form?.isNeeded(.message) == false)
        #expect(form?.isNeeded(.name) == true)
    }

    @Test @MainActor func messageFollowsAskInRingingNoAnswerAndAfterHours() async {
        for message in [Ask.off, .optional, .required] {
            let ask = DetailsQuestions(enabled: true, phone: .optional, email: .optional, message: message)
            let setup = makeModel(ask: ask, sender: RecordingSender(), waitSeconds: 10)
            let model = setup.model
            let clock = setup.clock
            model.ring(marlowLaw())
            guard let form = model.ringDetailsForm else {
                Issue.record("expected a details form for message \(message)")
                continue
            }
            #expect(form.isShown(.message) == (message != .off))
            #expect(form.isNeeded(.message) == (message == .required))
            form.name = Samples.sampleVisitorName
            if message == .required {
                #expect(!form.canSend)
                #expect(form.missing == [.message])
                form.message = "Here to visit"
            } else {
                #expect(form.canSend)
                form.message = "Here to visit"
            }
            #expect(form.canSend)

            clock.advance(by: 11)
            await waitForState(model, { $0 == .noAnswer(marlowLaw()) })
            model.sessionStateDidChange()
            #expect(model.ringDetailsForm === form)
            #expect(form.message == "Here to visit")
            #expect(form.isShown(.message) == (message != .off))
            #expect(form.isNeeded(.message) == (message == .required))

            let closed = makeModel(closed: true, ask: ask, sender: RecordingSender())
            closed.model.openAfterHours(marlowLaw())
            guard let afterHours = closed.model.afterHoursForm else {
                Issue.record("expected an after-hours form for message \(message)")
                continue
            }
            #expect(afterHours.isShown(.message) == (message != .off))
            #expect(afterHours.isNeeded(.message) == (message == .required))
        }
    }

    @Test @MainActor func noAnswerKeepsTypedDetailsAndRingAgainMakesANewID() async {
        let sender = RecordingSender()
        let setup = makeModel(sender: sender, waitSeconds: 10)
        let model = setup.model
        let clock = setup.clock
        model.ring(marlowLaw())
        guard let form = model.ringDetailsForm else {
            Issue.record("expected a details form")
            return
        }
        form.name = Samples.sampleVisitorName
        form.message = "Here to visit"
        let firstID = model.session?.currentRingID
        #expect(firstID != nil)

        clock.advance(by: 11)
        await waitForState(model, { $0 == .noAnswer(marlowLaw()) })
        model.sessionStateDidChange()
        #expect(model.ringDetailsForm === form)
        #expect(form.name == Samples.sampleVisitorName)
        #expect(form.message == "Here to visit")
        #expect(form.ringID == firstID)

        clock.advance(by: 3)
        model.ringAgain()
        #expect(model.ringDetailsForm === form)
        #expect(form.name == Samples.sampleVisitorName)
        #expect(form.message == "Here to visit")
        #expect(model.session?.state == .ringing(marlowLaw()))
        #expect(form.ringID == model.session?.currentRingID)
        #expect(form.ringID != firstID)
    }

    @Test @MainActor func typingHoldsTheReturnToFirst() async {
        let setup = makeModel(sender: RecordingSender(), waitSeconds: 10)
        let model = setup.model
        let clock = setup.clock
        model.ring(marlowLaw())
        guard let form = model.ringDetailsForm else {
            Issue.record("expected a details form")
            return
        }
        await settle()
        clock.advance(by: 11)
        await waitForState(model, { $0 == .noAnswer(marlowLaw()) })
        await settle()

        form.name = "A"
        clock.advance(by: 61)
        await settle()
        #expect(model.session?.state == .noAnswer(marlowLaw()))

        clock.advance(by: 29)
        await settle()
        #expect(form.name == "A")
        clock.advance(by: 1)
        await waitForState(model, { $0 == .idle })
        #expect(model.session?.state == .idle)
        model.sessionStateDidChange()
        #expect(model.ringDetailsForm == nil)
    }

    @Test @MainActor func focusedEmptyFieldDoesNotHoldTheReturnToFirst() async {
        let setup = makeModel(sender: RecordingSender(), waitSeconds: 10)
        let model = setup.model
        let clock = setup.clock
        model.ring(marlowLaw())
        guard let form = model.ringDetailsForm else {
            Issue.record("expected a details form")
            return
        }
        await settle()
        form.setFocus(.name)
        #expect(form.focusedField == .name)
        #expect(!form.holdsAutoReturn)

        clock.advance(by: 11)
        await settle()
        await waitForState(model, { $0 == .noAnswer(marlowLaw()) })
        #expect(model.ringDetailsForm === form)
        #expect(!form.holdsAutoReturn)
        await settle()
        clock.advance(by: 60)
        await waitForState(model, { $0 == .idle })
        #expect(model.session?.state == .idle)
        model.sessionStateDidChange()
        #expect(model.ringDetailsForm == nil)
    }

    @Test @MainActor func recentTouchHoldsTheReturnToFirst() async {
        let setup = makeModel(sender: RecordingSender(), waitSeconds: 10)
        let model = setup.model
        let clock = setup.clock
        model.ring(marlowLaw())
        guard let form = model.ringDetailsForm else {
            Issue.record("expected a details form")
            return
        }
        clock.advance(by: 11)
        await waitForState(model, { $0 == .noAnswer(marlowLaw()) })

        clock.advance(by: 55)
        form.touch()
        clock.advance(by: 5)
        await settle()
        #expect(model.session?.state == .noAnswer(marlowLaw()))

        clock.advance(by: 85)
        await waitForState(model, { $0 == .idle })
        #expect(model.session?.state == .idle)
    }

    @Test @MainActor func cancelAndChooseAnotherClearUnsentDetails() async {
        let sender = RecordingSender()
        let setup = makeModel(sender: sender)
        let model = setup.model
        let clock = setup.clock

        model.ring(marlowLaw())
        model.ringDetailsForm?.name = Samples.sampleVisitorName
        model.cancelRing()
        #expect(model.ringDetailsForm == nil)
        #expect(model.session?.state == .idle)
        let afterCancel = await sender.saved
        #expect(afterCancel.isEmpty)

        clock.advance(by: 3)
        model.ring(marlowLaw())
        model.ringDetailsForm?.name = Samples.sampleVisitorName
        model.chooseAnother()
        #expect(model.ringDetailsForm == nil)
        #expect(model.session?.state == .idle)
        let afterChoose = await sender.saved
        #expect(afterChoose.isEmpty)
    }

    @Test @MainActor func someoneComingClearsUnsentDetailsAndDoneClears() async {
        let sender = RecordingSender()
        let setup = makeModel(sender: sender, response: .coming)
        let model = setup.model
        model.ring(marlowLaw())
        guard let form = model.ringDetailsForm else {
            Issue.record("expected a details form")
            return
        }
        form.name = Samples.sampleVisitorName
        await waitForState(model, { $0 == .coming(marlowLaw()) })
        model.sessionStateDidChange()
        #expect(model.ringDetailsForm == nil)
        #expect(form.name.isEmpty)
        let saved = await sender.saved
        #expect(saved.isEmpty)

        model.comingDone()
        #expect(model.session?.state == .idle)
    }

    // MARK: Sending from the ring form

    @Test @MainActor func sendingFromTheRingFormCarriesTheRingID() async {
        let sender = RecordingSender(result: .sent)
        let setup = makeModel(sender: sender)
        let model = setup.model
        model.ring(marlowLaw())
        guard let form = model.ringDetailsForm else {
            Issue.record("expected a details form")
            return
        }
        form.name = Samples.sampleVisitorName
        form.message = "Here to visit"
        let ringID = form.ringID
        await form.send()
        #expect(form.phase == .sent)
        let saved = await sender.saved
        #expect(saved.count == 1)
        #expect(saved.first?.ringID == ringID)
        #expect(saved.first?.companyID == "marlow-law")
        #expect(saved.first?.name == Samples.sampleVisitorName)
        #expect(saved.first?.message == "Here to visit")
    }

    @Test @MainActor func sendingAfterRingAgainCarriesTheNewRingID() async {
        let sender = RecordingSender(result: .waiting)
        let setup = makeModel(sender: sender)
        let model = setup.model
        let clock = setup.clock
        model.ring(marlowLaw())
        guard let form = model.ringDetailsForm else {
            Issue.record("expected a details form")
            return
        }
        form.name = Samples.sampleVisitorName
        let firstID = form.ringID
        clock.advance(by: 3)
        model.ringAgain()
        let secondID = form.ringID
        #expect(secondID != firstID)
        await form.send()
        #expect(form.phase == .waiting)
        let saved = await sender.saved
        #expect(saved.first?.ringID == secondID)
    }

    @Test @MainActor func failedSendIsShownAsCouldNotSave() async {
        let sender = RecordingSender(result: .failed)
        let setup = makeModel(sender: sender)
        let model = setup.model
        model.ring(marlowLaw())
        guard let form = model.ringDetailsForm else {
            Issue.record("expected a details form")
            return
        }
        form.name = Samples.sampleVisitorName
        await form.send()
        #expect(form.phase == .couldNotSave)
        #expect(form.name == Samples.sampleVisitorName)
    }

    // MARK: After hours

    @Test @MainActor func afterHoursOpensOnlyWithDetailsOn() {
        let sender = RecordingSender()
        let open = makeModel(closed: true, sender: sender)
        open.model.openAfterHours(marlowLaw())
        #expect(open.model.afterHoursCompany?.id == "marlow-law")
        #expect(open.model.afterHoursForm?.context == .afterHours)
        #expect(open.model.afterHoursForm?.ringID == nil)
        #expect(open.model.afterHoursForm?.isShown(.message) == true)

        let standalone = makeModel(closed: true, connected: false, sender: sender)
        standalone.model.openAfterHours(marlowLaw())
        #expect(standalone.model.afterHoursCompany == nil)
        #expect(standalone.model.afterHoursForm == nil)

        let off = makeModel(closed: true, ask: DetailsQuestions(enabled: false), sender: sender)
        off.model.openAfterHours(marlowLaw())
        #expect(off.model.afterHoursCompany == nil)
        #expect(off.model.afterHoursForm == nil)
    }

    @Test @MainActor func afterHoursSendsWithoutARingID() async {
        let sender = RecordingSender(result: .sent)
        let setup = makeModel(closed: true, sender: sender)
        let model = setup.model
        model.openAfterHours(marlowLaw())
        guard let form = model.afterHoursForm else {
            Issue.record("expected a details form")
            return
        }
        form.name = Samples.sampleVisitorName
        form.message = "Here for a late meeting."
        await form.send()
        #expect(form.phase == .sent)
        let saved = await sender.saved
        #expect(saved.count == 1)
        #expect(saved.first?.ringID == nil)
        #expect(saved.first?.companyID == "marlow-law")
        #expect(saved.first?.message == "Here for a late meeting.")
    }

    @Test @MainActor func afterHoursClearsAfterNinetySecondsWithoutATouch() {
        let setup = makeModel(closed: true, sender: RecordingSender())
        let model = setup.model
        let clock = setup.clock
        model.openAfterHours(marlowLaw())
        guard let form = model.afterHoursForm else {
            Issue.record("expected a details form")
            return
        }
        form.name = Samples.sampleVisitorName

        clock.advance(by: 80)
        model.checkAfterHoursIdle()
        #expect(model.afterHoursForm != nil)

        form.touch()
        clock.advance(by: 89)
        model.checkAfterHoursIdle()
        #expect(model.afterHoursForm != nil)

        clock.advance(by: 2)
        model.checkAfterHoursIdle()
        #expect(model.afterHoursForm == nil)
        #expect(model.afterHoursCompany == nil)
        #expect(form.name.isEmpty)
    }

    @Test @MainActor func afterHoursFocusedButEmptyClosesAfterNinetySeconds() {
        let setup = makeModel(closed: true, sender: RecordingSender())
        let model = setup.model
        let clock = setup.clock
        model.openAfterHours(marlowLaw())
        guard let form = model.afterHoursForm else {
            Issue.record("expected a details form")
            return
        }
        form.setFocus(.name)
        #expect(form.focusedField == .name)
        #expect(!form.holdsAutoReturn)
        #expect(model.afterHoursForm === form)
        clock.advance(by: 89)
        model.checkAfterHoursIdle()
        #expect(model.afterHoursForm === form)
        #expect(!form.holdsAutoReturn)
        clock.advance(by: 1)
        model.checkAfterHoursIdle()
        #expect(model.afterHoursForm == nil)
    }

    @Test @MainActor func afterHoursCharacterRestartsNinetySecondsAndWipesAtTheEnd() {
        let setup = makeModel(closed: true, sender: RecordingSender())
        let model = setup.model
        let clock = setup.clock
        model.openAfterHours(marlowLaw())
        guard let form = model.afterHoursForm else {
            Issue.record("expected a details form")
            return
        }
        form.name = "A"
        clock.advance(by: 60)
        model.checkAfterHoursIdle()
        form.name = "Alex"
        clock.advance(by: 89)
        model.checkAfterHoursIdle()
        #expect(model.afterHoursForm === form)
        #expect(form.name == "Alex")
        clock.advance(by: 1)
        model.checkAfterHoursIdle()
        #expect(model.afterHoursForm == nil)
        #expect(form.name.isEmpty)
    }

    @Test @MainActor func afterHoursTimerClosesOnItsOwn() async {
        let setup = makeModel(closed: true, sender: RecordingSender())
        let model = setup.model
        let clock = setup.clock
        model.openAfterHours(marlowLaw())
        #expect(model.afterHoursForm != nil)
        await settle()
        clock.advance(by: 91)
        await settle()
        #expect(model.afterHoursForm == nil)
        #expect(model.afterHoursCompany == nil)
    }

    @Test @MainActor func afterHoursClosesWhenTheDoorOpens() {
        let setup = makeModel(closed: true, sender: RecordingSender())
        let model = setup.model
        let clock = setup.clock
        model.openAfterHours(marlowLaw())
        #expect(model.afterHoursForm != nil)
        #expect(!model.isOpen)

        clock.advance(by: nextOpenDate.timeIntervalSince(clock.now()))
        model.refresh()
        #expect(model.isOpen)
        #expect(model.afterHoursForm == nil)
        #expect(model.afterHoursCompany == nil)
    }

    @Test @MainActor func closeAfterHoursForgetsUnsentDetails() async {
        let sender = RecordingSender()
        let setup = makeModel(closed: true, sender: sender)
        let model = setup.model
        model.openAfterHours(marlowLaw())
        model.afterHoursForm?.name = Samples.sampleVisitorName
        model.closeAfterHours()
        #expect(model.afterHoursForm == nil)
        #expect(model.afterHoursCompany == nil)
        let saved = await sender.saved
        #expect(saved.isEmpty)
    }
}
