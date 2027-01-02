import XCTest
import UIKit

/// The Settings frame: the seven pages, the side menu and its Hide menu choice, the page
/// button and arrows, Before and Next, swipes, the upright form at accessibility text sizes,
/// the Overview rows and the one choice menu used for the page list.
@MainActor
final class SettingsPagesUITests: XCTestCase {
    private enum Sample {
        static let pin = "395827"
        static let visitorTitle = "Who are you visiting?"
        static let longName = "Harbour House Executive Business Centre Group"
    }

    private enum Arguments {
        static let seed = ["--seed-own-settings", "--finder", "three"]
        static let accessibility = [
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXXXL",
        ]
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

    /// Starts with the seeded Harbour House door, four companies (one without a bell), a PIN
    /// and Monday to Friday hours, at Monday 10am. `--setup-reset` also clears the remembered
    /// Hide menu choice, so the first launch of a test is the same every time.
    private func launchSettings(
        _ extra: [String] = [],
        resetMenu: Bool = true,
        orientation: UIDeviceOrientation = .portrait
    ) -> XCUIApplication {
        var arguments = Arguments.seed + ["--time", mondayOpenTime()] + extra
        if resetMenu { arguments.append("--setup-reset") }
        return launch(arguments, orientation: orientation)
    }

    /// Holds the logo and enters the PIN. On its side the logo is in the left panel at 32
    /// points from the corner, so 52 by 68 points is inside it whatever the top safe area is.
    private func openSettings(_ app: XCUIApplication, sideways: Bool = false) {
        waitForText(app, "Who are you visiting?", "before holding the logo")
        let point = sideways ? CGVector(dx: 0.051, dy: 0.088) : CGVector(dx: 0.08, dy: 0.06)
        app.coordinate(withNormalizedOffset: point).press(forDuration: 5.1)
        waitForText(app, "Enter your PIN", "after holding the logo")
        enter(Sample.pin, into: app.secureTextFields["Enter your 6-number PIN"], in: app, scrolling: true, "door PIN")
        press(app.buttons["Continue"], in: app, scrolling: true, leadsTo: .pageTitle("Overview", in: app), "Continue")
    }

    /// Opens the page list on the page button and chooses a page. `value` is the page
    /// button's new words, for example "Bells, 3 of 7".
    private func goToPage(_ id: String, _ value: String, in app: XCUIApplication, _ label: String = "") {
        let button = app.buttons["pageButton"]
        let row = app.buttons["choice-\(id)"]
        press(button, in: app, leadsTo: .shows(row, "the \(id) choice"), label)
        press(row, in: app, leadsTo: .value(of: button, is: value), label)
    }

    private func swipe(_ app: XCUIApplication, fromX: CGFloat, toX: CGFloat, y: CGFloat) {
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: fromX, dy: y))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: toX, dy: y))
        start.press(forDuration: 0.05, thenDragTo: end)
    }

    // MARK: Tests

    func testEveryMenuRowOpensItsPageAndBackToTheFrontDoorIsOnEveryPage() {
        let app = launchSettings(orientation: .landscapeLeft)
        openSettings(app, sideways: true)

        let pages: [(id: String, name: String, state: String)] = [
            ("overview", "Overview", "Look at 1 thing"),
            ("companies", "Companies", "4 companies"),
            ("bells", "Bells", "1 without a bell"),
            ("openingHours", "Opening hours", "5 days a week"),
            ("building", "Building", "Harbour House"),
            ("pin", "PIN", "Set"),
            ("connection", "Connection", "Works on its own"),
        ]
        waitFor(.pageTitle("Overview", in: app), in: app, "Overview title")
        for page in pages {
            let row = app.buttons["menu-\(page.id)"]
            waitFor(.shows(row, "the \(page.name) menu row"), in: app)
            waitFor(.value(of: row, is: page.state), in: app, "\(page.name) state line")
        }
        XCTAssertTrue(app.buttons["backToFrontDoor"].exists, "Back to the front door on Overview")

        for page in pages.dropFirst() {
            press(
                app.buttons["menu-\(page.id)"], in: app,
                leadsTo: .pageTitle(page.name, in: app),
                page.name
            )
            XCTAssertTrue(app.buttons["backToFrontDoor"].exists, "Back to the front door on \(page.name)")
        }
        press(app.buttons["backToFrontDoor"], in: app, leadsTo: .text(Sample.visitorTitle, in: app), "back to the front door")
    }

    func testPageButtonAndArrowsMoveAndArrowsAreGreyAtTheEnds() {
        let app = launchSettings()
        openSettings(app)
        let button = app.buttons["pageButton"]
        let previous = app.buttons["previousPage"]
        let next = app.buttons["nextPage"]
        waitFor(.value(of: button, is: "Overview, 1 of 7"), in: app, "Overview on the page button")
        waitFor(.shows(previous, "the arrow before"), in: app)
        waitFor(.shows(next, "the arrow after"), in: app)
        XCTAssertFalse(previous.isEnabled, "there is no page before Overview")
        XCTAssertTrue(next.isEnabled, "there is a page after Overview")

        press(next, in: app, leadsTo: .value(of: button, is: "Companies, 2 of 7"), "arrow after")
        XCTAssertTrue(previous.isEnabled, "there is a page before Companies")
        press(previous, in: app, leadsTo: .value(of: button, is: "Overview, 1 of 7"), "arrow before")

        // The page list opens from the page button, says each page's state, and closes on a
        // tap outside without changing the page.
        press(button, in: app, leadsTo: .shows(app.buttons["choice-connection"], "the page list"), "page list")
        waitFor(.value(of: app.buttons["choice-overview"], is: "Look at 1 thing"), in: app, "Overview choice")
        waitFor(.value(of: app.buttons["choice-companies"], is: "4 companies"), in: app, "Companies choice")
        waitFor(.value(of: app.buttons["choice-bells"], is: "1 without a bell"), in: app, "Bells choice")
        waitFor(.value(of: app.buttons["choice-openingHours"], is: "5 days a week"), in: app, "Opening hours choice")
        waitFor(.value(of: app.buttons["choice-building"], is: "Harbour House"), in: app, "Building choice")
        waitFor(.value(of: app.buttons["choice-pin"], is: "Set"), in: app, "PIN choice")
        waitFor(.value(of: app.buttons["choice-connection"], is: "Works on its own"), in: app, "Connection choice")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.9)).tap()
        waitFor(.gone(app.buttons["choice-connection"], "the page list"), in: app, "tap outside the page list")
        XCTAssertEqual(button.value as? String, "Overview, 1 of 7", "a tap outside the page list changed the page")

        press(button, in: app, leadsTo: .shows(app.buttons["choice-connection"], "the page list again"), "page list again")
        press(app.buttons["choice-pin"], in: app, leadsTo: .value(of: button, is: "PIN, 6 of 7"), "choose PIN")
        XCTAssertTrue(next.isEnabled, "there is a page after PIN")
        press(next, in: app, leadsTo: .value(of: button, is: "Connection, 7 of 7"), "arrow after PIN")
        XCTAssertFalse(next.isEnabled, "there is no page after Connection")
        XCTAssertTrue(previous.isEnabled, "there is a page before Connection")
        press(previous, in: app, leadsTo: .value(of: button, is: "PIN, 6 of 7"), "arrow before from Connection")
        app.terminate()
    }

    func testBeforeAndNextAtPageEndsAndSwipeChangesPageExceptWhileTyping() {
        let app = launchSettings()
        openSettings(app)
        let button = app.buttons["pageButton"]
        waitFor(.value(of: button, is: "Overview, 1 of 7"), in: app, "Overview on the page button")
        XCTAssertFalse(app.buttons["beforePage"].exists, "there is no Before on the first page")
        let nextEnd = app.buttons["nextPageEnd"]
        press(nextEnd, in: app, scrolling: true, leadsTo: .value(of: button, is: "Companies, 2 of 7"), "Next at the end of Overview")

        let before = app.buttons["beforePage"]
        reach(before, in: app, "Before on Companies")
        waitFor(.shows(before, "Before on Companies"), in: app)
        XCTAssertEqual(before.label, "Before: Overview")
        let nextAfter = app.buttons["nextPageEnd"]
        reach(nextAfter, in: app, "Next on Companies")
        XCTAssertEqual(nextAfter.label, "Next: Bells")

        goToPage("connection", "Connection, 7 of 7", in: app)
        XCTAssertFalse(app.buttons["nextPageEnd"].exists, "there is no Next on the last page")
        press(app.buttons["beforePage"], in: app, scrolling: true, leadsTo: .value(of: button, is: "PIN, 6 of 7"), "Before at the end of Connection")

        swipe(app, fromX: 0.75, toX: 0.25, y: 0.5)
        waitFor(.value(of: button, is: "Connection, 7 of 7"), in: app, "swipe to the next page")
        swipe(app, fromX: 0.25, toX: 0.75, y: 0.5)
        waitFor(.value(of: button, is: "PIN, 6 of 7"), in: app, "swipe to the page before")

        goToPage("building", "Building, 5 of 7", in: app)
        let building = app.textFields["Building name"]
        enter(" Tower", into: building, in: app, scrolling: true, contains: true, "building while typing")
        swipe(app, fromX: 0.75, toX: 0.25, y: 0.13)
        XCTAssertFalse(
            isReached(within: Limit.absence) { (button.value as? String ?? "") != "Building, 5 of 7" },
            "a swipe while a field is being typed in must not change the page"
        )
        goToPage("pin", "PIN, 6 of 7", in: app)
        waitFor(.noKeyboard(in: app), in: app, "the keyboard after changing page")
        swipe(app, fromX: 0.75, toX: 0.25, y: 0.5)
        waitFor(.value(of: button, is: "Connection, 7 of 7"), in: app, "swipe after leaving the field")
        app.terminate()
    }

    func testMenuHidesShowsAndIsRemembered() {
        let app = launchSettings(orientation: .landscapeLeft)
        openSettings(app, sideways: true)
        let menuRow = app.buttons["menu-overview"]
        waitFor(.shows(menuRow, "the side menu"), in: app)
        waitFor(.shows(app.buttons["hideMenu"], "Hide menu"), in: app)
        XCTAssertFalse(app.buttons["showMenu"].exists, "Show menu is not there while the menu is shown")

        press(app.buttons["hideMenu"], in: app, leadsTo: .gone(menuRow, "the side menu"), "Hide menu")
        waitFor(.shows(app.buttons["showMenu"], "Show menu"), in: app)
        XCTAssertEqual(app.buttons["pageButton"].value as? String, "Overview, 1 of 7")
        XCTAssertFalse(app.buttons["beforePage"].exists, "no Before on the first page")
        let nextEnd = app.buttons["nextPageEnd"]
        reach(nextEnd, in: app, "Next at the end of Overview without the side menu")
        XCTAssertTrue(nextEnd.exists)

        press(app.buttons["showMenu"], in: app, leadsTo: .shows(menuRow, "the side menu"), "Show menu")
        waitFor(.gone(nextEnd, "the end navigation while the side menu is shown"), in: app)
        press(app.buttons["hideMenu"], in: app, leadsTo: .gone(menuRow, "the side menu again"), "Hide menu again")
        app.terminate()

        let relaunched = launchSettings(resetMenu: false, orientation: .landscapeLeft)
        openSettings(relaunched, sideways: true)
        XCTAssertFalse(relaunched.buttons["menu-overview"].exists, "the hidden menu should stay hidden after a new launch")
        waitFor(.shows(relaunched.buttons["showMenu"], "Show menu after relaunch"), in: relaunched)
        XCTAssertEqual(relaunched.buttons["pageButton"].value as? String, "Overview, 1 of 7")
        press(relaunched.buttons["showMenu"], in: relaunched, leadsTo: .shows(relaunched.buttons["menu-overview"], "the side menu"), "Show menu after relaunch")
        XCTAssertTrue(relaunched.buttons["hideMenu"].exists, "Hide menu is back with the side menu")
        relaunched.terminate()
    }

    func testSidewaysAtAccessibilityTextSizesUsesTheUprightForm() {
        let app = launchSettings(Arguments.accessibility, orientation: .landscapeLeft)
        openSettings(app, sideways: true)
        let button = app.buttons["pageButton"]
        waitFor(.value(of: button, is: "Overview, 1 of 7"), in: app, "the page button on its side at accessibility text sizes")
        XCTAssertFalse(app.buttons["menu-overview"].exists, "there is no side menu at accessibility text sizes")
        XCTAssertFalse(app.buttons["hideMenu"].exists, "there is no Hide menu at accessibility text sizes")
        XCTAssertFalse(app.buttons["showMenu"].exists, "there is no Show menu at accessibility text sizes")
        XCTAssertFalse(app.buttons["beforePage"].exists, "no Before on the first page")

        let nextEnd = app.buttons["nextPageEnd"]
        reach(nextEnd, in: app, "Next at the end of Overview at accessibility text sizes")
        press(nextEnd, in: app, leadsTo: .value(of: button, is: "Companies, 2 of 7"), "Next at accessibility text sizes")
        let before = app.buttons["beforePage"]
        reach(before, in: app, "Before on Companies at accessibility text sizes")
        XCTAssertEqual(before.label, "Before: Overview")
        XCTAssertTrue(app.buttons["backToFrontDoor"].exists, "Back to the front door at accessibility text sizes")
    }

    func testOverviewSaysWhatIsGoodOrNeedsALookAndItsButtonsOpenThePage() {
        let app = launchSettings()
        openSettings(app)
        waitForText(app, "Is everything working?", "Overview subtitle")
        waitForText(app, "Look at this: 1 company has no bell", "Bells line")
        waitForText(app, "Good: the bells answer", "Network line")
        waitForText(app, "Good: 5 days a week", "Opening hours line")
        waitForText(app, "Good: PIN is set", "PIN line")

        let button = app.buttons["pageButton"]
        press(app.buttons["overview-ring-test"], in: app, scrolling: true, leadsTo: .text("It rang.", in: app), "Ring a test")
        press(app.buttons["overview-bells-action"], in: app, scrolling: true, leadsTo: .value(of: button, is: "Bells, 3 of 7"), "Choose a bell")
        goToPage("overview", "Overview, 1 of 7", in: app)
        press(app.buttons["overview-pin-action"], in: app, scrolling: true, leadsTo: .value(of: button, is: "PIN, 6 of 7"), "PIN")
        goToPage("overview", "Overview, 1 of 7", in: app)
        press(app.buttons["overview-openingHours-action"], in: app, scrolling: true, leadsTo: .value(of: button, is: "Opening hours, 4 of 7"), "Opening hours")
    }

    // MARK: Seeded shapes: 1, 7 and 30 companies and the 40-letter name

    /// Opens the page list from the page button and checks the state lines each page says,
    /// then closes it with a tap outside. The side menu shows the same state lines on its side.
    private func checkPageList(
        in app: XCUIApplication,
        overview: String,
        companies: String,
        bells: String,
        building: String? = nil
    ) {
        let button = app.buttons["pageButton"]
        press(button, in: app, leadsTo: .shows(app.buttons["choice-connection"], "the page list"), "page list")
        waitFor(.value(of: app.buttons["choice-overview"], is: overview), in: app, "Overview state line")
        waitFor(.value(of: app.buttons["choice-companies"], is: companies), in: app, "Companies state line")
        waitFor(.value(of: app.buttons["choice-bells"], is: bells), in: app, "Bells state line")
        if let building {
            waitFor(.value(of: app.buttons["choice-building"], is: building), in: app, "Building state line")
        }
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.95, dy: 0.9)).tap()
        waitFor(.gone(app.buttons["choice-connection"], "the page list"), in: app, "tap outside the page list")
    }

    func testOneCompanySeedShowsSingularCountsAndEveryCompanyHasABell() {
        let app = launchSettings(["--setup-companies", "1"])
        openSettings(app)
        waitForText(app, "Good: every company has a bell", "Overview bells line with 1 company")
        checkPageList(in: app, overview: "Everything works", companies: "1 company", bells: "1 bell")
        goToPage("bells", "Bells, 3 of 7", in: app)
        waitFor(.shows(app.buttons["bellChoice-marlow-law"], "Marlow Law's bell field"), in: app, "Bells with 1 company")
        XCTAssertFalse(app.staticTexts["No bell yet"].exists, "the one company has a bell")
        XCTAssertTrue(app.buttons["testBell-marlow-law"].isEnabled, "the one company's Test button works")
        app.terminate()
    }

    func testSevenCompanySeedShowsTheCountsAndTheLastCompanyHasNoBell() {
        let app = launchSettings(["--setup-companies", "7"])
        openSettings(app)
        waitForText(app, "Look at this: 1 company has no bell", "Overview bells line with 7 companies")
        checkPageList(in: app, overview: "Look at 1 thing", companies: "7 companies", bells: "1 without a bell")
        goToPage("bells", "Bells, 3 of 7", in: app)
        let lastBell = app.buttons["bellChoice-alder-co"]
        reach(lastBell, in: app, "Alder & Co's bell field")
        waitFor(.value(of: lastBell, is: "No bell yet"), in: app, "Alder & Co has no bell")
        waitForText(app, "No bell yet", "Alder & Co's row says it has no bell")
        XCTAssertFalse(app.buttons["testBell-alder-co"].isEnabled, "Test is off for the company with no bell")
        app.terminate()
    }

    func testThirtyCompaniesAndLongBuildingNameShowTheirStateAndTheLastCompanyIsReached() {
        let app = launchSettings(["--setup-companies", "30", "--building-name", Sample.longName])
        openSettings(app)
        waitForText(app, "Look at this: 1 company has no bell", "Overview bells line with 30 companies")
        checkPageList(
            in: app,
            overview: "Look at 1 thing",
            companies: "30 companies",
            bells: "1 without a bell",
            building: Sample.longName
        )

        goToPage("building", "Building, 5 of 7", in: app)
        waitFor(
            .value(of: app.textFields["Building name"], is: Sample.longName),
            in: app,
            "the full 40-letter building name"
        )
        let preview = app.descendants(matching: .any).matching(identifier: "buildingPreview").firstMatch
        waitFor(.shows(preview, "the building preview"), in: app, "the preview")
        waitFor(
            ScreenState(name: "the preview says \"\(Sample.longName)\"") {
                preview.exists && preview.label.contains(Sample.longName)
            },
            in: app,
            "the preview with the long name"
        )

        goToPage("companies", "Companies, 2 of 7", in: app)
        let lastCompany = app.buttons["editCompany-silver-birch-spa"]
        reach(lastCompany, in: app, "the last company's Edit button")
        waitFor(.shows(lastCompany, "the last company's Edit button"), in: app, "the last company")
        waitForText(app, "Silver Birch Spa", "the last company's name")

        goToPage("bells", "Bells, 3 of 7", in: app)
        let lastBell = app.buttons["bellChoice-silver-birch-spa"]
        reach(lastBell, in: app, "Silver Birch Spa's bell field")
        waitFor(.value(of: lastBell, is: "No bell yet"), in: app, "the last company has no bell")
        XCTAssertFalse(app.buttons["testBell-silver-birch-spa"].isEnabled, "Test is off for the company with no bell")
        app.terminate()
    }
}
