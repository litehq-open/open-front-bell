import XCTest
import UIKit

@MainActor
final class DetailsUITests: XCTestCase {
    private enum Arguments {
        static let detailsOpen = ["--samples", "--details", "--time", "2026-01-04T20:41:00Z", "--wait", "60"]
        static let detailsClosed = ["--samples", "--details", "--time", "2026-01-04T06:00:00Z"]
        static let detailsShortWait = ["--samples", "--details", "--time", "2026-01-04T20:41:00Z", "--wait", "6"]
        static let detailsBellFailed = [
            "--samples", "--details", "--bell", "failed", "--time", "2026-01-04T20:41:00Z", "--wait", "2",
        ]
        static let detailsSenderDown = [
            "--samples", "--details-sender", "down", "--time", "2026-01-04T20:41:00Z", "--wait", "60",
        ]
        static let detailsSenderSlow = [
            "--samples", "--details-sender", "slow", "--time", "2026-01-04T20:41:00Z", "--wait", "60",
        ]
        static let detailsQueueFull = [
            "--samples", "--details-queue", "full", "--time", "2026-01-04T20:41:00Z", "--wait", "60",
        ]
        static let connectedNoDetails = [
            "--samples", "--answer", "waiting", "--time", "2026-01-04T20:41:00Z", "--wait", "60",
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
    }

    private enum Cards {
        static let ringMarlow = "Ring Marlow Law, Level 1, Suite 2"
        static let closedMarlow = "Marlow Law, Level 1, Suite 2"
    }

    private enum Fields {
        static let name = "Name, needed"
        static let phone = "Phone"
        static let email = "Email"
        static let message = "Message"
        static let plainName = "Name"
    }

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

    private func launch(_ arguments: [String], orientation: UIDeviceOrientation = .portrait) -> XCUIApplication {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = orientation
        let app = XCUIApplication()
        app.launchArguments = arguments + ["--no-animations"]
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

    private func waitForValue(_ element: XCUIElement, _ expected: String, timeout: TimeInterval = 3) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if (element.value as? String) == expected { return true }
            Thread.sleep(forTimeInterval: 0.1)
        }
        return (element.value as? String) == expected
    }

    private func normalizedScreenshot() -> UIImage {
        let raw = XCUIScreen.main.screenshot().image
        guard raw.imageOrientation != .up, let cgImage = raw.cgImage else {
            return raw
        }
        let rotates: Bool
        switch raw.imageOrientation {
        case .left, .right, .leftMirrored, .rightMirrored:
            rotates = true
        default:
            rotates = false
        }
        let width = rotates ? cgImage.height : cgImage.width
        let height = rotates ? cgImage.width : cgImage.height
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format)
        return renderer.image { _ in
            raw.draw(in: CGRect(x: 0, y: 0, width: width, height: height))
        }
    }

    private func topRowIsAllBlack(_ image: UIImage) -> Bool {
        guard let cgImage = image.cgImage else { return false }
        let width = cgImage.width
        guard width > 0, cgImage.height > 0 else { return false }
        guard let row = cgImage.cropping(to: CGRect(x: 0, y: 0, width: width, height: 1)) else {
            return false
        }
        let bytesPerPixel = 4
        var pixels = [UInt8](repeating: 0, count: width * bytesPerPixel)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress,
                width: width,
                height: 1,
                bitsPerComponent: 8,
                bytesPerRow: width * bytesPerPixel,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.draw(row, in: CGRect(x: 0, y: 0, width: width, height: 1))
            return true
        }
        guard drawn else { return false }
        for index in stride(from: 0, to: pixels.count, by: bytesPerPixel) {
            if pixels[index] > 4 || pixels[index + 1] > 4 || pixels[index + 2] > 4 {
                return false
            }
        }
        return true
    }

    private func attachScreenshot(_ app: XCUIApplication, named name: String) {
        let image = normalizedScreenshot()
        if name.hasSuffix("-sideways") {
            XCTAssertGreaterThan(
                image.size.width,
                image.size.height,
                "\(name): sideways picture is not wider than high"
            )
            XCTAssertFalse(
                topRowIsAllBlack(image),
                "\(name): top row of pixels is all black"
            )
        }
        let attachment = XCTAttachment(image: image)
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func scrollForm(_ app: XCUIApplication, up: Bool) {
        let keyboard = app.keyboards.firstMatch.exists
        let dx: CGFloat = 0.75
        let startY: CGFloat
        let endY: CGFloat
        if up {
            startY = keyboard ? 0.40 : 0.78
            endY = keyboard ? 0.14 : 0.30
        } else {
            startY = keyboard ? 0.40 : 0.30
            endY = keyboard ? 0.14 : 0.75
        }
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: dx, dy: startY))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: dx, dy: endY))
        start.press(forDuration: 0.05, thenDragTo: end)
    }

    @discardableResult
    private func scrollFormUntilHittable(
        _ app: XCUIApplication,
        _ element: XCUIElement,
        up: Bool = true,
        attempts: Int = 10
    ) -> Bool {
        for _ in 0..<attempts {
            if element.exists, element.isHittable { return true }
            scrollForm(app, up: up)
        }
        return element.exists && element.isHittable
    }

    private func openRingingForm(_ app: XCUIApplication, suffix: String) {
        XCTAssertTrue(waitForText(app, Words.firstTitle), "\(suffix): missing first title")
        let card = app.buttons[Cards.ringMarlow]
        XCTAssertTrue(card.waitForExistence(timeout: 3), "\(suffix): missing Marlow card")
        card.tap()
        XCTAssertTrue(waitForText(app, Words.ringingTitle, timeout: 3), "\(suffix): missing ringing title")
        XCTAssertTrue(waitForText(app, Words.ringingHeading, timeout: 3), "\(suffix): missing details heading")
        XCTAssertFalse(app.keyboards.firstMatch.exists, "\(suffix): keyboard opened while the bell is ringing")
    }

    private func fillNameAndSend(_ app: XCUIApplication, suffix: String) {
        let name = app.textFields[Fields.name]
        XCTAssertTrue(name.waitForExistence(timeout: 3), "\(suffix): missing name field")
        XCTAssertTrue(scrollFormUntilHittable(app, name, up: false), "\(suffix): name field is not reachable")
        name.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 3), "\(suffix): keyboard did not open")
        app.typeText(Sample.name)
        let send = app.buttons[Words.send]
        XCTAssertTrue(send.waitForExistence(timeout: 3), "\(suffix): missing Send button")
        XCTAssertTrue(scrollFormUntilHittable(app, send), "\(suffix): Send button is not reachable")
        send.tap()
    }

    private func waitForKeyboardToHide(_ app: XCUIApplication, timeout: TimeInterval = 3) {
        let deadline = Date().addingTimeInterval(timeout)
        while app.keyboards.firstMatch.exists, Date() < deadline {
            Thread.sleep(forTimeInterval: 0.1)
        }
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
        status: String,
        timeout: TimeInterval = 8
    ) {
        for (suffix, orientation, _) in photoOrientations {
            let app = launch(arguments, orientation: orientation)
            openRingingForm(app, suffix: "\(base)-\(suffix)")
            fillNameAndSend(app, suffix: "\(base)-\(suffix)")
            XCTAssertTrue(
                waitForText(app, status, timeout: timeout),
                "\(base)-\(suffix): missing \(status)"
            )
            waitForKeyboardToHide(app)
            XCTAssertFalse(
                app.textFields[Fields.name].exists,
                "\(base)-\(suffix): form fields should be gone after Send"
            )
            if status != Words.sent {
                XCTAssertFalse(
                    waitForText(app, Words.sent, timeout: 0.5),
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

    func testDetailsFormShowsMessageLastWhileRingingAndSendsIt() {
        let app = launch(Arguments.detailsOpen)
        openRingingForm(app, suffix: "labels")
        XCTAssertTrue(app.staticTexts[Words.ringingWords].exists)
        XCTAssertFalse(app.buttons[Words.privacy].exists)

        let name = app.textFields[Fields.name]
        let phone = app.textFields[Fields.phone]
        let email = app.textFields[Fields.email]
        XCTAssertTrue(name.waitForExistence(timeout: 3), "missing name field")
        XCTAssertTrue(phone.exists, "missing phone field")
        XCTAssertTrue(email.exists, "missing email field")
        XCTAssertFalse(app.textFields["Phone, needed"].exists)
        XCTAssertFalse(app.textFields["Email, needed"].exists)
        let message = element(app, label: Fields.message)
        XCTAssertTrue(message.waitForExistence(timeout: 3), "settings ask for a message while ringing")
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

        XCTAssertTrue(scrollFormUntilHittable(app, name, up: false))
        name.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 3))
        app.typeText(Sample.name)
        XCTAssertTrue(scrollFormUntilHittable(app, message))
        message.tap()
        XCTAssertTrue(app.keyboards.firstMatch.exists)
        app.typeText("Here to visit")
        XCTAssertTrue(waitForValue(message, "Here to visit"), "message field held \(message.value as? String ?? "nothing")")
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
        XCTAssertTrue(scrollFormUntilHittable(app, send))
        send.tap()
        XCTAssertTrue(waitForText(app, Words.sent, timeout: 5), "typed message should send")
    }

    func testFieldsUseRightKeyboards() {
        let app = launch(Arguments.detailsOpen)
        openRingingForm(app, suffix: "keyboards")

        let name = app.textFields[Fields.name]
        XCTAssertTrue(name.waitForExistence(timeout: 3))
        name.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 3))
        XCTAssertTrue(
            key(app, "a").waitForExistence(timeout: 2),
            "name should use the letter keyboard"
        )

        let phone = app.textFields[Fields.phone]
        XCTAssertTrue(scrollFormUntilHittable(app, phone))
        phone.tap()
        XCTAssertTrue(
            key(app, "1").waitForExistence(timeout: 2),
            "phone should use the phone keyboard"
        )
        XCTAssertFalse(key(app, "a").exists, "phone keyboard should not show letters")

        let email = app.textFields[Fields.email]
        XCTAssertTrue(scrollFormUntilHittable(app, email))
        email.tap()
        XCTAssertTrue(
            key(app, "@").waitForExistence(timeout: 2),
            "email should use the email keyboard"
        )
    }

    func testTypedDetailsStayThroughNoAnswerAndRingAgainThenClear() {
        let app = launch(Arguments.detailsShortWait)
        openRingingForm(app, suffix: "stay")
        let name = app.textFields[Fields.name]
        XCTAssertTrue(name.waitForExistence(timeout: 3))
        name.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 3))
        app.typeText(Sample.name)
        XCTAssertTrue(waitForValue(name, Sample.name), "name field held \(name.value as? String ?? "nothing")")

        XCTAssertTrue(waitForText(app, Words.noAnswer, timeout: 8))
        XCTAssertTrue(waitForText(app, Words.otherHeading, timeout: 3))
        XCTAssertTrue(app.staticTexts[Words.otherWords].exists)
        XCTAssertEqual(app.textFields[Fields.name].value as? String, Sample.name)

        let again = app.buttons[Words.ringAgain]
        XCTAssertTrue(again.waitForExistence(timeout: 3))
        XCTAssertTrue(again.isHittable, "Ring again should stay reachable")
        again.tap()
        XCTAssertTrue(waitForText(app, Words.ringingTitle, timeout: 3))
        XCTAssertEqual(app.textFields[Fields.name].value as? String, Sample.name)

        XCTAssertTrue(waitForText(app, Words.noAnswer, timeout: 8))
        app.buttons[Words.chooseAnother].tap()
        XCTAssertTrue(waitForText(app, Words.firstTitle, timeout: 3))
        XCTAssertFalse(app.textFields[Fields.name].exists)

        app.buttons[Cards.ringMarlow].tap()
        XCTAssertTrue(waitForText(app, Words.ringingHeading, timeout: 3))
        let fresh = app.textFields[Fields.name]
        XCTAssertTrue(fresh.waitForExistence(timeout: 3))
        XCTAssertNotEqual(fresh.value as? String, Sample.name, "Choose another should clear unsent details")
    }

    func testCancelClearsUnsentDetails() {
        let app = launch(Arguments.detailsOpen)
        openRingingForm(app, suffix: "cancel")
        let name = app.textFields[Fields.name]
        XCTAssertTrue(name.waitForExistence(timeout: 3))
        name.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 3))
        app.typeText(Sample.name)
        app.buttons[Words.cancel].tap()
        XCTAssertTrue(waitForText(app, Words.firstTitle, timeout: 3))
        XCTAssertFalse(app.textFields[Fields.name].exists)

        app.buttons[Cards.ringMarlow].tap()
        XCTAssertTrue(waitForText(app, Words.ringingHeading, timeout: 3))
        let fresh = app.textFields[Fields.name]
        XCTAssertTrue(fresh.waitForExistence(timeout: 3))
        XCTAssertNotEqual(fresh.value as? String, Sample.name, "Cancel should clear unsent details")
    }

    func testBellProblemShowsTheDetailsForm() {
        let app = launch(Arguments.detailsBellFailed)
        XCTAssertTrue(waitForText(app, Words.firstTitle))
        app.buttons[Cards.ringMarlow].tap()
        XCTAssertTrue(waitForText(app, Words.bellProblem, timeout: 5))
        XCTAssertTrue(waitForText(app, Words.otherHeading, timeout: 3))
        XCTAssertTrue(app.staticTexts[Words.otherWords].exists)
        XCTAssertTrue(app.textFields[Fields.name].waitForExistence(timeout: 3))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 3), "bell-problem details should open the keyboard")
        XCTAssertTrue(app.buttons[Words.ringAgain].exists)
        XCTAssertTrue(app.buttons[Words.chooseAnother].exists)
        XCTAssertGreaterThanOrEqual(app.buttons[Words.ringAgain].frame.height, 63.5)
        XCTAssertGreaterThanOrEqual(app.buttons[Words.chooseAnother].frame.height, 63.5)
        XCTAssertTrue(app.buttons[Words.send].exists)
    }

    func testSlowConnectionStillReportsSent() {
        let app = launch(Arguments.detailsSenderSlow)
        openRingingForm(app, suffix: "slow")
        fillNameAndSend(app, suffix: "slow")
        XCTAssertTrue(waitForText(app, Words.sent, timeout: 8))
        waitForKeyboardToHide(app)
        XCTAssertTrue(app.staticTexts[Words.ringingTitle].exists)
        XCTAssertFalse(app.textFields[Fields.name].exists)
    }

    func testClosedCardsDoNothingWhenConnectedWithoutDetails() {
        let closedApp = launch(
            ["--samples", "--answer", "waiting", "--time", "2026-01-04T06:00:00Z", "--wait", "60"]
        )
        XCTAssertTrue(waitForText(closedApp, Words.closed))
        let card = closedApp.buttons[Cards.closedMarlow]
        XCTAssertTrue(card.exists)
        XCTAssertFalse(card.isEnabled)
        card.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        Thread.sleep(forTimeInterval: 0.5)
        XCTAssertTrue(closedApp.staticTexts[Words.closed].exists)
        XCTAssertFalse(closedApp.staticTexts[Words.afterHoursTitle].exists)
    }

    func testAfterHoursDetailsOpenPrivacyBackAndClear() {
        let app = launch(Arguments.detailsClosed)
        XCTAssertTrue(waitForText(app, Words.closed))
        let card = app.buttons[Cards.closedMarlow]
        XCTAssertTrue(card.exists)
        XCTAssertTrue(card.isEnabled, "connected details cards should open after hours")
        card.tap()
        XCTAssertTrue(waitForText(app, Words.afterHoursTitle, timeout: 3))
        XCTAssertTrue(app.buttons[Words.back].exists)

        let name = app.textFields[Fields.name]
        let phone = app.textFields[Fields.phone]
        let email = app.textFields[Fields.email]
        XCTAssertTrue(name.waitForExistence(timeout: 3))
        XCTAssertTrue(phone.exists)
        XCTAssertTrue(email.exists)
        XCTAssertGreaterThanOrEqual(name.frame.height, 63.5)
        XCTAssertGreaterThanOrEqual(phone.frame.height, 63.5)
        XCTAssertGreaterThanOrEqual(email.frame.height, 63.5)

        let message = element(app, label: Fields.message)
        XCTAssertTrue(message.waitForExistence(timeout: 3), "after hours should show the message field")
        XCTAssertTrue(scrollFormUntilHittable(app, message))
        XCTAssertGreaterThanOrEqual(message.frame.height, 63.5)

        let privacy = app.buttons[Words.privacy]
        XCTAssertTrue(privacy.waitForExistence(timeout: 3))
        XCTAssertTrue(scrollFormUntilHittable(app, privacy))
        XCTAssertGreaterThanOrEqual(privacy.frame.height, 63.5)
        privacy.tap()
        XCTAssertTrue(waitForText(app, Words.privacy, timeout: 3))
        XCTAssertTrue(
            app.staticTexts.containing(
                NSPredicate(format: "label CONTAINS[c] %@", "Your details go only to the company")
            ).firstMatch.waitForExistence(timeout: 3)
        )
        app.buttons[Words.close].tap()

        XCTAssertTrue(scrollFormUntilHittable(app, name, up: false))
        name.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 3))
        app.typeText(Sample.name)
        app.buttons[Words.back].tap()
        XCTAssertTrue(waitForText(app, Words.closed, timeout: 3))
        XCTAssertFalse(app.staticTexts[Words.afterHoursTitle].exists)

        app.buttons[Cards.closedMarlow].tap()
        XCTAssertTrue(waitForText(app, Words.afterHoursTitle, timeout: 3))
        let fresh = app.textFields[Fields.name]
        XCTAssertTrue(fresh.waitForExistence(timeout: 3))
        XCTAssertNotEqual(fresh.value as? String, Sample.name, "Back should clear unsent details")
    }

    func testAfterHoursCanSend() {
        let app = launch(Arguments.detailsClosed)
        XCTAssertTrue(waitForText(app, Words.closed))
        app.buttons[Cards.closedMarlow].tap()
        XCTAssertTrue(waitForText(app, Words.afterHoursTitle, timeout: 3))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 3), "after-hours details should open the keyboard")
        fillNameAndSend(app, suffix: "after-hours-send")
        XCTAssertTrue(waitForText(app, Words.sent, timeout: 5))
        waitForKeyboardToHide(app)
        XCTAssertFalse(app.textFields[Fields.name].exists)
        app.buttons[Words.back].tap()
        XCTAssertTrue(waitForText(app, Words.closed, timeout: 3))
    }

    func testAfterHoursNextAndDoneFollowShownFieldOrder() {
        let app = launch(Arguments.detailsClosed)
        XCTAssertTrue(waitForText(app, Words.closed))
        app.buttons[Cards.closedMarlow].tap()
        XCTAssertTrue(waitForText(app, Words.afterHoursTitle, timeout: 3))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 3))

        app.typeText("Alex Reed")
        app.buttons["keyboardNext"].tap()
        app.typeText("0210000000")
        app.buttons["keyboardNext"].tap()
        app.typeText("alex@example.com")
        app.buttons["keyboardNext"].tap()
        app.typeText("Here to visit")
        XCTAssertTrue(waitForValue(app.textFields[Fields.name], "Alex Reed"), "name field held \(app.textFields[Fields.name].value as? String ?? "nothing")")
        XCTAssertTrue(waitForValue(app.textFields[Fields.phone], "0210000000"), "phone field held \(app.textFields[Fields.phone].value as? String ?? "nothing")")
        XCTAssertTrue(waitForValue(app.textFields[Fields.email], "alex@example.com"), "email field held \(app.textFields[Fields.email].value as? String ?? "nothing")")
        app.buttons["keyboardDone"].tap()
        waitForKeyboardToHide(app)
        XCTAssertFalse(app.keyboards.firstMatch.exists)
    }

    // MARK: Screenshots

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
            XCTAssertTrue(field.waitForExistence(timeout: 3))
            if landscape {
                XCTAssertLessThanOrEqual(title.frame.maxX, heading.frame.minX + 1)
            } else {
                XCTAssertLessThanOrEqual(title.frame.maxY, heading.frame.minY + 1)
            }

            field.tap()
            let keyboardElement = app.keyboards.firstMatch
            XCTAssertTrue(
                keyboardElement.waitForExistence(timeout: 3),
                "details-keyboard-\(suffix): keyboard did not open"
            )
            app.typeText(Sample.name)
            Thread.sleep(forTimeInterval: 0.3)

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
            XCTAssertTrue(waitForValue(field, Sample.name), "details-keyboard-\(suffix): name field held \(field.value as? String ?? "nothing")")

            attachScreenshot(app, named: "details-keyboard-field-\(suffix)")
            XCTAssertTrue(scrollFormUntilHittable(app, send), "details-keyboard-\(suffix): Send is not reachable with the keyboard open")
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
            status: Words.couldNotSave,
            timeout: 10
        )
    }

    func testScreenshotNoAnswerDetails() {
        for (suffix, orientation, _) in photoOrientations {
            let app = launch(Arguments.detailsShortWait, orientation: orientation)
            XCTAssertTrue(waitForText(app, Words.firstTitle))
            app.buttons[Cards.ringMarlow].tap()
            XCTAssertTrue(waitForText(app, Words.ringingTitle, timeout: 3))
            XCTAssertTrue(waitForText(app, Words.noAnswer, timeout: 8))
            XCTAssertTrue(waitForText(app, Words.otherHeading, timeout: 3))
            XCTAssertTrue(app.staticTexts[Words.otherWords].exists)
            XCTAssertTrue(app.textFields[Fields.name].exists)
            XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 3), "no-answer details should open the keyboard")
            XCTAssertTrue(app.buttons[Words.ringAgain].exists)
            XCTAssertTrue(app.buttons[Words.chooseAnother].exists)
            attachScreenshot(app, named: "no-answer-details-\(suffix)")
            app.terminate()
        }
    }

    func testScreenshotDetailsAfterHours() {
        for (suffix, orientation, _) in photoOrientations {
            let app = launch(Arguments.detailsClosed, orientation: orientation)
            XCTAssertTrue(waitForText(app, Words.closed))
            let card = app.buttons[Cards.closedMarlow]
            XCTAssertTrue(card.waitForExistence(timeout: 3))
            XCTAssertTrue(card.isEnabled)
            card.tap()
            XCTAssertTrue(waitForText(app, Words.afterHoursTitle, timeout: 3))
            XCTAssertTrue(app.textFields[Fields.name].exists)
            XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 3), "after-hours details should open the keyboard")
            XCTAssertTrue(app.buttons[Words.privacy].exists)
            XCTAssertTrue(app.buttons[Words.back].exists)
            attachScreenshot(app, named: "details-after-hours-\(suffix)")
            app.terminate()
        }
    }

    func testScreenshotRingingWithoutDetails() {
        for (suffix, orientation, _) in photoOrientations {
            let app = launch(Arguments.connectedNoDetails, orientation: orientation)
            XCTAssertTrue(waitForText(app, Words.firstTitle))
            app.buttons[Cards.ringMarlow].tap()
            XCTAssertTrue(waitForText(app, Words.ringingTitle, timeout: 3))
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
