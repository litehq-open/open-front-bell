import SwiftUI
import FrontBellCore

/// The words, symbols and buttons No answer and Bell problem share, with and without details.
@MainActor
enum RingOutcome {
    static let ringingSymbol = "bell.fill"
    static let noAnswerSymbol = "clock.fill"
    static let bellProblemSymbol = "bell.slash"

    static func noAnswerMessage(company: Company) -> String {
        let meeting = "\(company.name) may be in a meeting."
        return company.phoneToShow == nil ? "\(meeting) Please try again." : "\(meeting) You can also call:"
    }

    static func bellProblemMessage(company: Company) -> String {
        company.phoneToShow == nil ? "Please try again." : "Please try again, or call:"
    }

    /// Most people want to ring again, so that is the main button and comes first.
    static func actions(
        onRingAgain: @escaping () -> Void,
        onChooseAnother: @escaping () -> Void
    ) -> [StateAction] {
        [
            StateAction(title: "Ring again", filled: true, action: onRingAgain),
            StateAction(title: "Choose another company", filled: false, action: onChooseAnother),
        ]
    }
}

/// The company's business number, large. It wraps when it is long, so no digit is ever cut off.
struct CompanyPhoneText: View {
    let phone: String
    let color: Color
    var role: TextRole = .title

    var body: some View {
        Text(phone)
            .lookFont(role)
            .monospacedDigit()
            .foregroundStyle(color)
            .fixedSize(horizontal: false, vertical: true)
    }
}
