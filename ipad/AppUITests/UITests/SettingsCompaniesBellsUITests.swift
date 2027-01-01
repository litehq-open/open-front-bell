import XCTest
import UIKit

/// The Companies and Bells pages: changing, adding and removing a company; each company's
/// bell from the shared choice menu with Test; how long a bell rings; typed text kept on
/// Done, on leaving a field, on choosing another row and on leaving the page; the largest
/// text size; upright and on its side; and the read-only words while connected.
@MainActor
final class SettingsCompaniesBellsUITests: XCTestCase {
    private enum Sample {
        static let pin = "395827"
        static let email = "bells@example.com"
        static let password = "sample-bell-account-password"
        static let visitorTitle = "Who are you visiting?"
        static let companiesSubtitle = "Choose Edit to change a company."
        static let bellsSubtitle = "Choose which bell rings for which company."
        static let phoneNote = "Visitors see it when nobody answers. Use the business number, not a person's."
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
        orientation: UIDeviceOrientation = .portrait
    ) -> XCUIApplication {
        launch(Arguments.seed + ["--time", mondayOpenTime()] + extra + ["--setup-reset"], orientation: orientation)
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

    /// Opens the page list on the page button and chooses a page. `value` is the page
    /// button's new words, for example "Bells, 3 of 7".
    private func goToPage(_ id: String, _ value: String, in app: XCUIApplication, _ label: String = "") {
        let button = app.buttons["pageButton"]
        let row = app.buttons["choice-\(id)"]
        press(button, in: app, leadsTo: .shows(row, "the \(id) choice"), label)
        press(row, in: app, leadsTo: .value(of: button, is: value), label)
    }

    /// Types the bell account and presses Find bells, which finds Bell A, Bell B and Bell C.
    private func findBells(_ app: XCUIApplication) {
        enter(Sample.email, into: app.textFields["Bell account email"], in: app, scrolling: true, "email")
        enter(Sample.password, into: app.secureTextFields["Bell account password"], in: app, scrolling: true, "password")
        let find = app.buttons["Find bells"]
        waitFor(.enabled(find, "Find bells"), in: app)
        press(
            find, in: app, scrolling: true,
            leadsTo: .shows(app.buttons["Use another bell account"], "Use another bell account"),
            "Find bells"
        )
    }

    // MARK: Companies

    func testEditACompanyChangesItsWordsInTheList() {
        let app = launchSettings()
        openSettings(app)
        goToPage("companies", "Companies, 2 of 7", in: app)
        waitForText(app, Sample.companiesSubtitle, "Companies subtitle")
        waitForText(app, "Marlow Law", "Marlow Law in the list")
        waitForText(app, "Level 1, Suite 2", "Marlow Law's place")

        press(
            app.buttons["Edit Marlow Law"], in: app, scrolling: true,
            leadsTo: .shows(app.textFields["Company name"], "the company fields"),
            "Edit Marlow Law"
        )
        let name = app.textFields["Company name"]
        waitFor(.value(of: name, is: "Marlow Law"), in: app, "the company name in the form")
        let whereField = app.textFields["Where to find them"]
        waitFor(.value(of: whereField, is: "Level 1, Suite 2"), in: app, "where to find them in the form")
        let phone = app.textFields["Company phone"]
        reach(phone, in: app, "the company phone field")
        replaceText(in: whereField, with: "Level 1, Suite 3", in: app, "the new place")
        press(
            app.buttons["companyDone"], in: app, scrolling: true,
            leadsTo: .gone(name, "the company fields"),
            "Done"
        )
        waitForText(app, "Level 1, Suite 3", "the new place in the list")
        XCTAssertFalse(app.staticTexts["Level 1, Suite 2"].exists, "the old place should be gone")
        waitFor(.shows(app.buttons["Edit Marlow Law"], "the Edit button back"), in: app)
    }

    func testAddACompanyAndRemoveIt() {
        let app = launchSettings()
        openSettings(app)
        goToPage("companies", "Companies, 2 of 7", in: app)

        press(
            app.buttons["Add a company"], in: app, scrolling: true,
            leadsTo: .shows(app.textFields["Company name"], "the new company fields"),
            "Add a company"
        )
        let name = app.textFields["Company name"]
        enter("Mason & Lee", into: name, in: app, scrolling: true, "the new company name")
        enter("Level 3, Suite 7", into: app.textFields["Where to find them"], in: app, scrolling: true, "where to find them")
        enter("555 0100", into: app.textFields["Company phone"], in: app, scrolling: true, "the company phone")
        waitForText(app, Sample.phoneNote, "the phone note")
        press(
            app.buttons["companyDone"], in: app, scrolling: true,
            leadsTo: .gone(name, "the new company fields"),
            "Done"
        )
        waitFor(.shows(app.staticTexts["Mason & Lee"], "the added company"), in: app)
        waitForText(app, "Level 3, Suite 7", "the added company's place")
        waitForText(app, "555 0100", "the added company's phone")

        press(
            app.buttons["Edit Mason & Lee"], in: app, scrolling: true,
            leadsTo: .shows(app.textFields["Company name"], "Mason & Lee's fields"),
            "Edit Mason & Lee"
        )
        waitFor(.value(of: app.textFields["Company name"], is: "Mason & Lee"), in: app, "the added company's name")
        waitFor(.value(of: app.textFields["Company phone"], is: "555 0100"), in: app, "the added company's phone")
        press(
            app.buttons["removeCompany"], in: app, scrolling: true,
            leadsTo: .shows(app.alerts["Remove Mason & Lee?"], "the remove question"),
            "Remove"
        )
        let alert = app.alerts["Remove Mason & Lee?"]
        press(alert.buttons["Remove"], in: app, leadsTo: .gone(alert, "the remove question"), "Remove in the question")
        waitFor(.gone(app.staticTexts["Mason & Lee"], "the removed company"), in: app)
        XCTAssertFalse(app.textFields["Company name"].exists, "the form closed after removing")
    }

    // MARK: Bells

    func testCompanyWithoutBellShowsOnBellsAndBellChoiceUsesTheSharedMenu() {
        let app = launchSettings()
        openSettings(app)
        goToPage("bells", "Bells, 3 of 7", in: app)
        waitForText(app, Sample.bellsSubtitle, "Bells subtitle")

        // Bridge Physio has no bell: its row says so, its field says so, and Test waits.
        waitForText(app, "Bridge Physio", "Bridge Physio on Bells")
        waitForText(app, "No bell yet", "Bridge Physio's row says it has no bell")
        let physioBell = app.buttons["Bell for Bridge Physio"]
        waitFor(.value(of: physioBell, is: "No bell yet"), in: app, "Bridge Physio's bell field")
        let physioTest = app.buttons["Test bell for Bridge Physio"]
        waitFor(.shows(physioTest, "Bridge Physio's Test button"), in: app)
        XCTAssertFalse(physioTest.isEnabled, "Test is grey while the company has no bell")
        let marlowTest = app.buttons["Test bell for Marlow Law"]
        waitFor(.enabled(marlowTest, "Marlow Law's Test button"), in: app)

        findBells(app)

        // The bell field opens the one shared choice menu and picks a bell.
        press(
            physioBell, in: app, scrolling: true,
            leadsTo: .shows(app.buttons["choice-bell-a"], "the bell choices"),
            "Bridge Physio's bell field"
        )
        waitFor(.shows(app.buttons["choice-"], "the No bell yet choice"), in: app)
        XCTAssertTrue(app.buttons["choice-"].isSelected, "the chosen bell is marked")
        press(app.buttons["choice-bell-a"], in: app, leadsTo: .value(of: physioBell, is: "Bell A"), "Bell A")
        waitFor(.enabled(physioTest, "Bridge Physio's Test button"), in: app)

        // A bell another company uses is grey and says which company has it.
        let marlowBell = app.buttons["Bell for Marlow Law"]
        press(
            marlowBell, in: app, scrolling: true,
            leadsTo: .shows(app.buttons["choice-bell-a"], "Marlow Law's bell choices"),
            "Marlow Law's bell field"
        )
        let taken = app.buttons["choice-bell-a"]
        waitFor(.shows(taken, "Bell A in Marlow Law's choices"), in: app)
        XCTAssertFalse(taken.isEnabled, "Bell A is used by Bridge Physio")
        waitFor(.value(of: taken, is: "Used by Bridge Physio"), in: app, "why Bell A cannot be taken")
        press(app.buttons["choice-bell-b"], in: app, leadsTo: .value(of: marlowBell, is: "Bell B"), "Bell B")

        press(physioTest, in: app, scrolling: true, leadsTo: .text("It rang.", in: app), "Test")
    }

    func testRingLengthUsesTheSharedChoiceMenuAndIsSaved() {
        let app = launchSettings()
        openSettings(app)
        goToPage("bells", "Bells, 3 of 7", in: app)
        waitForText(app, Sample.bellsSubtitle, "Bells subtitle")
        waitForText(app, "How long a bell rings", "the ring length heading")

        let ring = app.buttons["ringLength"]
        reach(ring, in: app, "the ring length field")
        waitFor(.shows(ring, "the ring length field"), in: app)
        let before = ring.value as? String ?? ""
        let pick = before == "5 seconds" ? "10" : "5"
        let title = pick == "10" ? "10 seconds" : "5 seconds"
        press(
            ring, in: app, leadsTo: .shows(app.buttons["choice-\(pick)"], "the ring length choices"),
            "ring length"
        )
        press(app.buttons["choice-\(pick)"], in: app, leadsTo: .value(of: ring, is: title), title)

        // The choice is saved at once: it is still there after another page and a new launch.
        goToPage("overview", "Overview, 1 of 7", in: app)
        goToPage("bells", "Bells, 3 of 7", in: app)
        waitFor(.value(of: app.buttons["ringLength"], is: title), in: app, "the ring length after coming back")
        app.terminate()

        let again = launchSettings()
        openSettings(again)
        goToPage("bells", "Bells, 3 of 7", in: again)
        waitFor(.value(of: again.buttons["ringLength"], is: title), in: again, "the ring length after a new launch")
    }

    // MARK: Typed text is kept

    func testTypedTextSurvivesChoosingAnotherRow() {
        let app = launchSettings()
        openSettings(app)
        goToPage("companies", "Companies, 2 of 7", in: app)
        press(
            app.buttons["Edit Marlow Law"], in: app, scrolling: true,
            leadsTo: .shows(app.textFields["Company name"], "Marlow Law's fields"),
            "Edit Marlow Law"
        )
        let name = app.textFields["Company name"]
        replaceText(in: name, with: "Marlow Law West", in: app, "the new name")

        // Choose another row while the cursor is still in the field.
        press(
            app.buttons["Edit Kauri Accounting"], in: app, scrolling: true,
            leadsTo: .value(of: name, is: "Kauri Accounting"),
            "Edit Kauri Accounting"
        )
        waitFor(.shows(app.staticTexts["Marlow Law West"], "the typed name kept in the list"), in: app)
        press(
            app.buttons["Edit Marlow Law West"], in: app, scrolling: true,
            leadsTo: .value(of: name, is: "Marlow Law West"),
            "Edit Marlow Law West"
        )
    }

    func testTypedTextIsSavedOnLeavingTheFieldAndSurvivesGoingBackToTheFrontDoor() {
        let app = launchSettings()
        openSettings(app)
        goToPage("companies", "Companies, 2 of 7", in: app)
        press(
            app.buttons["Edit Marlow Law"], in: app, scrolling: true,
            leadsTo: .shows(app.textFields["Where to find them"], "Marlow Law's fields"),
            "Edit Marlow Law"
        )
        let whereField = app.textFields["Where to find them"]
        waitFor(.value(of: whereField, is: "Level 1, Suite 2"), in: app, "where Marlow Law is")
        replaceText(in: whereField, with: "Level 1, Suite 3", in: app, "the new place")

        // Moving on to the next field leaves this one, and the text is saved there and then.
        let phone = app.textFields["Company phone"]
        press(app.buttons["keyboardNext"], in: app, leadsTo: .typing(in: phone, app), "Next after the place")
        press(app.buttons["keyboardDone"], in: app, leadsTo: .noKeyboard(in: app), "Done after the phone")
        waitFor(.shows(whereField, "the form still open"), in: app)

        // Back to the front door saves nothing more: the text was saved when the field was left.
        press(
            app.buttons["backToFrontDoor"], in: app, scrolling: true,
            leadsTo: .text(Sample.visitorTitle, in: app),
            "Back to the front door"
        )
        app.terminate()

        let again = launch(["--time", mondayOpenTime()])
        waitForText(again, Sample.visitorTitle, "the front door after a new launch")
        openSettings(again)
        goToPage("companies", "Companies, 2 of 7", in: again)
        waitForText(again, "Level 1, Suite 3", "the place saved when the field was left")
        XCTAssertFalse(again.staticTexts["Level 1, Suite 2"].exists, "the old place should be gone")
    }

    func testTypedTextStillInTheFieldIsSavedByBackToTheFrontDoor() {
        let app = launchSettings()
        openSettings(app)
        goToPage("companies", "Companies, 2 of 7", in: app)
        press(
            app.buttons["Edit Marlow Law"], in: app, scrolling: true,
            leadsTo: .shows(app.textFields["Company name"], "Marlow Law's fields"),
            "Edit Marlow Law"
        )
        let name = app.textFields["Company name"]
        waitFor(.value(of: name, is: "Marlow Law"), in: app, "the company name in the form")
        replaceText(in: name, with: "Marlow Law West", in: app, "the new name")

        // Leave the cursor in the field with the keyboard up and press Back to the front door.
        // The page's own save runs before the gate locks, so the typed name is kept.
        press(
            app.buttons["backToFrontDoor"], in: app, scrolling: true,
            leadsTo: .text(Sample.visitorTitle, in: app),
            "Back to the front door while the field is being typed in"
        )
        app.terminate()

        let again = launch(["--time", mondayOpenTime()])
        waitForText(again, Sample.visitorTitle, "the front door after a new launch")
        openSettings(again)
        goToPage("companies", "Companies, 2 of 7", in: again)
        waitForText(again, "Marlow Law West", "the name typed before Back to the front door")
        XCTAssertFalse(again.staticTexts["Marlow Law"].exists, "the old name should be gone")
    }

    func testTypedTextIsSavedWhenThePageIsLeft() {
        let app = launchSettings(orientation: .landscapeLeft)
        openSettings(app, sideways: true)
        press(
            app.buttons["menu-companies"], in: app,
            leadsTo: .text(Sample.companiesSubtitle, in: app),
            "Companies"
        )
        press(
            app.buttons["Edit Kauri Accounting"], in: app, scrolling: true,
            leadsTo: .shows(app.textFields["Company name"], "Kauri Accounting's fields"),
            "Edit Kauri Accounting"
        )
        let name = app.textFields["Company name"]
        replaceText(in: name, with: "Kauri Accounting North", in: app, "the new name")

        // Leave the page while the cursor is still in the field.
        press(
            app.buttons["menu-bells"], in: app,
            leadsTo: .text(Sample.bellsSubtitle, in: app),
            "Bells while typing"
        )
        waitFor(.noKeyboard(in: app), in: app, "the keyboard after leaving the page")
        press(
            app.buttons["menu-companies"], in: app,
            leadsTo: .text(Sample.companiesSubtitle, in: app),
            "back to Companies"
        )
        waitFor(.shows(app.staticTexts["Kauri Accounting North"], "the changed company"), in: app)
        XCTAssertFalse(app.textFields["Company name"].exists, "the form closed when the page was left")
    }

    // MARK: Sizes and shapes

    func testLargestTextSizeReachesEveryControl() {
        let app = launchSettings(Arguments.accessibility)
        openSettings(app)
        let pageButton = app.buttons["pageButton"]
        waitFor(.value(of: pageButton, is: "Overview, 1 of 7"), in: app, "Overview at the largest text size")

        press(app.buttons["nextPage"], in: app, leadsTo: .value(of: pageButton, is: "Companies, 2 of 7"), "the arrow to Companies")
        waitForText(app, Sample.companiesSubtitle, "Companies at the largest text size")
        let edit = app.buttons["Edit Marlow Law"]
        reach(edit, in: app, "Edit Marlow Law at the largest text size")
        press(
            edit, in: app,
            leadsTo: .shows(app.textFields["Company name"], "the company fields at the largest text size"),
            "Edit Marlow Law"
        )
        let name = app.textFields["Company name"]
        reach(name, in: app, "the company name field at the largest text size")
        reach(app.textFields["Where to find them"], in: app, "the where to find them field at the largest text size")
        reach(app.textFields["Company phone"], in: app, "the company phone field at the largest text size")
        reach(app.buttons["removeCompany"], in: app, "the Remove button at the largest text size")
        press(
            app.buttons["companyDone"], in: app, scrolling: true,
            leadsTo: .gone(name, "the company fields at the largest text size"),
            "Done at the largest text size"
        )

        let add = app.buttons["Add a company"]
        reach(add, in: app, "Add a company at the largest text size")
        press(
            add, in: app,
            leadsTo: .shows(app.textFields["Company name"], "the new company fields at the largest text size"),
            "Add a company"
        )
        reach(app.buttons["removeCompany"], in: app, "the new company's Remove button at the largest text size")
        press(
            app.buttons["removeCompany"], in: app, scrolling: true,
            leadsTo: .gone(app.textFields["Company name"], "the empty new company"),
            "Remove the empty new company"
        )

        press(app.buttons["nextPage"], in: app, leadsTo: .value(of: pageButton, is: "Bells, 3 of 7"), "the arrow to Bells")
        waitForText(app, Sample.bellsSubtitle, "Bells at the largest text size")
        let bell = app.buttons["Bell for Bridge Physio"]
        reach(bell, in: app, "Bridge Physio's bell at the largest text size")
        waitFor(.value(of: bell, is: "No bell yet"), in: app, "Bridge Physio's bell")
        let physioTest = app.buttons["Test bell for Bridge Physio"]
        reach(physioTest, in: app, "Bridge Physio's Test button at the largest text size")
        XCTAssertFalse(physioTest.isEnabled, "Test waits for a bell")
        let marlowTest = app.buttons["Test bell for Marlow Law"]
        reach(marlowTest, in: app, "Marlow Law's Test button at the largest text size")
        XCTAssertTrue(marlowTest.isEnabled, "Marlow Law has a saved bell")

        let ring = app.buttons["ringLength"]
        reach(ring, in: app, "the ring length at the largest text size")
        let before = ring.value as? String ?? ""
        let pick = before == "5 seconds" ? "10" : "5"
        let title = pick == "10" ? "10 seconds" : "5 seconds"
        press(
            ring, in: app,
            leadsTo: .shows(app.buttons["choice-\(pick)"], "the ring length choices at the largest text size"),
            "ring length"
        )
        press(app.buttons["choice-\(pick)"], in: app, leadsTo: .value(of: ring, is: title), title)

        reach(app.textFields["Bell account email"], in: app, "the bell account email at the largest text size")
        reach(app.secureTextFields["Bell account password"], in: app, "the bell account password at the largest text size")
        let find = app.buttons["Find bells"]
        reach(find, in: app, "Find bells at the largest text size")
        XCTAssertFalse(find.isEnabled, "Find bells waits for the account words")
    }

    func testCompaniesAndBellsWorkUprightAndOnTheirSide() {
        let shapes: [(name: String, orientation: UIDeviceOrientation, sideways: Bool)] = [
            ("upright", .portrait, false),
            ("on its side", .landscapeLeft, true),
        ]
        for shape in shapes {
            let app = launchSettings(orientation: shape.orientation)
            openSettings(app, sideways: shape.sideways)
            if shape.sideways {
                press(
                    app.buttons["menu-companies"], in: app,
                    leadsTo: .text(Sample.companiesSubtitle, in: app),
                    "Companies \(shape.name)"
                )
            } else {
                goToPage("companies", "Companies, 2 of 7", in: app, "Companies \(shape.name)")
                waitForText(app, Sample.companiesSubtitle, "Companies \(shape.name)")
            }

            // One company opens, and Done closes it without changing anything.
            press(
                app.buttons["Edit Marlow Law"], in: app, scrolling: true,
                leadsTo: .shows(app.textFields["Company name"], "the company fields \(shape.name)"),
                "Edit Marlow Law \(shape.name)"
            )
            let name = app.textFields["Company name"]
            waitFor(.value(of: name, is: "Marlow Law"), in: app, "the company name \(shape.name)")
            press(
                app.buttons["companyDone"], in: app, scrolling: true,
                leadsTo: .gone(name, "the company fields \(shape.name)"),
                "Done \(shape.name)"
            )
            waitFor(.shows(app.buttons["Edit Marlow Law"], "the company row \(shape.name)"), in: app)

            if shape.sideways {
                press(
                    app.buttons["menu-bells"], in: app,
                    leadsTo: .text(Sample.bellsSubtitle, in: app),
                    "Bells \(shape.name)"
                )
            } else {
                goToPage("bells", "Bells, 3 of 7", in: app, "Bells \(shape.name)")
                waitForText(app, Sample.bellsSubtitle, "Bells \(shape.name)")
            }

            // No bells have been found in this test, so the shared menu has one choice:
            // "No bell yet". A tap outside closes it and keeps the bell as it was.
            let bell = app.buttons["Bell for Bridge Physio"]
            let noBell = app.buttons["choice-"]
            press(
                bell, in: app, scrolling: true,
                leadsTo: .shows(noBell, "Bridge Physio's bell choices \(shape.name)"),
                "Bridge Physio's bell \(shape.name)"
            )
            let physioTest = app.buttons["Test bell for Bridge Physio"]
            XCTAssertFalse(physioTest.isEnabled, "Test is grey while Bridge Physio has no bell (\(shape.name))")
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.9)).tap()
            waitFor(.gone(noBell, "the bell choices \(shape.name)"), in: app, "tap outside \(shape.name)")
            waitFor(.value(of: bell, is: "No bell yet"), in: app, "Bridge Physio's bell after closing \(shape.name)")

            let ring = app.buttons["ringLength"]
            reach(ring, in: app, "the ring length \(shape.name)")
            let before = ring.value as? String ?? ""
            let pick = before == "5 seconds" ? "10" : "5"
            let title = pick == "10" ? "10 seconds" : "5 seconds"
            press(
                ring, in: app,
                leadsTo: .shows(app.buttons["choice-\(pick)"], "the ring length choices \(shape.name)"),
                "ring length \(shape.name)"
            )
            press(app.buttons["choice-\(pick)"], in: app, leadsTo: .value(of: ring, is: title), "ring length \(title) \(shape.name)")
            app.terminate()
        }
    }

    // MARK: Connected

    func testConnectedCompaniesAndBellsAreReadOnlyAndSayWhereToChangeThem() {
        // Give this iPad its own door first, so Disconnect has one to come back to.
        let own = launchSettings()
        waitForText(own, Sample.visitorTitle, "the own front door")
        own.terminate()

        // Monday 10am: after Disconnect the own door is back, and its hours must be open
        // whatever time of day the test runs.
        let app = launch(["--connected-pretend", "--finder", "three", "--time", mondayOpenTime()])
        waitForText(app, Sample.visitorTitle, "connected visitor screen")
        holdLogo(in: app)
        enter(Sample.pin, into: app.secureTextFields["Enter your 6-number PIN"], in: app, scrolling: true, "door PIN")
        press(app.buttons["Continue"], in: app, scrolling: true, leadsTo: .text("Overview", in: app), "Continue")

        goToPage("companies", "Companies, 2 of 7", in: app)
        waitForText(app, "Companies come from the connected system. Change them there.", "the read-only words on Companies")
        let edit = app.buttons["Edit Harbour Legal"]
        waitFor(.shows(edit, "Edit Harbour Legal"), in: app)
        XCTAssertFalse(edit.isEnabled, "A connected company cannot be changed here")
        let add = app.buttons["Add a company"]
        XCTAssertTrue(add.exists, "Add a company is shown on Companies")
        XCTAssertFalse(add.isEnabled, "A company cannot be added while connected")

        goToPage("bells", "Bells, 3 of 7", in: app)
        waitForText(app, "The connected system decides which company has which bell. Change it there.", "the read-only words on Bells")
        let bell = app.buttons["Bell for Harbour Legal"]
        waitFor(.shows(bell, "Harbour Legal's bell"), in: app)
        XCTAssertFalse(bell.isEnabled, "The connected system decides which bell rings")
        let test = app.buttons["Test bell for Harbour Legal"]
        waitFor(.shows(test, "Harbour Legal's Test button"), in: app)
        XCTAssertFalse(test.isEnabled, "Test is grey while Harbour Legal has no bell")
        let ring = app.buttons["ringLength"]
        reach(ring, in: app, "the ring length while connected")
        XCTAssertTrue(ring.isEnabled, "How long a bell rings is kept on this iPad")
        let email = app.textFields["Bell account email"]
        reach(email, in: app, "the bell account email while connected")
        XCTAssertTrue(email.isEnabled, "The bell account can still be changed while connected")

        goToPage("connection", "Connection, 7 of 7", in: app)
        let disconnect = app.buttons["Disconnect from this system"]
        let alert = app.alerts["Disconnect from this system?"]
        press(disconnect, in: app, scrolling: true, leadsTo: .shows(alert, "the question"), "Disconnect")
        press(
            alert.buttons["Disconnect"], in: app,
            leadsTo: .text(Sample.visitorTitle, in: app),
            "Disconnect in the question"
        )
        XCTAssertFalse(app.buttons["backToFrontDoor"].exists, "Settings closed after Disconnect")
        XCTAssertTrue(app.staticTexts["Marlow Law"].exists, "the own door and its companies are back")
    }
}
