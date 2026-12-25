import XCTest
import UIKit

@MainActor
final class VisitorScreensUITests: XCTestCase {
    private enum Arguments {
        static let open = ["--samples", "--time", "2026-01-04T20:41:00Z"]
        static let closed = ["--samples", "--time", "2026-01-04T06:00:00Z"]
        static let shortWait = ["--wait", "2"]
        static let coming = ["--answer", "coming"]
        static let bellFailed = ["--bell", "failed"]
        static let accessibility = [
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
        ]
    }

    private enum Words {
        static let firstTitle = "Who are you visiting?"
        static let firstExplanation = "Tap the company. We ring the bell in their office and someone comes to open the door."
        static let notice = "Please sign in at reception."
        static let ringingMarlow = "Ringing Marlow Law."
        static let ringingMessage = "Please wait here. Someone will open the door."
        static let coming = "Someone is on the way."
        static let comingMessage = "Marlow Law saw your bell. Please wait by the door."
        static let noAnswer = "No answer yet."
        static let noAnswerMessage = "Marlow Law may be in a meeting."
        static let bellProblem = "We couldn't ring the bell."
        static let bellProblemMessage = "Please call or try again."
        static let closed = "We're closed right now."
        static let nextOpen = "Open again Monday at 8:00am."
        static let setup = "Let's set up your front door"
    }

    private enum Cards {
        static let bridge = "Ring Bridge Physio, Level 2, Suite 6"
        static let harbour = "Ring Harbour Legal, Level 2, Suite 5"
        static let kauri = "Ring Kauri Accounting, Level 1, Suite 4"
        static let marlow = "Ring Marlow Law, Level 1, Suite 2"
        static let mason = "Ring Mason & Lee, Level 3, Suite 7"
        static let northlight = "Ring Northlight Studio, Level 3, Suite 8"
        static let all = [bridge, harbour, kauri, marlow, mason, northlight]
    }

    // MARK: Helpers

    private func launch(_ arguments: [String], orientation: UIDeviceOrientation = .portrait) -> XCUIApplication {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = orientation
        let app = XCUIApplication()
        app.launchArguments = arguments
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
        waitForWindow(app, landscape: orientation.isLandscape)
        return app
    }

    private func waitForWindow(_ app: XCUIApplication, landscape: Bool, timeout: TimeInterval = 5) {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            let frame = app.windows.firstMatch.frame
            if frame.width > 0, (frame.width > frame.height) == landscape { return }
            XCUIDevice.shared.orientation = landscape ? .landscapeLeft : .portrait
            Thread.sleep(forTimeInterval: 0.1)
        }
    }

    private func waitForText(_ app: XCUIApplication, _ text: String, timeout: TimeInterval = 5) -> Bool {
        app.staticTexts[text].waitForExistence(timeout: timeout)
    }

    private func attachScreenshot(_ app: XCUIApplication, named name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func waitForColumns(_ app: XCUIApplication, count: Int, timeout: TimeInterval = 5) -> Int {
        let deadline = Date().addingTimeInterval(timeout)
        var columns = 0
        while Date() < deadline {
            let frames = Cards.all.compactMap { label -> CGRect? in
                let button = app.buttons[label]
                return button.exists ? button.frame : nil
            }
            if frames.count == Cards.all.count {
                columns = Set(frames.map { Int($0.minX.rounded()) }).count
                if columns == count { return columns }
            }
            Thread.sleep(forTimeInterval: 0.1)
        }
        return columns
    }

    private func capture(
        _ base: String,
        arguments: [String],
        title: String,
        card: String? = nil,
        tap: String? = nil,
        titleAfterTap: String? = nil,
        timeout: TimeInterval = 5
    ) {
        for (suffix, orientation) in [("upright", UIDeviceOrientation.portrait), ("sideways", UIDeviceOrientation.landscapeLeft)] {
            let app = launch(arguments, orientation: orientation)
            XCTAssertTrue(waitForText(app, title, timeout: timeout), "\(base)-\(suffix): missing \(title)")
            if let card {
                XCTAssertTrue(app.buttons[card].waitForExistence(timeout: timeout), "\(base)-\(suffix): missing card")
            }
            if let tap {
                app.buttons[tap].tap()
                if let titleAfterTap {
                    XCTAssertTrue(waitForText(app, titleAfterTap, timeout: timeout), "\(base)-\(suffix): missing \(titleAfterTap)")
                }
            }
            attachScreenshot(app, named: "\(base)-\(suffix)")
            app.terminate()
        }
    }

    // MARK: Behaviour

    func testFirstScreenShowsCompaniesInNameOrderAndRings() {
        let app = launch(Arguments.open)
        XCTAssertTrue(waitForText(app, Words.firstTitle))
        XCTAssertTrue(app.staticTexts["Harbour House"].exists)
        XCTAssertTrue(app.staticTexts["9:41am"].exists)
        XCTAssertTrue(app.staticTexts[Words.notice].exists)
        XCTAssertTrue(app.staticTexts[Words.firstExplanation].exists)
        XCTAssertEqual(app.textFields.count, 0)
        XCTAssertEqual(app.buttons.count, 6)

        var frames: [CGRect] = []
        for label in Cards.all {
            let button = app.buttons[label]
            XCTAssertTrue(button.exists, label)
            frames.append(button.frame)
        }
        for index in 1..<frames.count {
            let previous = frames[index - 1]
            let current = frames[index]
            let sameRow = abs(current.minY - previous.minY) <= 2
            XCTAssertTrue(current.minY > previous.minY + 2 || (sameRow && current.minX > previous.minX),
                          "\(Cards.all[index]) is not after \(Cards.all[index - 1])")
        }

        let title = app.staticTexts[Words.firstTitle]
        let notice = app.staticTexts[Words.notice]
        XCTAssertGreaterThan(notice.frame.minY, title.frame.maxY - 1)

        app.buttons[Cards.marlow].tap()
        XCTAssertTrue(waitForText(app, Words.ringingMarlow, timeout: 3))
        XCTAssertTrue(app.staticTexts[Words.ringingMessage].exists)
        let cancel = app.buttons["Cancel"]
        XCTAssertTrue(cancel.exists)
        XCTAssertGreaterThanOrEqual(cancel.frame.height, 63.5)
        cancel.tap()
        XCTAssertTrue(waitForText(app, Words.firstTitle, timeout: 3))
        XCTAssertFalse(app.staticTexts[Words.ringingMarlow].exists)
    }

    func testNotAnsweredShowsNoAnswerAndRingAgainWorks() {
        let app = launch(Arguments.open + Arguments.shortWait)
        XCTAssertTrue(waitForText(app, Words.firstTitle))
        app.buttons[Cards.marlow].tap()
        XCTAssertTrue(waitForText(app, Words.ringingMarlow, timeout: 3))
        XCTAssertTrue(waitForText(app, Words.noAnswer, timeout: 3))
        XCTAssertTrue(app.staticTexts[Words.noAnswerMessage].exists)
        XCTAssertFalse(app.staticTexts[Words.coming].exists)
        XCTAssertFalse(app.buttons["Leave your details"].exists)
        XCTAssertFalse(app.staticTexts["Leave your details"].exists)
        let again = app.buttons["Ring again"]
        let another = app.buttons["Choose another company"]
        XCTAssertTrue(again.exists)
        XCTAssertTrue(another.exists)
        XCTAssertGreaterThanOrEqual(again.frame.height, 63.5)
        XCTAssertGreaterThanOrEqual(another.frame.height, 63.5)
        again.tap()
        XCTAssertTrue(waitForText(app, Words.ringingMarlow, timeout: 3))
        XCTAssertTrue(waitForText(app, Words.noAnswer, timeout: 3))
        app.buttons["Choose another company"].tap()
        XCTAssertTrue(waitForText(app, Words.firstTitle, timeout: 3))
    }

    func testAnsweredShowsComingAndReturnsToFirst() {
        let app = launch(Arguments.open + Arguments.coming + ["--wait", "1"])
        XCTAssertTrue(waitForText(app, Words.firstTitle))
        app.buttons[Cards.marlow].tap()
        XCTAssertTrue(waitForText(app, Words.coming, timeout: 3))
        XCTAssertTrue(app.staticTexts[Words.comingMessage].exists)
        XCTAssertFalse(app.buttons["Cancel"].exists)
        XCTAssertFalse(app.staticTexts[Words.ringingMarlow].exists)
        XCTAssertTrue(waitForText(app, Words.firstTitle, timeout: 3))
    }

    func testBellFailureShowsBellProblem() {
        let app = launch(Arguments.open + Arguments.bellFailed + Arguments.shortWait)
        XCTAssertTrue(waitForText(app, Words.firstTitle))
        app.buttons[Cards.marlow].tap()
        XCTAssertTrue(waitForText(app, Words.bellProblem, timeout: 3))
        XCTAssertTrue(app.staticTexts[Words.bellProblemMessage].exists)
        XCTAssertFalse(app.staticTexts[Words.coming].exists)
        XCTAssertFalse(app.staticTexts[Words.ringingMarlow].exists)
        XCTAssertEqual(app.buttons.count, 0)
    }

    func testClosedShowsNextOpeningAndCardsDoNothing() {
        let app = launch(Arguments.closed)
        XCTAssertTrue(waitForText(app, Words.closed))
        XCTAssertTrue(app.staticTexts[Words.nextOpen].exists)
        XCTAssertTrue(app.staticTexts["Harbour House"].exists)
        XCTAssertTrue(app.staticTexts["7:00pm"].exists)
        let marlow = app.buttons[Cards.marlow]
        XCTAssertTrue(marlow.exists)
        XCTAssertFalse(marlow.isEnabled)
        marlow.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        Thread.sleep(forTimeInterval: 0.5)
        XCTAssertTrue(app.staticTexts[Words.closed].exists)
        XCTAssertFalse(app.staticTexts[Words.ringingMarlow].exists)
        XCTAssertFalse(app.staticTexts[Words.firstTitle].exists)
    }

    func testSetupStartWithoutSamplesHasNoButtons() {
        let app = launch([])
        XCTAssertTrue(waitForText(app, Words.setup))
        XCTAssertEqual(app.buttons.count, 0)
        XCTAssertFalse(app.staticTexts[Words.firstTitle].exists)
        XCTAssertFalse(app.staticTexts["Harbour House"].exists)
    }

    func testTargetsAreAtLeast64Points() {
        let app = launch(Arguments.open + Arguments.shortWait)
        XCTAssertTrue(waitForText(app, Words.firstTitle))
        for label in Cards.all {
            let button = app.buttons[label]
            XCTAssertTrue(button.waitForExistence(timeout: 2), label)
            XCTAssertGreaterThanOrEqual(button.frame.height, 63.5, label)
        }
        app.buttons[Cards.marlow].tap()
        XCTAssertTrue(waitForText(app, Words.ringingMarlow, timeout: 3))
        let cancel = app.buttons["Cancel"]
        XCTAssertTrue(cancel.exists)
        XCTAssertGreaterThanOrEqual(cancel.frame.height, 63.5)
        XCTAssertTrue(waitForText(app, Words.noAnswer, timeout: 3))
        let again = app.buttons["Ring again"]
        let another = app.buttons["Choose another company"]
        XCTAssertTrue(again.waitForExistence(timeout: 2))
        XCTAssertTrue(another.exists)
        XCTAssertGreaterThanOrEqual(again.frame.height, 63.5)
        XCTAssertGreaterThanOrEqual(another.frame.height, 63.5)
    }

    func testCardsUseTwoColumnsUprightAndThreeOnItsSide() {
        let app = launch(Arguments.open)
        XCTAssertTrue(waitForText(app, Words.firstTitle))
        XCTAssertEqual(waitForColumns(app, count: 2), 2)
        XCUIDevice.shared.orientation = .landscapeLeft
        waitForWindow(app, landscape: true)
        XCTAssertEqual(waitForColumns(app, count: 3), 3)
    }

    func testAccessibilityTextSizeUsesOneColumn() {
        let app = launch(Arguments.open + Arguments.accessibility)
        XCTAssertTrue(waitForText(app, Words.firstTitle))
        let first = app.buttons[Cards.bridge]
        var swipes = 0
        while !first.exists && swipes < 6 {
            app.swipeUp()
            swipes += 1
        }
        XCTAssertTrue(first.exists)
        let window = app.windows.firstMatch.frame
        XCTAssertGreaterThan(first.frame.width, window.width * 0.7)
        XCTAssertGreaterThanOrEqual(first.frame.height, 63.5)
    }

    // MARK: Screenshots

    func testScreenshotFirst() {
        capture("first", arguments: Arguments.open, title: Words.firstTitle, card: Cards.marlow)
    }

    func testScreenshotRinging() {
        capture(
            "ringing",
            arguments: Arguments.open + Arguments.shortWait,
            title: Words.firstTitle,
            card: Cards.marlow,
            tap: Cards.marlow,
            titleAfterTap: Words.ringingMarlow,
            timeout: 3
        )
    }

    func testScreenshotComing() {
        capture(
            "coming",
            arguments: Arguments.open + Arguments.coming + Arguments.shortWait,
            title: Words.firstTitle,
            card: Cards.marlow,
            tap: Cards.marlow,
            titleAfterTap: Words.coming,
            timeout: 3
        )
    }

    func testScreenshotNoAnswer() {
        capture(
            "no-answer",
            arguments: Arguments.open + Arguments.shortWait,
            title: Words.firstTitle,
            card: Cards.marlow,
            tap: Cards.marlow,
            titleAfterTap: Words.noAnswer,
            timeout: 5
        )
    }

    func testScreenshotBellProblem() {
        capture(
            "bell-problem",
            arguments: Arguments.open + Arguments.bellFailed + Arguments.shortWait,
            title: Words.firstTitle,
            card: Cards.marlow,
            tap: Cards.marlow,
            titleAfterTap: Words.bellProblem,
            timeout: 3
        )
    }

    func testScreenshotClosed() {
        capture("closed", arguments: Arguments.closed, title: Words.closed, card: Cards.marlow)
    }

    func testScreenshotSetupStart() {
        capture("setup-start", arguments: [], title: Words.setup)
    }

    func testScreenshotFirstAccessibility() {
        let app = launch(Arguments.open + Arguments.accessibility)
        XCTAssertTrue(waitForText(app, Words.firstTitle))
        attachScreenshot(app, named: "first-accessibility-upright")
    }
}
