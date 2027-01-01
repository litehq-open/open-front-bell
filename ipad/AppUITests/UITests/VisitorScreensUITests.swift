import XCTest
import UIKit

@MainActor
final class VisitorScreensUITests: XCTestCase {
    private enum Arguments {
        static let open = ["--samples", "--time", "2026-01-04T20:41:00Z"]
        static let closed = ["--samples", "--time", "2026-01-04T06:00:00Z"]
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

    /// Seconds the held clock moves for the ring wait and the Coming screen to end.
    private static let ringWait = 45
    private static let comingWait = 20

    // MARK: Helpers

    private func ringMarlow(_ app: XCUIApplication, leadsTo title: String = Words.ringingMarlow) {
        waitForText(app, Words.firstTitle)
        press(app.buttons[Cards.marlow], in: app, leadsTo: .text(title, in: app))
    }

    private func waitForCards(_ app: XCUIApplication, labels: [String], columns: Int) -> Bool {
        isReached {
            let window = app.windows.firstMatch.frame.insetBy(dx: -1, dy: -1)
            var frames: [CGRect] = []
            for label in labels {
                let button = app.buttons[label]
                guard button.exists else { return false }
                let frame = button.frame
                guard frame.width > 0, frame.height > 0, window.contains(frame) else { return false }
                frames.append(frame)
            }
            return Set(frames.map { Int($0.minX.rounded()) }).count == columns
        }
    }

    private func assertCardsInsideWindow(
        _ app: XCUIApplication,
        labels: [String],
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let window = app.windows.firstMatch.frame
        var attached = false
        for label in labels {
            let button = app.buttons[label]
            XCTAssertTrue(button.exists, "\(label) is missing", file: file, line: line)
            let frame = button.frame
            let offWindow = frame.minX < window.minX - 1 || frame.maxX > window.maxX + 1
                || frame.minY < window.minY - 1 || frame.maxY > window.maxY + 1
            if offWindow, !attached {
                attachScreenshot(app, named: "card-off-window")
                attached = true
            }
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

    private func capture(
        _ base: String,
        arguments: [String],
        title: String,
        card: String? = nil,
        tap: String? = nil,
        titleAfterTap: String? = nil,
        titleAfterRingWait: String? = nil,
        search: String? = nil,
        waits: [String] = []
    ) {
        for (suffix, orientation) in [("upright", UIDeviceOrientation.portrait), ("sideways", UIDeviceOrientation.landscapeLeft)] {
            let label = "\(base)-\(suffix)"
            let app = launch(arguments, orientation: orientation)
            waitForText(app, title, label)
            if let card { waitFor(.shows(app.buttons[card], "the card \(card)"), in: app, label) }
            if let tap, let titleAfterTap {
                press(app.buttons[tap], in: app, leadsTo: .text(titleAfterTap, in: app), label)
            }
            if let titleAfterRingWait {
                moveClock(by: Self.ringWait, in: app, leadsTo: .text(titleAfterRingWait, in: app))
            }
            if let search { enter(search, into: app.textFields[Words.findTitle], in: app, label) }
            for wait in waits { waitFor(.named(wait, in: app), in: app, label) }
            attachScreenshot(app, named: label)
            app.terminate()
        }
    }

    // MARK: Behaviour

    func testFirstScreenShowsCompaniesInNameOrderAndRings() {
        let app = launch(Arguments.open)
        waitForText(app, Words.firstTitle)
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

        ringMarlow(app)
        XCTAssertTrue(app.staticTexts[Words.ringingMessage].exists)
        let cancel = app.buttons["Cancel"]
        XCTAssertTrue(cancel.exists)
        XCTAssertGreaterThanOrEqual(cancel.frame.height, 63.5)
        press(cancel, in: app, leadsTo: .text(Words.firstTitle, in: app))
        XCTAssertFalse(app.staticTexts[Words.ringingMarlow].exists)
    }

    func testNotAnsweredShowsNoAnswerAndRingAgainWorks() {
        let app = launch(Arguments.open)
        ringMarlow(app)
        moveClock(by: Self.ringWait, in: app, leadsTo: .text(Words.noAnswer, in: app))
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
        press(again, in: app, leadsTo: .text(Words.ringingMarlow, in: app))
        moveClock(by: Self.ringWait, in: app, leadsTo: .text(Words.noAnswer, in: app))
        press(another, in: app, leadsTo: .text(Words.firstTitle, in: app))
    }

    func testAnsweredShowsComingAndReturnsToFirst() {
        let app = launch(Arguments.open + Arguments.coming)
        ringMarlow(app, leadsTo: Words.coming)
        XCTAssertTrue(app.staticTexts[Words.comingMessage].exists)
        XCTAssertTrue(app.staticTexts[Words.comingClears].exists)
        let done = app.buttons["Done"]
        XCTAssertTrue(done.exists)
        XCTAssertGreaterThanOrEqual(done.frame.height, 63.5)
        XCTAssertFalse(app.buttons["Cancel"].exists)
        XCTAssertFalse(app.staticTexts[Words.ringingMarlow].exists)
        moveClock(by: Self.comingWait, in: app, leadsTo: .text(Words.firstTitle, in: app))
    }

    func testComingDoneReturnsToFirst() {
        let app = launch(Arguments.open + Arguments.coming)
        ringMarlow(app, leadsTo: Words.coming)
        press(app.buttons["Done"], in: app, leadsTo: .text(Words.firstTitle, in: app))
        XCTAssertFalse(app.staticTexts[Words.coming].exists)
    }

    func testBellFailureShowsBellProblem() {
        let app = launch(Arguments.open + Arguments.bellFailed)
        ringMarlow(app, leadsTo: Words.bellProblem)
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

    /// The bell takes a second to answer, so both rings can be seen before each problem.
    func testBellProblemButtonsWork() {
        let app = launch(Arguments.open + Arguments.bellFailed + ["--bell-delay", "1"])
        ringMarlow(app)
        moveClock(by: 1, in: app, leadsTo: .text(Words.bellProblem, in: app))
        press(app.buttons["Ring again"], in: app, leadsTo: .text(Words.ringingMarlow, in: app))
        moveClock(by: 1, in: app, leadsTo: .text(Words.bellProblem, in: app))
        XCTAssertFalse(app.staticTexts[Words.firstTitle].exists)
        press(app.buttons["Choose another company"], in: app, leadsTo: .text(Words.firstTitle, in: app))
        XCTAssertFalse(app.staticTexts[Words.bellProblem].exists)
    }

    func testClosedShowsNextOpeningAndCardsDoNothing() {
        let app = launch(Arguments.closed)
        waitForText(app, Words.closed)
        XCTAssertTrue(app.staticTexts[Words.nextOpen].exists)
        XCTAssertTrue(app.staticTexts["Harbour House"].exists)
        XCTAssertTrue(app.staticTexts["7:00pm"].exists)
        XCTAssertEqual(app.buttons.count, 0, "closed companies should not be buttons")
        XCTAssertFalse(app.staticTexts["Ring"].exists)
        XCTAssertFalse(app.staticTexts[Words.footer].exists)
        let marlow = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", Cards.marlowClosed)).firstMatch
        XCTAssertTrue(marlow.exists)
        XCTAssertTrue(standsStill(marlow))
        marlow.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        XCTAssertFalse(app.staticTexts[Words.ringingMarlow].waitForExistence(timeout: Limit.absence))
        XCTAssertTrue(app.staticTexts[Words.closed].exists)
        XCTAssertFalse(app.staticTexts[Words.firstTitle].exists)
    }

    func testSetupStartWithoutSamplesHasOnlyTheTwoChoices() {
        let app = launch(["--setup-reset"])
        waitForText(app, Words.setup)
        XCTAssertEqual(app.buttons.count, 2)
        XCTAssertTrue(app.buttons["Use it on its own"].exists)
        XCTAssertTrue(app.buttons["Connect it to a system"].exists)
        XCTAssertFalse(app.staticTexts[Words.firstTitle].exists)
        XCTAssertFalse(app.staticTexts["Harbour House"].exists)
    }

    func testTargetsAreAtLeast64Points() {
        let app = launch(Arguments.open)
        waitForText(app, Words.firstTitle)
        for label in Cards.all {
            let button = app.buttons[label]
            waitFor(.shows(button, "the card"), in: app, label)
            XCTAssertGreaterThanOrEqual(button.frame.height, 63.5, label)
        }
        ringMarlow(app)
        let cancel = app.buttons["Cancel"]
        XCTAssertTrue(cancel.exists)
        XCTAssertGreaterThanOrEqual(cancel.frame.height, 63.5)
        moveClock(by: Self.ringWait, in: app, leadsTo: .text(Words.noAnswer, in: app))
        let again = app.buttons["Ring again"]
        let another = app.buttons["Choose another company"]
        waitFor(.shows(again, "Ring again"), in: app)
        XCTAssertTrue(another.exists)
        XCTAssertGreaterThanOrEqual(again.frame.height, 63.5)
        XCTAssertGreaterThanOrEqual(another.frame.height, 63.5)
    }

    func testCardsUseTwoColumnsUprightAndOnItsSide() {
        let app = launch(Arguments.open)
        waitForText(app, Words.firstTitle)
        XCTAssertTrue(waitForCards(app, labels: Cards.all, columns: 2))
        turn(app, to: .landscapeLeft)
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
            waitForText(app, Words.firstTitle, "\(item.count) companies")
            if expected.mostVisited {
                waitForText(app, Words.mostVisited, "\(item.count) companies")
                let seeAll = app.buttons["See all \(item.count) companies"]
                waitFor(.shows(seeAll, "the see all button"), in: app, "\(item.count) companies")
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

            turn(app, to: .landscapeLeft)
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
        waitForText(app, Words.firstTitle)
        waitForText(app, Words.mostVisited)
        let search = app.textFields[Words.findTitle]
        enter("l", into: search, in: app, "first letter")
        waitFor(.typing(in: search, app), in: app, "search keyboard should remain open after the first letter")
        waitForText(app, Words.findTitle)
        waitForText(app, Words.findExplanation)
        // The cursor must still be in the field, with nobody pressing it again.
        typeAtCursor("e", into: search, in: app, expecting: "le", "second letter")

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
            for _ in 0..<Limit.drags where !result.exists { drag(app, towardsTop: false) }
            waitFor(.shows(result, "the company"), in: app, label)
        }
        XCTAssertFalse(app.buttons["Ring Marlow Law, Suite 1"].exists)
        XCTAssertFalse(app.buttons["Ring Alder & Co, Suite 7"].exists)

        press(app.buttons["Back"], in: app, leadsTo: .text(Words.firstTitle, in: app))
        waitForText(app, Words.mostVisited)
        waitFor(.shows(app.buttons["See all 30 companies"], "the see all button"), in: app)
        let cleared = app.textFields["Find a company"].value as? String ?? ""
        XCTAssertNotEqual(cleared, "le")
        XCTAssertFalse(app.buttons["Ring Dale & Sons, Suite 13"].exists)
    }

    func testSearchFindsNothing() {
        let app = launch(Arguments.open + ["--companies", "30"])
        waitForText(app, Words.firstTitle)
        let seeAll = app.buttons["See all 30 companies"]
        press(seeAll, in: app, leadsTo: .text(Words.findTitle, in: app))
        enter("zzzz", into: app.textFields[Words.findTitle], in: app)
        waitForText(app, Words.nothingFound)
        XCTAssertTrue(app.staticTexts[Words.nothingFoundWords].exists)
        XCTAssertFalse(app.buttons["Ring Marlow Law, Suite 1"].exists)
        XCTAssertFalse(app.buttons["Ring Alder & Co, Suite 7"].exists)
        press(app.buttons["Back"], in: app, leadsTo: .text(Words.firstTitle, in: app))
        waitFor(.shows(seeAll, "the see all button"), in: app)
    }

    func testAccessibilityTextSizeUsesOneColumn() {
        let app = launch(Arguments.open + Arguments.accessibility)
        waitForText(app, Words.firstTitle)
        let first = app.buttons[Cards.bridge]
        var swipes = 0
        while !first.exists && swipes < 6 {
            app.swipeUp()
            swipes += 1
        }
        XCTAssertTrue(standsStill(first))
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
            arguments: Arguments.open,
            title: Words.firstTitle,
            card: Cards.marlow,
            tap: Cards.marlow,
            titleAfterTap: Words.ringingMarlow
        )
    }

    func testScreenshotComing() {
        capture(
            "coming",
            arguments: Arguments.open + Arguments.coming,
            title: Words.firstTitle,
            card: Cards.marlow,
            tap: Cards.marlow,
            titleAfterTap: Words.coming
        )
    }

    func testScreenshotNoAnswer() {
        capture(
            "no-answer",
            arguments: Arguments.open,
            title: Words.firstTitle,
            card: Cards.marlow,
            tap: Cards.marlow,
            titleAfterTap: Words.ringingMarlow,
            titleAfterRingWait: Words.noAnswer
        )
    }

    func testScreenshotBellProblem() {
        capture(
            "bell-problem",
            arguments: Arguments.open + Arguments.bellFailed,
            title: Words.firstTitle,
            card: Cards.marlow,
            tap: Cards.marlow,
            titleAfterTap: Words.bellProblem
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
        waitForText(app, Words.firstTitle)
        attachScreenshot(app, named: "first-accessibility-upright")
    }

    func testScreenshotThirtyAccessibility() {
        let app = launch(Arguments.open + ["--companies", "30"] + Arguments.accessibility)
        waitForText(app, Words.firstTitle)
        attachScreenshot(app, named: "thirty-accessibility-upright")
    }
}
