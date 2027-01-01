import FrontBellCore
import SwiftUI
import Testing
import UIKit
@testable import OpenFrontBell

@MainActor
struct VisitorDesignTests {
    private let plain = Company(id: "marlow-law", name: "Marlow Law", whereToFind: "Suite 1")
    private let withPhone = Company(id: "marlow-law", name: "Marlow Law", whereToFind: "Suite 1", phone: "555 0100")

    // MARK: No answer and Bell problem

    @Test func ringAgainIsTheMainButtonAndRings() {
        var tapped: [String] = []
        let actions = RingOutcome.actions(
            onRingAgain: { tapped.append("again") },
            onChooseAnother: { tapped.append("another") }
        )
        #expect(actions.map(\.title) == ["Ring again", "Choose another company"])
        #expect(actions.map(\.filled) == [true, false])
        actions.forEach { $0.action() }
        #expect(tapped == ["again", "another"])
    }

    @Test func noAnswerHasItsOwnSymbol() {
        let symbols = [
            DetailsRingState.ringing(plain).symbol,
            DetailsRingState.noAnswer(plain).symbol,
            DetailsRingState.bellProblem(plain).symbol,
        ]
        #expect(symbols == ["bell.fill", "clock.fill", "bell.slash"])
        for symbol in symbols + ["envelope", "minus.circle.fill"] {
            #expect(UIImage(systemName: symbol) != nil, "\(symbol)")
        }
    }

    @Test func circlesMoveOnlyWhileRingingAndNotWithReduceMotion() {
        #expect(PulsingSymbol.moves(ringing: DetailsRingState.ringing(plain).pulses, reduceMotion: false))
        #expect(!PulsingSymbol.moves(ringing: DetailsRingState.ringing(plain).pulses, reduceMotion: true))
        #expect(!PulsingSymbol.moves(ringing: DetailsRingState.noAnswer(plain).pulses, reduceMotion: false))
        #expect(!PulsingSymbol.moves(ringing: DetailsRingState.bellProblem(plain).pulses, reduceMotion: false))
    }

    @Test func wordsOfferACallOnlyWithANumber() {
        #expect(DetailsRingState.noAnswer(plain).message == "Marlow Law may be in a meeting. Please try again.")
        #expect(DetailsRingState.bellProblem(plain).message == "Please try again.")
        #expect(DetailsRingState.noAnswer(plain).phone == nil)

        #expect(DetailsRingState.noAnswer(withPhone).message == "Marlow Law may be in a meeting. You can also call:")
        #expect(DetailsRingState.bellProblem(withPhone).message == "Please try again, or call:")
        #expect(DetailsRingState.noAnswer(withPhone).phone == "555 0100")
        #expect(DetailsRingState.bellProblem(withPhone).phone == "555 0100")
        #expect(DetailsRingState.ringing(withPhone).phone == nil)
    }

    // MARK: Closed

    @Test func closedBlockReadsWellAndDiffersFromDarkOwnerColors() throws {
        #expect(Look.textRGB.contrast(with: Look.closedRGB) >= Look.minimumContrast)
        #expect(Look.whiteRGB.contrast(with: Look.textRGB) >= Look.minimumContrast)
        for hex in ["#000000", "#111111", "#0A0B10", Look.defaultOwnerHex] {
            let owner = try #require(RGB(hex: hex))
            #expect(owner.contrast(with: Look.closedRGB) >= Look.minimumContrast, "\(hex)")
        }
    }

    @Test func cardsSayWhatTheyDo() {
        #expect(CardAction.ring.title == "Ring")
        #expect(CardAction.ring.label(for: plain) == "Ring Marlow Law, Suite 1")
        #expect(CardAction.leaveMessage.title == "Leave a message")
        #expect(CardAction.leaveMessage.label(for: plain) == "Leave a message for Marlow Law, Suite 1")
    }

    // MARK: After hours on its side

    @Test func nameAndPhoneShareARowOnlyWhenPairedAndBothAsked() {
        func rows(_ fields: [DetailsForm.Field], _ paired: Bool) -> [[DetailsForm.Field]] {
            DetailsFieldRow.rows(for: fields, paired: paired).map(\.fields)
        }
        let all: [DetailsForm.Field] = [.name, .phone, .email, .message]
        #expect(rows(all, true) == [[.name, .phone], [.email], [.message]])
        #expect(rows(all, false) == [[.name], [.phone], [.email], [.message]])
        #expect(rows([.name, .email], true) == [[.name], [.email]])
        #expect(rows([], true) == [])
    }

    // MARK: Status bar and launch arguments

    @Test(arguments: ["2026-01-04T20:41:00Z", "2026-01-04T06:00:00Z"])
    func visitorScreensHideTheStatusBar(time: String) async throws {
        let options = LaunchOptions.parse(["--samples", "--time", time])
        let model = AppModel(configuration: options.configuration)
        let settings = try #require(model.settings)
        let session = try #require(model.session)
        let scene = try #require(
            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        )
        let controller = UIHostingController(rootView: VisitorRoot(model: model, settings: settings, session: session))
        let window = UIWindow(windowScene: scene)
        window.rootViewController = controller
        window.isHidden = false
        defer { window.isHidden = true }
        for _ in 0..<100 where !controller.prefersStatusBarHidden {
            window.layoutIfNeeded()
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(controller.prefersStatusBarHidden)
    }

    @Test func phoneAndColorArgumentsChangeTheSamples() {
        let plain = LaunchOptions.parse(["--samples"]).configuration.settings
        #expect(plain?.companies.allSatisfy { $0.phone == nil } == true)
        let changed = LaunchOptions.parse(["--samples", "--company-phones", "--color", "#111111"]).configuration.settings
        #expect(changed?.companies.allSatisfy { $0.phone == Samples.companyPhone } == true)
        #expect(changed?.color == "#111111")
        #expect(LaunchOptions.parse(["--color", "black"]).ownerColor == nil)
    }
}
