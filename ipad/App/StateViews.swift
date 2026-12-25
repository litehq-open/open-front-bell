import SwiftUI
import FrontBellCore

/// Ringing: the bell is ringing in the office.
struct RingingView: View {
    let company: Company
    let theme: Theme
    let onCancel: () -> Void

    static let message = "Please wait here. Someone will open the door."

    static func title(company: Company) -> String {
        "Ringing \(company.name)."
    }

    var body: some View {
        StateScreen(
            title: RingingView.title(company: company),
            message: RingingView.message,
            theme: theme,
            buttons: [StateButton(title: "Cancel", kind: .primary, action: onCancel)]
        )
    }
}

/// Coming: the company answered the bell. Only ever shown from `RingSession.State.coming`.
struct ComingView: View {
    let company: Company
    let theme: Theme

    static let title = "Someone is on the way."

    static func message(company: Company) -> String {
        "\(company.name) saw your bell. Please wait by the door."
    }

    var body: some View {
        StateScreen(
            title: ComingView.title,
            message: ComingView.message(company: company),
            theme: theme
        )
    }
}

/// No answer: the bell rang or the wait ran out without an answer.
struct NoAnswerView: View {
    let company: Company
    let theme: Theme
    let onRingAgain: () -> Void
    let onChooseAnother: () -> Void

    static let title = "No answer yet."

    static func message(company: Company) -> String {
        "\(company.name) may be in a meeting."
    }

    var body: some View {
        StateScreen(
            title: NoAnswerView.title,
            message: NoAnswerView.message(company: company),
            theme: theme,
            buttons: [
                StateButton(title: "Ring again", kind: .primary, action: onRingAgain),
                StateButton(title: "Choose another company", kind: .secondary, action: onChooseAnother),
            ]
        )
    }
}

/// Bell problem: the bell failed and no system received the ring. Never pretends it rang.
struct BellProblemView: View {
    let theme: Theme

    static let title = "We couldn't ring the bell."
    static let message = "Please call or try again."

    var body: some View {
        StateScreen(
            title: BellProblemView.title,
            message: BellProblemView.message,
            theme: theme
        )
    }
}

/// Closed: the door's hours say no ringing right now. The cards are shown but do nothing.
struct ClosedView: View {
    let theme: Theme
    let nextOpenText: String
    let companies: [Company]

    static let title = "We're closed right now."

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        GeometryReader { geometry in
            let columns = Look.columnCount(
                width: geometry.size.width,
                height: geometry.size.height,
                accessibility: dynamicTypeSize.isAccessibilitySize
            )
            ScrollView {
                VStack(alignment: .leading, spacing: Look.zero) {
                    ScreenTitle(text: ClosedView.title)
                    Text(nextOpenText)
                        .lookFont(.body)
                        .foregroundStyle(Look.text)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, Look.titleToBodySpacing)
                    CompanyGrid(companies: companies, enabled: false, theme: theme, columns: columns, onRing: { _ in })
                        .padding(.top, Look.sectionSpacing)
                }
                .padding(Look.screenPadding)
                .frame(maxWidth: Look.contentMaxWidth, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
        }
    }
}
