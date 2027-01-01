import UIKit
import XCTest

/// The one place for time limits. A shared test Mac can stand still for 20 seconds or more
/// in the middle of a step, so a limit only says when to give up, never how fast the app is.
/// A step goes on the moment its state is there.
enum Limit {
    static let state: TimeInterval = 5
    /// How long a target must keep its place before it counts as standing still.
    static let still: TimeInterval = 0.5
    /// How long to look for something that must not appear.
    static let absence: TimeInterval = 0.5
    static let look: TimeInterval = 0.1
    static let drags = 10
}

/// A state of the screen with a name, so a failure says what never came.
@MainActor
struct ScreenState {
    let name: String
    let isReached: () -> Bool

    static func shows(_ element: XCUIElement, _ name: String) -> ScreenState {
        ScreenState(name: "\(name) is shown") { element.exists }
    }

    static func text(_ words: String, in app: XCUIApplication) -> ScreenState {
        shows(app.staticTexts[words], "\"\(words)\"")
    }

    /// The title at the top of the current Settings page has these words.
    static func pageTitle(_ words: String, in app: XCUIApplication) -> ScreenState {
        ScreenState(name: "the page title \"\(words)\"") {
            let title = app.staticTexts["pageTitle"]
            return title.exists && title.label == words
        }
    }

    /// The words are there as a text, a button or a field.
    static func named(_ words: String, in app: XCUIApplication) -> ScreenState {
        ScreenState(name: "\"\(words)\" is shown") {
            app.staticTexts[words].exists || app.buttons[words].exists || app.textFields[words].exists
        }
    }

    static func gone(_ element: XCUIElement, _ name: String) -> ScreenState {
        ScreenState(name: "\(name) is gone") { !element.exists }
    }

    static func enabled(_ element: XCUIElement, _ name: String) -> ScreenState {
        ScreenState(name: "\(name) can be pressed") { element.exists && element.isEnabled }
    }

    static func value(of element: XCUIElement, is expected: String) -> ScreenState {
        ScreenState(name: "the value is \"\(expected)\"") {
            element.exists && (element.value as? String ?? "") == expected
        }
    }

    static func value(of element: XCUIElement, contains expected: String) -> ScreenState {
        ScreenState(name: "the value contains \"\(expected)\"") {
            element.exists && (element.value as? String ?? "").contains(expected)
        }
    }

    static func keyboard(in app: XCUIApplication) -> ScreenState {
        shows(app.keyboards.firstMatch, "the keyboard")
    }

    static func noKeyboard(in app: XCUIApplication) -> ScreenState {
        gone(app.keyboards.firstMatch, "the keyboard")
    }

    /// The field has the cursor and the keyboard is there.
    static func typing(in field: XCUIElement, _ app: XCUIApplication) -> ScreenState {
        ScreenState(name: "the field has the cursor and the keyboard is shown") {
            guard field.exists, app.keyboards.firstMatch.exists else { return false }
            var hasCursor = NSPredicate(format: "hasKeyboardFocus == 1 AND label == %@", field.label)
            // A field without a label of its own is known by the words inside it.
            if let words = field.placeholderValue, !words.isEmpty {
                let sameWords = NSPredicate(format: "placeholderValue == %@", words)
                hasCursor = NSCompoundPredicate(andPredicateWithSubpredicates: [hasCursor, sameWords])
            }
            return app.descendants(matching: .any).matching(hasCursor).firstMatch.exists
        }
    }
}

/// The steps every interface test is made of.
@MainActor
extension XCTestCase {
    // MARK: Waiting

    /// Looks again and again until the condition holds, and one last time after the limit.
    func isReached(within limit: TimeInterval = Limit.state, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(limit)
        while Date() < deadline {
            if condition() { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(Limit.look))
        }
        return condition()
    }

    func waitFor(
        _ state: ScreenState,
        in app: XCUIApplication,
        _ label: String = "",
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        if isReached(within: Limit.state, state.isReached) { return }
        XCTFail("\(label): never saw that \(state.name). \(screenSummary(app))", file: file, line: line)
    }

    func waitForText(
        _ app: XCUIApplication,
        _ words: String,
        _ label: String = "",
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        waitFor(.text(words, in: app), in: app, label, file: file, line: line)
    }

    /// True once the target exists, can be pressed and has kept its place.
    func standsStill(_ target: XCUIElement, limit: TimeInterval = Limit.state) -> Bool {
        var place = CGRect.null
        var since = Date()
        return isReached(within: limit) {
            guard target.exists else { place = .null; return false }
            let frame = target.frame
            guard frame == place else {
                place = frame
                since = Date()
                return false
            }
            return Date().timeIntervalSince(since) >= Limit.still
        }
    }

    /// True once every target exists and all of them have kept their places.
    func standStill(_ targets: [XCUIElement], limit: TimeInterval = Limit.state) -> Bool {
        var places: [CGRect] = []
        var since = Date()
        return isReached(within: limit) {
            guard targets.allSatisfy(\.exists) else { places = []; return false }
            let frames = targets.map(\.frame)
            guard frames == places else {
                places = frames
                since = Date()
                return false
            }
            return Date().timeIntervalSince(since) >= Limit.still
        }
    }

    // MARK: Pressing

    /// Waits until the target can be pressed and stands still, presses it once, and waits for
    /// the state that press must lead to. The state must be new, or it would prove nothing.
    /// `scrolling` brings a target in a form out from under the keyboard and the bottom bars.
    func press(
        _ target: XCUIElement,
        in app: XCUIApplication,
        scrolling: Bool = false,
        at offset: CGVector? = nil,
        leadsTo state: ScreenState,
        _ label: String = "",
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        if scrolling { reach(target, in: app, label, file: file, line: line) }
        makeReady(target, in: app, label, file: file, line: line)
        XCTAssertFalse(state.isReached(), "\(label): before the press already \(state.name)", file: file, line: line)
        tapOnce(target, at: offset)
        waitFor(state, in: app, label, file: file, line: line)
    }

    /// For the rare press that the screen does not answer, such as saving a name that is
    /// already in its field. The step after it must prove that it worked.
    func pressWithoutAnswer(
        _ target: XCUIElement,
        in app: XCUIApplication,
        _ label: String = "",
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        reach(target, in: app, label, file: file, line: line)
        makeReady(target, in: app, label, file: file, line: line)
        tapOnce(target, at: nil)
    }

    private func makeReady(
        _ target: XCUIElement,
        in app: XCUIApplication,
        _ label: String,
        file: StaticString,
        line: UInt
    ) {
        let ready = isReached {
            guard target.exists, target.isEnabled, target.isHittable else { return false }
            return standsStill(target, limit: Limit.still * 4) && target.isHittable
        }
        if ready { return }
        XCTFail("\(label): the target never stood still and pressable. \(screenSummary(app))", file: file, line: line)
    }

    private func tapOnce(_ target: XCUIElement, at offset: CGVector?) {
        if let offset {
            target.coordinate(withNormalizedOffset: offset).tap()
        } else {
            target.tap()
        }
    }

    /// Holds the logo for five seconds, which asks for the PIN.
    func holdLogo(in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.06)).press(forDuration: 5.1)
        waitForText(app, "Enter your PIN", "after holding the logo", file: file, line: line)
    }

    // MARK: Typing

    /// Presses the field unless it already has the cursor, waits for the keyboard, types, and
    /// waits until the field holds the words. `expecting` is the whole value when the field was
    /// not empty; `contains` is for fields that may correct the words.
    func enter(
        _ words: String,
        into field: XCUIElement,
        in app: XCUIApplication,
        scrolling: Bool = false,
        expecting whole: String? = nil,
        contains: Bool = false,
        _ label: String = "",
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        waitFor(.shows(field, "the field"), in: app, label, file: file, line: line)
        let typing = ScreenState.typing(in: field, app)
        if !typing.isReached() {
            if scrolling { reach(field, in: app, label, file: file, line: line) }
            makeReady(field, in: app, label, file: file, line: line)
            tapOnce(field, at: nil)
        }
        typeAtCursor(words, into: field, in: app, expecting: whole, contains: contains, label, file: file, line: line)
    }

    /// Types where the app itself must have put the cursor. It never presses the field.
    func typeAtCursor(
        _ words: String,
        into field: XCUIElement,
        in app: XCUIApplication,
        expecting whole: String? = nil,
        contains: Bool = false,
        _ label: String = "",
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        waitFor(.typing(in: field, app), in: app, label, file: file, line: line)
        if field.elementType == .secureTextField {
            typeSecret(words, into: field, in: app, label, file: file, line: line)
            return
        }
        app.typeText(words)
        let expected = whole ?? words
        let state: ScreenState = contains ? .value(of: field, contains: expected) : .value(of: field, is: expected)
        if isReached(state.isReached) { return }
        let held = field.exists ? field.value as? String ?? "nothing" : "nothing"
        XCTFail("\(label): never saw that \(state.name), the field held \"\(held)\"", file: file, line: line)
    }

    /// A secret field shows dots, so this waits for dots that no longer change.
    private func typeSecret(
        _ words: String,
        into field: XCUIElement,
        in app: XCUIApplication,
        _ label: String,
        file: StaticString,
        line: UInt
    ) {
        let before = field.value as? String ?? ""
        app.typeText(words)
        var last = before
        let settled = isReached {
            let now = field.exists ? field.value as? String ?? "" : ""
            defer { last = now }
            return !now.isEmpty && now != before && now == last
        }
        XCTAssertTrue(settled, "\(label): the secret field took no text. \(screenSummary(app))", file: file, line: line)
    }

    func replaceText(
        in field: XCUIElement,
        with words: String,
        in app: XCUIApplication,
        _ label: String = "",
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        waitFor(.shows(field, "the field"), in: app, label, file: file, line: line)
        let old = field.value as? String ?? ""
        let deletes = String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.isEmpty ? 0 : old.count + 2)
        enter(deletes + words, into: field, in: app, scrolling: true, expecting: words, label, file: file, line: line)
    }

    // MARK: Scrolling a form

    /// The lowest point of the form that nothing covers: above the keyboard, the app's own
    /// Next or Done bar over it, and the Back and Continue bar.
    private func visibleBottom(_ app: XCUIApplication) -> CGFloat {
        let barPadding: CGFloat = 12
        var bottom = app.windows.firstMatch.frame.maxY
        let keyboard = app.keyboards.firstMatch
        if keyboard.exists, keyboard.frame.height > 0 { bottom = min(bottom, keyboard.frame.minY) }
        for id in ["keyboardNext", "keyboardDone"] {
            let bar = app.buttons[id]
            if bar.exists { bottom = min(bottom, bar.frame.minY - barPadding) }
        }
        // Back is part of the bottom bar only next to Continue or Finish; elsewhere it is in the header.
        let back = app.buttons["Back"]
        for title in ["Continue", "Finish"] where back.exists {
            let onward = app.buttons[title]
            if onward.exists { bottom = min(bottom, back.frame.minY - barPadding, onward.frame.minY - barPadding) }
        }
        return bottom
    }

    /// Scrolls until the target is in the open, then waits until it stands still there.
    /// `upFirst` says where to look for a row that is not drawn yet.
    func reach(
        _ target: XCUIElement,
        in app: XCUIApplication,
        upFirst: Bool = false,
        _ label: String = "",
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        for attempt in 0...Limit.drags {
            let bottom = visibleBottom(app)
            guard target.exists else {
                let firstHalf = attempt < Limit.drags / 2
                drag(app, towardsTop: firstHalf == upFirst, bottom: bottom)
                continue
            }
            _ = standsStill(target, limit: Limit.still * 4)
            guard target.exists else { continue }
            let frame = target.frame
            if frame.maxY <= visibleBottom(app) + 1, target.isHittable { return }
            if attempt < Limit.drags { drag(app, towardsTop: frame.maxY <= bottom + 1, bottom: bottom) }
        }
        XCTFail("\(label): the target could not be scrolled into the open. \(screenSummary(app))", file: file, line: line)
    }

    func drag(_ app: XCUIApplication, towardsTop: Bool, bottom: CGFloat? = nil) {
        let height = app.windows.firstMatch.frame.height
        guard height > 0 else { return }
        let share = (bottom ?? visibleBottom(app)) / height
        let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: share * (towardsTop ? 0.60 : 0.72)))
        let end = app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: share * (towardsTop ? 0.95 : 0.25)))
        start.press(forDuration: 0.05, thenDragTo: end)
    }

    // MARK: Starting, turning and the clock

    /// Starts the app with its clock held, so no screen changes by itself during a stall.
    func launch(_ arguments: [String], orientation: UIDeviceOrientation = .portrait) -> XCUIApplication {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = orientation
        let app = XCUIApplication()
        app.launchArguments = arguments + ["--no-animations", "--hold-clock"]
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: Limit.state), "the app did not start")
        turn(app, to: orientation)
        return app
    }

    /// Turns the iPad and waits until the app's window has that shape and the first card
    /// has the same frame in two readings in a row.
    func turn(
        _ app: XCUIApplication,
        to orientation: UIDeviceOrientation,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let hasShape = {
            let frame = app.windows.firstMatch.exists ? app.windows.firstMatch.frame : .zero
            return frame.width > 0 && (frame.width > frame.height) == orientation.isLandscape
        }
        if !hasShape() { XCUIDevice.shared.orientation = orientation }
        XCTAssertTrue(isReached(hasShape), "the window did not turn", file: file, line: line)

        // The window takes its new shape before the cards finish moving into it.
        // A screen without a card has nothing to wait for.
        let firstCard = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Ring ")).firstMatch
        guard firstCard.exists else { return }
        var last = firstCard.frame
        _ = isReached {
            guard firstCard.exists else { return false }
            let frame = firstCard.frame
            guard frame.width > 0, frame.height > 0 else { return false }
            defer { last = frame }
            return frame == last
        }
    }

    /// Moves the held clock. The app knows the steps 1, 20 and 45 seconds (`HeldTime.steps`).
    func moveClock(
        by seconds: Int,
        in app: XCUIApplication,
        leadsTo state: ScreenState,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertFalse(state.isReached(), "before the clock moved already \(state.name)", file: file, line: line)
        CFNotificationCenterPostNotification(
            CFNotificationCenterGetDarwinNotifyCenter(),
            CFNotificationName("org.example.openfrontbell.clock.forward.\(seconds)" as CFString),
            nil,
            nil,
            true
        )
        waitFor(state, in: app, "\(seconds) seconds later", file: file, line: line)
    }

    // MARK: Pictures and words for failures

    /// Reads the whole screen in one snapshot: `debugDescription` is the one public XCTest call
    /// that answers with the element tree as text, so a screen that changes while a failure is
    /// being written cannot hide the reason of the failure. The lines of the tree are printed
    /// like `StaticText, 0x..., {{x, y}, {w, h}}, label: 'Settings'`.
    func screenSummary(_ app: XCUIApplication) -> String {
        var texts: [String] = []
        var buttons: [String] = []
        for line in app.debugDescription.split(separator: "\n") {
            guard let element = screenElement(inTreeLine: String(line)) else { continue }
            guard !element.label.isEmpty else { continue }
            if element.kind == "StaticText" {
                if !texts.contains(element.label) { texts.append(element.label) }
            } else if element.kind == "Button" {
                buttons.append(element.label)
            }
        }
        return "texts=\(texts) buttons=\(buttons)"
    }

    /// The kind and the label of one line of the element tree, or nil for a line that is not a
    /// static text or a button.
    private func screenElement(inTreeLine line: String) -> (kind: String, label: String)? {
        var rest = Substring(line.trimmingCharacters(in: .whitespaces))
        if rest.hasPrefix("→") {
            rest = Substring(String(rest.dropFirst()).trimmingCharacters(in: .whitespaces))
        }
        let kind = String(rest.prefix { $0 != "," && !$0.isWhitespace })
        guard kind == "StaticText" || kind == "Button" else { return nil }
        return (kind, quotedValue(after: "label: ", in: rest) ?? "")
    }

    /// The words between the quotes after `label: `. A label may hold an apostrophe, as in
    /// "Let's set up your front door", so the closing quote is the one that ends the line or
    /// comes just before the next `attribute: `.
    private func quotedValue(after key: String, in line: Substring) -> String? {
        guard let keyRange = line.range(of: key) else { return nil }
        let value = line[keyRange.upperBound...]
        guard let opening = value.first, opening == "'" || opening == "\"" else { return nil }
        let start = value.index(after: value.startIndex)
        var index = start
        while index < value.endIndex {
            if value[index] == opening {
                let after = value.index(after: index)
                if after == value.endIndex { return String(value[start..<index]) }
                let tail = value[after...]
                if tail.hasPrefix(", ") {
                    let attribute = tail.dropFirst(2).prefix { $0 != ":" }
                    let next = tail.dropFirst(2 + attribute.count)
                    if !attribute.isEmpty, !attribute.contains(where: { $0.isWhitespace }), next.hasPrefix(": ") {
                        return String(value[start..<index])
                    }
                }
            }
            index = value.index(after: index)
        }
        return nil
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

    func attachScreenshot(_ app: XCUIApplication, named name: String) {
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
}
