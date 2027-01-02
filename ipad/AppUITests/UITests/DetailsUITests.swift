import XCTest
import UIKit

@MainActor
final class DetailsUITests: XCTestCase {
    private enum Arguments {
        static let detailsOpen = ["--samples", "--details", "--time", "2026-01-04T20:41:00Z"]
        static let detailsClosed = ["--samples", "--details", "--time", "2026-01-04T06:00:00Z"]
        static let detailsBellFailed = [
            "--samples", "--details", "--bell", "failed", "--time", "2026-01-04T20:41:00Z",
        ]
        static let detailsSenderDown = [
            "--samples", "--details-sender", "down", "--time", "2026-01-04T20:41:00Z",
        ]
        static let detailsSenderSlow = [
            "--samples", "--details-sender", "slow", "--time", "2026-01-04T20:41:00Z",
        ]
        static let detailsQueueFull = [
            "--samples", "--details-queue", "full", "--time", "2026-01-04T20:41:00Z",
        ]
        static let connectedNoDetails = [
            "--samples", "--answer", "waiting", "--time", "2026-01-04T20:41:00Z",
        ]
    }

    private enum Words {
        static let firstTitle = "Who are you visiting?"
        static let ringingTitle = "Ringing Marlow Law."
        static let ringingMessage = "Please wait here. Someone will open the door."
        static let ringingHeading = "Tell them who's here."
        static let ringingWords = "If you'd like to, while you wait. The bell is already ringing."
        static let otherHeading = "Leave your details."
        static let otherWords = "So Marlow Law can get back to you."
        static let noAnswer = "No answer yet."
        static let bellProblem = "We couldn't ring the bell."
        static let closed = "We're closed right now."
        static let sent = "Thanks, your details are sent."
        static let waiting = "Thanks. We'll send your details as soon as the connection is back."
        static let couldNotSave = "We couldn't save your details. Please tell someone when the door opens."
        static let send = "Send"
        static let privacy = "Privacy"
        static let close = "Close"
        static let back = "Back"
        static let ringAgain = "Ring again"
        static let chooseAnother = "Choose another company"
        static let cancel = "Cancel"
        static let afterHoursTitle = "Leave your details for Marlow Law"
        static let detailsFooter = "Ringing a bell needs no details from you."
    }

    private enum Cards {
        static let ringMarlow = "Ring Marlow Law, Level 1, Suite 2"
        static let closedMarlow = "Marlow Law, Level 1, Suite 2"
        static let leaveMarlow = "Leave a message for Marlow Law, Level 1, Suite 2"
    }

    private enum Fields {
        static let name = "Name, needed"
        static let phone = "Phone"
        static let email = "Email"
        static let message = "Message"
        static let plainName = "Name"
    }

    /// Seconds the held clock moves for the ring wait to end.
    private static let ringWait = 45

    /// The one made-up visitor used by the samples and tests.
    private enum Sample {
        static let name = "Alex Reed"
    }

    private var photoOrientations: [(suffix: String, orientation: UIDeviceOrientation, landscape: Bool)] {
        [
            ("upright", .portrait, false),
            ("sideways", .landscapeLeft, true),
        ]
    }

    // MARK: Helpers

    private func ringMarlow(_ app: XCUIApplication, leadsTo title: String = Words.ringingTitle, _ label: String) {
        waitForText(app, Words.firstTitle, label)
        press(app.buttons[Cards.ringMarlow], in: app, leadsTo: .text(title, in: app), label)
    }

    private func openRingingForm(_ app: XCUIApplication, suffix: String) {
        ringMarlow(app, suffix)
        waitForText(app, Words.ringingHeading, suffix)
        XCTAssertFalse(app.keyboards.firstMatch.exists, "\(suffix): keyboard opened while the bell is ringing")
    }

    private func openAfterHours(_ app: XCUIApplication, _ label: String) {
        waitForText(app, Words.closed, label)
        press(app.buttons[Cards.leaveMarlow], in: app, leadsTo: .text(Words.afterHoursTitle, in: app), label)
    }

    private func enterName(_ app: XCUIApplication, _ label: String) {
        enter(Sample.name, into: app.textFields[Fields.name], in: app, scrolling: true, label)
    }

    private func fillNameAndSend(_ app: XCUIApplication, leadsTo status: String, suffix: String) {
        enterName(app, suffix)
        press(app.buttons[Words.send], in: app, scrolling: true, leadsTo: .text(status, in: app), suffix)
    }

    private func key(_ app: XCUIApplication, _ label: String) -> XCUIElement {
        app.keys.matching(NSPredicate(format: "label ==[c] %@", label)).firstMatch
    }

    private func element(_ app: XCUIApplication, label: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", label)).firstMatch
    }

    private func assertAboveKeyboard(
        _ element: XCUIElement,
        keyboard: CGRect,
        window: CGRect,
        label: String
    ) {
        XCTAssertTrue(element.exists, "\(label) is missing")
        let frame = element.frame
        XCTAssertGreaterThanOrEqual(frame.minY, window.minY - 1, "\(label) is above the window")
        XCTAssertLessThanOrEqual(frame.maxY, keyboard.minY + 1, "\(label) is not above the keyboard")
        XCTAssertLessThanOrEqual(frame.maxX, window.maxX + 1, "\(label) is off the right")
        XCTAssertGreaterThanOrEqual(frame.minX, window.minX - 1, "\(label) is off the left")
        XCTAssertFalse(frame.intersects(keyboard), "\(label) is under the keyboard")
    }

    private func captureAfterSend(
        _ base: String,
        arguments: [String],
        status: String
    ) {
        for (suffix, orientation, _) in photoOrientations {
            let app = launch(arguments, orientation: orientation)
            openRingingForm(app, suffix: "\(base)-\(suffix)")
            fillNameAndSend(app, leadsTo: status, suffix: "\(base)-\(suffix)")
            waitFor(.noKeyboard(in: app), in: app, "\(base)-\(suffix)")
            XCTAssertFalse(
                app.textFields[Fields.name].exists,
                "\(base)-\(suffix): form fields should be gone after Send"
            )
            if status != Words.sent {
                XCTAssertFalse(
                    app.staticTexts[Words.sent].waitForExistence(timeout: Limit.absence),
                    "\(base)-\(suffix): said sent when the details were not kept"
                )
            }
            XCTAssertTrue(
                app.staticTexts[Words.ringingTitle].exists,
                "\(base)-\(suffix): bell words should stay after Send"
            )
            XCTAssertTrue(
                app.staticTexts[Words.ringingMessage].exists,
                "\(base)-\(suffix): bell message should stay after Send"
            )
            attachScreenshot(app, named: "\(base)-\(suffix)")
            app.terminate()
        }
    }

    // MARK: Behaviour

    /// The samples ask for a message as optional, which is not off. A message
    /// that is off or required follows the same rule and is covered in the unit
    /// tests, because the sample launch arguments have no switch for ask.
    func testDetailsFormShowsMessageWhenAskedInRingingNoAnswerAndAfterHours() {
        let app = launch(Arguments.detailsOpen)
        openRingingForm(app, suffix: "labels")
        XCTAssertFalse(app.staticTexts[Words.detailsFooter].exists, "the no-details sentence should be hidden when details are on")
        XCTAssertTrue(app.staticTexts[Words.ringingWords].exists)
        XCTAssertFalse(app.buttons[Words.privacy].exists)

        let name = app.textFields[Fields.name]
        let phone = app.textFields[Fields.phone]
        let email = app.textFields[Fields.email]
        waitFor(.shows(name, "the name field"), in: app)
        XCTAssertTrue(phone.exists, "missing phone field")
        XCTAssertTrue(email.exists, "missing email field")
        XCTAssertFalse(app.textFields["Phone, needed"].exists)
        XCTAssertFalse(app.textFields["Email, needed"].exists)
        let message = element(app, label: Fields.message)
        waitFor(.shows(message, "the message field that settings ask for"), in: app)
        XCTAssertFalse(
            app.staticTexts[Fields.plainName].exists,
            "visible labels should not be read a second time by VoiceOver"
        )

        XCTAssertGreaterThanOrEqual(name.frame.height, 63.5)
        XCTAssertGreaterThanOrEqual(phone.frame.height, 63.5)
        XCTAssertGreaterThanOrEqual(email.frame.height, 63.5)
        XCTAssertGreaterThanOrEqual(message.frame.height, 63.5)
        XCTAssertGreaterThanOrEqual(message.frame.minY, email.frame.maxY, "message should be last")

        let send = app.buttons[Words.send]
        let cancel = app.buttons[Words.cancel]
        XCTAssertTrue(send.exists)
        XCTAssertTrue(cancel.exists)
        XCTAssertGreaterThanOrEqual(send.frame.height, 63.5)
        XCTAssertGreaterThanOrEqual(cancel.frame.height, 63.5)
        XCTAssertFalse(send.isEnabled, "Send should wait for the needed name")

        enterName(app, "name")
        enter("Here to visit", into: message, in: app, scrolling: true, "message")
        XCTAssertTrue(standsStill(message), "the form should stand still after typing")
        XCTAssertTrue(message.isHittable, "message field should remain reachable above the keyboard")
        XCTAssertTrue(cancel.isHittable, "Cancel should remain reachable with the keyboard up")
        assertAboveKeyboard(
            message,
            keyboard: app.keyboards.firstMatch.frame,
            window: app.windows.firstMatch.frame,
            label: "ringing message field"
        )
        assertAboveKeyboard(
            cancel,
            keyboard: app.keyboards.firstMatch.frame,
            window: app.windows.firstMatch.frame,
            label: "Cancel"
        )
        press(send, in: app, scrolling: true, leadsTo: .text(Words.sent, in: app), "typed message should send")
        app.terminate()

        // No answer keeps the ringing form, so the message field is still last.
        let noAnswerApp = launch(Arguments.detailsOpen)
        ringMarlow(noAnswerApp, "no answer message")
        moveClock(by: Self.ringWait, in: noAnswerApp, leadsTo: .text(Words.noAnswer, in: noAnswerApp))
        waitForText(noAnswerApp, Words.otherHeading)
        let noAnswerMessage = element(noAnswerApp, label: Fields.message)
        waitFor(.shows(noAnswerMessage, "the message field on No answer"), in: noAnswerApp, "no answer")
        XCTAssertGreaterThanOrEqual(
            noAnswerMessage.frame.minY,
            noAnswerApp.textFields[Fields.email].frame.maxY,
            "message should be last on No answer"
        )
        XCTAssertTrue(noAnswerApp.buttons[Words.ringAgain].exists)
        XCTAssertTrue(noAnswerApp.buttons[Words.chooseAnother].exists)
        noAnswerApp.terminate()

        // After hours shows the same message field last.
        let afterHoursApp = launch(Arguments.detailsClosed)
        openAfterHours(afterHoursApp, "after hours message")
        let afterHoursMessage = element(afterHoursApp, label: Fields.message)
        waitFor(.shows(afterHoursMessage, "the message field after hours"), in: afterHoursApp, "after hours")
        reach(afterHoursMessage, in: afterHoursApp, "after hours message")
        XCTAssertGreaterThanOrEqual(
            afterHoursMessage.frame.minY,
            afterHoursApp.textFields[Fields.email].frame.maxY,
            "message should be last after hours"
        )
        afterHoursApp.terminate()
    }

    func testFieldsUseRightKeyboards() {
        let app = launch(Arguments.detailsOpen)
        openRingingForm(app, suffix: "keyboards")

        let name = app.textFields[Fields.name]
        press(name, in: app, scrolling: true, leadsTo: .typing(in: name, app))
        waitFor(.shows(key(app, "a"), "the letter keyboard"), in: app)

        let phone = app.textFields[Fields.phone]
        press(phone, in: app, scrolling: true, leadsTo: .typing(in: phone, app))
        waitFor(.shows(key(app, "1"), "the phone keyboard"), in: app)
        XCTAssertFalse(key(app, "a").exists, "phone keyboard should not show letters")

        let email = app.textFields[Fields.email]
        press(email, in: app, scrolling: true, leadsTo: .typing(in: email, app))
        waitFor(.shows(key(app, "@"), "the email keyboard"), in: app)
    }

    func testTypedDetailsStayThroughNoAnswerAndRingAgainThenClear() {
        let app = launch(Arguments.detailsOpen)
        openRingingForm(app, suffix: "stay")
        let name = app.textFields[Fields.name]
        let message = element(app, label: Fields.message)
        enterName(app, "stay")
        enter("Here to visit", into: message, in: app, scrolling: true, "stay message")

        moveClock(by: Self.ringWait, in: app, leadsTo: .text(Words.noAnswer, in: app))
        waitForText(app, Words.otherHeading)
        XCTAssertTrue(app.staticTexts[Words.otherWords].exists)
        waitFor(.value(of: name, is: Sample.name), in: app, "No answer should keep the name")
        waitFor(.value(of: message, is: "Here to visit"), in: app, "No answer should keep the message")

        press(app.buttons[Words.ringAgain], in: app, leadsTo: .text(Words.ringingTitle, in: app))
        waitFor(.value(of: name, is: Sample.name), in: app, "Ring again should keep the name")
        waitFor(.value(of: message, is: "Here to visit"), in: app, "Ring again should keep the message")

        moveClock(by: Self.ringWait, in: app, leadsTo: .text(Words.noAnswer, in: app))
        press(app.buttons[Words.chooseAnother], in: app, leadsTo: .text(Words.firstTitle, in: app))
        XCTAssertFalse(name.exists)
        XCTAssertFalse(message.exists)

        openRingingForm(app, suffix: "stay again")
        waitFor(.shows(name, "the name field"), in: app)
        waitFor(.shows(message, "the message field"), in: app, "stay again")
        XCTAssertNotEqual(name.value as? String, Sample.name, "Choose another should clear unsent details")
        XCTAssertNotEqual(message.value as? String, "Here to visit", "Choose another should clear the unsent message")
    }

    func testCancelClearsUnsentDetails() {
        let app = launch(Arguments.detailsOpen)
        openRingingForm(app, suffix: "cancel")
        let name = app.textFields[Fields.name]
        enterName(app, "cancel")
        press(app.buttons[Words.cancel], in: app, leadsTo: .text(Words.firstTitle, in: app))
        XCTAssertFalse(name.exists)

        openRingingForm(app, suffix: "after cancel")
        waitFor(.shows(name, "the name field"), in: app)
        XCTAssertNotEqual(name.value as? String, Sample.name, "Cancel should clear unsent details")
    }

    func testBellProblemShowsTheDetailsForm() {
        let app = launch(Arguments.detailsBellFailed)
        ringMarlow(app, leadsTo: Words.bellProblem, "bell problem")
        waitForText(app, Words.otherHeading)
        XCTAssertTrue(app.staticTexts[Words.otherWords].exists)
        waitFor(.typing(in: app.textFields[Fields.name], app), in: app, "bell-problem details should open the keyboard")
        XCTAssertTrue(app.buttons[Words.ringAgain].exists)
        XCTAssertTrue(app.buttons[Words.chooseAnother].exists)
        XCTAssertGreaterThanOrEqual(app.buttons[Words.ringAgain].frame.height, 63.5)
        XCTAssertGreaterThanOrEqual(app.buttons[Words.chooseAnother].frame.height, 63.5)
        XCTAssertTrue(app.buttons[Words.send].exists)
    }

    func testSlowConnectionStillReportsSent() {
        let app = launch(Arguments.detailsSenderSlow)
        openRingingForm(app, suffix: "slow")
        fillNameAndSend(app, leadsTo: Words.sent, suffix: "slow")
        waitFor(.noKeyboard(in: app), in: app, "slow")
        XCTAssertTrue(app.staticTexts[Words.ringingTitle].exists)
        XCTAssertFalse(app.textFields[Fields.name].exists)
    }

    func testClosedCardsDoNothingWhenConnectedWithoutDetails() {
        let closedApp = launch(
            ["--samples", "--answer", "waiting", "--time", "2026-01-04T06:00:00Z"]
        )
        waitForText(closedApp, Words.closed)
        XCTAssertFalse(closedApp.buttons[Cards.closedMarlow].exists)
        XCTAssertFalse(closedApp.buttons[Cards.leaveMarlow].exists)
        let card = element(closedApp, label: Cards.closedMarlow)
        XCTAssertTrue(standsStill(card))
        card.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertFalse(closedApp.staticTexts[Words.afterHoursTitle].waitForExistence(timeout: Limit.absence))
        XCTAssertTrue(closedApp.staticTexts[Words.closed].exists)
    }

    func testAfterHoursDetailsOpenPrivacyBackAndClear() {
        let app = launch(Arguments.detailsClosed)
        waitForText(app, Words.closed)
        XCTAssertTrue(app.buttons[Cards.leaveMarlow].isEnabled, "connected details cards should open after hours")
        openAfterHours(app, "after hours")
        XCTAssertTrue(app.buttons[Words.back].exists)

        let name = app.textFields[Fields.name]
        let phone = app.textFields[Fields.phone]
        let email = app.textFields[Fields.email]
        waitFor(.shows(name, "the name field"), in: app)
        XCTAssertTrue(phone.exists)
        XCTAssertTrue(email.exists)
        XCTAssertGreaterThanOrEqual(name.frame.height, 63.5)
        XCTAssertGreaterThanOrEqual(phone.frame.height, 63.5)
        XCTAssertGreaterThanOrEqual(email.frame.height, 63.5)

        let message = element(app, label: Fields.message)
        waitFor(.shows(message, "the message field"), in: app, "after hours")
        reach(message, in: app, "message")
        XCTAssertGreaterThanOrEqual(message.frame.height, 63.5)

        let privacy = app.buttons[Words.privacy]
        reach(privacy, in: app, "privacy")
        XCTAssertGreaterThanOrEqual(privacy.frame.height, 63.5)
        press(privacy, in: app, scrolling: true, leadsTo: .text(Words.privacy, in: app))
        let privacyWords = app.staticTexts.containing(
            NSPredicate(format: "label CONTAINS[c] %@", "Your details go only to the company")
        ).firstMatch
        waitFor(.shows(privacyWords, "the privacy text"), in: app)
        press(app.buttons[Words.close], in: app, leadsTo: .gone(privacyWords, "the privacy text"))

        enterName(app, "after privacy")
        press(app.buttons[Words.back], in: app, leadsTo: .text(Words.closed, in: app))
        XCTAssertFalse(app.staticTexts[Words.afterHoursTitle].exists)

        openAfterHours(app, "after Back")
        waitFor(.shows(name, "the name field"), in: app)
        XCTAssertNotEqual(name.value as? String, Sample.name, "Back should clear unsent details")
    }

    func testAfterHoursCanSend() {
        let app = launch(Arguments.detailsClosed)
        openAfterHours(app, "after-hours-send")
        let name = app.textFields[Fields.name]
        waitFor(.typing(in: name, app), in: app, "after-hours details should open the keyboard")
        fillNameAndSend(app, leadsTo: Words.sent, suffix: "after-hours-send")
        waitFor(.noKeyboard(in: app), in: app)
        XCTAssertFalse(name.exists)
        press(app.buttons[Words.back], in: app, leadsTo: .text(Words.closed, in: app))
    }

    func testAfterHoursNextAndDoneFollowShownFieldOrder() {
        let app = launch(Arguments.detailsClosed)
        openAfterHours(app, "field order")

        let next = app.buttons["keyboardNext"]
        let name = app.textFields[Fields.name]
        let phone = app.textFields[Fields.phone]
        let email = app.textFields[Fields.email]
        let message = element(app, label: Fields.message)
        typeAtCursor("Alex Reed", into: name, in: app, "name")
        press(next, in: app, leadsTo: .typing(in: phone, app), "Next after name")
        typeAtCursor("0210000000", into: phone, in: app, "phone")
        press(next, in: app, leadsTo: .typing(in: email, app), "Next after phone")
        typeAtCursor("alex@example.com", into: email, in: app, "email")
        press(next, in: app, leadsTo: .typing(in: message, app), "Next after email")
        typeAtCursor("Here to visit", into: message, in: app, "message")

        waitFor(.value(of: name, is: "Alex Reed"), in: app, "name at the end")
        waitFor(.value(of: phone, is: "0210000000"), in: app, "phone at the end")
        waitFor(.value(of: email, is: "alex@example.com"), in: app, "email at the end")
        press(app.buttons["keyboardDone"], in: app, leadsTo: .noKeyboard(in: app))
    }

    func testPhoneFieldNextBarStandsAboveFullKeyboard() {
        for (suffix, orientation, landscape) in photoOrientations {
            let app = launch(Arguments.detailsClosed, orientation: orientation)
            openAfterHours(app, "phone keyboard \(suffix)")
            let keyboard = app.keyboards.firstMatch
            let next = app.buttons["keyboardNext"]
            let phone = app.textFields[Fields.phone]
            press(next, in: app, leadsTo: .typing(in: phone, app), "Next after name \(suffix)")
            typeAtCursor("0210000000", into: phone, in: app, "phone keyboard \(suffix)")
            waitFor(.keyboard(in: app), in: app, "phone keyboard \(suffix)")
            XCTAssertTrue(standsStill(next), "phone keyboard \(suffix): Next bar did not settle")

            let windowFrame = app.windows.firstMatch.frame
            let keyboardFrame = keyboard.frame
            let nextFrame = next.frame
            XCTAssertEqual(windowFrame.width > windowFrame.height, landscape, "phone keyboard \(suffix): orientation")
            // On iPad (A16) the full keyboard is 279 pt of a 1180 pt window (about 24%), so 25% is
            // too high; the floating number pad is caught by the width check below and Next's place.
            XCTAssertGreaterThan(
                keyboardFrame.height,
                windowFrame.height * 0.2,
                "phone keyboard \(suffix): expected a full keyboard, not a floating number pad"
            )
            XCTAssertGreaterThan(
                keyboardFrame.width,
                windowFrame.width * 0.8,
                "phone keyboard \(suffix): keyboard should span most of the window"
            )
            XCTAssertLessThanOrEqual(
                nextFrame.maxY,
                keyboardFrame.minY + 1,
                "phone keyboard \(suffix): Next bar is below the keyboard"
            )
            XCTAssertLessThanOrEqual(
                keyboardFrame.minY - nextFrame.maxY,
                72,
                "phone keyboard \(suffix): Next bar is in the bottom-right corner, not above the keyboard"
            )
            XCTAssertGreaterThanOrEqual(nextFrame.minX, windowFrame.minX, "phone keyboard \(suffix): Next is offscreen")
            XCTAssertLessThanOrEqual(nextFrame.maxX, windowFrame.maxX, "phone keyboard \(suffix): Next is offscreen")
            app.terminate()
        }
    }

    func testRingingMessageKeyboardKeepsLabelSendAndCancelReachable() {
        for (suffix, orientation, landscape) in photoOrientations {
            let label = "ringing-message-keyboard-\(suffix)"
            let app = launch(Arguments.detailsOpen, orientation: orientation)
            openRingingForm(app, suffix: label)
            let message = element(app, label: Fields.message)
            waitFor(.shows(message, "the message field"), in: app, label)
            enter("Here to visit", into: message, in: app, scrolling: true, label)
            waitFor(.keyboard(in: app), in: app, label)
            XCTAssertTrue(standsStill(message), "\(label): the form did not stand still")

            let window = app.windows.firstMatch.frame
            let keyboard = app.keyboards.firstMatch.frame
            XCTAssertEqual(window.width > window.height, landscape, "\(label): keyboard flipped the layout")
            XCTAssertEqual(message.label, Fields.message, "\(label): message field label is missing")
            XCTAssertEqual(message.value as? String, "Here to visit", "\(label): message field")
            XCTAssertTrue(message.isHittable, "\(label): message field should stay reachable above the keyboard")
            assertAboveKeyboard(message, keyboard: keyboard, window: window, label: "\(label): message field")
            // The label is hidden from VoiceOver on purpose; the field top edge measures its visible row.
            XCTAssertGreaterThanOrEqual(
                message.frame.minY,
                window.minY + 32,
                "\(label): the visible Message label row above the field is inside the window"
            )
            let done = app.buttons["keyboardDone"]
            XCTAssertTrue(done.exists, "\(label): the Done bar should stay above the keyboard")
            assertAboveKeyboard(done, keyboard: keyboard, window: window, label: "\(label): Done bar")

            let title = app.staticTexts[Words.ringingTitle]
            XCTAssertTrue(title.exists, "\(label): Ringing should stay visible")
            assertAboveKeyboard(title, keyboard: keyboard, window: window, label: "\(label): ringing title")
            let cancel = app.buttons[Words.cancel]
            XCTAssertTrue(cancel.exists, "\(label): Cancel should stay visible")
            XCTAssertTrue(cancel.isHittable, "\(label): Cancel should stay reachable with the keyboard up")
            assertAboveKeyboard(cancel, keyboard: keyboard, window: window, label: "\(label): Cancel")

            let send = app.buttons[Words.send]
            reach(send, in: app, "\(label): Send with the keyboard open")
            XCTAssertTrue(send.isHittable, "\(label): Send should stay reachable with the keyboard up")
            assertAboveKeyboard(
                send,
                keyboard: app.keyboards.firstMatch.frame,
                window: app.windows.firstMatch.frame,
                label: "\(label): Send"
            )
            XCTAssertTrue(cancel.exists && cancel.isHittable, "\(label): Cancel should stay visible after scrolling to Send")
            assertAboveKeyboard(
                title,
                keyboard: app.keyboards.firstMatch.frame,
                window: app.windows.firstMatch.frame,
                label: "\(label): ringing title after scrolling to Send"
            )
            app.terminate()
        }
    }

    // MARK: Screenshots

    func testScreenshotPhoneFieldInUse() {
        for (suffix, orientation, landscape) in photoOrientations {
            let app = launch(Arguments.detailsClosed, orientation: orientation)
            openAfterHours(app, "phone-field-\(suffix)")
            let keyboard = app.keyboards.firstMatch
            let next = app.buttons["keyboardNext"]
            let phone = app.textFields[Fields.phone]
            press(next, in: app, leadsTo: .typing(in: phone, app), "Next after name \(suffix)")
            typeAtCursor("0210000000", into: phone, in: app, "phone-field-\(suffix)")
            waitFor(.keyboard(in: app), in: app, "phone-field-\(suffix)")
            XCTAssertTrue(standsStill(next), "phone-field-\(suffix): Next bar did not settle")
            XCTAssertEqual(
                app.windows.firstMatch.frame.width > app.windows.firstMatch.frame.height,
                landscape,
                "phone-field-\(suffix): orientation"
            )
            XCTAssertGreaterThan(
                keyboard.frame.height,
                app.windows.firstMatch.frame.height * 0.2,
                "phone-field-\(suffix): expected the full keyboard"
            )
            XCTAssertLessThanOrEqual(
                next.frame.maxY,
                keyboard.frame.minY + 1,
                "phone-field-\(suffix): Next bar should be above the keyboard"
            )
            attachScreenshot(app, named: "phone-field-\(suffix)")
            app.terminate()
        }
    }

    func testScreenshotRingingDetails() {
        for (suffix, orientation, landscape) in photoOrientations {
            let app = launch(Arguments.detailsOpen, orientation: orientation)
            openRingingForm(app, suffix: "ringing-details-\(suffix)")
            XCTAssertTrue(app.staticTexts[Words.ringingWords].exists)
            XCTAssertTrue(app.textFields[Fields.name].exists)
            XCTAssertTrue(app.textFields[Fields.phone].exists)
            XCTAssertTrue(app.textFields[Fields.email].exists)
            XCTAssertTrue(app.buttons[Words.send].exists)
            XCTAssertTrue(app.buttons[Words.cancel].exists)
            let title = app.staticTexts[Words.ringingTitle]
            let heading = app.staticTexts[Words.ringingHeading]
            if landscape {
                XCTAssertLessThanOrEqual(title.frame.maxX, heading.frame.minX + 1)
            } else {
                XCTAssertLessThanOrEqual(title.frame.maxY, heading.frame.minY + 1)
            }
            attachScreenshot(app, named: "ringing-details-\(suffix)")
            app.terminate()
        }
    }

    func testScreenshotDetailsKeyboard() {
        for (suffix, orientation, landscape) in photoOrientations {
            let app = launch(Arguments.detailsOpen, orientation: orientation)
            openRingingForm(app, suffix: "details-keyboard-\(suffix)")
            let title = app.staticTexts[Words.ringingTitle]
            let message = app.staticTexts[Words.ringingMessage]
            let heading = app.staticTexts[Words.ringingHeading]
            let field = app.textFields[Fields.name]
            waitFor(.shows(field, "the name field"), in: app)
            if landscape {
                XCTAssertLessThanOrEqual(title.frame.maxX, heading.frame.minX + 1)
            } else {
                XCTAssertLessThanOrEqual(title.frame.maxY, heading.frame.minY + 1)
            }

            enterName(app, "details-keyboard-\(suffix)")
            let keyboardElement = app.keyboards.firstMatch
            XCTAssertTrue(standsStill(field), "details-keyboard-\(suffix): the form did not stand still")

            let window = app.windows.firstMatch.frame
            let keyboard = keyboardElement.frame
            let send = app.buttons[Words.send]
            XCTAssertEqual(
                window.width > window.height,
                landscape,
                "details-keyboard-\(suffix): keyboard flipped the layout"
            )
            if landscape {
                XCTAssertLessThanOrEqual(
                    title.frame.maxX,
                    field.frame.minX + 1,
                    "details-keyboard-\(suffix): form should stay right of the bell"
                )
            } else {
                XCTAssertLessThanOrEqual(
                    title.frame.maxY,
                    field.frame.minY + 1,
                    "details-keyboard-\(suffix): form should stay below the bell"
                )
            }
            assertAboveKeyboard(
                title,
                keyboard: keyboard,
                window: window,
                label: "details-keyboard-\(suffix): ringing title"
            )
            assertAboveKeyboard(
                message,
                keyboard: keyboard,
                window: window,
                label: "details-keyboard-\(suffix): ringing message"
            )
            assertAboveKeyboard(
                field,
                keyboard: keyboard,
                window: window,
                label: "details-keyboard-\(suffix): name field"
            )
            // The label is hidden from VoiceOver on purpose; the field top edge measures its visible row.
            XCTAssertGreaterThanOrEqual(
                field.frame.minY,
                window.minY + 32,
                "details-keyboard-\(suffix): the visible name label row above the field is inside the window"
            )
            XCTAssertEqual(field.label, Fields.name, "details-keyboard-\(suffix): name field label is missing")
            XCTAssertEqual(field.value as? String, Sample.name, "details-keyboard-\(suffix): name field")

            attachScreenshot(app, named: "details-keyboard-field-\(suffix)")
            reach(send, in: app, "details-keyboard-\(suffix): Send with the keyboard open")
            assertAboveKeyboard(
                send,
                keyboard: keyboardElement.frame,
                window: app.windows.firstMatch.frame,
                label: "details-keyboard-\(suffix): Send"
            )
            attachScreenshot(app, named: "details-keyboard-send-\(suffix)")
            app.terminate()
        }
    }

    func testScreenshotRingingMessageUpright() {
        screenshotRingingMessage(orientation: .portrait, suffix: "upright", landscape: false)
    }

    func testScreenshotRingingMessageSideways() {
        screenshotRingingMessage(orientation: .landscapeLeft, suffix: "sideways", landscape: true)
    }

    /// The picture the CTO asked for: the ringing form with the message typed and the
    /// real keyboard open, upright and on its side.
    func testScreenshotRingingMessageKeyboardPicture() {
        for (suffix, orientation, landscape) in photoOrientations {
            let label = "ringing-message-keyboard-picture-\(suffix)"
            let app = launch(Arguments.detailsOpen, orientation: orientation)
            openRingingForm(app, suffix: label)
            let message = element(app, label: Fields.message)
            waitFor(.shows(message, "the message field"), in: app, label)
            enter("Here to visit", into: message, in: app, scrolling: true, label)
            waitFor(.keyboard(in: app), in: app, label)
            requireOnScreenKeyboard(app, label)
            XCTAssertTrue(standsStill(message), "\(label): the form did not stand still")

            let window = app.windows.firstMatch.frame
            let keyboard = app.keyboards.firstMatch.frame
            XCTAssertEqual(window.width > window.height, landscape, "\(label): orientation")
            XCTAssertEqual(message.label, Fields.message, "\(label): message field label is missing")
            XCTAssertEqual(message.value as? String, "Here to visit", "\(label): message field")
            XCTAssertTrue(message.isHittable, "\(label): message field should stay reachable above the keyboard")
            assertAboveKeyboard(message, keyboard: keyboard, window: window, label: "\(label): message field")
            XCTAssertGreaterThanOrEqual(
                message.frame.minY,
                window.minY + 32,
                "\(label): the visible Message label row above the field is inside the window"
            )
            let done = app.buttons["keyboardDone"]
            XCTAssertTrue(done.exists, "\(label): the Done bar should stay above the keyboard")
            assertAboveKeyboard(done, keyboard: keyboard, window: window, label: "\(label): Done bar")
            let title = app.staticTexts[Words.ringingTitle]
            XCTAssertTrue(title.exists, "\(label): Ringing should stay visible")
            assertAboveKeyboard(title, keyboard: keyboard, window: window, label: "\(label): ringing title")
            let cancel = app.buttons[Words.cancel]
            XCTAssertTrue(cancel.exists, "\(label): Cancel should stay visible")
            XCTAssertTrue(cancel.isHittable, "\(label): Cancel should stay reachable with the keyboard up")
            assertAboveKeyboard(cancel, keyboard: keyboard, window: window, label: "\(label): Cancel")
            attachScreenshot(app, named: label)
            app.terminate()
        }
    }

    private func screenshotRingingMessage(
        orientation: UIDeviceOrientation,
        suffix: String,
        landscape: Bool
    ) {
        let label = "ringing-message-\(suffix)"
        let app = launch(Arguments.detailsOpen, orientation: orientation)
        openRingingForm(app, suffix: label)
        let message = element(app, label: Fields.message)
        waitFor(.shows(message, "the message field"), in: app, label)
        enter("Here to visit", into: message, in: app, scrolling: true, label)
        waitFor(.keyboard(in: app), in: app, label)
        requireOnScreenKeyboard(app, label)
        XCTAssertTrue(standsStill(message), "\(label): the form did not stand still")

        let window = app.windows.firstMatch.frame
        let keyboard = app.keyboards.firstMatch.frame
        XCTAssertEqual(window.width > window.height, landscape, "\(label): orientation")
        XCTAssertEqual(message.label, Fields.message, "\(label): message field label is missing")
        XCTAssertEqual(message.value as? String, "Here to visit", "\(label): message field")
        assertAboveKeyboard(message, keyboard: keyboard, window: window, label: "\(label): message field")
        XCTAssertGreaterThanOrEqual(
            message.frame.minY,
            window.minY + 32,
            "\(label): the visible Message label row above the field is inside the window"
        )
        let title = app.staticTexts[Words.ringingTitle]
        XCTAssertTrue(title.exists, "\(label): Ringing should stay visible")
        assertAboveKeyboard(title, keyboard: keyboard, window: window, label: "\(label): ringing title")
        let cancel = app.buttons[Words.cancel]
        XCTAssertTrue(cancel.exists, "\(label): Cancel should stay visible")
        assertAboveKeyboard(cancel, keyboard: keyboard, window: window, label: "\(label): Cancel")
        attachScreenshot(app, named: label)

        let send = app.buttons[Words.send]
        reach(send, in: app, "\(label): Send with the keyboard open")
        assertAboveKeyboard(
            send,
            keyboard: app.keyboards.firstMatch.frame,
            window: app.windows.firstMatch.frame,
            label: "\(label): Send"
        )
        app.terminate()
    }

    func testScreenshotDetailsSent() {
        captureAfterSend("details-sent", arguments: Arguments.detailsOpen, status: Words.sent)
    }

    func testScreenshotDetailsWaiting() {
        captureAfterSend("details-waiting", arguments: Arguments.detailsSenderDown, status: Words.waiting)
    }

    func testScreenshotDetailsCouldNotSave() {
        captureAfterSend(
            "details-could-not-save",
            arguments: Arguments.detailsQueueFull,
            status: Words.couldNotSave
        )
    }

    func testScreenshotNoAnswerDetails() {
        for (suffix, orientation, _) in photoOrientations {
            let app = launch(Arguments.detailsOpen, orientation: orientation)
            ringMarlow(app, suffix)
            moveClock(by: Self.ringWait, in: app, leadsTo: .text(Words.noAnswer, in: app))
            waitForText(app, Words.otherHeading)
            XCTAssertTrue(app.staticTexts[Words.otherWords].exists)
            XCTAssertTrue(app.textFields[Fields.name].exists)
            waitFor(.keyboard(in: app), in: app, "no-answer details should open the keyboard")
            XCTAssertTrue(app.buttons[Words.ringAgain].exists)
            XCTAssertTrue(app.buttons[Words.chooseAnother].exists)
            attachScreenshot(app, named: "no-answer-details-\(suffix)")
            app.terminate()
        }
    }

    func testScreenshotDetailsAfterHours() {
        for (suffix, orientation, landscape) in photoOrientations {
            let app = launch(Arguments.detailsClosed, orientation: orientation)
            openAfterHours(app, suffix)
            XCTAssertTrue(app.textFields[Fields.name].exists)
            waitFor(.typing(in: app.textFields[Fields.name], app), in: app, "after-hours details should open the keyboard")
            requireOnScreenKeyboard(app, "after-hours details \(suffix)")
            let title = app.staticTexts[Words.afterHoursTitle]
            let field = app.textFields[Fields.name]
            XCTAssertEqual(app.windows.firstMatch.frame.width > app.windows.firstMatch.frame.height, landscape)
            if landscape {
                XCTAssertEqual(field.frame.minY, app.textFields[Fields.phone].frame.minY, accuracy: 1, "sideways after-hours Name and Phone should sit beside each other")
                XCTAssertLessThan(title.frame.maxY, field.frame.minY, "sideways after-hours fields should sit below their title")
            } else {
                XCTAssertLessThan(title.frame.maxY, field.frame.minY, "upright after-hours fields should sit below their title")
            }
            XCTAssertTrue(app.buttons[Words.privacy].exists)
            XCTAssertTrue(app.buttons[Words.back].exists)
            attachScreenshot(app, named: "details-after-hours-\(suffix)")
            app.terminate()
        }
    }

    func testScreenshotRingingWithoutDetails() {
        for (suffix, orientation, _) in photoOrientations {
            let app = launch(Arguments.connectedNoDetails, orientation: orientation)
            ringMarlow(app, suffix)
            XCTAssertTrue(app.staticTexts[Words.ringingMessage].exists)
            XCTAssertFalse(app.staticTexts[Words.ringingHeading].exists)
            XCTAssertFalse(app.staticTexts[Words.otherHeading].exists)
            XCTAssertFalse(app.textFields[Fields.name].exists)
            XCTAssertTrue(app.buttons[Words.cancel].exists)
            XCTAssertEqual(app.buttons.count, 1)
            attachScreenshot(app, named: "ringing-no-details-\(suffix)")
            app.terminate()
        }
    }
}
