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
        static let hoursLine = "Bells ring 8:00am to 5:00pm, Monday to Friday"
        static let footer = "Ringing a bell needs no details from you."
        static let findTitle = "Find a company"
        static let findExplanation = "Type part of the name, or scroll the list."
        static let mostVisited = "Most visited"
        static let nothingFound = "Nothing found."
        static let nothingFoundWords = "Check the spelling, or clear the box to see every company."
        static let ringingMarlow = "Ringing Marlow Law."
        static let ringingMessage = "Please wait here. Someone will open the door."
        static let coming = "Someone is on the way."
        static let comingMessage = "Marlow Law saw your bell. Please wait by the door."
        static let comingClears = "This screen clears automatically."
        static let noAnswer = "No answer yet."
        static let noAnswerMessage = "Marlow Law may be in a meeting. Please try again."
        static let bellProblem = "We couldn't ring the bell."
        static let bellProblemMessage = "Please try again."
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
        static let marlowClosed = "Marlow Law, Level 1, Suite 2"
    }

    private struct SampleCompany {
        let name: String
        let suite: Int

        var ringLabel: String { "Ring \(name), Suite \(suite)" }
    }

    /// The thirty sample companies, in the order `Samples.allCompanies` lists them.
    private static let sampleCompanies: [SampleCompany] = [
        SampleCompany(name: "Marlow Law", suite: 1),
        SampleCompany(name: "Kauri Accounting", suite: 2),
        SampleCompany(name: "Harbour Legal", suite: 3),
        SampleCompany(name: "Bridge Physio", suite: 4),
        SampleCompany(name: "Mason & Lee", suite: 5),
        SampleCompany(name: "Northlight Studio", suite: 6),
        SampleCompany(name: "Alder & Co", suite: 7),
        SampleCompany(name: "Beacon Travel", suite: 8),
        SampleCompany(name: "Blue Door Design", suite: 9),
        SampleCompany(name: "Cedar Finance", suite: 10),
        SampleCompany(name: "Coastline Media", suite: 11),
        SampleCompany(name: "Copper Lane", suite: 12),
        SampleCompany(name: "Dale & Sons", suite: 13),
        SampleCompany(name: "Eastgate Homes", suite: 14),
        SampleCompany(name: "Ironbark Legal", suite: 15),
        SampleCompany(name: "Maple Payroll", suite: 16),
        SampleCompany(name: "Westside Legal", suite: 17),
        SampleCompany(name: "Fern & Field", suite: 18),
        SampleCompany(name: "Granite Works", suite: 19),
        SampleCompany(name: "Hilltop Dental", suite: 20),
        SampleCompany(name: "Ivy Lane Studio", suite: 21),
        SampleCompany(name: "Juniper Books", suite: 22),
        SampleCompany(name: "Kea Consulting", suite: 23),
        SampleCompany(name: "Lantern Interiors", suite: 24),
        SampleCompany(name: "Moss & Stone", suite: 25),
        SampleCompany(name: "Orchard Tax", suite: 26),
        SampleCompany(name: "Pinecrest Care", suite: 27),
        SampleCompany(name: "Quarry Coffee", suite: 28),
        SampleCompany(name: "Riverbend Print", suite: 29),
        SampleCompany(name: "Silver Birch Spa", suite: 30),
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

    private func closedCompany(_ app: XCUIApplication, _ label: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", label)).firstMatch
    }

    private func scrollResultsUntilVisible(_ app: XCUIApplication, _ element: XCUIElement) {
        for _ in 0..<8 {
            guard !element.exists else { return }
            let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.42))
            let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.12))
            start.press(forDuration: 0.05, thenDragTo: end)
        }
    }

    private func recoverFindScreen(_ app: XCUIApplication, query: String, openAllCompanies: Bool) {
        let findIsShowing = app.staticTexts[Words.findTitle].exists
        if !findIsShowing {
            if openAllCompanies {
                app.buttons["See all 30 companies"].tap()
            }
        }
        let search = app.textFields[Words.findTitle]
        XCTAssertTrue(search.waitForExistence(timeout: 3))
        let currentQuery = search.value as? String ?? ""
        if currentQuery != query {
            search.tap()
            if !currentQuery.isEmpty {
                search.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: currentQuery.count))
            }
            search.typeText(query)
        }
        XCTAssertTrue(waitForText(app, Words.findTitle, timeout: 3))
        XCTAssertTrue(waitForText(app, Words.findExplanation, timeout: 3))
        XCTAssertEqual(search.value as? String, query)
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

    private func waitForCards(
        _ app: XCUIApplication,
        labels: [String],
        columns: Int,
        timeout: TimeInterval = 5
    ) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            var frames: [CGRect] = []
            var allThere = true
            for label in labels {
                let button = app.buttons[label]
                if button.exists {
                    let frame = button.frame
                    if frame.width > 0, frame.height > 0 {
                        frames.append(frame)
                        continue
                    }
                }
                allThere = false
                break
            }
            if allThere {
                let columnPositions = Set(frames.map { Int($0.minX.rounded()) })
                if columnPositions.count == columns { return true }
            }
            Thread.sleep(forTimeInterval: 0.1)
        }
        return false
    }

    private func assertCardsInsideWindow(
        _ app: XCUIApplication,
        labels: [String],
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let window = app.windows.firstMatch.frame
        for label in labels {
            let button = app.buttons[label]
            XCTAssertTrue(button.exists, "\(label) is missing", file: file, line: line)
            let frame = button.frame
            XCTAssertGreaterThanOrEqual(frame.minX, window.minX - 1, "\(label) is off the left", file: file, line: line)
            XCTAssertLessThanOrEqual(frame.maxX, window.maxX + 1, "\(label) is off the right", file: file, line: line)
            XCTAssertGreaterThanOrEqual(frame.minY, window.minY - 1, "\(label) is off the top", file: file, line: line)
            XCTAssertLessThanOrEqual(frame.maxY, window.maxY + 1, "\(label) is off the bottom", file: file, line: line)
        }
    }

    private func expectedCompanies(for count: Int) -> (labels: [String], mostVisited: Bool) {
        let chosen = Array(Self.sampleCompanies.prefix(count))
        if count > 12 {
            return (Array(chosen.prefix(8)).map(\.ringLabel), true)
        }
        let sorted = chosen.sorted { $0.name.lowercased() < $1.name.lowercased() }
        return (sorted.map(\.ringLabel), false)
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

    private func capture(
        _ base: String,
        arguments: [String],
        title: String,
        card: String? = nil,
        tap: String? = nil,
        titleAfterTap: String? = nil,
        search: String? = nil,
        waits: [String] = [],
        timeout: TimeInterval = 5
    ) {
        for (suffix, orientation) in [("upright", UIDeviceOrientation.portrait), ("sideways", UIDeviceOrientation.landscapeLeft)] {
            let app = launch(arguments, orientation: orientation)
            XCTAssertTrue(waitForText(app, title, timeout: timeout), "\(base)-\(suffix): missing \(title)")
            if let card {
                XCTAssertTrue(app.buttons[card].waitForExistence(timeout: timeout), "\(base)-\(suffix): missing card \(card)")
            }
            if let tap {
                let button = app.buttons[tap]
                XCTAssertTrue(button.waitForExistence(timeout: timeout), "\(base)-\(suffix): missing button \(tap)")
                button.tap()
                if let titleAfterTap {
                    XCTAssertTrue(waitForText(app, titleAfterTap, timeout: timeout), "\(base)-\(suffix): missing \(titleAfterTap)")
                }
            }
            if let search {
                let field = app.textFields["Find a company"]
                XCTAssertTrue(field.waitForExistence(timeout: timeout), "\(base)-\(suffix): missing search field")
                field.tap()
                requireOnScreenKeyboard(app, "\(base)-\(suffix)", timeout: timeout)
                app.typeText(search)
            }
            for wait in waits {
                XCTAssertTrue(waitForAny(app, wait, timeout: timeout), "\(base)-\(suffix): missing \(wait)")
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
        XCTAssertTrue(app.staticTexts[Words.hoursLine].exists)
        XCTAssertTrue(app.staticTexts[Words.footer].exists)
        XCTAssertFalse(app.staticTexts["Please sign in at reception."].exists)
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
        XCTAssertTrue(app.staticTexts[Words.comingClears].exists)
        let done = app.buttons["Done"]
        XCTAssertTrue(done.exists)
        XCTAssertGreaterThanOrEqual(done.frame.height, 63.5)
        XCTAssertFalse(app.buttons["Cancel"].exists)
        XCTAssertFalse(app.staticTexts[Words.ringingMarlow].exists)
        XCTAssertTrue(waitForText(app, Words.firstTitle, timeout: 3))
    }

    func testComingDoneReturnsToFirst() {
        let app = launch(Arguments.open + Arguments.coming)
        XCTAssertTrue(waitForText(app, Words.firstTitle))
        app.buttons[Cards.marlow].tap()
        XCTAssertTrue(waitForText(app, Words.coming, timeout: 3))
        app.buttons["Done"].tap()
        XCTAssertTrue(waitForText(app, Words.firstTitle, timeout: 3))
        XCTAssertFalse(app.staticTexts[Words.coming].exists)
    }

    func testBellFailureShowsBellProblem() {
        let app = launch(Arguments.open + Arguments.bellFailed + Arguments.shortWait)
        XCTAssertTrue(waitForText(app, Words.firstTitle))
        app.buttons[Cards.marlow].tap()
        XCTAssertTrue(waitForText(app, Words.bellProblem, timeout: 3))
        XCTAssertTrue(app.staticTexts[Words.bellProblemMessage].exists)
        XCTAssertFalse(app.staticTexts[Words.coming].exists)
        XCTAssertFalse(app.staticTexts[Words.ringingMarlow].exists)
        XCTAssertEqual(app.buttons.count, 2)
        let again = app.buttons["Ring again"]
        let another = app.buttons["Choose another company"]
        XCTAssertTrue(again.exists)
        XCTAssertTrue(another.exists)
        XCTAssertGreaterThanOrEqual(again.frame.height, 63.5)
        XCTAssertGreaterThanOrEqual(another.frame.height, 63.5)
    }

    func testBellProblemButtonsWork() {
        let app = launch(Arguments.open + Arguments.bellFailed + Arguments.shortWait)
        XCTAssertTrue(waitForText(app, Words.firstTitle))
        app.buttons[Cards.marlow].tap()
        XCTAssertTrue(waitForText(app, Words.bellProblem, timeout: 3))
        let again = app.buttons["Ring again"]
        XCTAssertTrue(again.waitForExistence(timeout: 3))
        Thread.sleep(forTimeInterval: 0.6)
        again.tap()
        XCTAssertTrue(waitForText(app, Words.bellProblem, timeout: 3))
        XCTAssertFalse(app.staticTexts[Words.firstTitle].exists)
        app.buttons["Choose another company"].tap()
        XCTAssertTrue(waitForText(app, Words.firstTitle, timeout: 3))
        XCTAssertFalse(app.staticTexts[Words.bellProblem].exists)
    }

    func testClosedShowsNextOpeningAndCardsDoNothing() {
        let app = launch(Arguments.closed)
        XCTAssertTrue(waitForText(app, Words.closed))
        XCTAssertTrue(app.staticTexts[Words.nextOpen].exists)
        XCTAssertTrue(app.staticTexts["Harbour House"].exists)
        XCTAssertTrue(app.staticTexts["7:00pm"].exists)
        XCTAssertEqual(app.buttons.count, 0, "closed companies should not be buttons")
        XCTAssertFalse(app.staticTexts["Ring"].exists)
        XCTAssertFalse(app.staticTexts[Words.footer].exists)
        let marlow = closedCompany(app, Cards.marlowClosed)
        XCTAssertTrue(marlow.exists)
        marlow.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        Thread.sleep(forTimeInterval: 0.5)
        XCTAssertTrue(app.staticTexts[Words.closed].exists)
        XCTAssertFalse(app.staticTexts[Words.ringingMarlow].exists)
        XCTAssertFalse(app.staticTexts[Words.firstTitle].exists)
    }

    func testSetupStartWithoutSamplesHasOnlyTheTwoChoices() {
        let app = launch(["--setup-reset"])
        XCTAssertTrue(waitForText(app, Words.setup))
        XCTAssertEqual(app.buttons.count, 2)
        XCTAssertTrue(app.buttons["Use it on its own"].exists)
        XCTAssertTrue(app.buttons["Connect it to a system"].exists)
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

    func testCardsUseTwoColumnsUprightAndOnItsSide() {
        let app = launch(Arguments.open)
        XCTAssertTrue(waitForText(app, Words.firstTitle))
        XCTAssertTrue(waitForCards(app, labels: Cards.all, columns: 2))
        XCUIDevice.shared.orientation = .landscapeLeft
        waitForWindow(app, landscape: true)
        XCTAssertTrue(waitForCards(app, labels: Cards.all, columns: 2))
    }

    func testCompanyCountsShowRightColumnsAndCardsOnScreen() {
        let cases: [(count: Int, upright: Int, sideways: Int)] = [
            (1, 1, 1),
            (4, 1, 2),
            (8, 2, 2),
            (12, 2, 3),
            (13, 2, 2),
            (30, 2, 2),
        ]
        for item in cases {
            let expected = expectedCompanies(for: item.count)
            let app = launch(Arguments.open + ["--companies", "\(item.count)"])
            XCTAssertTrue(waitForText(app, Words.firstTitle), "\(item.count) companies: missing first title")
            if expected.mostVisited {
                XCTAssertTrue(waitForText(app, Words.mostVisited, timeout: 3), "\(item.count) companies: missing most visited")
                XCTAssertTrue(
                    app.buttons["See all \(item.count) companies"].waitForExistence(timeout: 3),
                    "\(item.count) companies: missing see all button"
                )
                let hidden = Self.sampleCompanies[expected.labels.count]
                XCTAssertFalse(
                    app.buttons[hidden.ringLabel].exists,
                    "\(item.count) companies: \(hidden.name) should not be on the first screen"
                )
            }
            XCTAssertTrue(
                waitForCards(app, labels: expected.labels, columns: item.upright),
                "\(item.count) companies upright: expected \(item.upright) columns"
            )
            assertCardsInsideWindow(app, labels: expected.labels)

            XCUIDevice.shared.orientation = .landscapeLeft
            waitForWindow(app, landscape: true)
            XCTAssertTrue(
                waitForCards(app, labels: expected.labels, columns: item.sideways),
                "\(item.count) companies sideways: expected \(item.sideways) columns"
            )
            assertCardsInsideWindow(app, labels: expected.labels)
            app.terminate()
        }
    }

    func testSearchFindsCompaniesAndBack() {
        let app = launch(Arguments.open + ["--companies", "30"])
        XCTAssertTrue(waitForText(app, Words.firstTitle))
        XCTAssertTrue(waitForText(app, Words.mostVisited, timeout: 3))
        let search = app.textFields["Find a company"]
        XCTAssertTrue(search.waitForExistence(timeout: 3))
        search.tap()
        app.typeText("l")
        recoverFindScreen(app, query: "l", openAllCompanies: false)
        XCTAssertTrue(waitForText(app, Words.findTitle, timeout: 3))
        XCTAssertTrue(waitForText(app, Words.findExplanation, timeout: 3))
        app.typeText("e")
        recoverFindScreen(app, query: "le", openAllCompanies: false)
        XCTAssertEqual(app.textFields["Find a company"].value as? String, "le")

        let found = [
            "Ring Dale & Sons, Suite 13",
            "Ring Harbour Legal, Suite 3",
            "Ring Ironbark Legal, Suite 15",
            "Ring Maple Payroll, Suite 16",
            "Ring Mason & Lee, Suite 5",
            "Ring Westside Legal, Suite 17",
        ]
        for label in found {
            let result = app.buttons[label]
            scrollResultsUntilVisible(app, result)
            XCTAssertTrue(result.waitForExistence(timeout: 3), label)
        }
        XCTAssertFalse(app.buttons["Ring Marlow Law, Suite 1"].exists)
        XCTAssertFalse(app.buttons["Ring Alder & Co, Suite 7"].exists)

        app.buttons["Back"].tap()
        XCTAssertTrue(waitForText(app, Words.firstTitle, timeout: 3))
        XCTAssertTrue(waitForText(app, Words.mostVisited, timeout: 3))
        XCTAssertTrue(app.buttons["See all 30 companies"].waitForExistence(timeout: 3))
        let cleared = app.textFields["Find a company"].value as? String ?? ""
        XCTAssertNotEqual(cleared, "le")
        XCTAssertFalse(app.buttons["Ring Dale & Sons, Suite 13"].exists)
    }

    func testSearchFindsNothing() {
        let app = launch(Arguments.open + ["--companies", "30"])
        XCTAssertTrue(waitForText(app, Words.firstTitle))
        let seeAll = app.buttons["See all 30 companies"]
        XCTAssertTrue(seeAll.waitForExistence(timeout: 3))
        seeAll.tap()
        XCTAssertTrue(waitForText(app, Words.findTitle, timeout: 3))
        let search = app.textFields["Find a company"]
        XCTAssertTrue(search.waitForExistence(timeout: 3))
        search.tap()
        app.typeText("zzzz")
        recoverFindScreen(app, query: "zzzz", openAllCompanies: true)
        XCTAssertTrue(waitForText(app, Words.nothingFound, timeout: 3))
        XCTAssertTrue(app.staticTexts[Words.nothingFoundWords].exists)
        XCTAssertFalse(app.buttons["Ring Marlow Law, Suite 1"].exists)
        XCTAssertFalse(app.buttons["Ring Alder & Co, Suite 7"].exists)
        app.buttons["Back"].tap()
        XCTAssertTrue(waitForText(app, Words.firstTitle, timeout: 3))
        XCTAssertTrue(app.buttons["See all 30 companies"].waitForExistence(timeout: 3))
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
        capture("closed", arguments: Arguments.closed, title: Words.closed, waits: ["Closed"])
    }

    func testScreenshotSetupStart() {
        capture("setup-start", arguments: ["--setup-reset"], title: Words.setup)
    }

    func testScreenshotOne() {
        capture(
            "one",
            arguments: Arguments.open + ["--companies", "1"],
            title: Words.firstTitle,
            card: "Ring Marlow Law, Suite 1"
        )
    }

    func testScreenshotFour() {
        capture(
            "four",
            arguments: Arguments.open + ["--companies", "4"],
            title: Words.firstTitle,
            card: "Ring Marlow Law, Suite 1"
        )
    }

    func testScreenshotEight() {
        capture(
            "eight",
            arguments: Arguments.open + ["--companies", "8"],
            title: Words.firstTitle,
            card: "Ring Marlow Law, Suite 1"
        )
    }

    func testScreenshotTwelve() {
        capture(
            "twelve",
            arguments: Arguments.open + ["--companies", "12"],
            title: Words.firstTitle,
            card: "Ring Marlow Law, Suite 1"
        )
    }

    func testScreenshotThirty() {
        capture(
            "thirty",
            arguments: Arguments.open + ["--companies", "30"],
            title: Words.firstTitle,
            card: "Ring Marlow Law, Suite 1",
            waits: [Words.mostVisited, "See all 30 companies"]
        )
    }

    func testScreenshotFind() {
        capture(
            "find",
            arguments: Arguments.open + ["--companies", "30"],
            title: Words.firstTitle,
            tap: "See all 30 companies",
            titleAfterTap: Words.findTitle,
            waits: ["Ring Alder & Co, Suite 7"]
        )
    }

    func testScreenshotFindNothing() {
        capture(
            "find-nothing",
            arguments: Arguments.open + ["--companies", "30"],
            title: Words.firstTitle,
            tap: "See all 30 companies",
            titleAfterTap: Words.findTitle,
            search: "zzzz",
            waits: [Words.nothingFound]
        )
    }

    func testScreenshotFirstAccessibility() {
        let app = launch(Arguments.open + Arguments.accessibility)
        XCTAssertTrue(waitForText(app, Words.firstTitle))
        attachScreenshot(app, named: "first-accessibility-upright")
    }

    func testScreenshotThirtyAccessibility() {
        let app = launch(Arguments.open + ["--companies", "30"] + Arguments.accessibility)
        XCTAssertTrue(waitForText(app, Words.firstTitle))
        attachScreenshot(app, named: "thirty-accessibility-upright")
    }
}
