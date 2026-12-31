import XCTest
import UIKit

@MainActor
final class SetupUITests: XCTestCase {
    private enum Words {
        static let startTitle = "Let's set up your front door"
        static let connectTitle = "Connect it to a system"
        static let nameTitle = "Name and look"
        static let bellsTitle = "Companies and bells"
        static let hoursTitle = "Opening hours and PIN"
        static let readyTitle = "Your front door is ready"
        static let wrongPassword = "Wrong email or password."
        static let locked = "Turn on Third-Party Compatibility in the Tapo app, then restart the bell."
        static let noneFound = "Check the bells are plugged in and on the same Wi-Fi as this iPad."
        static let denied = "Local network access is off. Turn it on in Settings > Privacy & Security > Local Network."
        static let visitorTitle = "Who are you visiting?"
    }

    private enum Sample {
        static let building = "Harbour House"
        static let company = "Northwind Studio"
        static let companyTwo = "Northwind Studio Two"
        static let companyRenamed = "Northwind Studio East"
        static let email = "bells@example.com"
        static let password = "sample-bell-account-password"
        static let pin = "395827"
        static let whereToFind = "Level 2"
    }

    private let orientations: [(suffix: String, orientation: UIDeviceOrientation, landscape: Bool)] = [
        ("upright", .portrait, false),
        ("sideways", .landscapeLeft, true),
    ]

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

    private func waitForWindow(_ app: XCUIApplication, landscape: Bool, timeout: TimeInterval = 20) {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            let frame = app.windows.firstMatch.frame
            if frame.width > 0, (frame.width > frame.height) == landscape { return }
            Thread.sleep(forTimeInterval: 0.1)
        }
        XCTFail("Window did not settle in \(landscape ? "landscape" : "portrait")")
    }

    private func waitForText(_ app: XCUIApplication, _ text: String, timeout: TimeInterval = 5) -> Bool {
        app.staticTexts[text].waitForExistence(timeout: timeout)
    }

    private func waitForAny(_ app: XCUIApplication, _ text: String, timeout: TimeInterval = 5) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if app.staticTexts[text].exists || app.buttons[text].exists || app.textFields[text].exists {
                return true
            }
            Thread.sleep(forTimeInterval: 0.1)
        }
        return app.staticTexts[text].exists || app.buttons[text].exists || app.textFields[text].exists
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

    private func dragUp(_ app: XCUIApplication) {
        let keyboard = app.keyboards.firstMatch.exists
        let startY: CGFloat = keyboard ? 0.42 : 0.76
        let endY: CGFloat = keyboard ? 0.12 : 0.28
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: startY))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: endY))
        start.press(forDuration: 0.05, thenDragTo: end)
    }

    private func dragDown(_ app: XCUIApplication) {
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.32))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.78))
        start.press(forDuration: 0.05, thenDragTo: end)
    }

    private func clearOfKeyboard(_ app: XCUIApplication, _ element: XCUIElement) -> Bool {
        guard element.exists, element.isHittable else { return false }
        let keyboard = app.keyboards.firstMatch
        guard keyboard.exists else { return true }
        let frame = element.frame
        let keys = keyboard.frame
        return !frame.intersects(keys) && frame.maxY <= keys.minY + 1
    }

    @discardableResult
    private func scrollUntilHittable(
        _ app: XCUIApplication,
        _ element: XCUIElement,
        up: Bool = true,
        attempts: Int = 14
    ) -> Bool {
        for _ in 0..<attempts {
            if clearOfKeyboard(app, element) { return true }
            let window = app.windows.firstMatch.frame
            let keyboard = app.keyboards.firstMatch
            let visibleBottom = keyboard.exists ? min(window.maxY, keyboard.frame.minY) : window.maxY
            if element.exists {
                let frame = element.frame
                if keyboard.exists, frame.maxY > keyboard.frame.minY, frame.midY < window.midY {
                    dragUp(app)
                } else if frame.midY < window.midY {
                    dragDown(app)
                } else if frame.midY > visibleBottom {
                    dragUp(app)
                } else {
                    dragUp(app)
                }
            } else if up {
                dragUp(app)
            } else {
                dragDown(app)
            }
        }
        return clearOfKeyboard(app, element)
    }

    private func scrollAboveFooter(_ app: XCUIApplication, _ element: XCUIElement) -> Bool {
        for _ in 0..<8 {
            guard element.exists, element.isHittable else { return false }
            let back = app.buttons["Back"]
            let footerTop = back.exists ? back.frame.minY : app.windows.firstMatch.frame.maxY
            if element.frame.maxY <= footerTop - 20 { return true }
            dragUp(app)
            Thread.sleep(forTimeInterval: 0.3)
        }
        guard element.exists, element.isHittable else { return false }
        let back = app.buttons["Back"]
        let footerTop = back.exists ? back.frame.minY : app.windows.firstMatch.frame.maxY
        return element.frame.maxY <= footerTop - 20
    }

    private func openMenu(_ app: XCUIApplication, _ menu: XCUIElement, expecting item: XCUIElement) {
        let deadline = Date().addingTimeInterval(20)
        var stableSince: Date?
        var previousFrame = CGRect.null
        var frameSettled = false
        while Date() < deadline {
            guard menu.exists, menu.isHittable else {
                stableSince = nil
                Thread.sleep(forTimeInterval: 0.1)
                continue
            }
            let frame = menu.frame
            if frame == previousFrame {
                if stableSince == nil { stableSince = Date() }
                if let stableSince, Date().timeIntervalSince(stableSince) >= 0.5 {
                    frameSettled = true
                    break
                }
            } else {
                previousFrame = frame
                stableSince = nil
            }
            Thread.sleep(forTimeInterval: 0.1)
        }
        XCTAssertTrue(menu.exists && menu.isHittable, "Menu button did not become hittable: \(screenSummary(app))")
        XCTAssertTrue(frameSettled, "Menu button frame did not settle: \(screenSummary(app))")
        hideKeyboard(app)
        XCTAssertTrue(
            waitForStableHittableFrameAboveKeyboard(app, button: menu),
            "Menu button frame did not settle above the keyboard: \(screenSummary(app))"
        )
        menu.tap()
        XCTAssertTrue(item.waitForExistence(timeout: 10), "Menu entry did not appear after one tap: \(screenSummary(app))")
    }

    private func waitForValue(_ element: XCUIElement, _ expected: String, timeout: TimeInterval = 3) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if (element.value as? String) == expected { return true }
            Thread.sleep(forTimeInterval: 0.1)
        }
        return (element.value as? String) == expected
    }

    private func hideKeyboard(_ app: XCUIApplication) {
        guard app.keyboards.firstMatch.exists else { return }
        let hide = app.keyboards.buttons["Hide keyboard"]
        guard hide.exists else { return }
        hide.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
    }

    private func waitForKeyboard(_ app: XCUIApplication, field: XCUIElement) {
        if app.keyboards.firstMatch.waitForExistence(timeout: 2) { return }
        field.tap()
        _ = app.keyboards.firstMatch.waitForExistence(timeout: 2)
    }

    private func waitForStableHittableFrameAboveKeyboard(
        _ app: XCUIApplication,
        button: XCUIElement,
        timeout: TimeInterval = 4
    ) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        var previousFrame = CGRect.null
        var stableSince: Date?
        while Date() < deadline {
            if button.exists && button.isHittable && clearOfKeyboard(app, button) {
                let frame = button.frame
                if frame == previousFrame {
                    if stableSince == nil { stableSince = Date() }
                    if let stableSince, Date().timeIntervalSince(stableSince) >= 0.5 { return true }
                } else {
                    previousFrame = frame
                    stableSince = Date()
                }
            } else {
                previousFrame = .null
                stableSince = nil
            }
            Thread.sleep(forTimeInterval: 0.1)
        }
        return false
    }

    private func typeAndEndEditing(
        _ app: XCUIApplication,
        field: XCUIElement,
        text: String,
        button: XCUIElement,
        suffix: String
    ) {
        field.tap()
        waitForKeyboard(app, field: field)
        XCTAssertTrue(app.keyboards.firstMatch.exists, "\(suffix): keyboard did not appear for text entry")
        app.typeText(text)
        if !app.keyboards.firstMatch.exists {
            field.tap()
            XCTAssertTrue(
                app.keyboards.firstMatch.waitForExistence(timeout: 2),
                "\(suffix): keyboard did not return after typing"
            )
        }
        let returnKey = app.keys.matching(NSPredicate(format: "label ==[c] %@", "return")).firstMatch
        if returnKey.exists {
            field.typeText(XCUIKeyboardKey.return.rawValue)
        } else {
            hideKeyboard(app)
        }
        XCTAssertTrue(
            scrollUntilHittable(app, button),
            "\(suffix): button not reachable after ending editing"
        )
        XCTAssertTrue(
            waitForStableHittableFrameAboveKeyboard(app, button: button),
            "\(suffix): button frame did not settle above the keyboard"
        )
    }

    private func screenSummary(_ app: XCUIApplication) -> String {
        var texts: [String] = []
        for text in app.staticTexts.allElementsBoundByIndex where !text.label.isEmpty {
            if !texts.contains(text.label) { texts.append(text.label) }
        }
        let buttons = app.buttons.allElementsBoundByIndex.map(\.label).filter { !$0.isEmpty }
        return "texts=\(texts) buttons=\(buttons)"
    }

    private func replaceText(_ field: XCUIElement, with text: String, app: XCUIApplication) {
        field.tap()
        waitForKeyboard(app, field: field)
        let current = field.value as? String ?? ""
        if !current.isEmpty {
            let deletes = String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count + 2)
            field.typeText(deletes)
        }
        field.typeText(text)
    }

    private func openStepOne(_ app: XCUIApplication) {
        XCTAssertTrue(waitForText(app, Words.startTitle))
        app.buttons["Use it on its own"].tap()
        XCTAssertTrue(waitForText(app, Words.nameTitle))
    }

    private func goToStepTwo(_ app: XCUIApplication, suffix: String) {
        openStepOne(app)
        let name = app.textFields["Building name (needed)"]
        XCTAssertTrue(name.waitForExistence(timeout: 3), "\(suffix): missing building name field")
        name.tap()
        waitForKeyboard(app, field: name)
        app.typeText(Sample.building)
        let go = app.buttons["Continue"]
        XCTAssertTrue(go.waitForExistence(timeout: 3), "\(suffix): missing Continue")
        go.tap()
        XCTAssertTrue(waitForText(app, Words.bellsTitle), "\(suffix): missing bells title")
    }

    @discardableResult
    private func findBells(_ app: XCUIApplication, suffix: String) -> String? {
        let email = app.textFields["Bell account email"]
        XCTAssertTrue(email.waitForExistence(timeout: 3), "\(suffix): missing email field")
        XCTAssertTrue(scrollUntilHittable(app, email), "\(suffix): email field not reachable")
        email.tap()
        waitForKeyboard(app, field: email)
        app.typeText(Sample.email)
        XCTAssertEqual(
            email.value as? String,
            Sample.email,
            "\(suffix): email field did not receive the text. \(screenSummary(app))"
        )
        email.typeText(XCUIKeyboardKey.return.rawValue)

        let password = app.secureTextFields["Bell account password"]
        XCTAssertTrue(password.waitForExistence(timeout: 3), "\(suffix): missing password field")
        XCTAssertTrue(scrollUntilHittable(app, password), "\(suffix): password field not reachable")
        let emptyValue = password.value as? String ?? ""
        password.tap()
        waitForKeyboard(app, field: password)
        app.typeText(Sample.password)
        password.typeText(XCUIKeyboardKey.return.rawValue)

        let find = app.buttons["Find bells"]
        XCTAssertTrue(find.waitForExistence(timeout: 3), "\(suffix): missing Find bells")
        XCTAssertTrue(
            find.isEnabled,
            "\(suffix): Find bells should be enabled after typing. \(screenSummary(app))"
        )
        XCTAssertTrue(scrollUntilHittable(app, find), "\(suffix): Find bells not reachable")
        find.tap()
        return emptyValue
    }

    private func addCompany(_ app: XCUIApplication, named name: String, whereToFind: String? = nil, suffix: String) {
        let field = app.textFields["Company name (needed)"]
        XCTAssertTrue(scrollUntilHittable(app, field), "\(suffix): company name field not reachable")
        let add = app.buttons["Add company"]
        typeAndEndEditing(app, field: field, text: name, button: add, suffix: suffix)
        XCTAssertEqual(
            field.value as? String,
            name,
            "\(suffix): company name field did not receive the text. \(screenSummary(app))"
        )
        if let whereToFind {
            let whereField = app.textFields["Where to find them"]
            XCTAssertTrue(scrollUntilHittable(app, whereField), "\(suffix): where to find field not reachable")
            typeAndEndEditing(app, field: whereField, text: whereToFind, button: add, suffix: suffix)
            XCTAssertEqual(
                whereField.value as? String,
                whereToFind,
                "\(suffix): where to find field did not receive the text. \(screenSummary(app))"
            )
            XCTAssertEqual(
                field.value as? String,
                name,
                "\(suffix): company name changed while typing where to find. \(screenSummary(app))"
            )
        }
        XCTAssertTrue(scrollUntilHittable(app, add), "\(suffix): Add company not reachable")
        XCTAssertTrue(add.isEnabled, "\(suffix): Add company should be enabled. \(screenSummary(app))")
        add.tap()
        let row = app.staticTexts[name]
        for _ in 0..<4 where !row.exists { dragUp(app) }
        for _ in 0..<8 where !row.exists { dragDown(app) }
        XCTAssertTrue(
            scrollUntilHittable(app, row, up: false, attempts: 8),
            "\(suffix): missing added company \(name). \(screenSummary(app))"
        )
    }

    private func enterPIN(_ app: XCUIApplication, _ value: String, again confirm: String? = nil, suffix: String) {
        let pin = app.secureTextFields["PIN (6 numbers)"]
        XCTAssertTrue(scrollUntilHittable(app, pin), "\(suffix): missing first PIN field")
        let set = app.buttons["Set PIN"]
        typeAndEndEditing(app, field: pin, text: value, button: set, suffix: suffix)
        let again = app.secureTextFields["Type the PIN again"]
        XCTAssertTrue(scrollUntilHittable(app, again), "\(suffix): missing second PIN field")
        typeAndEndEditing(app, field: again, text: confirm ?? value, button: set, suffix: suffix)
        XCTAssertTrue(scrollUntilHittable(app, set), "\(suffix): missing Set PIN")
        set.tap()
    }

    private func timeZoneName(_ identifier: String) -> String {
        guard let zone = TimeZone(identifier: identifier) else { return identifier }
        let locale = Locale(identifier: "en_US")
        if let generic = zone.localizedName(for: .generic, locale: locale) { return generic }
        if let standard = zone.localizedName(for: .standard, locale: locale) { return standard }
        let part = identifier.split(separator: "/").last.map(String.init) ?? identifier
        return part.replacingOccurrences(of: "_", with: " ")
    }

    private func setupPicker(_ app: XCUIApplication, id: String, label: String) -> XCUIElement {
        let byId = app.descendants(matching: .any).matching(identifier: id).firstMatch
        if byId.exists { return byId }
        let predicate = NSPredicate(
            format: "label == %@ OR label BEGINSWITH %@ OR label BEGINSWITH %@",
            label,
            label + ",",
            label + " "
        )
        let byDatePicker = app.datePickers.matching(predicate).firstMatch
        if byDatePicker.exists { return byDatePicker }
        let byButton = app.buttons.matching(predicate).firstMatch
        if byButton.exists { return byButton }
        return app.descendants(matching: .any).matching(predicate).firstMatch
    }

    private func tapPicker(_ element: XCUIElement) {
        let frame = element.frame
        let x = frame.width > 100 ? min(0.5, 50 / frame.width) : 0.5
        element.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.5)).tap()
    }

    private func todayText() -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let components = calendar.dateComponents([.year, .month, .day], from: Date())
        return String(
            format: "%04d-%02d-%02d",
            components.year ?? 0,
            components.month ?? 0,
            components.day ?? 0
        )
    }

    private func mondayOpenTime() -> String {
        var components = DateComponents()
        components.year = 2026
        components.month = 1
        components.day = 5
        components.hour = 10
        components.minute = 0
        let date = Calendar.current.date(from: components) ?? Date()
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = TimeZone.current
        return formatter.string(from: date)
    }

    // MARK: Start and step 1

    func testConnectScreenRefusesHTTPAndBackReturnsToStart() {
        let app = launch(["--setup-reset"])
        XCTAssertTrue(waitForText(app, Words.startTitle))
        let useButton = app.buttons["Use it on its own"]
        let connectButton = app.buttons["Connect it to a system"]
        XCTAssertTrue(useButton.waitForExistence(timeout: 3))
        XCTAssertTrue(connectButton.exists)
        XCTAssertGreaterThanOrEqual(useButton.frame.height, 43.5)
        XCTAssertGreaterThanOrEqual(connectButton.frame.height, 43.5)

        connectButton.tap()
        XCTAssertTrue(waitForText(app, Words.connectTitle))
        XCTAssertFalse(app.buttons["Use it on its own"].exists)
        let address = app.textFields["System address"]
        XCTAssertTrue(address.waitForExistence(timeout: 3))
        address.tap()
        address.typeText("http://system.example")
        app.buttons["Connect"].tap()
        XCTAssertTrue(waitForText(app, "Enter an address that starts with https://."))
        let cancel = app.buttons["Cancel"]
        XCTAssertTrue(cancel.waitForExistence(timeout: 3))
        XCTAssertGreaterThanOrEqual(cancel.frame.height, 43.5)
        cancel.tap()
        XCTAssertTrue(waitForText(app, Words.startTitle))

        XCTAssertTrue(useButton.waitForExistence(timeout: 3))
        useButton.tap()
        XCTAssertTrue(waitForText(app, Words.nameTitle))
        XCTAssertTrue(waitForText(app, "Step 1 of 3"))
        XCTAssertTrue(app.textFields["Building name (needed)"].waitForExistence(timeout: 3))
        XCTAssertFalse(app.buttons["Continue"].isEnabled)
        XCTAssertGreaterThanOrEqual(app.buttons["Continue"].frame.height, 43.5)
        XCTAssertGreaterThanOrEqual(app.buttons["Back"].frame.height, 43.5)
        XCTAssertFalse(app.staticTexts["Building name (needed)"].exists)
        XCTAssertTrue(app.buttons["Time zone"].exists)
        let color = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Color")).firstMatch
        XCTAssertTrue(color.exists)
    }

    func testConnectShowsLargeCodeAndApprovalButtonOnlyWhenProvided() {
        let app = launch(["--setup-reset", "--connect-pretend"])
        app.buttons["Connect it to a system"].tap()
        let address = app.textFields["System address"]
        XCTAssertTrue(address.waitForExistence(timeout: 3))
        address.tap()
        address.typeText("system.example")
        app.buttons["Connect"].tap()
        let code = app.staticTexts["Code 731204"]
        XCTAssertTrue(code.waitForExistence(timeout: 3))
        XCTAssertGreaterThanOrEqual(code.frame.height, 50)
        XCTAssertTrue(waitForText(app, "Enter this code in your system to approve this iPad."))
        XCTAssertFalse(app.buttons["Open approval page"].exists)
        app.buttons["Cancel"].tap()
        XCTAssertTrue(waitForText(app, Words.startTitle))

        let approved = launch(["--setup-reset", "--connect-approve-page"])
        approved.buttons["Connect it to a system"].tap()
        let approvedAddress = approved.textFields["System address"]
        XCTAssertTrue(approvedAddress.waitForExistence(timeout: 3))
        approvedAddress.tap()
        approvedAddress.typeText("system.example")
        approved.buttons["Connect"].tap()
        XCTAssertTrue(approved.buttons["Open approval page"].waitForExistence(timeout: 3))
        approved.buttons["Cancel"].tap()
    }

    func testConnectedSettingsAreReadOnlyAndDisconnectWaitsForPIN() {
        let app = launch(["--connected-pretend"])
        XCTAssertTrue(waitForText(app, Words.visitorTitle, timeout: 8))
        let logo = app.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.06))
        logo.press(forDuration: 5.1)
        XCTAssertTrue(app.staticTexts["Enter your PIN"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Disconnect from this system"].exists)
        let pin = app.secureTextFields["Enter your 6-number PIN"]
        XCTAssertTrue(pin.waitForExistence(timeout: 3))
        pin.tap()
        pin.typeText(Sample.pin)
        app.buttons["Continue"].tap()
        XCTAssertTrue(app.staticTexts["Settings"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.textFields["Building name"].isEnabled)
        XCTAssertTrue(app.buttons["Rename"].exists)
        XCTAssertFalse(app.buttons["Rename"].isEnabled)
        let addTime = app.buttons["Add time"]
        XCTAssertTrue(addTime.exists)
        XCTAssertFalse(addTime.isEnabled)
        XCTAssertTrue(app.buttons["Disconnect from this system"].exists)
        app.buttons["Disconnect from this system"].tap()
        XCTAssertTrue(app.alerts["Disconnect from this system?"].waitForExistence(timeout: 3))
        app.alerts.buttons["Disconnect"].tap()
        XCTAssertTrue(waitForText(app, Words.startTitle, timeout: 5))
    }

    func testCheckEverythingSaysTheFactsBehindThePINAndSettingsEndsWithTheVersion() {
        let app = launch(["--connected-pretend"])
        XCTAssertTrue(waitForText(app, Words.visitorTitle, timeout: 8))
        let logo = app.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.06))
        logo.press(forDuration: 5.1)
        let pin = app.secureTextFields["Enter your 6-number PIN"]
        XCTAssertTrue(pin.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Check everything"].exists)
        pin.tap()
        pin.typeText(Sample.pin)
        app.buttons["Continue"].tap()
        XCTAssertTrue(waitForText(app, "Settings", timeout: 5))

        let version = app.staticTexts["settingsVersion"]
        XCTAssertTrue(version.waitForExistence(timeout: 3))
        let versionWords = version.label
        XCTAssertNotNil(
            versionWords.range(of: "^Version 1\\.0 \\(build [0-9]+\\)$", options: .regularExpression), versionWords)

        let checkEverything = app.buttons["Check everything"]
        XCTAssertTrue(scrollUntilHittable(app, checkEverything))
        checkEverything.tap()
        XCTAssertTrue(waitForText(app, "No bell: Harbour Legal", timeout: 5))
        XCTAssertTrue(app.staticTexts[versionWords].exists)
        XCTAssertTrue(app.staticTexts["1 company"].exists)
        XCTAssertTrue(app.staticTexts["A PIN is set"].exists)
        XCTAssertTrue(app.staticTexts["No visitor details are waiting"].exists)
        XCTAssertFalse(app.buttons["Ring a test"].exists)
        app.buttons["Back"].tap()
        XCTAssertTrue(waitForText(app, "Settings", timeout: 5))
        app.terminate()
    }

    func testStepOneTimeZoneIsThisiPadAndSearchable() {
        let app = launch(["--setup-reset"])
        openStepOne(app)
        let timeZone = app.buttons["Time zone"]
        XCTAssertTrue(timeZone.waitForExistence(timeout: 3))
        XCTAssertEqual(timeZone.value as? String, timeZoneName(TimeZone.current.identifier))
        XCTAssertGreaterThanOrEqual(timeZone.frame.height, 43.5)

        timeZone.tap()
        XCTAssertTrue(waitForText(app, "Choose a time zone"))
        let search = app.textFields["Search time zones"]
        XCTAssertTrue(search.waitForExistence(timeout: 3))
        search.tap()
        app.typeText("Auckland")
        let choice = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "Auckland")).firstMatch
        XCTAssertTrue(choice.waitForExistence(timeout: 3), "missing Auckland time zone")
        XCTAssertGreaterThanOrEqual(choice.frame.height, 43.5)
        choice.tap()

        XCTAssertTrue(timeZone.waitForExistence(timeout: 3))
        XCTAssertTrue(waitForValue(timeZone, timeZoneName("Pacific/Auckland")))
    }

    func testStepOneKeyboardKeepsFieldAndContinueVisible() {
        for (suffix, orientation, _) in orientations {
            let app = launch(["--setup-reset"], orientation: orientation)
            openStepOne(app)
            let field = app.textFields["Building name (needed)"]
            XCTAssertTrue(field.waitForExistence(timeout: 3), "\(suffix): missing name field")
            field.tap()
            XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 3), "\(suffix): keyboard did not open")
            app.typeText(Sample.building)
            let window = app.windows.firstMatch.frame
            let keyboard = app.keyboards.firstMatch.frame
            let go = app.buttons["Continue"]
            XCTAssertTrue(go.exists, "\(suffix): missing Continue")
            XCTAssertTrue(go.isEnabled, "\(suffix): Continue should be enabled")
            for (label, element) in [("field", field), ("Continue", go)] {
                let frame = element.frame
                XCTAssertTrue(frame.intersects(window), "\(suffix): \(label) is off screen")
                XCTAssertFalse(frame.intersects(keyboard), "\(suffix): \(label) is under the keyboard")
                XCTAssertLessThanOrEqual(frame.maxY, keyboard.minY + 1, "\(suffix): \(label) is below the keyboard")
            }
            XCTAssertEqual(field.value as? String, Sample.building)
            go.tap()
            XCTAssertTrue(waitForText(app, Words.bellsTitle, timeout: 5), "\(suffix): Continue did not go on")
            app.terminate()
        }
    }

    func testNameIsSavedAndRelaunchGoesToStepTwo() {
        let app = launch(["--setup-reset"])
        openStepOne(app)
        let field = app.textFields["Building name (needed)"]
        XCTAssertTrue(field.waitForExistence(timeout: 3))
        field.tap()
        app.typeText(Sample.building)
        Thread.sleep(forTimeInterval: 1.0)
        app.terminate()

        let relaunched = launch([])
        XCTAssertTrue(waitForText(relaunched, Words.bellsTitle, timeout: 5))
        XCTAssertFalse(relaunched.staticTexts[Words.startTitle].exists)
        relaunched.buttons["Back"].tap()
        XCTAssertTrue(waitForText(relaunched, Words.nameTitle))
        XCTAssertEqual(relaunched.textFields["Building name (needed)"].value as? String, Sample.building)
    }

    // MARK: Bells and companies

    func testWrongPasswordProblemUsesPlainWordsAndClearsThePassword() {
        assertBellProblem(mode: "wrong-password", message: Words.wrongPassword)
    }

    func testLockedProblemUsesPlainWordsAndClearsThePassword() {
        assertBellProblem(mode: "locked", message: Words.locked)
    }

    func testNoBellsProblemUsesPlainWordsAndClearsThePassword() {
        assertBellProblem(mode: "none", message: Words.noneFound)
    }

    func testDeniedProblemUsesPlainWordsAndClearsThePassword() {
        assertBellProblem(mode: "denied", message: Words.denied)
    }

    private func assertBellProblem(mode: String, message: String) {
        let app = launch(["--setup-reset", "--finder", mode])
        goToStepTwo(app, suffix: mode)
        let emptyValue = findBells(app, suffix: mode)
        XCTAssertTrue(
            waitForText(app, message, timeout: 5),
            "\(mode): missing \(message). \(screenSummary(app))"
        )
        let password = app.secureTextFields["Bell account password"]
        XCTAssertTrue(password.waitForExistence(timeout: 3), "\(mode): password field should stay")
        XCTAssertEqual(
            password.value as? String ?? "",
            emptyValue ?? "",
            "\(mode): typed password should be cleared"
        )
        XCTAssertFalse(app.buttons["Test Bell A"].exists, "\(mode): should not list bells")
        XCTAssertTrue(app.buttons["Skip bells for now"].exists, "\(mode): missing skip button")
        app.terminate()
    }

    func testBellsFoundTestSkipAndCompanyBellMenu() {
        let app = launch(["--setup-reset", "--finder", "three"])
        goToStepTwo(app, suffix: "companies")
        let emptyValue = findBells(app, suffix: "companies")
        XCTAssertTrue(
            waitForText(app, "Bell A", timeout: 5),
            "companies: missing Bell A. \(screenSummary(app))"
        )
        let testA = app.buttons["Test Bell A"]
        XCTAssertTrue(testA.waitForExistence(timeout: 3))
        XCTAssertTrue(app.buttons["Test Bell B"].exists)
        XCTAssertTrue(app.buttons["Test Bell C"].exists)
        XCTAssertGreaterThanOrEqual(testA.frame.height, 43.5)
        XCTAssertTrue(scrollUntilHittable(app, testA), "Test Bell A not reachable")
        testA.tap()
        XCTAssertTrue(waitForText(app, "It rang.", timeout: 5))
        let password = app.secureTextFields["Bell account password"]
        XCTAssertEqual(
            password.value as? String ?? "",
            emptyValue ?? "",
            "Find bells should clear the typed password"
        )

        let skip = app.buttons["Skip bells for now"]
        XCTAssertTrue(scrollUntilHittable(app, skip), "Skip bells not reachable")
        skip.tap()
        XCTAssertTrue(waitForText(app, "You can add bells later."))
        XCTAssertFalse(app.buttons["Test Bell A"].exists)
        let show = app.buttons["Show bells"]
        XCTAssertTrue(show.waitForExistence(timeout: 3))
        show.tap()
        XCTAssertTrue(app.buttons["Test Bell A"].waitForExistence(timeout: 3))

        addCompany(app, named: Sample.company, suffix: "companies")
        XCTAssertTrue(app.staticTexts["No bell yet"].waitForExistence(timeout: 3))

        let choose = app.buttons["Choose bell for \(Sample.company)"]
        XCTAssertTrue(scrollUntilHittable(app, choose), "Choose bell not reachable")
        XCTAssertEqual(choose.value as? String, "No bell yet")
        let bellA = app.buttons["Bell A"]
        openMenu(app, choose, expecting: bellA)
        XCTAssertTrue(bellA.waitForExistence(timeout: 3))
        bellA.tap()
        XCTAssertTrue(waitForValue(choose, "Bell A"))

        addCompany(app, named: Sample.companyTwo, suffix: "companies")
        let chooseTwo = app.buttons["Choose bell for \(Sample.companyTwo)"]
        XCTAssertTrue(scrollUntilHittable(app, chooseTwo), "Choose bell for second company not reachable")
        let used = app.buttons["Bell A (used by \(Sample.company))"]
        openMenu(app, chooseTwo, expecting: used)
        XCTAssertTrue(used.waitForExistence(timeout: 3), "missing bell in-use label")
        XCTAssertFalse(used.isEnabled, "a bell in use should not be selectable")
        let bellB = app.buttons["Bell B"]
        XCTAssertTrue(bellB.exists)
        bellB.tap()
        XCTAssertTrue(waitForValue(chooseTwo, "Bell B"))

        let renames = app.buttons.matching(NSPredicate(format: "label == %@", "Rename"))
        XCTAssertEqual(renames.count, 2)
        let renameTwo = renames.element(boundBy: 1)
        XCTAssertTrue(scrollUntilHittable(app, renameTwo), "Rename not reachable")
        renameTwo.tap()
        let addCompanyField = app.textFields["Company name (needed)"]
        XCTAssertTrue(addCompanyField.exists, "Add company field should remain separate from Rename")
        XCTAssertEqual(addCompanyField.value as? String, "", "Rename should not fill the Add company form")
        let renameField = app.textFields["Rename company"]
        XCTAssertTrue(renameField.waitForExistence(timeout: 3))
        replaceText(renameField, with: Sample.companyRenamed, app: app)
        hideKeyboard(app)
        let save = app.buttons["Save"]
        XCTAssertTrue(scrollUntilHittable(app, save), "Save rename not reachable")
        save.tap()
        XCTAssertTrue(waitForText(app, Sample.companyRenamed))
        XCTAssertFalse(app.staticTexts[Sample.companyTwo].exists)

        let removes = app.buttons.matching(NSPredicate(format: "label == %@", "Remove"))
        XCTAssertEqual(removes.count, 2)
        let removeTwo = removes.element(boundBy: 1)
        XCTAssertTrue(scrollUntilHittable(app, removeTwo), "Remove not reachable")
        removeTwo.tap()
        let alert = app.alerts["Remove \(Sample.companyRenamed)?"]
        XCTAssertTrue(alert.waitForExistence(timeout: 3), "missing remove confirmation")
        XCTAssertTrue(alert.staticTexts["Their bell can be used by another company."].exists)
        XCTAssertTrue(alert.buttons["Remove"].exists)
        XCTAssertTrue(alert.buttons["Cancel"].exists)
        alert.buttons["Cancel"].tap()
        XCTAssertTrue(waitForText(app, Sample.companyRenamed), "Cancel should keep the company")

        XCTAssertTrue(scrollUntilHittable(app, removeTwo), "Remove not reachable after cancel")
        removeTwo.tap()
        let again = app.alerts["Remove \(Sample.companyRenamed)?"]
        XCTAssertTrue(again.waitForExistence(timeout: 3))
        again.buttons["Remove"].tap()
        XCTAssertFalse(
            app.staticTexts[Sample.companyRenamed].waitForExistence(timeout: 1),
            "Remove should delete the company after one confirmation"
        )
        XCTAssertTrue(app.staticTexts[Sample.company].exists)
    }

    func testSkippedBellsCanBeAddedAndTestedFromSettings() {
        let app = launch(["--setup-reset", "--finder", "three", "--time", mondayOpenTime()])
        goToStepTwo(app, suffix: "settings-bells")
        let skip = app.buttons["Skip bells for now"]
        XCTAssertTrue(scrollUntilHittable(app, skip))
        skip.tap()
        addCompany(app, named: Sample.company, suffix: "settings-bells")
        app.buttons["Continue"].tap()
        XCTAssertTrue(waitForText(app, Words.hoursTitle))
        app.buttons["Add Monday, 9:00 to 17:00"].tap()
        enterPIN(app, Sample.pin, suffix: "settings-bells")
        app.buttons["Finish"].tap()
        XCTAssertTrue(waitForText(app, Words.readyTitle, timeout: 5))
        app.buttons["Open the front door"].tap()
        XCTAssertTrue(waitForText(app, Words.visitorTitle, timeout: 8))

        let logo = app.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.06))
        logo.press(forDuration: 5.1)
        XCTAssertTrue(app.secureTextFields["Enter your 6-number PIN"].waitForExistence(timeout: 5))
        let pin = app.secureTextFields["Enter your 6-number PIN"]
        pin.tap()
        pin.typeText(Sample.pin)
        app.buttons["Continue"].tap()
        XCTAssertTrue(waitForText(app, "Settings", timeout: 5))

        let email = app.textFields["Bell account email"]
        XCTAssertTrue(scrollUntilHittable(app, email))
        email.tap()
        waitForKeyboard(app, field: email)
        app.typeText(Sample.email)
        let password = app.secureTextFields["Bell account password"]
        XCTAssertTrue(scrollUntilHittable(app, password))
        password.tap()
        waitForKeyboard(app, field: password)
        app.typeText(Sample.password)
        hideKeyboard(app)
        let find = app.buttons["Find bells"]
        XCTAssertTrue(scrollUntilHittable(app, find))
        XCTAssertTrue(find.isEnabled, "Find bells should be enabled after typing")
        find.tap()
        let another = app.buttons["Use another bell account"]
        if !another.waitForExistence(timeout: 5) {
            XCTFail("Use another bell account did not appear after Find bells. Screen:\n\(app.debugDescription)")
        }
        XCTAssertFalse(password.exists, "The account fields should clear after a successful find")

        let choose = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "No bell yet")).firstMatch
        XCTAssertTrue(scrollUntilHittable(app, choose))
        let bell = app.buttons["Bell A"]
        openMenu(app, choose, expecting: bell)
        XCTAssertTrue(bell.waitForExistence(timeout: 3))
        bell.tap()
        let test = app.buttons["Test bell"]
        XCTAssertTrue(scrollUntilHittable(app, test))
        test.tap()
        XCTAssertTrue(waitForText(app, "It rang.", timeout: 5))

        let checkEverything = app.buttons["Check everything"]
        XCTAssertTrue(scrollUntilHittable(app, checkEverything))
        checkEverything.tap()
        XCTAssertTrue(waitForText(app, "Every company has a bell", timeout: 5))
        XCTAssertTrue(app.staticTexts["1 company"].exists)
        XCTAssertTrue(app.staticTexts["Bell id bell-a"].exists)
        XCTAssertFalse(app.staticTexts["Ringing now."].exists, "A check must never ring")
        let ringTest = app.buttons["Ring a test"]
        XCTAssertTrue(scrollUntilHittable(app, ringTest))
        ringTest.tap()
        XCTAssertTrue(waitForText(app, "Ringing now.", timeout: 5))
        app.buttons["Cancel"].tap()
        XCTAssertTrue(ringTest.waitForExistence(timeout: 5))
        XCTAssertFalse(app.staticTexts["Ringing now."].exists)
        app.buttons["Back"].tap()
        XCTAssertTrue(waitForText(app, "Settings", timeout: 5))
        app.terminate()
    }

    func testSettingsKeyboardNextAndDoneNavigation() {
        let app = launch(["--setup-reset", "--finder", "three", "--time", mondayOpenTime()])
        goToStepTwo(app, suffix: "settings-keyboard")
        let skip = app.buttons["Skip bells for now"]
        XCTAssertTrue(scrollUntilHittable(app, skip))
        skip.tap()
        addCompany(app, named: Sample.company, suffix: "settings-keyboard")
        app.buttons["Continue"].tap()
        XCTAssertTrue(waitForText(app, Words.hoursTitle))
        app.buttons["Add Monday, 9:00 to 17:00"].tap()
        enterPIN(app, Sample.pin, suffix: "settings-keyboard")
        app.buttons["Finish"].tap()
        XCTAssertTrue(waitForText(app, Words.readyTitle, timeout: 5))
        app.buttons["Open the front door"].tap()
        XCTAssertTrue(waitForText(app, Words.visitorTitle, timeout: 8))

        app.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.06)).press(forDuration: 5.1)
        let pin = app.secureTextFields["Enter your 6-number PIN"]
        XCTAssertTrue(pin.waitForExistence(timeout: 5))
        pin.tap()
        pin.typeText(Sample.pin)
        app.buttons["Continue"].tap()
        XCTAssertTrue(waitForText(app, "Settings", timeout: 5))

        let building = app.textFields["Building name"]
        XCTAssertTrue(scrollUntilHittable(app, building))
        building.tap()
        waitForKeyboard(app, field: building)
        app.typeText(" Tower")
        let next = app.buttons["keyboardNext"]
        XCTAssertTrue(next.waitForExistence(timeout: 3))
        next.tap()
        let welcome = app.textFields["Welcome words"]
        XCTAssertTrue(welcome.waitForExistence(timeout: 3))
        app.typeText("Welcome in")
        XCTAssertTrue((welcome.value as? String)?.contains("Welcome in") == true)
        next.tap()
        let notice = app.textFields["Notice"]
        XCTAssertTrue(notice.waitForExistence(timeout: 3))
        app.typeText("Please wait")
        XCTAssertTrue((notice.value as? String)?.contains("Please wait") == true)
        let done = app.buttons["keyboardDone"]
        XCTAssertTrue(done.waitForExistence(timeout: 3))
        done.tap()
        let keyboard = app.keyboards.firstMatch
        let hiddenAfterNotice = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == false"), object: keyboard
        )
        XCTAssertEqual(XCTWaiter.wait(for: [hiddenAfterNotice], timeout: 3), .completed)

        let company = app.textFields["Company name"]
        XCTAssertTrue(scrollUntilHittable(app, company))
        company.tap()
        waitForKeyboard(app, field: company)
        app.typeText("Sample company")
        XCTAssertTrue(next.waitForExistence(timeout: 3))
        next.tap()
        let location = app.textFields["Where to find them"]
        XCTAssertTrue(location.waitForExistence(timeout: 3))
        app.typeText("Front desk")
        XCTAssertTrue((location.value as? String)?.contains("Front desk") == true)
        XCTAssertTrue(done.waitForExistence(timeout: 3))
        done.tap()
        let hiddenAfterCompany = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == false"), object: keyboard
        )
        XCTAssertEqual(XCTWaiter.wait(for: [hiddenAfterCompany], timeout: 3), .completed)

        let newPIN = app.secureTextFields["New 6-number PIN"]
        XCTAssertTrue(scrollUntilHittable(app, newPIN))
        newPIN.tap()
        waitForKeyboard(app, field: newPIN)
        app.typeText("123456")
        XCTAssertTrue(next.waitForExistence(timeout: 3))
        next.tap()
        let confirmPIN = app.secureTextFields["Type the PIN again"]
        XCTAssertTrue(confirmPIN.waitForExistence(timeout: 3))
        app.typeText("654321")
        XCTAssertFalse((confirmPIN.value as? String ?? "").isEmpty)
        XCTAssertTrue(done.waitForExistence(timeout: 3))
        done.tap()
        let hiddenAfterPIN = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == false"), object: keyboard
        )
        XCTAssertEqual(XCTWaiter.wait(for: [hiddenAfterPIN], timeout: 3), .completed)
        app.terminate()
    }

    func testOwnSettingsCanOpenConnectAndReturnWithoutChangingVisitorSetup() {
        let app = launch(["--setup-reset", "--finder", "three", "--time", mondayOpenTime()])
        goToStepTwo(app, suffix: "settings-connect")
        let skip = app.buttons["Skip bells for now"]
        XCTAssertTrue(scrollUntilHittable(app, skip))
        skip.tap()
        addCompany(app, named: Sample.company, suffix: "settings-connect")
        app.buttons["Continue"].tap()
        XCTAssertTrue(waitForText(app, Words.hoursTitle))
        app.buttons["Add Monday, 9:00 to 17:00"].tap()
        enterPIN(app, Sample.pin, suffix: "settings-connect")
        app.buttons["Finish"].tap()
        XCTAssertTrue(waitForText(app, Words.readyTitle, timeout: 5))
        app.buttons["Open the front door"].tap()
        XCTAssertTrue(waitForText(app, Words.visitorTitle, timeout: 8))

        let logo = app.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.06))
        logo.press(forDuration: 5.1)
        let pin = app.secureTextFields["Enter your 6-number PIN"]
        XCTAssertTrue(pin.waitForExistence(timeout: 5))
        pin.tap()
        pin.typeText(Sample.pin)
        app.buttons["Continue"].tap()
        XCTAssertTrue(waitForText(app, "Settings", timeout: 5))

        let connect = app.buttons["Connect it to a system"]
        XCTAssertTrue(scrollUntilHittable(app, connect))
        XCTAssertGreaterThanOrEqual(connect.frame.height, 43.5)
        connect.tap()
        XCTAssertTrue(app.textFields["System address"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Connect"].exists)
        XCTAssertTrue(app.buttons["Cancel"].exists)
        let address = app.textFields["System address"]
        address.tap()
        address.typeText("http://example.invalid")
        app.buttons["Connect"].tap()
        XCTAssertTrue(waitForText(app, "Enter an address that starts with https://.", timeout: 3))
        app.buttons["Cancel"].tap()
        XCTAssertTrue(waitForText(app, "Settings", timeout: 5))
        let done = app.buttons["Done"]
        XCTAssertTrue(scrollUntilHittable(app, done))
        done.tap()
        XCTAssertTrue(waitForText(app, Words.visitorTitle, timeout: 5))
        XCTAssertTrue(app.staticTexts[Sample.company].exists)
    }

    func testThreeHundredCompaniesOpenAtTheHoursStep() {
        let app = launch(["--setup-reset", "--setup-companies", "300"])
        XCTAssertTrue(waitForText(app, Words.hoursTitle, timeout: 5))
        app.buttons["Back"].tap()
        XCTAssertTrue(waitForText(app, Words.bellsTitle))
        XCTAssertTrue(app.staticTexts[Sample.company].waitForExistence(timeout: 5))
        XCTAssertTrue(waitForAny(app, "No bell yet"))
    }

    func testHoursStepPointsBackToCompaniesAndBellsWhenCompanyHasNoBell() {
        let app = launch(["--setup-reset", "--setup-companies", "1", "--finder", "three"])
        XCTAssertTrue(waitForText(app, Words.hoursTitle))
        XCTAssertTrue(app.staticTexts["No company has a bell yet."].waitForExistence(timeout: 3))
        let goToBells = app.buttons["Companies and bells"]
        XCTAssertTrue(scrollUntilHittable(app, goToBells))
        goToBells.tap()
        XCTAssertTrue(waitForText(app, Words.bellsTitle))

        findBells(app, suffix: "hours-bells")
        XCTAssertTrue(waitForText(app, "Bell A", timeout: 5))
        let choose = app.buttons["Choose bell for Northwind Studio"]
        XCTAssertTrue(scrollUntilHittable(app, choose))
        let bell = app.buttons["Bell A"]
        openMenu(app, choose, expecting: bell)
        bell.tap()
        XCTAssertTrue(waitForValue(choose, "Bell A"))
        app.buttons["Continue"].tap()
        XCTAssertTrue(waitForText(app, Words.hoursTitle))
        XCTAssertFalse(app.staticTexts["No company has a bell yet."].exists)
        app.terminate()
    }

    // MARK: Hours, PIN and finish

    func testHoursClosedDatesPINAndReady() {
        let app = launch(["--setup-reset", "--setup-companies", "1"])
        XCTAssertTrue(waitForText(app, Words.hoursTitle, timeout: 5))
        let finish = app.buttons["Finish"]
        XCTAssertTrue(finish.waitForExistence(timeout: 3))
        XCTAssertFalse(finish.isEnabled)
        XCTAssertFalse(app.staticTexts["Monday 9:00 to 17:00"].exists, "offered hours are not saved yet")

        let offer = app.buttons["Add Monday, 9:00 to 17:00"]
        XCTAssertTrue(offer.waitForExistence(timeout: 3))
        XCTAssertGreaterThanOrEqual(offer.frame.height, 43.5)
        offer.tap()
        XCTAssertTrue(waitForText(app, "Monday 9:00 to 17:00"))
        XCTAssertFalse(app.buttons["Add Monday, 9:00 to 17:00"].exists)

        let fromPicker = setupPicker(app, id: "setup-from", label: "From")
        XCTAssertTrue(scrollUntilHittable(app, fromPicker), "from time picker not reachable")
        XCTAssertGreaterThanOrEqual(fromPicker.frame.height, 43.5)
        let toPicker = setupPicker(app, id: "setup-to", label: "To")
        XCTAssertTrue(scrollUntilHittable(app, toPicker), "to time picker not reachable")
        XCTAssertGreaterThanOrEqual(toPicker.frame.height, 43.5)

        let closedPicker = setupPicker(app, id: "setup-closed-date", label: "Closed date")
        XCTAssertTrue(scrollUntilHittable(app, closedPicker), "closed date picker not reachable")
        XCTAssertGreaterThanOrEqual(closedPicker.frame.height, 43.5)
        let closedDateText = todayText()
        let addClosed = app.buttons["Add closed date"]
        XCTAssertTrue(scrollUntilHittable(app, addClosed), "Add closed date not reachable")
        XCTAssertTrue(scrollAboveFooter(app, addClosed), "Add closed date is under the footer")
        addClosed.tap()
        let removeClosed = app.buttons["Remove closed date \(closedDateText)"]
        let deadline = Date().addingTimeInterval(5)
        var removeClosedExists = removeClosed.exists
        while !removeClosedExists && Date() < deadline {
            dragUp(app)
            removeClosedExists = removeClosed.exists
        }
        XCTAssertTrue(removeClosedExists, "The first tap should add the closed date. \(screenSummary(app))")
        XCTAssertTrue(scrollUntilHittable(app, addClosed), "Add closed date not reachable again")
        addClosed.tap()
        XCTAssertTrue(waitForText(app, "That date is already closed.", timeout: 5), screenSummary(app))

        enterPIN(app, "123456", suffix: "easy")
        XCTAssertTrue(waitForText(app, "Choose 6 numbers that are harder to guess."))
        enterPIN(app, "395827", again: "395828", suffix: "mismatch")
        XCTAssertTrue(waitForText(app, "The two PINs do not match. Type the same 6 numbers twice."))
        enterPIN(app, Sample.pin, suffix: "hours")
        XCTAssertTrue(
            waitForText(app, "PIN is set.", timeout: 5),
            "hours: missing PIN is set. \(screenSummary(app))"
        )

        XCTAssertTrue(finish.waitForExistence(timeout: 3))
        XCTAssertTrue(finish.isEnabled)
        finish.tap()
        XCTAssertTrue(waitForText(app, Words.readyTitle, timeout: 5))
        for line in [
            "To keep visitors in this app, turn on Guided Access in Settings > Accessibility.",
            "Then triple-click the top button when the front door opens.",
        ] {
            XCTAssertTrue(app.staticTexts[line].exists, "missing Guided Access line: \(line)")
        }
        let open = app.buttons["Open the front door"]
        XCTAssertTrue(open.waitForExistence(timeout: 3))
        XCTAssertGreaterThanOrEqual(open.frame.height, 43.5)
    }

    func testEmptyiPadSetUpReachesVisitorScreenAndReopensThere() {
        let time = mondayOpenTime()
        let app = launch(["--setup-reset", "--finder", "three", "--time", time])
        XCTAssertTrue(waitForText(app, Words.startTitle))
        app.buttons["Use it on its own"].tap()
        XCTAssertTrue(waitForText(app, Words.nameTitle))
        let name = app.textFields["Building name (needed)"]
        XCTAssertTrue(name.waitForExistence(timeout: 3))
        name.tap()
        waitForKeyboard(app, field: name)
        app.typeText(Sample.building)
        app.buttons["Continue"].tap()
        XCTAssertTrue(waitForText(app, Words.bellsTitle))

        findBells(app, suffix: "visitor")
        XCTAssertTrue(
            waitForText(app, "Bell A", timeout: 5),
            "visitor: missing Bell A. \(screenSummary(app))"
        )
        addCompany(app, named: Sample.company, whereToFind: Sample.whereToFind, suffix: "visitor")
        let choose = app.buttons["Choose bell for \(Sample.company)"]
        XCTAssertTrue(scrollUntilHittable(app, choose), "Choose bell not reachable")
        let bellA = app.buttons["Bell A"]
        openMenu(app, choose, expecting: bellA)
        XCTAssertTrue(bellA.waitForExistence(timeout: 3))
        bellA.tap()
        XCTAssertTrue(waitForValue(choose, "Bell A"))
        let next = app.buttons["Continue"]
        XCTAssertTrue(next.waitForExistence(timeout: 3))
        XCTAssertTrue(next.isEnabled)
        next.tap()
        XCTAssertTrue(waitForText(app, Words.hoursTitle), "missing hours step")

        let offer = app.buttons["Add Monday, 9:00 to 17:00"]
        XCTAssertTrue(offer.waitForExistence(timeout: 3))
        offer.tap()
        XCTAssertTrue(waitForText(app, "Monday 9:00 to 17:00"))
        enterPIN(app, Sample.pin, suffix: "visitor")
        XCTAssertTrue(
            waitForText(app, "PIN is set.", timeout: 5),
            "visitor: missing PIN is set. \(screenSummary(app))"
        )
        let finish = app.buttons["Finish"]
        XCTAssertTrue(finish.waitForExistence(timeout: 3))
        XCTAssertTrue(finish.isEnabled)
        finish.tap()
        XCTAssertTrue(waitForText(app, Words.readyTitle, timeout: 5))
        app.buttons["Open the front door"].tap()

        XCTAssertTrue(waitForText(app, Words.visitorTitle, timeout: 8))
        let card = app.buttons["Ring \(Sample.company), \(Sample.whereToFind)"]
        XCTAssertTrue(card.waitForExistence(timeout: 5), "missing company card on visitor screen")
        let logoPoint = app.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.06))
        logoPoint.tap()
        XCTAssertFalse(app.staticTexts["Enter your PIN"].waitForExistence(timeout: 1))
        logoPoint.press(forDuration: 5.1)
        XCTAssertTrue(app.staticTexts["Enter your PIN"].waitForExistence(timeout: 5))
        let pinEntry = app.secureTextFields["Enter your 6-number PIN"]
        XCTAssertTrue(pinEntry.waitForExistence(timeout: 3))
        pinEntry.tap()
        pinEntry.typeText("111111")
        app.buttons["Continue"].tap()
        XCTAssertTrue(app.staticTexts["Wrong PIN. 4 tries left."].waitForExistence(timeout: 3))
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.buttons["Ring \(Sample.company), \(Sample.whereToFind)"].waitForExistence(timeout: 3))
        logoPoint.press(forDuration: 5.1)
        XCTAssertTrue(app.staticTexts["Enter your PIN"].waitForExistence(timeout: 5))
        let correctPIN = app.secureTextFields["Enter your 6-number PIN"]
        correctPIN.tap()
        correctPIN.typeText(Sample.pin)
        app.buttons["Continue"].tap()
        XCTAssertTrue(app.staticTexts["Settings"].waitForExistence(timeout: 5))
        let building = app.textFields["Building name"]
        XCTAssertTrue(building.waitForExistence(timeout: 3))
        replaceText(building, with: "Harbour House East", app: app)
        app.buttons["Save name and look"].tap()
        XCTAssertTrue(waitForValue(building, "Harbour House East"))
        let done = app.buttons["Done"]
        XCTAssertTrue(scrollUntilHittable(app, done))
        done.tap()
        XCTAssertTrue(waitForText(app, "Harbour House East", timeout: 5))
        app.terminate()

        let relaunched = launch(["--time", time])
        XCTAssertTrue(waitForText(relaunched, Words.visitorTitle, timeout: 8))
        XCTAssertTrue(
            relaunched.buttons["Ring \(Sample.company), \(Sample.whereToFind)"].waitForExistence(timeout: 5)
        )
        XCTAssertFalse(relaunched.staticTexts[Words.startTitle].exists)

        let relaunchedLogo = relaunched.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.06))
        relaunchedLogo.press(forDuration: 5.1)
        XCTAssertTrue(relaunched.staticTexts["Enter your PIN"].waitForExistence(timeout: 5))
        for attempt in 0..<5 {
            let entry = relaunched.secureTextFields["Enter your 6-number PIN"]
            XCTAssertTrue(entry.waitForExistence(timeout: 3))
            entry.tap()
            entry.typeText("111111")
            relaunched.buttons["Continue"].tap()
            if attempt < 4 {
                XCTAssertTrue(relaunched.staticTexts["Wrong PIN. \(4 - attempt) tries left."].waitForExistence(timeout: 3))
            }
        }
        let waitMessage = relaunched.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Try again in ")).firstMatch
        XCTAssertTrue(waitMessage.waitForExistence(timeout: 3))
        XCTAssertFalse(relaunched.buttons["Continue"].isEnabled)
    }

    // MARK: Screenshots

    func testScreenshotSetupJourney() {
        for (suffix, orientation, _) in orientations {
            let app = launch(["--setup-reset", "--finder", "three"], orientation: orientation)
            openStepOne(app)
            XCTAssertTrue(app.textFields["Building name (needed)"].waitForExistence(timeout: 3))
            attachScreenshot(app, named: "setup-name-look-\(suffix)")

            let name = app.textFields["Building name (needed)"]
            name.tap()
            waitForKeyboard(app, field: name)
            app.typeText(Sample.building)
            app.buttons["Continue"].tap()
            XCTAssertTrue(waitForText(app, Words.bellsTitle))

            findBells(app, suffix: suffix)
            XCTAssertTrue(
                waitForText(app, "Bell A", timeout: 5),
                "\(suffix): missing Bell A. \(screenSummary(app))"
            )
            XCTAssertTrue(app.buttons["Test Bell A"].waitForExistence(timeout: 3))
            XCTAssertTrue(scrollUntilHittable(app, app.buttons["Test Bell A"]), "\(suffix): bells not reachable")
            attachScreenshot(app, named: "setup-bells-found-\(suffix)")

            let bellMenu = app.buttons["Bell for this company"]
            XCTAssertTrue(scrollUntilHittable(app, bellMenu), "\(suffix): bell menu not reachable")
            let bellA = app.buttons["Bell A"]
            openMenu(app, bellMenu, expecting: bellA)
            XCTAssertTrue(bellA.waitForExistence(timeout: 3), "\(suffix): missing Bell A in menu")
            bellA.tap()
            addCompany(app, named: Sample.company, whereToFind: Sample.whereToFind, suffix: suffix)
            addCompany(app, named: Sample.companyTwo, suffix: suffix)
            XCTAssertTrue(app.staticTexts[Sample.company].waitForExistence(timeout: 3))
            XCTAssertTrue(scrollUntilHittable(app, app.staticTexts["Companies"], up: false))
            attachScreenshot(app, named: "setup-companies-\(suffix)")

            let next = app.buttons["Continue"]
            XCTAssertTrue(next.waitForExistence(timeout: 3))
            XCTAssertTrue(next.isEnabled)
            next.tap()
            XCTAssertTrue(waitForText(app, Words.hoursTitle), "\(suffix): missing hours step")

            let offer = app.buttons["Add Monday, 9:00 to 17:00"]
            XCTAssertTrue(offer.waitForExistence(timeout: 3))
            offer.tap()
            XCTAssertTrue(waitForText(app, "Monday 9:00 to 17:00"))
            let tuesday = app.buttons["Add Tuesday, 9:00 to 17:00"]
            if tuesday.exists, tuesday.isHittable {
                tuesday.tap()
                XCTAssertTrue(waitForText(app, "Tuesday 9:00 to 17:00"))
            }
            XCTAssertTrue(
                scrollUntilHittable(app, app.staticTexts["Monday 9:00 to 17:00"]),
                "\(suffix): saved hours not reachable"
            )
            attachScreenshot(app, named: "setup-hours-\(suffix)")

            let pin = app.secureTextFields["PIN (6 numbers)"]
            XCTAssertTrue(scrollUntilHittable(app, pin), "\(suffix): PIN field not reachable")
            attachScreenshot(app, named: "setup-pin-\(suffix)")

            enterPIN(app, Sample.pin, suffix: suffix)
            XCTAssertTrue(waitForText(app, "PIN is set.", timeout: 5))
            let finish = app.buttons["Finish"]
            XCTAssertTrue(finish.waitForExistence(timeout: 3))
            XCTAssertTrue(finish.isEnabled)
            finish.tap()
            XCTAssertTrue(waitForText(app, Words.readyTitle, timeout: 5))
            XCTAssertTrue(app.buttons["Open the front door"].waitForExistence(timeout: 3))
            attachScreenshot(app, named: "setup-ready-\(suffix)")
            app.terminate()
        }
    }

    func testScreenshotSetupPickers() {
        for (suffix, orientation, _) in orientations {
            let timeApp = launch(["--setup-reset", "--setup-companies", "1"], orientation: orientation)
            XCTAssertTrue(waitForText(timeApp, Words.hoursTitle), "\(suffix): missing hours step")
            let from = setupPicker(timeApp, id: "setup-from", label: "From")
            XCTAssertTrue(scrollUntilHittable(timeApp, from), "\(suffix): From picker not reachable")
            XCTAssertTrue(scrollAboveFooter(timeApp, from), "\(suffix): From picker is under the footer")
            tapPicker(from)
            Thread.sleep(forTimeInterval: 1)
            XCTAssertTrue(waitForText(timeApp, Words.hoursTitle), "\(suffix): left the hours step")
            attachScreenshot(timeApp, named: "setup-time-picker-\(suffix)")
            timeApp.terminate()

            let dateApp = launch(["--setup-reset", "--setup-companies", "1"], orientation: orientation)
            XCTAssertTrue(waitForText(dateApp, Words.hoursTitle), "\(suffix): missing hours step")
            let closed = setupPicker(dateApp, id: "setup-closed-date", label: "Closed date")
            XCTAssertTrue(scrollUntilHittable(dateApp, closed), "\(suffix): closed date picker not reachable")
            XCTAssertTrue(scrollAboveFooter(dateApp, closed), "\(suffix): closed date picker is under the footer")
            tapPicker(closed)
            Thread.sleep(forTimeInterval: 1)
            XCTAssertTrue(waitForText(dateApp, Words.hoursTitle), "\(suffix): left the hours step")
            attachScreenshot(dateApp, named: "setup-closed-date-picker-\(suffix)")
            dateApp.terminate()
        }
    }

    func testScreenshotBellProblems() {
        let problems: [(name: String, mode: String, message: String)] = [
            ("locked", "locked", Words.locked),
            ("none", "none", Words.noneFound),
        ]
        for (suffix, orientation, _) in orientations {
            for problem in problems {
                let app = launch(["--setup-reset", "--finder", problem.mode], orientation: orientation)
                goToStepTwo(app, suffix: "\(problem.name)-\(suffix)")
                findBells(app, suffix: "\(problem.name)-\(suffix)")
                XCTAssertTrue(
                    waitForText(app, problem.message, timeout: 5),
                    "\(problem.name)-\(suffix): missing message. \(screenSummary(app))"
                )
                attachScreenshot(app, named: "setup-bells-\(problem.name)-\(suffix)")
                app.terminate()
            }
        }
    }
}
