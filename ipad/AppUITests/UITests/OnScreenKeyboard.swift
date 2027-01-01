import XCTest

/// Fails when the simulator shows no keyboard on the screen, because then nobody sees what a
/// keyboard covers. The simulator hides it while the Mac's own keyboard is connected.
///
/// Turn it on once, before the simulator starts:
///
///     xcrun simctl shutdown all
///     defaults write com.apple.iphonesimulator ConnectHardwareKeyboard -bool false
///
/// In an open Simulator it is I/O > Keyboard, with Connect Hardware Keyboard off.
@MainActor
extension XCTestCase {
    /// The keyboard's frame once it is really on the screen. A connected Mac keyboard leaves
    /// a keyboard element that is missing, off the screen, or only a thin bar.
    @discardableResult
    func requireOnScreenKeyboard(
        _ app: XCUIApplication,
        _ label: String,
        timeout: TimeInterval = 3,
        file: StaticString = #filePath,
        line: UInt = #line
    ) -> CGRect {
        let keyboard = app.keyboards.firstMatch
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if keyboard.exists {
                let window = app.windows.firstMatch.frame
                let shown = keyboard.frame.intersection(window)
                if !shown.isNull, shown.height >= 200, app.keys.count > 0 { return keyboard.frame }
            }
            Thread.sleep(forTimeInterval: 0.1)
        } while Date() < deadline
        XCTFail(
            "\(label): no on-screen keyboard. Turn off Connect Hardware Keyboard in the simulator "
                + "(see OnScreenKeyboard.swift) and run again.",
            file: file,
            line: line
        )
        return .null
    }
}
