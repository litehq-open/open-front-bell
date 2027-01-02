import XCTest
import UIKit

/// The pictures of Settings for the picture run: the seven pages upright and on its side with
/// the menu hidden, the open page list, and one open dropdown, all with the seeded four
/// companies and Harbour House. A second shape pictures the pages that change with 30
/// companies and the 40-letter building name: Overview, Companies, Bells, Building and the
/// open page list, upright and on its side. Every method starts with `testScreenshot`, so the
/// normal checks leave them out with IPAD_SCREENSHOTS=0.
@MainActor
final class SettingsPagesScreenshotUITests: XCTestCase {
    private enum Sample {
        static let pin = "395827"
        static let visitorTitle = "Who are you visiting?"
        static let bellsSubtitle = "Choose which bell rings for which company."
        static let longName = "Harbour House Executive Business Centre Group"
    }

    private struct Page {
        let id: String
        let name: String
        let value: String
        let shot: String
    }

    private static let pages: [Page] = [
        Page(id: "overview", name: "Overview", value: "Overview, 1 of 7", shot: "overview"),
        Page(id: "companies", name: "Companies", value: "Companies, 2 of 7", shot: "companies"),
        Page(id: "bells", name: "Bells", value: "Bells, 3 of 7", shot: "bells"),
        Page(
            id: "openingHours",
            name: "Opening hours",
            value: "Opening hours, 4 of 7",
            shot: "opening-hours"
        ),
        Page(id: "building", name: "Building", value: "Building, 5 of 7", shot: "building"),
        Page(id: "pin", name: "PIN", value: "PIN, 6 of 7", shot: "pin"),
        Page(id: "connection", name: "Connection", value: "Connection, 7 of 7", shot: "connection"),
    ]

    /// The four pages that change with the number of companies or the length of the name.
    /// Opening hours, PIN and Connection do not, so the 30-company shape does not picture them.
    private static let shapePages: [Page] = pages.filter { page in
        ["overview", "companies", "bells", "building"].contains(page.id)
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
    /// Hide menu choice, so every picture starts the same way. With `thirtyCompanies` it seeds
    /// 30 made-up companies (the last without a bell) and the 40-letter building name.
    private func launchSettings(
        orientation: UIDeviceOrientation = .portrait,
        thirtyCompanies: Bool = false
    ) -> XCUIApplication {
        var arguments = ["--seed-own-settings", "--finder", "three", "--time", mondayOpenTime(), "--setup-reset"]
        if thirtyCompanies {
            arguments += ["--setup-companies", "30", "--building-name", Sample.longName]
        }
        return launch(arguments, orientation: orientation)
    }

    /// Holds the logo and enters the PIN. On its side the logo is in the left panel at 32
    /// points from the corner, so 52 by 68 points is inside it whatever the top safe area is.
    private func openSettings(_ app: XCUIApplication, sideways: Bool = false) {
        waitForText(app, Sample.visitorTitle, "before holding the logo")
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

    /// On its side the side menu is shown first; hiding it gives the page the page button
    /// and the full width, as upright has.
    private func hideSideMenu(_ app: XCUIApplication) {
        press(
            app.buttons["hideMenu"], in: app,
            leadsTo: .gone(app.buttons["menu-overview"], "the side menu"),
            "Hide menu"
        )
    }

    // MARK: The seven pages

    func testScreenshotSettingsPagesUpright() {
        let app = launchSettings()
        openSettings(app)
        for page in Self.pages {
            if page.id != "overview" {
                goToPage(page.id, page.value, in: app, page.name)
            }
            waitFor(.pageTitle(page.name, in: app), in: app, "\(page.name) title")
            attachScreenshot(app, named: "settings-\(page.shot)-upright")
        }
        app.terminate()
    }

    func testScreenshotSettingsPagesSideways() {
        let app = launchSettings(orientation: .landscapeLeft)
        openSettings(app, sideways: true)
        hideSideMenu(app)
        for page in Self.pages {
            if page.id != "overview" {
                goToPage(page.id, page.value, in: app, page.name)
            }
            waitFor(.pageTitle(page.name, in: app), in: app, "\(page.name) title on its side")
            attachScreenshot(app, named: "settings-\(page.shot)-sideways")
        }
        app.terminate()
    }

    // MARK: The open page list

    func testScreenshotSettingsMenuUpright() {
        let app = launchSettings()
        openSettings(app)
        press(
            app.buttons["pageButton"], in: app,
            leadsTo: .shows(app.buttons["choice-connection"], "the page list"),
            "page list"
        )
        waitFor(.shows(app.buttons["choice-overview"], "the Overview choice"), in: app)
        attachScreenshot(app, named: "settings-menu-upright")
        app.terminate()
    }

    func testScreenshotSettingsMenuSideways() {
        let app = launchSettings(orientation: .landscapeLeft)
        openSettings(app, sideways: true)
        hideSideMenu(app)
        press(
            app.buttons["pageButton"], in: app,
            leadsTo: .shows(app.buttons["choice-connection"], "the page list"),
            "page list"
        )
        waitFor(.shows(app.buttons["choice-overview"], "the Overview choice"), in: app)
        attachScreenshot(app, named: "settings-menu-sideways")
        app.terminate()
    }

    // MARK: One open dropdown

    func testScreenshotSettingsDropdownUpright() {
        let app = launchSettings()
        openSettings(app)
        goToPage("bells", "Bells, 3 of 7", in: app)
        waitForText(app, Sample.bellsSubtitle, "Bells subtitle")
        let ring = app.buttons["ringLength"]
        reach(ring, in: app, "the ring length field")
        press(
            ring, in: app,
            leadsTo: .shows(app.buttons["choice-5"], "the ring length choices"),
            "ring length"
        )
        waitFor(.shows(app.buttons["choice-10"], "the longest ring length"), in: app)
        attachScreenshot(app, named: "settings-dropdown-upright")
        app.terminate()
    }

    func testScreenshotSettingsDropdownSideways() {
        let app = launchSettings(orientation: .landscapeLeft)
        openSettings(app, sideways: true)
        press(
            app.buttons["menu-bells"], in: app,
            leadsTo: .text(Sample.bellsSubtitle, in: app),
            "Bells"
        )
        let ring = app.buttons["ringLength"]
        reach(ring, in: app, "the ring length field on its side")
        press(
            ring, in: app,
            leadsTo: .shows(app.buttons["choice-5"], "the ring length choices"),
            "ring length"
        )
        waitFor(.shows(app.buttons["choice-10"], "the longest ring length"), in: app)
        attachScreenshot(app, named: "settings-dropdown-sideways")
        app.terminate()
    }

    // MARK: 30 companies and the 40-letter name

    private func waitForShapePage(_ page: Page, in app: XCUIApplication) {
        waitFor(.pageTitle(page.name, in: app), in: app, "\(page.name) title with 30 companies")
        switch page.id {
        case "overview":
            waitForText(app, "Look at this: 1 company has no bell", "Overview bells line with 30 companies")
        case "companies":
            waitForText(app, "Marlow Law", "Companies list with 30 companies")
        case "bells":
            waitFor(
                .shows(app.buttons["bellChoice-marlow-law"], "Marlow Law's bell field"),
                in: app,
                "Bells list with 30 companies"
            )
        case "building":
            waitFor(
                .value(of: app.textFields["Building name"], is: Sample.longName),
                in: app,
                "Building name with the 40-letter name"
            )
        default:
            break
        }
    }

    private func waitForThirtyCompanyMenu(in app: XCUIApplication) {
        waitFor(.shows(app.buttons["choice-connection"], "the page list"), in: app, "the page list with 30 companies")
        waitFor(.value(of: app.buttons["choice-overview"], is: "Look at 1 thing"), in: app, "Overview state with 30 companies")
        waitFor(.value(of: app.buttons["choice-companies"], is: "30 companies"), in: app, "Companies state with 30 companies")
        waitFor(.value(of: app.buttons["choice-bells"], is: "1 without a bell"), in: app, "Bells state with 30 companies")
        waitFor(
            .value(of: app.buttons["choice-building"], is: Sample.longName),
            in: app,
            "Building state with the 40-letter name"
        )
    }

    func testScreenshotSettingsShapeUpright() {
        let app = launchSettings(thirtyCompanies: true)
        openSettings(app)
        for page in Self.shapePages {
            if page.id != "overview" {
                goToPage(page.id, page.value, in: app, page.name)
            }
            waitForShapePage(page, in: app)
            attachScreenshot(app, named: "settings-\(page.shot)-upright-30")
        }
        goToPage("overview", "Overview, 1 of 7", in: app, "Overview")
        press(
            app.buttons["pageButton"], in: app,
            leadsTo: .shows(app.buttons["choice-connection"], "the page list"),
            "page list with 30 companies"
        )
        waitForThirtyCompanyMenu(in: app)
        attachScreenshot(app, named: "settings-menu-upright-30")
        app.terminate()
    }

    func testScreenshotSettingsShapeSideways() {
        let app = launchSettings(orientation: .landscapeLeft, thirtyCompanies: true)
        openSettings(app, sideways: true)
        hideSideMenu(app)
        for page in Self.shapePages {
            if page.id != "overview" {
                goToPage(page.id, page.value, in: app, page.name)
            }
            waitForShapePage(page, in: app)
            attachScreenshot(app, named: "settings-\(page.shot)-sideways-30")
        }
        goToPage("overview", "Overview, 1 of 7", in: app, "Overview")
        press(
            app.buttons["pageButton"], in: app,
            leadsTo: .shows(app.buttons["choice-connection"], "the page list"),
            "page list with 30 companies on its side"
        )
        waitForThirtyCompanyMenu(in: app)
        attachScreenshot(app, named: "settings-menu-sideways-30")
        app.terminate()
    }
}
