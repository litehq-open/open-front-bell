import UIKit
import XCTest

/// What a visitor sees after a ring nobody answered and while closed, and the company phone
/// from set-up to the door.
@MainActor
final class VisitorDesignUITests: XCTestCase {
    private enum Arguments {
        static let open = ["--samples", "--time", "2026-01-04T20:41:00Z"]
        static let closed = ["--samples", "--time", "2026-01-04T06:00:00Z"]
        static let bellFailed = ["--bell", "failed"]
        static let bellDelay = ["--bell-delay", "1"]
        static let details = ["--details"]
        static let phones = ["--company-phones"]
        static let nearBlack = ["--color", "#111111"]
    }

    private enum Words {
        static let first = "Who are you visiting?"
        static let footer = "Ringing a bell needs no details from you."
        static let noAnswer = "No answer yet."
        static let noAnswerWithoutPhone = "Marlow Law may be in a meeting. Please try again."
        static let noAnswerWithPhone = "Marlow Law may be in a meeting. You can also call:"
        static let bellProblem = "We couldn't ring the bell."
        static let bellProblemWithPhone = "Please try again, or call:"
        static let closed = "We're closed right now."
        static let afterHours = "Leave your details for Marlow Law"
        static let phone = "555 0100"
        static let ring = "Ring Marlow Law, Level 1, Suite 2"
        static let ringing = "Ringing Marlow Law."
        static let leaveMessage = "Leave a message for Marlow Law, Level 1, Suite 2"
        static let closedRow = "Marlow Law, Level 1, Suite 2"
    }

    private let orientations: [(suffix: String, orientation: UIDeviceOrientation)] = [
        ("upright", .portrait), ("sideways", .landscapeLeft),
    ]
    private static let ringWait = 45

    // MARK: Helpers

    private func ringMarlow(_ app: XCUIApplication, until title: String) {
        waitForText(app, Words.first)
        press(app.buttons[Words.ring], in: app, leadsTo: .text(Words.ringing, in: app))
        if title == Words.bellProblem {
            moveClock(by: 1, in: app, leadsTo: .text(Words.bellProblem, in: app))
        } else {
            moveClock(by: Self.ringWait, in: app, leadsTo: .text(title, in: app))
        }
    }

    private func element(_ app: XCUIApplication, label: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", label)).firstMatch
    }

    /// Goes through every field with Next and Done, which puts the keyboard away.
    private func putKeyboardAway(_ app: XCUIApplication) {
        requireOnScreenKeyboard(app, "after hours")
        for _ in 0..<3 { app.buttons["keyboardNext"].tap() }
        app.buttons["keyboardDone"].tap()
        waitFor(.noKeyboard(in: app), in: app, "after Done")
        // The keyboard leaving gives the form its full room again; wait until the
        // fields and the button at the bottom have stopped moving.
        XCTAssertTrue(
            standStill([app.textFields["Name, needed"], app.buttons["Send"]]),
            "the after-hours form never settled after the keyboard went away"
        )
    }

    private func openAfterHours(_ app: XCUIApplication) {
        waitForText(app, Words.closed)
        press(app.buttons[Words.leaveMessage], in: app, leadsTo: .text(Words.afterHours, in: app))
    }

    // MARK: Behaviour

    func testRingAgainComesFirst() {
        for extra in [[], Arguments.bellFailed] {
            let app = launch(Arguments.open + (extra.isEmpty ? [] : Arguments.bellDelay + extra))
            ringMarlow(app, until: extra.isEmpty ? Words.noAnswer : Words.bellProblem)
            let again = app.buttons["Ring again"].frame
            let another = app.buttons["Choose another company"].frame
            XCTAssertTrue(
                again.maxX <= another.minX || again.maxY <= another.minY,
                "Ring again should come before Choose another company"
            )
            app.terminate()
        }
    }

    func testCompanyPhoneShowsOnNoAnswerAndBellProblem() {
        let quiet = launch(Arguments.open + Arguments.phones)
        ringMarlow(quiet, until: Words.noAnswer)
        XCTAssertTrue(quiet.staticTexts[Words.noAnswerWithPhone].exists)
        XCTAssertTrue(quiet.staticTexts[Words.phone].exists)
        quiet.terminate()

        let failed = launch(Arguments.open + Arguments.phones + Arguments.bellDelay + Arguments.bellFailed)
        ringMarlow(failed, until: Words.bellProblem)
        XCTAssertTrue(failed.staticTexts[Words.bellProblemWithPhone].exists)
        XCTAssertTrue(failed.staticTexts[Words.phone].exists)
        failed.terminate()

        let details = launch(Arguments.open + Arguments.phones + Arguments.details)
        ringMarlow(details, until: Words.noAnswer)
        XCTAssertTrue(details.staticTexts[Words.phone].exists)
    }

    func testWithoutAPhoneTheWordsSayTryAgain() {
        let app = launch(Arguments.open)
        ringMarlow(app, until: Words.noAnswer)
        XCTAssertTrue(app.staticTexts[Words.noAnswerWithoutPhone].exists)
        XCTAssertFalse(app.staticTexts[Words.phone].exists)
    }

    func testNoDetailsSentenceIsGoneWhenDetailsAreOn() {
        let app = launch(Arguments.open + Arguments.details)
        waitForText(app, Words.first)
        XCTAssertFalse(app.staticTexts[Words.footer].exists)
    }

    func testClosedMarkShowsWithANearBlackOwnerColor() {
        let app = launch(Arguments.closed + Arguments.nearBlack)
        waitForText(app, Words.closed)
        XCTAssertTrue(app.staticTexts["Closed"].exists)
        app.terminate()

        let open = launch(Arguments.open + Arguments.nearBlack)
        waitForText(open, Words.first)
        XCTAssertFalse(open.staticTexts["Closed"].exists)
    }

    func testClosedCardsSayLeaveAMessageOnlyWithDetails() {
        let connected = launch(Arguments.closed + Arguments.details)
        waitForText(connected, Words.closed)
        XCTAssertTrue(connected.buttons[Words.leaveMessage].exists)
        connected.terminate()

        let own = launch(Arguments.closed)
        waitForText(own, Words.closed)
        XCTAssertFalse(own.buttons[Words.leaveMessage].exists)
        XCTAssertFalse(own.buttons[Words.closedRow].exists)
        XCTAssertTrue(element(own, label: Words.closedRow).exists)
    }

    func testAfterHoursOnItsSideIsAllInOneView() {
        let app = launch(Arguments.closed + Arguments.details, orientation: .landscapeLeft)
        openAfterHours(app)
        putKeyboardAway(app)

        let name = app.textFields["Name, needed"]
        let phone = app.textFields["Phone"]
        let email = app.textFields["Email"]
        let message = element(app, label: "Message")
        let send = app.buttons["Send"]
        let window = app.windows.firstMatch.frame
        for (label, item) in [
            ("title", app.staticTexts[Words.afterHours]), ("Back", app.buttons["Back"]),
            ("Name", name), ("Phone", phone), ("Email", email), ("Message", message),
            ("Send", send), ("Privacy", app.buttons["Privacy"]),
        ] {
            XCTAssertTrue(item.exists, "\(label) is missing")
            XCTAssertTrue(window.contains(item.frame), "\(label) is not in the one view")
        }
        XCTAssertEqual(name.frame.minY, phone.frame.minY, accuracy: 1, "Name and Phone should be beside each other")
        XCTAssertLessThan(name.frame.maxX, phone.frame.minX)
        XCTAssertGreaterThan(email.frame.minY, name.frame.maxY)
        XCTAssertGreaterThan(message.frame.minY, email.frame.maxY)
        XCTAssertGreaterThan(send.frame.minY, message.frame.maxY)
    }

    func testAfterHoursUprightKeepsOneFieldPerRow() {
        let app = launch(Arguments.closed + Arguments.details)
        openAfterHours(app)
        let name = app.textFields["Name, needed"]
        let phone = app.textFields["Phone"]
        waitFor(.shows(name, "the name field"), in: app)
        XCTAssertGreaterThan(phone.frame.minY, name.frame.maxY)
    }

    // MARK: Screenshots

    func testScreenshotNoAnswerPhone() {
        for (suffix, orientation) in orientations {
            let app = launch(Arguments.open + Arguments.phones, orientation: orientation)
            ringMarlow(app, until: Words.noAnswer)
            attachScreenshot(app, named: "no-answer-phone-\(suffix)")
            app.terminate()
        }
    }

    func testScreenshotBellProblemPhone() {
        for (suffix, orientation) in orientations {
            let app = launch(
                Arguments.open + Arguments.phones + Arguments.bellDelay + Arguments.bellFailed,
                orientation: orientation
            )
            ringMarlow(app, until: Words.bellProblem)
            attachScreenshot(app, named: "bell-problem-phone-\(suffix)")
            app.terminate()
        }
    }

    func testScreenshotNoAnswerDetailsPhone() {
        for (suffix, orientation) in orientations {
            let app = launch(
                Arguments.open + Arguments.phones + Arguments.details,
                orientation: orientation
            )
            ringMarlow(app, until: Words.noAnswer)
            requireOnScreenKeyboard(app, "no-answer-details-phone-\(suffix)")
            attachScreenshot(app, named: "no-answer-details-phone-\(suffix)")
            app.terminate()
        }
    }

    func testScreenshotNearBlackOwnerColor() {
        for (suffix, orientation) in orientations {
            let open = launch(Arguments.open + Arguments.nearBlack, orientation: orientation)
            waitForText(open, Words.first)
            attachScreenshot(open, named: "first-dark-\(suffix)")
            open.terminate()
            let closed = launch(Arguments.closed + Arguments.nearBlack, orientation: orientation)
            waitForText(closed, Words.closed)
            attachScreenshot(closed, named: "closed-dark-\(suffix)")
            closed.terminate()
        }
    }

    func testScreenshotClosedWithDetails() {
        for (suffix, orientation) in orientations {
            let app = launch(Arguments.closed + Arguments.details, orientation: orientation)
            waitForText(app, Words.closed)
            attachScreenshot(app, named: "closed-details-\(suffix)")
            app.terminate()
        }
    }

    func testScreenshotAfterHoursWithoutKeyboard() {
        for (suffix, orientation) in orientations {
            let app = launch(Arguments.closed + Arguments.details, orientation: orientation)
            openAfterHours(app)
            putKeyboardAway(app)
            attachScreenshot(app, named: "details-after-hours-no-keyboard-\(suffix)")
            app.terminate()
        }
    }
}
