import Foundation
import Testing
@testable import FrontBellCore

actor SaveRecorder {
    private(set) var calls: [VisitorDetails] = []
    private var results: [DetailsSaveResult] = []
    private var gate: CheckedContinuation<Void, Never>?
    private var gated = false

    func setResults(_ results: [DetailsSaveResult]) { self.results = results }
    func setGated(_ gated: Bool) { self.gated = gated }

    func save(_ details: VisitorDetails) async -> DetailsSaveResult {
        calls.append(details)
        if gated {
            await withCheckedContinuation { gate = $0 }
        }
        if !results.isEmpty { return results.removeFirst() }
        return .sent
    }

    func release() {
        gated = false
        let gate = gate
        self.gate = nil
        gate?.resume()
    }
}

private func detailsClock() -> FakeClock {
    FakeClock(ISO8601DateFormatter().date(from: "2026-01-05T00:00:00Z")!)
}

private let testCompanyID = "marlow-law"

private func questions(
    enabled: Bool? = true,
    phone: Ask? = .required,
    email: Ask? = .optional,
    message: Ask? = .required
) -> DetailsQuestions {
    DetailsQuestions(enabled: enabled, phone: phone, email: email, message: message)
}

@MainActor
private func makeForm(
    clock: FakeClock,
    ask: DetailsQuestions = questions(),
    context: DetailsForm.Context = .whileRinging,
    ringID: UUID? = UUID(),
    recorder: SaveRecorder
) -> DetailsForm {
    DetailsForm(
        ask: ask,
        context: context,
        companyID: testCompanyID,
        ringID: ringID,
        time: clock,
        save: { details in await recorder.save(details) }
    )
}

@Test func detailsFormIsEnabledOnlyWhenAskAllows() {
    #expect(!DetailsForm.isEnabled(nil))
    #expect(DetailsForm.isEnabled(DetailsQuestions(enabled: true)))
    #expect(DetailsForm.isEnabled(DetailsQuestions(enabled: nil)))
    #expect(!DetailsForm.isEnabled(DetailsQuestions(enabled: false)))
}

@Test @MainActor func detailsFormShowsNameAndAskedFields() async {
    let clock = detailsClock()
    let recorder = SaveRecorder()
    for context in [DetailsForm.Context.whileRinging, .afterHours] {
        for phone: Ask in [.off, .optional, .required] {
            for email: Ask in [.off, .optional, .required] {
                for message: Ask in [.off, .optional, .required] {
                    let form = makeForm(
                        clock: clock,
                        ask: questions(phone: phone, email: email, message: message),
                        context: context,
                        recorder: recorder
                    )
                    var expected: [DetailsForm.Field] = [.name]
                    if phone != .off { expected.append(.phone) }
                    if email != .off { expected.append(.email) }
                    if message != .off { expected.append(.message) }
                    #expect(form.shownFields == expected)
                    #expect(form.isNeeded(.name))
                    #expect(form.isNeeded(.phone) == (phone == .required))
                    #expect(form.isNeeded(.email) == (email == .required))
                    #expect(form.isNeeded(.message) == (message == .required))
                }
            }
        }
    }
}

@Test @MainActor func detailsFormNeedsAMessageInEveryPlaceWhenSettingsSayRequired() async {
    let clock = detailsClock()
    let recorder = SaveRecorder()
    // No answer keeps the whileRinging form, so these two contexts cover all
    // three places: while the bell rings, on No answer and after hours.
    for context in [DetailsForm.Context.whileRinging, .afterHours] {
        for message: Ask in [.off, .optional, .required] {
            let form = makeForm(
                clock: clock,
                ask: questions(phone: .off, email: .off, message: message),
                context: context,
                recorder: recorder
            )
            #expect(form.isShown(.message) == (message != .off))
            #expect(form.isNeeded(.message) == (message == .required))
            form.name = "Alex Reed"
            if message == .required {
                #expect(form.missing == [.message])
                #expect(!form.canSend)
                #expect(form.makeDetails() == nil)
                form.message = "Here to visit"
                #expect(form.missing.isEmpty)
                #expect(form.canSend)
                #expect(form.makeDetails()?.message == "Here to visit")
            } else {
                #expect(form.missing.isEmpty)
                #expect(form.canSend)
                form.message = "Here to visit"
                #expect(form.makeDetails()?.message == (message == .off ? nil : "Here to visit"))
            }
        }
    }
}

@Test @MainActor func detailsFormSendsTheMessageTypedWhileRinging() async throws {
    let clock = detailsClock()
    let recorder = SaveRecorder()
    let ringID = UUID()
    let form = makeForm(
        clock: clock,
        ask: questions(phone: .off, email: .off, message: .required),
        context: .whileRinging,
        ringID: ringID,
        recorder: recorder
    )
    form.name = "Alex Reed"
    #expect(form.missing == [.message])
    form.message = " Please call tomorrow. "
    #expect(form.makeDetails()?.message == "Please call tomorrow.")
    await form.send()
    let calls = await recorder.calls
    let details = try #require(calls.first)
    #expect(details.companyID == testCompanyID)
    #expect(details.ringID == ringID)
    #expect(details.name == "Alex Reed")
    #expect(details.message == "Please call tomorrow.")
    #expect(form.phase == .sent)
}

@Test @MainActor func detailsFormAdvancesFocusInShownFieldOrder() {
    let clock = detailsClock()
    let recorder = SaveRecorder()
    let form = makeForm(
        clock: clock,
        ask: questions(phone: .required, email: .optional, message: .required),
        context: .afterHours,
        recorder: recorder
    )

    #expect(form.nextField(after: nil) == nil)
    #expect(form.nextField(after: .name) == .phone)
    #expect(form.nextField(after: .phone) == .email)
    #expect(form.nextField(after: .email) == .message)
    #expect(form.nextField(after: .message) == nil)
}

@Test @MainActor func detailsFormKnowsTheLengthsTheGuideAllows() {
    #expect(DetailsForm.maxLength(for: .name) == 120)
    #expect(DetailsForm.maxLength(for: .phone) == 40)
    #expect(DetailsForm.maxLength(for: .email) == 254)
    #expect(DetailsForm.maxLength(for: .message) == 1000)
}

@Test @MainActor func detailsFormKeepsTypedValuesWithinTheGuideLengths() async {
    let clock = detailsClock()
    let recorder = SaveRecorder()
    let form = makeForm(clock: clock, recorder: recorder)

    form.name = String(repeating: "a", count: 130)
    form.phone = String(repeating: "1", count: 50)
    form.email = "alex@example.com"
    form.message = String(repeating: "m", count: 1010)

    #expect(form.name.count == 120)
    #expect(form.phone.count == 40)
    #expect(form.email.count == 16)
    #expect(form.message.count == 1000)
}

@Test @MainActor func detailsFormReportsWhatIsMissingAndSendsOnlyAfterSend() async throws {
    let clock = detailsClock()
    let recorder = SaveRecorder()
    let ringID = UUID()
    let form = makeForm(clock: clock, ringID: ringID, recorder: recorder)

    #expect(form.phase == .editing)
    #expect(form.shownFields == [.name, .phone, .email, .message])
    #expect(form.missing == [.name, .phone, .message])
    #expect(!form.canSend)
    #expect(form.makeDetails() == nil)

    form.name = "  Alex Reed  "
    #expect(form.missing == [.phone, .message])
    form.phone = " 021 000 0000 "
    form.email = "alex@example.com"
    #expect(form.missing == [.message])
    #expect(!form.canSend)
    form.message = " Here to visit "
    #expect(form.missing.isEmpty)
    #expect(form.canSend)
    let beforeSend = await recorder.calls
    #expect(beforeSend.isEmpty)
    #expect(form.phase == .editing)

    clock.advance(by: 7)
    await form.send()

    let calls = await recorder.calls
    #expect(calls.count == 1)
    let details = try #require(calls.first)
    #expect(details.companyID == testCompanyID)
    #expect(details.ringID == ringID)
    #expect(details.leftAt == clock.now())
    #expect(details.name == "Alex Reed")
    #expect(details.phone == "021 000 0000")
    #expect(details.email == "alex@example.com")
    #expect(details.message == "Here to visit")
    #expect(form.phase == .sent)
}

@Test @MainActor func detailsFormChecksEmailFormatWhenTyped() async {
    let clock = detailsClock()
    let recorder = SaveRecorder()
    let form = makeForm(
        clock: clock,
        ask: questions(phone: .off, email: .optional, message: .off),
        recorder: recorder
    )
    form.name = "Alex Reed"
    form.email = "not-an-email"
    #expect(form.missing == [.email])
    #expect(!form.canSend)
    await form.send()
    let invalidCalls = await recorder.calls
    #expect(invalidCalls.isEmpty)

    form.email = "alex@example.com"
    #expect(form.missing.isEmpty)
    #expect(form.canSend)
}

@Test @MainActor func detailsFormPhasesFollowTheSaveResult() async {
    let clock = detailsClock()
    let recorder = SaveRecorder()

    await recorder.setResults([.waiting])
    let waiting = makeForm(clock: clock, recorder: recorder)
    waiting.name = "Alex Reed"
    waiting.phone = "021 000 0000"
    waiting.message = "Here to visit"
    await waiting.send()
    #expect(waiting.phase == .waiting)

    await recorder.setResults([.failed])
    let failed = makeForm(clock: clock, recorder: recorder)
    failed.name = "Alex Reed"
    failed.phone = "021 000 0000"
    failed.message = "Here to visit"
    await failed.send()
    #expect(failed.phase == .couldNotSave)
    #expect(failed.name == "Alex Reed")
    #expect(failed.phone == "021 000 0000")
    #expect(failed.message == "Here to visit")
    #expect(failed.canSend)

    await recorder.setResults([.sent])
    await failed.send()
    #expect(failed.phase == .sent)
    #expect(!failed.canSend)
}

@Test @MainActor func detailsFormSendsOnlyOnceWhileSaving() async {
    let clock = detailsClock()
    let recorder = SaveRecorder()
    await recorder.setGated(true)
    let form = makeForm(clock: clock, recorder: recorder)
    form.name = "Alex Reed"
    form.phone = "021 000 0000"
    form.message = "Here to visit"

    let first = Task { await form.send() }
    await settle()
    #expect(form.isSaving)
    await form.send()
    let gatedCalls = await recorder.calls
    #expect(gatedCalls.count == 1)

    await recorder.release()
    await first.value
    #expect(form.phase == .sent)
    let finalCalls = await recorder.calls
    #expect(finalCalls.count == 1)
}

@Test @MainActor func detailsFormClearsAfterNinetySecondsWithoutATouch() async {
    let clock = detailsClock()
    let recorder = SaveRecorder()
    let form = makeForm(clock: clock, recorder: recorder)

    form.name = "Alex Reed"
    form.phone = "021 000 0000"
    form.email = "alex@example.com"
    form.message = "Here to visit"
    await settle()
    clock.advance(by: 89)
    await settle()
    #expect(form.name == "Alex Reed")

    clock.advance(by: 1)
    await settle()
    #expect(form.name == "")
    #expect(form.phone == "")
    #expect(form.email == "")
    #expect(form.message == "")
    #expect(form.phase == .editing)
}

@Test @MainActor func detailsFormTouchRestartsTheNinetySeconds() async {
    let clock = detailsClock()
    let recorder = SaveRecorder()
    let form = makeForm(clock: clock, recorder: recorder)

    form.name = "Alex Reed"
    await settle()
    clock.advance(by: 60)
    await settle()
    form.touch()
    await settle()
    clock.advance(by: 60)
    await settle()
    #expect(form.name == "Alex Reed")
    clock.advance(by: 30)
    await settle()
    #expect(form.name == "")
}

@Test @MainActor func detailsFormClearForgetsTypedValuesAndPhase() async {
    let clock = detailsClock()
    let recorder = SaveRecorder()
    await recorder.setResults([.waiting])
    let form = makeForm(clock: clock, recorder: recorder)
    form.name = "Alex Reed"
    form.phone = "021 000 0000"
    form.message = "Here to visit"
    await form.send()
    #expect(form.phase == .waiting)

    form.clear()
    #expect(form.name == "")
    #expect(form.phone == "")
    #expect(form.email == "")
    #expect(form.message == "")
    #expect(form.phase == .editing)
    #expect(!form.holdsAutoReturn)
}

@Test @MainActor func detailsFormHoldsAutoReturnAfterTouchForNinetySeconds() async {
    let clock = detailsClock()
    let recorder = SaveRecorder()
    let form = makeForm(clock: clock, recorder: recorder)

    #expect(!form.holdsAutoReturn)

    form.touch()
    await settle()
    clock.advance(by: 89)
    await settle()
    #expect(form.holdsAutoReturn)
    clock.advance(by: 1)
    await settle()
    #expect(!form.holdsAutoReturn)
}

@Test @MainActor func detailsFormForgettingRingIDKeepsTypedValues() async {
    let clock = detailsClock()
    let recorder = SaveRecorder()
    let firstID = UUID()
    let form = makeForm(clock: clock, ringID: firstID, recorder: recorder)
    form.name = "Alex Reed"
    form.phone = "021 000 0000"
    form.message = "Here to visit"

    let secondID = UUID()
    form.ringID = secondID
    #expect(form.name == "Alex Reed")
    #expect(form.message == "Here to visit")
    await form.send()
    let calls = await recorder.calls
    #expect(calls.first?.ringID == secondID)
}

@Test @MainActor func detailsFormAfterHoursCarriesMessageAndOnlyShownFields() async throws {
    let clock = detailsClock()
    let recorder = SaveRecorder()
    let form = makeForm(
        clock: clock,
        ask: questions(phone: .off, email: .optional, message: .required),
        context: .afterHours,
        ringID: nil,
        recorder: recorder
    )
    form.name = "Alex Reed"
    form.message = " Please call tomorrow. "
    form.email = "alex@example.com"
    await form.send()

    let calls = await recorder.calls
    let details = try #require(calls.first)
    #expect(details.companyID == testCompanyID)
    #expect(details.ringID == nil)
    #expect(details.name == "Alex Reed")
    #expect(details.phone == nil)
    #expect(details.email == "alex@example.com")
    #expect(details.message == "Please call tomorrow.")
}

@Test @MainActor func detailsFormForgetsWhatWasTypedOnceItIsSentOrWaiting() async {
    for result in [DetailsSaveResult.sent, .waiting] {
        let recorder = SaveRecorder()
        await recorder.setResults([result])
        let form = makeForm(clock: detailsClock(), recorder: recorder)
        form.name = "Alex Reed"
        form.phone = "021 000 0000"
        form.email = "alex@example.com"
        form.message = "Here to visit"
        await form.send()
        #expect(form.phase == (result == .sent ? .sent : .waiting))
        #expect(form.name == "")
        #expect(form.phone == "")
        #expect(form.email == "")
        #expect(form.message == "")
        #expect(await recorder.calls.count == 1)
    }
}

@Test @MainActor func detailsFormFocusedWithoutTypingDoesNotHoldTheScreen() async {
    let clock = detailsClock()
    let form = makeForm(clock: clock, recorder: SaveRecorder())
    form.setFocus(.name)
    #expect(form.focusedField == .name)
    // Choosing a field does not touch or hold the form.
    #expect(!form.holdsAutoReturn)
    await settle()
    #expect(!form.holdsAutoReturn)
    clock.advance(by: 90)
    await settle()
    #expect(form.name == "")
    #expect(!form.holdsAutoReturn)
    #expect(form.focusedField == .name)
}

@Test @MainActor func detailsFormCharacterRestartsIdleAndWipesAtTheEnd() async {
    let clock = detailsClock()
    let form = makeForm(clock: clock, recorder: SaveRecorder())
    form.setFocus(.name)
    #expect(form.focusedField == .name)
    form.name = "A"
    #expect(form.holdsAutoReturn)
    await settle()
    clock.advance(by: 60)
    await settle()
    form.name = "Alex"
    await settle()
    clock.advance(by: 89)
    await settle()
    #expect(form.name == "Alex")
    clock.advance(by: 1)
    await settle()
    #expect(form.name.isEmpty)
    #expect(!form.holdsAutoReturn)
}
