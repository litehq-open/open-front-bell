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
        static let phone = "555 0100"
    }

    private let orientations: [(suffix: String, orientation: UIDeviceOrientation, landscape: Bool)] = [
        ("upright", .portrait, false),
        ("sideways", .landscapeLeft, true),
    ]

    // MARK: Helpers

    private func label(_ suffix: String, _ words: String) -> String { "\(suffix): \(words)" }

    private func openStepOne(_ app: XCUIApplication) {
        waitForText(app, Words.startTitle)
        press(app.buttons["Use it on its own"], in: app, leadsTo: .text(Words.nameTitle, in: app))
    }

    private func goToStepTwo(_ app: XCUIApplication, suffix: String) {
        openStepOne(app)
        let name = app.textFields["Building name (needed)"]
        enter(Sample.building, into: name, in: app, scrolling: true, label(suffix, "building name"))
        press(app.buttons["Continue"], in: app, leadsTo: .text(Words.bellsTitle, in: app), label(suffix, "Continue"))
    }

    /// Returns what the empty password field held before typing.
    @discardableResult
    private func findBells(_ app: XCUIApplication, leadsTo state: ScreenState, suffix: String) -> String {
        let email = app.textFields["Bell account email"]
        enter(Sample.email, into: email, in: app, scrolling: true, label(suffix, "email"))

        let password = app.secureTextFields["Bell account password"]
        waitFor(.shows(password, "the password field"), in: app, suffix)
        let emptyValue = password.value as? String ?? ""
        enter(Sample.password, into: password, in: app, scrolling: true, label(suffix, "password"))

        let find = app.buttons["Find bells"]
        waitFor(.enabled(find, "Find bells"), in: app, suffix)
        press(find, in: app, scrolling: true, leadsTo: state, label(suffix, "Find bells"))
        return emptyValue
    }

    @discardableResult
    private func findThreeBells(_ app: XCUIApplication, suffix: String) -> String {
        let testA = app.buttons["Test Bell A"]
        let emptyValue = findBells(app, leadsTo: .shows(testA, "Test Bell A"), suffix: suffix)
        waitForText(app, "Bell A", suffix)
        return emptyValue
    }

    private func addCompany(_ app: XCUIApplication, named name: String, whereToFind: String? = nil, phone: String? = nil, suffix: String) {
        let field = app.textFields["Company name (needed)"]
        enter(name, into: field, in: app, scrolling: true, label(suffix, "company name"))
        if let whereToFind {
            let whereField = app.textFields["Where to find them"]
            enter(whereToFind, into: whereField, in: app, scrolling: true, label(suffix, "where to find them"))
            waitFor(.value(of: field, is: name), in: app, label(suffix, "company name after where to find them"))
        }
        if let phone {
            let phoneField = app.textFields["Company phone"]
            enter(phone, into: phoneField, in: app, scrolling: true, label(suffix, "company phone"))
            waitFor(.value(of: phoneField, is: phone), in: app, label(suffix, "company phone"))
        }
        let add = app.buttons["Add company"]
        waitFor(.enabled(add, "Add company"), in: app, suffix)
        // The app empties the field only when it has added the company.
        press(add, in: app, scrolling: true, leadsTo: .value(of: field, is: ""), label(suffix, "Add company"))
        reach(app.staticTexts[name], in: app, upFirst: true, label(suffix, "the added company \(name)"))
    }

    /// Opens the menu, presses the bell and waits until the menu names it.
    private func choose(_ bell: String, from menu: XCUIElement, in app: XCUIApplication, _ label: String) {
        let item = app.buttons[bell]
        press(menu, in: app, scrolling: true, leadsTo: .shows(item, "the menu entry \(bell)"), label)
        press(item, in: app, leadsTo: .value(of: menu, is: bell), label)
    }

    /// A PIN field says it takes a one-time code, so iPadOS never offers its own strong password
    /// over it. The offer is the system's "Fill Strong Password" button, with the identifier
    /// `GenerateStrongPasswordButton`; it shows in the app or in the system's own window.
    private func assertNoStrongPasswordOffer(
        in app: XCUIApplication,
        _ label: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let offer = NSPredicate(
            format: "identifier == %@ OR label == %@",
            "GenerateStrongPasswordButton",
            "Fill Strong Password"
        )
        let inApp = app.descendants(matching: .any).matching(offer).firstMatch
        XCTAssertFalse(
            inApp.exists,
            "\(label): the app offers a strong password over the PIN field",
            file: file, line: line
        )
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let inSystem = springboard.descendants(matching: .any).matching(offer).firstMatch
        XCTAssertFalse(
            inSystem.exists,
            "\(label): the system offers a strong password over the PIN field",
            file: file, line: line
        )
    }

    private func enterPIN(
        _ app: XCUIApplication,
        _ value: String,
        again confirm: String? = nil,
        leadsTo message: String = "PIN is set.",
        suffix: String
    ) {
        let pin = app.secureTextFields["PIN (6 numbers)"]
        enter(value, into: pin, in: app, scrolling: true, label(suffix, "first PIN"))
        // The cursor is in the PIN field now: the strong password offer must not be there.
        assertNoStrongPasswordOffer(in: app, label(suffix, "first PIN"))
        let again = app.secureTextFields["Type the PIN again"]
        enter(confirm ?? value, into: again, in: app, scrolling: true, label(suffix, "second PIN"))
        press(app.buttons["Set PIN"], in: app, scrolling: true, leadsTo: .text(message, in: app), label(suffix, "Set PIN"))
    }

    private func addMonday(_ app: XCUIApplication, suffix: String) {
        let offer = app.buttons["Add Monday, 9:00 to 17:00"]
        press(offer, in: app, scrolling: true, leadsTo: .text("Monday 9:00 to 17:00", in: app), label(suffix, "Monday"))
    }

    private func finishAndOpenTheDoor(_ app: XCUIApplication, suffix: String) {
        press(app.buttons["Finish"], in: app, leadsTo: .text(Words.readyTitle, in: app), label(suffix, "Finish"))
        let open = app.buttons["Open the front door"]
        press(open, in: app, leadsTo: .text(Words.visitorTitle, in: app), label(suffix, "open the door"))
    }

    /// Sets up a door with one company and no bell, and opens it.
    private func openDoorWithoutBells(_ app: XCUIApplication, suffix: String) {
        goToStepTwo(app, suffix: suffix)
        let skip = app.buttons["Skip bells for now"]
        press(skip, in: app, scrolling: true, leadsTo: .text("You can add bells later.", in: app), suffix)
        addCompany(app, named: Sample.company, suffix: suffix)
        press(app.buttons["Continue"], in: app, leadsTo: .text(Words.hoursTitle, in: app), suffix)
        addMonday(app, suffix: suffix)
        enterPIN(app, Sample.pin, suffix: suffix)
        finishAndOpenTheDoor(app, suffix: suffix)
    }

    private func enterDoorPIN(_ app: XCUIApplication, _ value: String, leadsTo words: String, _ label: String = "") {
        enter(value, into: app.secureTextFields["Enter your 6-number PIN"], in: app, label)
        press(app.buttons["Continue"], in: app, leadsTo: .text(words, in: app), label)
    }

    private func openSettings(_ app: XCUIApplication) {
        holdLogo(in: app)
        enterDoorPIN(app, Sample.pin, leadsTo: "Overview")
    }

    /// Opens the page list on the page button and chooses a page. `value` is the page
    /// button's new words, for example "Building, 5 of 7".
    private func goToPage(_ id: String, _ value: String, in app: XCUIApplication, _ label: String = "") {
        let button = app.buttons["pageButton"]
        let row = app.buttons["choice-\(id)"]
        press(button, in: app, leadsTo: .shows(row, "the \(id) choice"), label)
        press(row, in: app, leadsTo: .value(of: button, is: value), label)
    }

    private func openConnect(_ app: XCUIApplication) {
        let connect = app.buttons["Connect it to a system"]
        let address = app.textFields["System address"]
        press(connect, in: app, scrolling: true, leadsTo: .shows(address, "the system address field"))
        waitForText(app, Words.connectTitle)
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

    /// Opens the picker by its words on the left, and waits for the iPad's own picker.
    private func openPicker(_ element: XCUIElement, in app: XCUIApplication, _ label: String) {
        reach(element, in: app, label)
        let width = element.frame.width
        let offset = CGVector(dx: width > 100 ? min(0.5, 50 / width) : 0.5, dy: 0.5)
        let picker = app.datePickers.firstMatch
        press(element, in: app, at: offset, leadsTo: .shows(picker, "the picker"), label)
        XCTAssertTrue(standsStill(picker), "\(label): the picker did not stand still")
        waitForText(app, Words.hoursTitle, label)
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
        waitForText(app, Words.startTitle)
        let useButton = app.buttons["Use it on its own"]
        let connectButton = app.buttons["Connect it to a system"]
        waitFor(.shows(useButton, "Use it on its own"), in: app)
        XCTAssertTrue(connectButton.exists)
        XCTAssertGreaterThanOrEqual(useButton.frame.height, 43.5)
        XCTAssertGreaterThanOrEqual(connectButton.frame.height, 43.5)

        openConnect(app)
        XCTAssertFalse(app.buttons["Use it on its own"].exists)
        enter("http://system.example", into: app.textFields["System address"], in: app)
        let refused = "Enter an address that starts with https://."
        press(app.buttons["Connect"], in: app, scrolling: true, leadsTo: .text(refused, in: app))
        let cancel = app.buttons["Cancel"]
        waitFor(.shows(cancel, "Cancel"), in: app)
        XCTAssertGreaterThanOrEqual(cancel.frame.height, 43.5)
        press(cancel, in: app, scrolling: true, leadsTo: .text(Words.startTitle, in: app))

        press(useButton, in: app, leadsTo: .text(Words.nameTitle, in: app))
        waitForText(app, "Step 1 of 3")
        waitFor(.shows(app.textFields["Building name (needed)"], "the building name field"), in: app)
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
        openConnect(app)
        enter("system.example", into: app.textFields["System address"], in: app)
        let code = app.staticTexts["Code 731204"]
        press(app.buttons["Connect"], in: app, scrolling: true, leadsTo: .shows(code, "the code"))
        XCTAssertGreaterThanOrEqual(code.frame.height, 50)
        waitForText(app, "Enter this code in your system to approve this iPad.")
        XCTAssertFalse(app.buttons["Open approval page"].exists)
        press(app.buttons["Cancel"], in: app, scrolling: true, leadsTo: .text(Words.startTitle, in: app))

        let approved = launch(["--setup-reset", "--connect-approve-page"])
        openConnect(approved)
        enter("system.example", into: approved.textFields["System address"], in: approved)
        let page = approved.buttons["Open approval page"]
        press(approved.buttons["Connect"], in: approved, scrolling: true, leadsTo: .shows(page, "the approval button"))
        press(approved.buttons["Cancel"], in: approved, scrolling: true, leadsTo: .text(Words.startTitle, in: approved))
    }

    func testConnectedSettingsAreReadOnlyAndDisconnectWaitsForPIN() {
        let app = launch(["--connected-pretend"])
        waitForText(app, Words.visitorTitle)
        holdLogo(in: app)
        XCTAssertFalse(app.buttons["Disconnect from this system"].exists)
        enterDoorPIN(app, Sample.pin, leadsTo: "Overview")
        goToPage("building", "Building, 5 of 7", in: app)
        XCTAssertFalse(app.textFields["Building name"].isEnabled)
        goToPage("companies", "Companies, 2 of 7", in: app)
        let edit = app.buttons["Edit Harbour Legal"]
        XCTAssertTrue(edit.exists)
        XCTAssertFalse(edit.isEnabled)
        goToPage("openingHours", "Opening hours, 4 of 7", in: app)
        let addTime = app.buttons["Add time"]
        XCTAssertTrue(addTime.exists)
        XCTAssertFalse(addTime.isEnabled)
        goToPage("connection", "Connection, 7 of 7", in: app)
        let disconnect = app.buttons["Disconnect from this system"]
        XCTAssertTrue(disconnect.exists)
        let alert = app.alerts["Disconnect from this system?"]
        press(disconnect, in: app, scrolling: true, leadsTo: .shows(alert, "the question"))
        press(app.alerts.buttons["Disconnect"], in: app, leadsTo: .text(Words.startTitle, in: app))
    }

    func testCheckEverythingSaysTheFactsBehindThePINAndSettingsEndsWithTheVersion() {
        let app = launch(["--connected-pretend"])
        waitForText(app, Words.visitorTitle, "connected visitor screen")
        XCTAssertFalse(app.buttons["Check everything"].exists)
        holdLogo(in: app)
        enterDoorPIN(app, Sample.pin, leadsTo: "Overview")

        goToPage("connection", "Connection, 7 of 7", in: app)
        let version = app.staticTexts["settingsVersion"]
        reach(version, in: app, "the Settings version")
        waitFor(.shows(version, "the Settings version"), in: app)
        let versionWords = version.label
        XCTAssertNotNil(
            versionWords.range(of: #"^Version 1\.0 \(build [0-9]+\)$"#, options: .regularExpression), versionWords)

        goToPage("overview", "Overview, 1 of 7", in: app)
        let checkEverything = app.buttons["Check everything"]
        press(checkEverything, in: app, scrolling: true, leadsTo: .text("No bell: Harbour Legal", in: app))
        XCTAssertTrue(app.staticTexts[versionWords].exists)
        XCTAssertTrue(app.staticTexts["1 company"].exists)
        XCTAssertTrue(app.staticTexts["A PIN is set"].exists)
        XCTAssertTrue(app.staticTexts["No visitor details are waiting"].exists)
        XCTAssertFalse(app.buttons["Ring a test"].exists)
        let checkAgain = app.buttons["Check again"]
        press(
            app.buttons["Back"], in: app,
            leadsTo: ScreenState(name: "the self-check closed and Settings is available") {
                !checkAgain.exists && checkEverything.exists && checkEverything.isEnabled
            }
        )
        app.terminate()
    }

    func testConnectedWithoutSettingsShowsTheWaitingScreen() {
        let app = launch(["--connected-waiting"])
        let title = "Connected. Waiting for the settings."
        waitForText(app, title, "connected waiting screen")
        XCTAssertFalse(app.staticTexts[Words.startTitle].exists)
        let again = app.buttons["Try again"]
        waitFor(.shows(again, "Try again"), in: app)
        XCTAssertGreaterThanOrEqual(again.frame.height, 43.5)
        pressWithoutAnswer(again, in: app, "try again")
        XCTAssertTrue(app.staticTexts[title].exists)
    }

    func testConnectionBlockIsBehindThePINAndConnectedSettingsFindBells() {
        let app = launch(["--connected-pretend", "--finder", "three"])
        waitForText(app, Words.visitorTitle, "connected visitor screen")
        holdLogo(in: app)
        let pin = app.secureTextFields["Enter your 6-number PIN"]
        waitFor(.shows(pin, "the PIN field"), in: app)
        XCTAssertFalse(app.staticTexts["Connection"].exists)
        enter(Sample.pin, into: pin, in: app)
        press(app.buttons["Continue"], in: app, leadsTo: .text("Overview", in: app))
        goToPage("connection", "Connection, 7 of 7", in: app)
        waitForText(app, "Connection", "the Connection block")
        XCTAssertTrue(app.staticTexts["System: system.example"].exists)
        XCTAssertTrue(app.staticTexts["Door: Harbour House"].exists)
        XCTAssertTrue(app.staticTexts["Details: None waiting"].exists)
        waitForText(app, "Bells: No bells found yet", "the initial bell status")
        waitFor(.shows(app.buttons["Update now"], "Update now"), in: app)

        goToPage("bells", "Bells, 3 of 7", in: app)
        let email = app.textFields["Bell account email"]
        XCTAssertTrue(email.isEnabled)
        enter(Sample.email, into: email, in: app, scrolling: true)
        let password = app.secureTextFields["Bell account password"]
        enter(Sample.password, into: password, in: app, scrolling: true)
        press(
            app.buttons["Find bells"], in: app, scrolling: true,
            leadsTo: .text("Bells found: Bell A, Bell B, Bell C", in: app),
            "find connected bells"
        )
        waitForText(app, "Bells found: Bell A, Bell B, Bell C", "the found bells")
        goToPage("connection", "Connection, 7 of 7", in: app)
        waitForText(app, "Bells: All 3 bells can be reached", "reachable bell status")
        goToPage("companies", "Companies, 2 of 7", in: app)
        let edit = app.buttons["Edit Harbour Legal"]
        XCTAssertTrue(edit.exists)
        XCTAssertFalse(edit.isEnabled)
    }

    func testStepOneTimeZoneIsThisiPadAndSearchable() {
        let app = launch(["--setup-reset"])
        openStepOne(app)
        let timeZone = app.buttons["Time zone"]
        waitFor(.shows(timeZone, "Time zone"), in: app)
        XCTAssertEqual(timeZone.value as? String, timeZoneName(TimeZone.current.identifier))
        XCTAssertGreaterThanOrEqual(timeZone.frame.height, 43.5)

        press(timeZone, in: app, scrolling: true, leadsTo: .text("Choose a time zone", in: app))
        let search = app.textFields["Search time zones"]
        enter("Auckland", into: search, in: app)
        let choice = app.buttons.matching(NSPredicate(format: "label CONTAINS[c] %@", "Auckland")).firstMatch
        waitFor(.shows(choice, "the Auckland time zone"), in: app)
        XCTAssertGreaterThanOrEqual(choice.frame.height, 43.5)
        press(choice, in: app, leadsTo: .gone(search, "the list of time zones"))
        waitFor(.value(of: timeZone, is: timeZoneName("Pacific/Auckland")), in: app)
    }

    func testStepOneKeyboardKeepsFieldAndContinueVisible() {
        for (suffix, orientation, _) in orientations {
            let app = launch(["--setup-reset"], orientation: orientation)
            openStepOne(app)
            let field = app.textFields["Building name (needed)"]
            enter(Sample.building, into: field, in: app, scrolling: true, suffix)
            waitFor(.enabled(app.buttons["Continue"], "Continue"), in: app, suffix)
            XCTAssertTrue(standsStill(field), "\(suffix): the field did not stand still")
            XCTAssertTrue(standsStill(app.buttons["Continue"]), "\(suffix): Continue did not stand still")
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
            press(go, in: app, leadsTo: .text(Words.bellsTitle, in: app), suffix)
            app.terminate()
        }
    }

    func testNameIsSavedAndRelaunchGoesToStepTwo() {
        let app = launch(["--setup-reset"])
        openStepOne(app)
        enter(Sample.building, into: app.textFields["Building name (needed)"], in: app, scrolling: true)
        // Leave the app the way a person does before it is ended.
        XCUIDevice.shared.press(.home)
        XCTAssertTrue(isReached { app.state != .runningForeground }, "the app did not leave the screen")
        app.terminate()

        let relaunched = launch([])
        waitForText(relaunched, Words.bellsTitle)
        XCTAssertFalse(relaunched.staticTexts[Words.startTitle].exists)
        press(relaunched.buttons["Back"], in: relaunched, leadsTo: .text(Words.nameTitle, in: relaunched))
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
        let emptyValue = findBells(app, leadsTo: .text(message, in: app), suffix: mode)
        let password = app.secureTextFields["Bell account password"]
        waitFor(.shows(password, "the password field"), in: app, mode)
        XCTAssertEqual(
            password.value as? String ?? "",
            emptyValue,
            "\(mode): typed password should be cleared"
        )
        XCTAssertFalse(app.buttons["Test Bell A"].exists, "\(mode): should not list bells")
        XCTAssertTrue(app.buttons["Skip bells for now"].exists, "\(mode): missing skip button")
        app.terminate()
    }

    func testBellsFoundTestSkipAndCompanyBellMenu() {
        let app = launch(["--setup-reset", "--finder", "three"])
        goToStepTwo(app, suffix: "companies")
        let emptyValue = findThreeBells(app, suffix: "companies")
        let testA = app.buttons["Test Bell A"]
        XCTAssertTrue(app.buttons["Test Bell B"].exists)
        XCTAssertTrue(app.buttons["Test Bell C"].exists)
        XCTAssertGreaterThanOrEqual(testA.frame.height, 43.5)
        press(testA, in: app, scrolling: true, leadsTo: .text("It rang.", in: app))
        let password = app.secureTextFields["Bell account password"]
        XCTAssertEqual(
            password.value as? String ?? "",
            emptyValue,
            "Find bells should clear the typed password"
        )

        let skip = app.buttons["Skip bells for now"]
        press(skip, in: app, scrolling: true, leadsTo: .text("You can add bells later.", in: app))
        XCTAssertFalse(app.buttons["Test Bell A"].exists)
        press(app.buttons["Show bells"], in: app, scrolling: true, leadsTo: .shows(testA, "Test Bell A"))

        addCompany(app, named: Sample.company, suffix: "companies")
        waitForText(app, "No bell yet")

        let chooseOne = app.buttons["Choose bell for \(Sample.company)"]
        reach(chooseOne, in: app, "Choose bell")
        XCTAssertEqual(chooseOne.value as? String, "No bell yet")
        choose("Bell A", from: chooseOne, in: app, "first company")

        addCompany(app, named: Sample.companyTwo, suffix: "companies")
        let chooseTwo = app.buttons["Choose bell for \(Sample.companyTwo)"]
        let used = app.buttons["Bell A (used by \(Sample.company))"]
        press(chooseTwo, in: app, scrolling: true, leadsTo: .shows(used, "the bell in use"), "second company")
        XCTAssertFalse(used.isEnabled, "a bell in use should not be selectable")
        let bellB = app.buttons["Bell B"]
        XCTAssertTrue(bellB.exists)
        press(bellB, in: app, leadsTo: .value(of: chooseTwo, is: "Bell B"), "second company")

        let renames = app.buttons.matching(NSPredicate(format: "label == %@", "Rename"))
        XCTAssertEqual(renames.count, 2)
        let renameTwo = renames.element(boundBy: 1)
        let renameField = app.textFields["Rename company"]
        press(renameTwo, in: app, scrolling: true, leadsTo: .shows(renameField, "the rename field"))
        let addCompanyField = app.textFields["Company name (needed)"]
        XCTAssertTrue(addCompanyField.exists, "Add company field should remain separate from Rename")
        XCTAssertEqual(addCompanyField.value as? String, "", "Rename should not fill the Add company form")
        replaceText(in: renameField, with: Sample.companyRenamed, in: app, "rename")
        press(app.buttons["Save"], in: app, scrolling: true, leadsTo: .text(Sample.companyRenamed, in: app))
        XCTAssertFalse(app.staticTexts[Sample.companyTwo].exists)

        let removes = app.buttons.matching(NSPredicate(format: "label == %@", "Remove"))
        XCTAssertEqual(removes.count, 2)
        let removeTwo = removes.element(boundBy: 1)
        let alert = app.alerts["Remove \(Sample.companyRenamed)?"]
        press(removeTwo, in: app, scrolling: true, leadsTo: .shows(alert, "the remove question"))
        XCTAssertTrue(alert.staticTexts["Their bell can be used by another company."].exists)
        XCTAssertTrue(alert.buttons["Remove"].exists)
        XCTAssertTrue(alert.buttons["Cancel"].exists)
        press(alert.buttons["Cancel"], in: app, leadsTo: .gone(alert, "the remove question"))
        waitForText(app, Sample.companyRenamed, "Cancel should keep the company")

        press(removeTwo, in: app, scrolling: true, leadsTo: .shows(alert, "the remove question"), "after Cancel")
        press(alert.buttons["Remove"], in: app, leadsTo: .gone(alert, "the remove question"))
        waitForText(app, Sample.company)
        waitFor(.gone(app.staticTexts[Sample.companyRenamed], "the removed company"), in: app)
        XCTAssertTrue(app.staticTexts[Sample.company].exists)
    }

    func testSkippedBellsCanBeAddedAndTestedFromSettings() {
        let app = launch(["--setup-reset", "--finder", "three", "--time", mondayOpenTime()])
        openDoorWithoutBells(app, suffix: "settings-bells")
        openSettings(app)
        goToPage("bells", "Bells, 3 of 7", in: app)

        enter(Sample.email, into: app.textFields["Bell account email"], in: app, scrolling: true, "email")
        let password = app.secureTextFields["Bell account password"]
        enter(Sample.password, into: password, in: app, scrolling: true, "password")
        let find = app.buttons["Find bells"]
        waitFor(.enabled(find, "Find bells"), in: app)
        let another = app.buttons["Use another bell account"]
        press(find, in: app, scrolling: true, leadsTo: .shows(another, "Use another bell account"))
        waitFor(.gone(password, "the password field"), in: app)
        XCTAssertFalse(password.exists, "The account fields should clear after a successful find")

        let menu = app.buttons["Bell for \(Sample.company)"]
        let bell = app.buttons["Bell A"]
        let test = app.buttons["Test bell for \(Sample.company)"]
        press(menu, in: app, scrolling: true, leadsTo: .shows(bell, "the menu entry Bell A"))
        press(bell, in: app, leadsTo: .enabled(test, "Test bell"))
        press(test, in: app, scrolling: true, leadsTo: .text("It rang.", in: app))

        goToPage("overview", "Overview, 1 of 7", in: app)
        let checkEverything = app.buttons["Check everything"]
        press(checkEverything, in: app, scrolling: true, leadsTo: .text("Every company has a bell", in: app))
        XCTAssertTrue(app.staticTexts["1 company"].exists)
        XCTAssertTrue(app.staticTexts["Bell id bell-a"].exists)
        XCTAssertFalse(app.staticTexts["Ringing now."].exists, "A check must never ring")
        let ringTest = app.buttons["Ring a test"]
        let ringing = app.staticTexts["Ringing now."]
        press(ringTest, in: app, scrolling: true, leadsTo: .shows(ringing, "Ringing now."))
        press(app.buttons["Cancel"], in: app, leadsTo: .gone(ringing, "Ringing now."))
        waitFor(.shows(ringTest, "Ring a test"), in: app)
        XCTAssertFalse(ringing.exists)
        let checkAgain = app.buttons["Check again"]
        press(
            app.buttons["Back"], in: app,
            leadsTo: ScreenState(name: "the self-check closed and Settings is available") {
                !checkAgain.exists && checkEverything.exists && checkEverything.isEnabled
            }
        )
        app.terminate()
    }

    func testSettingsKeyboardNextAndDoneNavigation() {
        let app = launch(["--setup-reset", "--finder", "three", "--time", mondayOpenTime()])
        openDoorWithoutBells(app, suffix: "settings-keyboard")
        openSettings(app)
        goToPage("building", "Building, 5 of 7", in: app)

        let next = app.buttons["keyboardNext"]
        let done = app.buttons["keyboardDone"]
        let building = app.textFields["Building name"]
        enter(" Tower", into: building, in: app, scrolling: true, contains: true, "building")
        let welcome = app.textFields["Welcome words"]
        press(next, in: app, leadsTo: .typing(in: welcome, app), "Next after building")
        typeAtCursor("Welcome in", into: welcome, in: app, contains: true, "welcome")
        let notice = app.textFields["Notice"]
        press(next, in: app, leadsTo: .typing(in: notice, app), "Next after welcome")
        typeAtCursor("Please wait", into: notice, in: app, contains: true, "notice")
        press(done, in: app, leadsTo: .noKeyboard(in: app), "Done after notice")

        goToPage("companies", "Companies, 2 of 7", in: app)
        let company = app.textFields["Company name"]
        press(
            app.buttons["Add a company"], in: app, scrolling: true,
            leadsTo: .shows(company, "the new company fields"), "Add a company")
        enter("Sample company", into: company, in: app, scrolling: true, contains: true, "company")
        let location = app.textFields["Where to find them"]
        press(next, in: app, leadsTo: .typing(in: location, app), "Next after company")
        typeAtCursor("Front desk", into: location, in: app, contains: true, "location")
        let phone = app.textFields["Company phone"]
        press(next, in: app, leadsTo: .typing(in: phone, app), "Next after location")
        typeAtCursor("555 0100", into: phone, in: app, contains: true, "phone")
        press(done, in: app, leadsTo: .noKeyboard(in: app), "Done after phone")

        goToPage("pin", "PIN, 6 of 7", in: app)
        let newPIN = app.secureTextFields["New 6-number PIN"]
        enter("123456", into: newPIN, in: app, scrolling: true, "new PIN")
        // The cursor is in the PIN field now: the strong password offer must not be there.
        assertNoStrongPasswordOffer(in: app, "settings-keyboard: new PIN")
        let confirmPIN = app.secureTextFields["Type the PIN again"]
        press(next, in: app, leadsTo: .typing(in: confirmPIN, app), "Next after new PIN")
        typeAtCursor("654321", into: confirmPIN, in: app, "second PIN")
        assertNoStrongPasswordOffer(in: app, "settings-keyboard: second PIN")
        XCTAssertFalse((confirmPIN.value as? String ?? "").isEmpty)
        press(done, in: app, leadsTo: .noKeyboard(in: app), "Done after second PIN")
        app.terminate()
    }

    func testOwnSettingsCanOpenConnectAndReturnWithoutChangingVisitorSetup() {
        let app = launch(["--setup-reset", "--finder", "three", "--time", mondayOpenTime()])
        openDoorWithoutBells(app, suffix: "settings-connect")
        openSettings(app)
        goToPage("connection", "Connection, 7 of 7", in: app)

        let connect = app.buttons["Connect it to a system"]
        reach(connect, in: app, "connect")
        XCTAssertGreaterThanOrEqual(connect.frame.height, 43.5)
        openConnect(app)
        XCTAssertTrue(app.buttons["Connect"].exists)
        XCTAssertTrue(app.buttons["Cancel"].exists)
        enter("http://example.invalid", into: app.textFields["System address"], in: app)
        let refused = "Enter an address that starts with https://."
        press(app.buttons["Connect"], in: app, scrolling: true, leadsTo: .text(refused, in: app))
        press(app.buttons["Cancel"], in: app, scrolling: true, leadsTo: .pageTitle("Overview", in: app))
        press(app.buttons["backToFrontDoor"], in: app, scrolling: true, leadsTo: .text(Words.visitorTitle, in: app))
        XCTAssertTrue(app.staticTexts[Sample.company].exists)
    }

    func testThreeHundredCompaniesOpenAtTheHoursStep() {
        let app = launch(["--setup-reset", "--setup-companies", "300"])
        waitForText(app, Words.hoursTitle)
        press(app.buttons["Back"], in: app, leadsTo: .text(Words.bellsTitle, in: app))
        waitForText(app, Sample.company)
        waitFor(.named("No bell yet", in: app), in: app)
    }

    func testHoursStepPointsBackToCompaniesAndBellsWhenCompanyHasNoBell() {
        let app = launch(["--setup-reset", "--setup-companies", "1", "--finder", "three"])
        waitForText(app, Words.hoursTitle)
        waitForText(app, "No company has a bell yet.")
        let companyName = app.textFields["Company name (needed)"]
        let goToBells = app.buttons["Companies and bells"]
        press(goToBells, in: app, scrolling: true, leadsTo: .shows(companyName, "the companies step"))
        waitForText(app, Words.bellsTitle)

        findThreeBells(app, suffix: "hours-bells")
        choose("Bell A", from: app.buttons["Choose bell for \(Sample.company)"], in: app, "hours-bells")
        press(app.buttons["Continue"], in: app, leadsTo: .text(Words.hoursTitle, in: app))
        XCTAssertFalse(app.staticTexts["No company has a bell yet."].exists)
        app.terminate()
    }

    // MARK: Hours, PIN and finish

    func testHoursClosedDatesPINAndReady() {
        let app = launch(["--setup-reset", "--setup-companies", "1"])
        waitForText(app, Words.hoursTitle)
        let finish = app.buttons["Finish"]
        waitFor(.shows(finish, "Finish"), in: app)
        XCTAssertFalse(finish.isEnabled)
        XCTAssertFalse(app.staticTexts["Monday 9:00 to 17:00"].exists, "offered hours are not saved yet")

        let offer = app.buttons["Add Monday, 9:00 to 17:00"]
        waitFor(.shows(offer, "the Monday offer"), in: app)
        XCTAssertGreaterThanOrEqual(offer.frame.height, 43.5)
        addMonday(app, suffix: "hours")
        XCTAssertFalse(app.buttons["Add Monday, 9:00 to 17:00"].exists)

        let fromPicker = setupPicker(app, id: "setup-from", label: "From")
        reach(fromPicker, in: app, "from time picker")
        XCTAssertGreaterThanOrEqual(fromPicker.frame.height, 43.5)
        let toPicker = setupPicker(app, id: "setup-to", label: "To")
        reach(toPicker, in: app, "to time picker")
        XCTAssertGreaterThanOrEqual(toPicker.frame.height, 43.5)

        let closedPicker = setupPicker(app, id: "setup-closed-date", label: "Closed date")
        reach(closedPicker, in: app, "closed date picker")
        XCTAssertGreaterThanOrEqual(closedPicker.frame.height, 43.5)
        let closedDateText = todayText()
        let addClosed = app.buttons["Add closed date"]
        let removeClosed = app.buttons["Remove closed date \(closedDateText)"]
        press(addClosed, in: app, scrolling: true, leadsTo: .shows(removeClosed, "the closed date"), "first press")
        let alreadyClosed = "That date is already closed."
        press(addClosed, in: app, scrolling: true, leadsTo: .text(alreadyClosed, in: app), "second press")

        enterPIN(app, "123456", leadsTo: "Choose 6 numbers that are harder to guess.", suffix: "easy")
        enterPIN(
            app,
            "395827",
            again: "395828",
            leadsTo: "The two PINs do not match. Type the same 6 numbers twice.",
            suffix: "mismatch"
        )
        enterPIN(app, Sample.pin, suffix: "hours")

        waitFor(.enabled(finish, "Finish"), in: app)
        press(finish, in: app, leadsTo: .text(Words.readyTitle, in: app))
        for line in [
            "To keep visitors in this app, turn on Guided Access in Settings > Accessibility.",
            "Then triple-click the top button when the front door opens.",
        ] {
            XCTAssertTrue(app.staticTexts[line].exists, "missing Guided Access line: \(line)")
        }
        let open = app.buttons["Open the front door"]
        waitFor(.shows(open, "Open the front door"), in: app)
        XCTAssertGreaterThanOrEqual(open.frame.height, 43.5)
    }

    func testEmptyiPadSetUpReachesVisitorScreenAndReopensThere() {
        let time = mondayOpenTime()
        let app = launch(["--setup-reset", "--finder", "three", "--time", time])
        goToStepTwo(app, suffix: "visitor")
        findThreeBells(app, suffix: "visitor")
        addCompany(app, named: Sample.company, whereToFind: Sample.whereToFind, phone: Sample.phone, suffix: "visitor")
        XCTAssertTrue(app.staticTexts[Sample.phone].exists, "the added company should show its phone")
        choose("Bell A", from: app.buttons["Choose bell for \(Sample.company)"], in: app, "visitor")
        press(app.buttons["Continue"], in: app, leadsTo: .text(Words.hoursTitle, in: app))
        addMonday(app, suffix: "visitor")
        enterPIN(app, Sample.pin, suffix: "visitor")
        finishAndOpenTheDoor(app, suffix: "visitor")

        let card = app.buttons["Ring \(Sample.company), \(Sample.whereToFind)"]
        waitFor(.shows(card, "the company card"), in: app)
        XCTAssertTrue(standsStill(card))
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.06)).tap()
        XCTAssertFalse(app.staticTexts["Enter your PIN"].waitForExistence(timeout: Limit.absence))
        holdLogo(in: app)
        enterDoorPIN(app, "111111", leadsTo: "Wrong PIN. 4 tries left.")
        press(app.buttons["Cancel"], in: app, leadsTo: .shows(card, "the company card"))
        openSettings(app)
        goToPage("building", "Building, 5 of 7", in: app)
        let building = app.textFields["Building name"]
        waitFor(.value(of: building, is: Sample.building), in: app)
        replaceText(in: building, with: "Harbour House East", in: app)
        pressWithoutAnswer(app.buttons["Save name and look"], in: app, "save the name")
        waitFor(.value(of: building, is: "Harbour House East"), in: app)
        // The Building page previews the top of the first screen, so the new name is a text
        // there too. The visitor screen is not shown while Settings is open: its company card
        // is gone, and it has the new name in its header once Back to the front door is pressed.
        press(app.buttons["backToFrontDoor"], in: app, scrolling: true, leadsTo: .shows(card, "the company card"))
        waitFor(.text("Harbour House East", in: app), in: app, "the saved name on the visitor screen")
        app.terminate()

        let relaunched = launch(["--time", time])
        waitForText(relaunched, Words.visitorTitle)
        let sameCard = relaunched.buttons["Ring \(Sample.company), \(Sample.whereToFind)"]
        waitFor(.shows(sameCard, "the company card"), in: relaunched)
        XCTAssertFalse(relaunched.staticTexts[Words.startTitle].exists)

        holdLogo(in: relaunched)
        for left in [4, 3, 2, 1] {
            enterDoorPIN(relaunched, "111111", leadsTo: "Wrong PIN. \(left) tries left.", "\(left) left")
        }
        let waitMessage = relaunched.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Try again in ")).firstMatch
        enter("111111", into: relaunched.secureTextFields["Enter your 6-number PIN"], in: relaunched)
        press(relaunched.buttons["Continue"], in: relaunched, leadsTo: .shows(waitMessage, "the wait"))
        XCTAssertFalse(relaunched.buttons["Continue"].isEnabled)
    }

    // MARK: Screenshots

    func testScreenshotSetupJourney() {
        for (suffix, orientation, _) in orientations {
            let app = launch(["--setup-reset", "--finder", "three"], orientation: orientation)
            openStepOne(app)
            let name = app.textFields["Building name (needed)"]
            waitFor(.shows(name, "the building name field"), in: app, suffix)
            attachScreenshot(app, named: "setup-name-look-\(suffix)")

            enter(Sample.building, into: name, in: app, scrolling: true, suffix)
            press(app.buttons["Continue"], in: app, leadsTo: .text(Words.bellsTitle, in: app), suffix)

            findThreeBells(app, suffix: suffix)
            reach(app.buttons["Test Bell A"], in: app, "\(suffix): bells")
            attachScreenshot(app, named: "setup-bells-found-\(suffix)")

            choose("Bell A", from: app.buttons["Bell for this company"], in: app, "\(suffix): bell menu")
            addCompany(app, named: Sample.company, whereToFind: Sample.whereToFind, suffix: suffix)
            addCompany(app, named: Sample.companyTwo, suffix: suffix)
            // The company rows can be outside the visible accessibility tree after adding
            // the second company. Bring the first row into view before checking it.
            reach(app.staticTexts[Sample.company], in: app, upFirst: true, "\(suffix): first company remains in the list")
            reach(app.staticTexts["Companies"], in: app, upFirst: true, suffix)
            attachScreenshot(app, named: "setup-companies-\(suffix)")

            press(app.buttons["Continue"], in: app, leadsTo: .text(Words.hoursTitle, in: app), suffix)
            addMonday(app, suffix: suffix)
            let tuesday = app.buttons["Add Tuesday, 9:00 to 17:00"]
            press(tuesday, in: app, scrolling: true, leadsTo: .text("Tuesday 9:00 to 17:00", in: app), suffix)
            reach(app.staticTexts["Monday 9:00 to 17:00"], in: app, "\(suffix): saved hours")
            attachScreenshot(app, named: "setup-hours-\(suffix)")

            reach(app.secureTextFields["PIN (6 numbers)"], in: app, "\(suffix): PIN field")
            attachScreenshot(app, named: "setup-pin-\(suffix)")

            enterPIN(app, Sample.pin, suffix: suffix)
            press(app.buttons["Finish"], in: app, leadsTo: .text(Words.readyTitle, in: app), suffix)
            waitFor(.shows(app.buttons["Open the front door"], "Open the front door"), in: app, suffix)
            attachScreenshot(app, named: "setup-ready-\(suffix)")
            app.terminate()
        }
    }

    func testScreenshotSetupPickers() {
        for (suffix, orientation, _) in orientations {
            let timeApp = launch(["--setup-reset", "--setup-companies", "1"], orientation: orientation)
            waitForText(timeApp, Words.hoursTitle, suffix)
            openPicker(setupPicker(timeApp, id: "setup-from", label: "From"), in: timeApp, "\(suffix): From picker")
            attachScreenshot(timeApp, named: "setup-time-picker-\(suffix)")
            timeApp.terminate()

            let dateApp = launch(["--setup-reset", "--setup-companies", "1"], orientation: orientation)
            waitForText(dateApp, Words.hoursTitle, suffix)
            let closed = setupPicker(dateApp, id: "setup-closed-date", label: "Closed date")
            openPicker(closed, in: dateApp, "\(suffix): closed date picker")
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
                findBells(app, leadsTo: .text(problem.message, in: app), suffix: "\(problem.name)-\(suffix)")
                attachScreenshot(app, named: "setup-bells-\(problem.name)-\(suffix)")
                app.terminate()
            }
        }
    }
}
