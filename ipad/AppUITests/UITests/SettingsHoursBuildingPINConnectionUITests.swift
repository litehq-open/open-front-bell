import XCTest
import UIKit

/// The Opening hours, Building, PIN and Connection pages of Settings: the week in one line,
/// seven day rows with a switch and the times, a second time on a day, closed dates in
/// words, the building preview and time zone, the new PIN twice, the connection on its own
/// and connected, and the pages at the largest text size, upright and on its side.
@MainActor
final class SettingsHoursBuildingPINConnectionUITests: XCTestCase {
    private enum Sample {
        static let pin = "395827"
        static let newPIN = "482915"
        static let visitorTitle = "Who are you visiting?"
        static let building = "Harbour House"
    }

    private enum Arguments {
        static let seed = ["--seed-own-settings", "--finder", "three"]
        static let accessibility = [
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
        ]
    }

    private struct Page {
        let id: String
        let name: String
        let buttonValue: String
        let subtitle: String
    }

    private enum Pages {
        static let overview = Page(
            id: "overview",
            name: "Overview",
            buttonValue: "Overview, 1 of 7",
            subtitle: "Is everything working?"
        )
        static let openingHours = Page(
            id: "openingHours",
            name: "Opening hours",
            buttonValue: "Opening hours, 4 of 7",
            subtitle: "Outside these hours visitors see that the door is closed."
        )
        static let building = Page(
            id: "building",
            name: "Building",
            buttonValue: "Building, 5 of 7",
            subtitle: "This is what visitors see first."
        )
        static let pin = Page(
            id: "pin",
            name: "PIN",
            buttonValue: "PIN, 6 of 7",
            subtitle: "Only people with this PIN can open the settings."
        )
        static let connection = Page(
            id: "connection",
            name: "Connection",
            buttonValue: "Connection, 7 of 7",
            subtitle: "Whether this iPad works on its own or with a connected system."
        )
    }

    private static let weekdays = ["mon", "tue", "wed", "thu", "fri", "sat", "sun"]

    // MARK: Helpers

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

    /// Starts with the seeded Harbour House door, four companies (one without a bell), a PIN
    /// and Monday to Friday hours, at Monday 10am. `--setup-reset` also clears the remembered
    /// Hide menu choice, so the first launch of a test is the same every time.
    private func launchSettings(
        _ extra: [String] = [],
        orientation: UIDeviceOrientation = .portrait
    ) -> XCUIApplication {
        let arguments = Arguments.seed + ["--time", mondayOpenTime()] + extra + ["--setup-reset"]
        return launch(arguments, orientation: orientation)
    }

    /// Holds the logo and enters the PIN. On its side the logo is in the left panel at 32
    /// points from the corner, so 52 by 68 points is inside it whatever the top safe area is.
    private func openSettings(_ app: XCUIApplication, sideways: Bool = false) {
        let point = sideways ? CGVector(dx: 0.051, dy: 0.088) : CGVector(dx: 0.08, dy: 0.06)
        app.coordinate(withNormalizedOffset: point).press(forDuration: 5.1)
        waitForText(app, "Enter your PIN", "after holding the logo")
        enter(Sample.pin, into: app.secureTextFields["Enter your 6-number PIN"], in: app, scrolling: true, "door PIN")
        press(app.buttons["Continue"], in: app, scrolling: true, leadsTo: .text("Overview", in: app), "Continue")
    }

    /// Opens the page list on the page button and chooses a page (the upright form).
    private func goToPage(_ page: Page, in app: XCUIApplication, _ label: String = "") {
        let button = app.buttons["pageButton"]
        let row = app.buttons["choice-\(page.id)"]
        press(button, in: app, leadsTo: .shows(row, "the \(page.id) choice"), label)
        press(row, in: app, leadsTo: .value(of: button, is: page.buttonValue), label)
    }

    /// Goes to a page by its side menu row on its side, or by the page button upright.
    private func goTo(_ page: Page, in app: XCUIApplication, _ label: String = "") {
        let menuRow = app.buttons["menu-\(page.id)"]
        if menuRow.exists {
            press(menuRow, in: app, leadsTo: .text(page.subtitle, in: app), label)
        } else {
            goToPage(page, in: app, label)
        }
    }

    /// A state that is there when the element's words are exactly `expected`.
    private func label(_ element: XCUIElement, is expected: String, _ name: String) -> ScreenState {
        ScreenState(name: "\(name) says \"\(expected)\"") {
            element.exists && element.label == expected
        }
    }

    /// A state that is there when the preview of the first screen is one element that says
    /// the building name.
    private func previewSays(_ preview: XCUIElement, _ name: String, _ what: String) -> ScreenState {
        ScreenState(name: "\(what) says \"\(name)\"") {
            preview.exists && preview.label.contains(name)
        }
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

    private func todayClosed() -> (stored: String, words: String) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let components = calendar.dateComponents([.year, .month, .day], from: Date())
        let stored = String(
            format: "%04d-%02d-%02d",
            components.year ?? 0,
            components.month ?? 0,
            components.day ?? 0
        )
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = .current
        formatter.dateFormat = "EEEE d MMMM"
        return (stored, formatter.string(from: Date()))
    }

    /// A choice in the open list that can be taken, is not the chosen one and has a different
    /// name from `current`. The list opens with the chosen row in the middle and the rows
    /// beside it can share its name (the zones of one offset do), so the list is scrolled a
    /// little at a time until a row with another name is in the open.
    private func otherChoice(in choices: XCUIElementQuery, notNamed current: String) -> XCUIElement? {
        var from = 0
        for _ in 0...15 {
            let count = choices.count
            var top: Int?
            var bottom: Int?
            var index = from
            while index < count {
                let choice = choices.element(boundBy: index)
                if choice.exists, choice.isHittable {
                    if top == nil { top = index }
                    bottom = index
                    if choice.isEnabled, !choice.isSelected, !choice.label.isEmpty, choice.label != current {
                        return choice
                    }
                } else if top != nil {
                    break
                }
                index += 1
            }
            guard let top, let bottom else { return nil }
            from = max(0, top - 1)
            // Drag from a row in the middle of the open part of the list, so the touch starts
            // inside the card and moves the list, not the page behind it.
            let grip = choices.element(boundBy: (top + bottom) / 2)
            let start = grip.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            let end = start.withOffset(CGVector(dx: 0, dy: -300))
            start.press(forDuration: 0.1, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.1)
            _ = standsStill(grip, limit: Limit.still * 4)
        }
        return nil
    }

    // MARK: Opening hours

    func testOpeningHoursWeekButtonSevenRowsFifteenMinuteStepsSecondTimeAndClosedDates() {
        let app = launchSettings()
        openSettings(app)
        goToPage(Pages.openingHours, in: app, "Opening hours page")
        waitForText(app, Pages.openingHours.subtitle, "Opening hours subtitle")

        // One button with the week in one line.
        let week = app.buttons["openingHoursWeek"]
        waitFor(.shows(week, "the week button"), in: app)
        waitFor(
            label(week, is: "Monday to Friday, 8:00am to 5:00pm", "the week button"),
            in: app,
            "the seeded week summary"
        )
        press(
            week, in: app, scrolling: true,
            leadsTo: label(week, is: "Monday to Friday, 9:00am to 5:00pm", "the week button"),
            "the week button"
        )

        // Seven rows, each with a switch and the times: Monday to Friday on at 9:00am to 5:00pm.
        for day in ["mon", "tue", "wed", "thu", "fri"] {
            let toggle = app.switches["daySwitch-\(day)"]
            waitFor(.shows(toggle, "the \(day) switch"), in: app)
            waitFor(.value(of: toggle, is: "1"), in: app, "\(day) is on")
            let from = app.buttons["dayFrom-\(day)-0"]
            let to = app.buttons["dayTo-\(day)-0"]
            waitFor(.shows(from, "the \(day) from time"), in: app)
            waitFor(.value(of: from, is: "9:00am"), in: app, "\(day) from")
            waitFor(.value(of: to, is: "5:00pm"), in: app, "\(day) to")
        }
        for day in ["sat", "sun"] {
            let toggle = app.switches["daySwitch-\(day)"]
            waitFor(.shows(toggle, "the \(day) switch"), in: app)
            waitFor(.value(of: toggle, is: "0"), in: app, "\(day) is off")
            waitFor(.shows(app.staticTexts["dayClosed-\(day)"], "the \(day) Closed line"), in: app)
            XCTAssertFalse(app.buttons["dayFrom-\(day)-0"].exists, "\(day) has no time while it is off")
        }

        // Times are chosen in steps of 15 minutes from the shared choice menu. The "Add another
        // time" form starts right after Monday's last time: 5:00pm to 6:00pm.
        let addDay = app.buttons["addHoursDay"]
        let addFrom = app.buttons["addHoursFrom"]
        let addTo = app.buttons["addHoursTo"]
        reach(addDay, in: app, "the add time day")
        waitFor(.value(of: addDay, is: "Monday"), in: app, "the add time day starts on Monday")
        waitFor(.value(of: addFrom, is: "5:00pm"), in: app, "the add time from starts after the last time")
        waitFor(.value(of: addTo, is: "6:00pm"), in: app, "the add time to")
        let sixFifteen = app.buttons["choice-18:15"]
        press(addTo, in: app, scrolling: true, leadsTo: .shows(sixFifteen, "the 6:15pm choice"), "the To menu")
        XCTAssertTrue(app.buttons["choice-18:00"].exists, "the chosen 6:00pm is in the list")
        XCTAssertTrue(sixFifteen.exists, "6:15pm is in the list")
        XCTAssertFalse(app.buttons["choice-18:07"].exists, "times come in steps of 15 minutes")
        press(sixFifteen, in: app, leadsTo: .value(of: addTo, is: "6:15pm"), "6:15pm")

        // A second time on a day stays possible.
        press(
            app.buttons["Add time"], in: app, scrolling: true,
            leadsTo: .shows(app.buttons["dayFrom-mon-1"], "the second Monday time"),
            "Add time"
        )
        waitFor(.value(of: app.buttons["dayFrom-mon-0"], is: "9:00am"), in: app, "Monday first from")
        waitFor(.value(of: app.buttons["dayTo-mon-0"], is: "5:00pm"), in: app, "Monday first to")
        waitFor(.value(of: app.buttons["dayFrom-mon-1"], is: "5:00pm"), in: app, "Monday second from")
        waitFor(.value(of: app.buttons["dayTo-mon-1"], is: "6:15pm"), in: app, "Monday second to")
        XCTAssertTrue(app.buttons["removeHours-mon-1"].exists, "the second Monday time can be removed")
        waitFor(
            label(week, is: "5 days a week", "the week button"),
            in: app,
            "the summary after Monday has two times"
        )

        // The day is chosen from the shared choice menu, and the suggested times follow it.
        press(addDay, in: app, scrolling: true, leadsTo: .shows(app.buttons["choice-sat"], "the Saturday choice"), "the day menu")
        press(app.buttons["choice-sat"], in: app, leadsTo: .value(of: addDay, is: "Saturday"), "choose Saturday")
        waitFor(.value(of: addFrom, is: "9:00am"), in: app, "Saturday's suggested from")
        waitFor(.value(of: addTo, is: "5:00pm"), in: app, "Saturday's suggested to")
        press(addDay, in: app, leadsTo: .shows(app.buttons["choice-tue"], "the Tuesday choice"), "the day menu again")
        press(app.buttons["choice-tue"], in: app, leadsTo: .value(of: addDay, is: "Tuesday"), "choose Tuesday")
        waitFor(.value(of: addFrom, is: "5:00pm"), in: app, "Tuesday's suggested from")
        waitFor(.value(of: addTo, is: "6:00pm"), in: app, "Tuesday's suggested to")

        // The switch turns a day on with 9:00am to 5:00pm, and off again.
        let saturday = app.switches["daySwitch-sat"]
        let saturdayClosed = app.staticTexts["dayClosed-sat"]
        press(
            saturday, in: app, scrolling: true,
            leadsTo: ScreenState(name: "Saturday is on with times") {
                (saturday.value as? String ?? "") == "1" && app.buttons["dayFrom-sat-0"].exists
            },
            "Saturday switch"
        )
        waitFor(.value(of: app.buttons["dayFrom-sat-0"], is: "9:00am"), in: app, "Saturday from")
        waitFor(.value(of: app.buttons["dayTo-sat-0"], is: "5:00pm"), in: app, "Saturday to")
        waitFor(.gone(saturdayClosed, "the Saturday Closed line"), in: app, "Saturday is open")
        press(
            saturday, in: app, scrolling: true,
            leadsTo: ScreenState(name: "Saturday is off again") {
                (saturday.value as? String ?? "") == "0" && app.staticTexts["dayClosed-sat"].exists
            },
            "Saturday switch off"
        )
        XCTAssertFalse(app.buttons["dayFrom-sat-0"].exists, "Saturday has no time while it is off")

        // Closed dates are written as a weekday and a date, and the same date is refused twice.
        let today = todayClosed()
        let addClosed = app.buttons["Add closed date"]
        press(
            addClosed, in: app, scrolling: true,
            leadsTo: .shows(app.staticTexts["closedDate-\(today.stored)"], "the closed date row"),
            "Add closed date"
        )
        let closedRow = app.staticTexts["closedDate-\(today.stored)"]
        waitFor(label(closedRow, is: today.words, "the closed date"), in: app, "the closed date in words")
        press(
            addClosed, in: app, scrolling: true,
            leadsTo: .text("That date is already closed.", in: app),
            "Add the same closed date again"
        )
        press(
            app.buttons["removeClosedDate-\(today.stored)"], in: app, scrolling: true,
            leadsTo: .gone(closedRow, "the closed date row"),
            "Remove closed date"
        )
        app.terminate()
    }

    // MARK: Building

    func testBuildingPreviewNameWordsNoticeAndTimeZoneWithTheSharedChoiceMenu() {
        let app = launchSettings()
        openSettings(app)
        goToPage(Pages.building, in: app, "Building page")
        waitForText(app, Pages.building.subtitle, "Building subtitle")

        let preview = app.descendants(matching: .any).matching(identifier: "buildingPreview").firstMatch
        waitFor(.shows(preview, "the preview of the first screen"), in: app)
        waitFor(previewSays(preview, Sample.building, "the preview"), in: app, "the preview starts with the building name")

        let color = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Color")).firstMatch
        waitFor(.shows(color, "the Color control"), in: app)

        let building = app.textFields["Building name"]
        waitFor(.value(of: building, is: Sample.building), in: app, "the building name field")
        enter(" Tower", into: building, in: app, scrolling: true, contains: true, "building name")
        waitFor(previewSays(preview, "Tower", "the preview"), in: app, "the preview follows the typed name")

        // A change of row: the time zone is chosen from the one shared choice menu, and the
        // typed words stay in their fields.
        let zone = app.buttons["timeZone"]
        reach(zone, in: app, "the time zone field")
        waitFor(.shows(zone, "the time zone field"), in: app)
        let zoneBefore = zone.value as? String ?? ""
        XCTAssertFalse(zoneBefore.isEmpty, "the time zone field shows the zone")
        let choices = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "choice-"))
        press(zone, in: app, leadsTo: .shows(choices.firstMatch, "the time zone choices"), "the time zone menu")
        let picked = otherChoice(in: choices, notNamed: zoneBefore)
        XCTAssertNotNil(picked, "a time zone other than the current one is in the open list")
        guard let picked else { return }
        let pickedName = picked.label
        press(picked, in: app, leadsTo: .value(of: zone, is: pickedName), "choose \(pickedName)")
        waitFor(.value(of: building, contains: "Tower"), in: app, "the typed building name after choosing a time zone")
        waitFor(previewSays(preview, "Tower", "the preview"), in: app, "the preview after choosing a time zone")
        XCTAssertTrue(app.textFields["Welcome words"].exists, "Welcome words is still on the page")
        XCTAssertTrue(app.textFields["Notice"].exists, "Notice is still on the page")

        // Save leaves the field and closes the keyboard, so the upright form, and its page
        // button, are back.
        pressWithoutAnswer(app.buttons["Save name and look"], in: app, "Save name and look")
        waitFor(.noKeyboard(in: app), in: app, "the keyboard after Save")

        // The new name is saved already, before leaving the page.
        let button = app.buttons["pageButton"]
        press(button, in: app, leadsTo: .shows(app.buttons["choice-building"], "the page list"), "page list")
        waitFor(.value(of: app.buttons["choice-building"], contains: "Tower"), in: app, "the saved building name")
        press(app.buttons["choice-pin"], in: app, leadsTo: .value(of: button, is: "PIN, 6 of 7"), "choose PIN")
        goToPage(Pages.building, in: app, "Building again")
        waitFor(.value(of: building, contains: "Tower"), in: app, "the building name after leaving the page")
        waitFor(.value(of: zone, is: pickedName), in: app, "the time zone after leaving the page")
        waitFor(previewSays(preview, "Tower", "the preview"), in: app, "the preview after leaving the page")
        app.terminate()
    }

    func testTypedBuildingTextIsSavedOnLeavingAFieldOnDoneAndOnLeavingThePage() {
        let app = launchSettings()
        openSettings(app)
        goToPage(Pages.building, in: app, "Building page")

        let building = app.textFields["Building name"]
        waitFor(.value(of: building, is: Sample.building), in: app, "the building name field")
        enter(" Tower", into: building, in: app, scrolling: true, contains: true, "building name")

        // Next leaves the field and moves to Welcome words.
        let welcome = app.textFields["Welcome words"]
        press(app.buttons["keyboardNext"], in: app, leadsTo: .typing(in: welcome, app), "Next after the building name")
        typeAtCursor("Welcome in", into: welcome, in: app, contains: true, "welcome words")

        // Next leaves Welcome words and moves to Notice.
        let notice = app.textFields["Notice"]
        press(app.buttons["keyboardNext"], in: app, leadsTo: .typing(in: notice, app), "Next after the welcome words")
        typeAtCursor("Please wait", into: notice, in: app, contains: true, "notice")

        // Done saves the notice.
        press(app.buttons["keyboardDone"], in: app, leadsTo: .noKeyboard(in: app), "Done after the notice")

        // Type more in the notice and leave the page with Back to the front door, without Done.
        enter(" now", into: notice, in: app, scrolling: true, contains: true, "notice again")
        press(
            app.buttons["backToFrontDoor"], in: app, scrolling: true,
            leadsTo: .text(Sample.visitorTitle, in: app),
            "back to the front door"
        )

        // Settings reads the saved set-up again, so the words were saved, not only shown.
        openSettings(app)
        goToPage(Pages.building, in: app, "Building again")
        waitFor(.value(of: building, contains: "Tower"), in: app, "the saved building name")
        waitFor(.value(of: welcome, contains: "Welcome in"), in: app, "the saved welcome words")
        waitFor(.value(of: notice, contains: "Please wait"), in: app, "the saved notice")
        waitFor(.value(of: notice, contains: "now"), in: app, "the notice typed before leaving the page")
        app.terminate()
    }

    // MARK: PIN

    func testPINPageTakesOnlyTheNewPINTwiceAndKeepsThePINRules() {
        let app = launchSettings()
        openSettings(app)
        goToPage(Pages.pin, in: app, "PIN page")
        waitForText(app, Pages.pin.subtitle, "PIN subtitle")

        let newPIN = app.secureTextFields["New 6-number PIN"]
        let confirmPIN = app.secureTextFields["Type the PIN again"]
        waitFor(.shows(newPIN, "the new PIN field"), in: app)
        waitFor(.shows(confirmPIN, "the second PIN field"), in: app)
        XCTAssertEqual(app.secureTextFields.count, 2, "the page asks only for the new PIN, twice")
        XCTAssertFalse(app.secureTextFields["Current PIN"].exists, "there is no current PIN field")

        // Typing the new PIN shows no strong password offer (#84).
        enter("123456", into: newPIN, in: app, scrolling: true, "new PIN")
        assertNoStrongPasswordOffer(in: app, "new PIN")

        // Next leaves the new PIN for the second field and Done closes the keyboard. With the
        // keyboard down the upright form, and its page button, are back.
        press(app.buttons["keyboardNext"], in: app, leadsTo: .typing(in: confirmPIN, app), "Next after the new PIN")
        press(app.buttons["keyboardDone"], in: app, leadsTo: .noKeyboard(in: app), "Done after the new PIN")

        // Nothing typed is lost by choosing another page and coming back.
        goToPage(Pages.overview, in: app, "Overview")
        goToPage(Pages.pin, in: app, "PIN again")
        XCTAssertFalse((newPIN.value as? String ?? "").isEmpty, "the typed new PIN is still in its field")

        // The two PINs must match.
        enter("654321", into: confirmPIN, in: app, scrolling: true, "second PIN")
        press(app.buttons["keyboardDone"], in: app, leadsTo: .noKeyboard(in: app), "Done after the second PIN")
        press(
            app.buttons["Change PIN"], in: app, scrolling: true,
            leadsTo: .text("The two PINs do not match. Type the same 6 numbers twice.", in: app),
            "Change PIN with two different PINs"
        )

        // The PIN rules are the same as in the set-up.
        enter("123456", into: newPIN, in: app, scrolling: true, "easy new PIN")
        enter("123456", into: confirmPIN, in: app, scrolling: true, "easy second PIN")
        press(app.buttons["keyboardDone"], in: app, leadsTo: .noKeyboard(in: app), "Done after the easy PIN")
        press(
            app.buttons["Change PIN"], in: app, scrolling: true,
            leadsTo: .text("Choose 6 numbers that are harder to guess.", in: app),
            "Change PIN to an easy PIN"
        )

        // A new PIN that keeps the rules is saved, and the old PIN no longer opens Settings.
        enter(Sample.newPIN, into: newPIN, in: app, scrolling: true, "new PIN")
        assertNoStrongPasswordOffer(in: app, "new PIN again")
        enter(Sample.newPIN, into: confirmPIN, in: app, scrolling: true, "new PIN again")
        press(app.buttons["keyboardDone"], in: app, leadsTo: .noKeyboard(in: app), "Done after the new PIN")
        press(
            app.buttons["Change PIN"], in: app, scrolling: true,
            leadsTo: .gone(app.staticTexts["Choose 6 numbers that are harder to guess."], "the PIN message"),
            "Change PIN"
        )

        press(
            app.buttons["backToFrontDoor"], in: app, scrolling: true,
            leadsTo: .text(Sample.visitorTitle, in: app),
            "back to the front door"
        )
        holdLogo(in: app)
        enter(Sample.pin, into: app.secureTextFields["Enter your 6-number PIN"], in: app, "old PIN")
        press(app.buttons["Continue"], in: app, leadsTo: .text("Wrong PIN. 4 tries left.", in: app), "old PIN is refused")
        enter(Sample.newPIN, into: app.secureTextFields["Enter your 6-number PIN"], in: app, "new PIN")
        press(app.buttons["Continue"], in: app, leadsTo: .text("Overview", in: app), "the new PIN opens Settings")
        app.terminate()
    }

    // MARK: Connection

    func testConnectionOnItsOwnAndConnectedShowsReadOnlyPagesAndWhereToChangeThem() {
        // On its own.
        let app = launchSettings()
        openSettings(app)
        goToPage(Pages.connection, in: app, "Connection page")
        waitForText(app, Pages.connection.subtitle, "Connection subtitle")
        waitFor(
            label(app.staticTexts["connectionState"], is: "Works on its own", "the connection state"),
            in: app,
            "own state"
        )
        waitFor(
            label(app.staticTexts["connectionStateLine"], is: "Everything is kept on this iPad.", "the connection line"),
            in: app,
            "own line"
        )
        waitFor(.enabled(app.buttons["Connect it to a system"], "Connect it to a system"), in: app)
        waitForText(app, "App version", "App version")
        let version = app.staticTexts["settingsVersion"]
        reach(version, in: app, "the app version")
        waitFor(.shows(version, "the app version"), in: app)
        XCTAssertNotNil(
            version.label.range(of: #"^Version 1\.0 \(build [0-9]+\)$"#, options: .regularExpression),
            version.label
        )
        app.terminate()

        // Connected: the pages the system decides are readable and say where to change them.
        let connected = launch(["--connected-pretend"])
        waitForText(connected, Sample.visitorTitle, "connected visitor screen")
        holdLogo(in: connected)
        enter(Sample.pin, into: connected.secureTextFields["Enter your 6-number PIN"], in: connected, "door PIN")
        press(connected.buttons["Continue"], in: connected, leadsTo: .text("Overview", in: connected), "Continue")
        goToPage(Pages.connection, in: connected, "Connection page")
        waitFor(
            label(connected.staticTexts["connectionState"], is: "Connected", "the connection state"),
            in: connected,
            "connected state"
        )
        waitFor(
            label(
                connected.staticTexts["connectionStateLine"],
                is: "Companies, bells, hours and building come from the system. Change them there.",
                "the connection line"
            ),
            in: connected,
            "connected line"
        )
        waitFor(.shows(connected.buttons["Disconnect from this system"], "Disconnect from this system"), in: connected)
        waitFor(.shows(connected.buttons["Update now"], "Update now"), in: connected)

        goToPage(Pages.openingHours, in: connected, "Opening hours page")
        waitForText(connected, "Opening hours come from the system. Change them there.", "Opening hours read only note")
        let week = connected.buttons["openingHoursWeek"]
        waitFor(label(week, is: "Monday to Sunday, all day", "the week button"), in: connected, "connected week summary")
        XCTAssertFalse(week.isEnabled, "the week button is read only when connected")
        let mondaySwitch = connected.switches["daySwitch-mon"]
        waitFor(.shows(mondaySwitch, "the Monday switch"), in: connected)
        XCTAssertFalse(mondaySwitch.isEnabled, "the switch is read only when connected")
        let mondayFrom = connected.buttons["dayFrom-mon-0"]
        waitFor(.value(of: mondayFrom, is: "12:00am"), in: connected, "connected Monday from")
        XCTAssertFalse(mondayFrom.isEnabled, "the from time is read only when connected")
        XCTAssertFalse(connected.buttons["Add time"].isEnabled, "Add time is read only when connected")
        XCTAssertFalse(connected.buttons["Add closed date"].isEnabled, "Add closed date is read only when connected")

        goToPage(Pages.building, in: connected, "Building page")
        waitForText(connected, "Name and look come from the system. Change them there.", "Building read only note")
        let building = connected.textFields["Building name"]
        waitFor(.value(of: building, is: Sample.building), in: connected, "the connected building name")
        XCTAssertFalse(building.isEnabled, "the building name is read only when connected")
        let zone = connected.buttons["timeZone"]
        waitFor(.shows(zone, "the time zone field"), in: connected)
        XCTAssertFalse(zone.isEnabled, "the time zone is read only when connected")
        XCTAssertFalse(connected.buttons["Save name and look"].isEnabled, "Save is read only when connected")
        connected.terminate()
    }

    // MARK: Upright, on its side and the largest text size

    func testPagesWorkUprightAndOnItsSide() {
        for orientation in [UIDeviceOrientation.portrait, .landscapeLeft] {
            let sideways = orientation == .landscapeLeft
            let app = launchSettings(orientation: orientation)
            openSettings(app, sideways: sideways)
            waitForText(app, "Overview", "Overview title in orientation \(orientation.rawValue)")

            goTo(Pages.openingHours, in: app, "Opening hours in orientation \(orientation.rawValue)")
            waitForText(app, Pages.openingHours.subtitle, "Opening hours subtitle")
            waitFor(
                label(app.buttons["openingHoursWeek"], is: "Monday to Friday, 8:00am to 5:00pm", "the week button"),
                in: app,
                "the week button"
            )
            for day in Self.weekdays {
                waitFor(.shows(app.switches["daySwitch-\(day)"], "the \(day) switch"), in: app)
            }
            waitFor(.value(of: app.buttons["dayFrom-mon-0"], is: "8:00am"), in: app, "Monday from")
            waitFor(.value(of: app.buttons["dayTo-mon-0"], is: "5:00pm"), in: app, "Monday to")
            let mondayFrom = app.buttons["dayFrom-mon-0"]
            let mondayTo = app.buttons["dayTo-mon-0"]
            let removeMonday = app.buttons["removeHours-mon-0"]
            reach(removeMonday, in: app, "Remove Monday")
            waitFor(.shows(removeMonday, "Remove Monday"), in: app)
            XCTAssertLessThan(
                abs(removeMonday.frame.midY - mondayFrom.frame.midY),
                6,
                "Remove is on the same line as the Monday times (\(orientation.rawValue))"
            )
            XCTAssertGreaterThan(
                removeMonday.frame.minX,
                mondayTo.frame.maxX,
                "Remove is at the right of the Monday times (\(orientation.rawValue))"
            )

            goTo(Pages.building, in: app, "Building in orientation \(orientation.rawValue)")
            waitForText(app, Pages.building.subtitle, "Building subtitle")
            let preview = app.descendants(matching: .any).matching(identifier: "buildingPreview").firstMatch
            waitFor(previewSays(preview, Sample.building, "the preview"), in: app, "the preview")
            waitFor(.value(of: app.textFields["Building name"], is: Sample.building), in: app, "the building name")
            waitFor(.shows(app.textFields["Welcome words"], "Welcome words"), in: app)
            waitFor(.shows(app.textFields["Notice"], "Notice"), in: app)
            waitFor(.shows(app.buttons["timeZone"], "the time zone field"), in: app)

            goTo(Pages.pin, in: app, "PIN in orientation \(orientation.rawValue)")
            waitForText(app, Pages.pin.subtitle, "PIN subtitle")
            waitFor(.shows(app.secureTextFields["New 6-number PIN"], "the new PIN field"), in: app)
            waitFor(.shows(app.secureTextFields["Type the PIN again"], "the second PIN field"), in: app)
            waitFor(.shows(app.buttons["Change PIN"], "Change PIN"), in: app)

            goTo(Pages.connection, in: app, "Connection in orientation \(orientation.rawValue)")
            waitForText(app, Pages.connection.subtitle, "Connection subtitle")
            waitFor(.shows(app.staticTexts["connectionState"], "the connection state"), in: app)
            waitFor(.shows(app.buttons["Connect it to a system"], "Connect it to a system"), in: app)
            waitFor(.shows(app.staticTexts["settingsVersion"], "the app version"), in: app)
            app.terminate()
        }
    }

    func testLargestTextSizeOnItsSideReachesEveryControlOnMyPages() {
        let app = launchSettings(Arguments.accessibility, orientation: .landscapeLeft)
        openSettings(app, sideways: true)
        let button = app.buttons["pageButton"]
        let next = app.buttons["nextPage"]
        waitFor(.value(of: button, is: "Overview, 1 of 7"), in: app, "the page button at the largest text size")

        // The arrows in the top bar go through the pages without opening the page list.
        for value in ["Companies, 2 of 7", "Bells, 3 of 7", "Opening hours, 4 of 7"] {
            press(next, in: app, leadsTo: .value(of: button, is: value), "arrow after to \(value)")
        }
        waitForText(app, Pages.openingHours.subtitle, "Opening hours subtitle")
        reach(app.buttons["openingHoursWeek"], in: app, "the week button at the largest text size")
        reach(app.switches["daySwitch-sun"], in: app, "the Sunday switch at the largest text size")
        reach(app.buttons["dayFrom-mon-0"], in: app, "Monday from at the largest text size")
        reach(app.buttons["dayTo-mon-0"], in: app, "Monday to at the largest text size")
        reach(app.buttons["removeHours-mon-0"], in: app, "Remove Monday at the largest text size")
        reach(app.buttons["addHoursDay"], in: app, "the day menu at the largest text size")
        reach(app.buttons["addHoursFrom"], in: app, "the from menu at the largest text size")
        reach(app.buttons["addHoursTo"], in: app, "the to menu at the largest text size")
        reach(app.buttons["Add time"], in: app, "Add time at the largest text size")
        reach(app.buttons["settings-closed-date"], in: app, "the closed date picker at the largest text size")
        reach(app.buttons["Add closed date"], in: app, "Add closed date at the largest text size")

        press(next, in: app, leadsTo: .value(of: button, is: "Building, 5 of 7"), "arrow after to Building")
        waitForText(app, Pages.building.subtitle, "Building subtitle")
        let preview = app.descendants(matching: .any).matching(identifier: "buildingPreview").firstMatch
        waitFor(.shows(preview, "the preview at the largest text size"), in: app)
        let window = app.windows.firstMatch.frame
        XCTAssertTrue(
            preview.frame.minY >= window.minY && preview.frame.maxY <= window.maxY,
            "the preview of the first screen is in the window at the largest text size"
        )
        reach(app.textFields["Building name"], in: app, "Building name at the largest text size")
        let color = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Color")).firstMatch
        reach(color, in: app, "Color at the largest text size")
        reach(app.textFields["Welcome words"], in: app, "Welcome words at the largest text size")
        reach(app.textFields["Notice"], in: app, "Notice at the largest text size")
        reach(app.buttons["timeZone"], in: app, "the time zone field at the largest text size")
        reach(app.buttons["Save name and look"], in: app, "Save name and look at the largest text size")

        press(next, in: app, leadsTo: .value(of: button, is: "PIN, 6 of 7"), "arrow after to PIN")
        waitForText(app, Pages.pin.subtitle, "PIN subtitle")
        reach(app.secureTextFields["New 6-number PIN"], in: app, "the new PIN field at the largest text size")
        reach(app.secureTextFields["Type the PIN again"], in: app, "the second PIN field at the largest text size")
        reach(app.buttons["Change PIN"], in: app, "Change PIN at the largest text size")

        press(next, in: app, leadsTo: .value(of: button, is: "Connection, 7 of 7"), "arrow after to Connection")
        waitForText(app, Pages.connection.subtitle, "Connection subtitle")
        reach(app.buttons["Connect it to a system"], in: app, "Connect it to a system at the largest text size")
        reach(app.staticTexts["settingsVersion"], in: app, "the app version at the largest text size")
        app.terminate()
    }
}
