import SwiftUI
import FrontBellCore

/// The header and the background every visitor screen shares.
struct VisitorScaffold<Content: View>: View {
    let buildingName: String
    let time: String
    let theme: Theme
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: Look.zero) {
            HeaderView(buildingName: buildingName, time: time, theme: theme)
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .background(Look.background.ignoresSafeArea())
    }
}

/// The owner colour across the top, with the building's name and the time.
struct HeaderView: View {
    let buildingName: String
    let time: String
    let theme: Theme

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Look.headerSpacing) {
            Text(buildingName)
                .lookFont(.companyName)
                .foregroundStyle(theme.onOwner)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: Look.headerSpacing)
            Text(time)
                .lookFont(.body)
                .monospacedDigit()
                .foregroundStyle(theme.onOwner)
                .fixedSize()
        }
        .padding(.horizontal, Look.screenPadding)
        .padding(.vertical, Look.headerPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(theme.owner.ignoresSafeArea(edges: .top))
    }
}

/// The big title at the top of a screen. VoiceOver treats it as a heading.
struct ScreenTitle: View {
    let text: String

    var body: some View {
        Text(text)
            .lookFont(.title)
            .foregroundStyle(Look.text)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }
}

/// The owner's notice, a card under the title.
struct NoticeView: View {
    let text: String

    var body: some View {
        Text(text)
            .lookFont(.body)
            .foregroundStyle(Look.text)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Look.cardPadding)
            .background(Look.card)
            .clipShape(RoundedRectangle(cornerRadius: Look.corner))
            .overlay(
                RoundedRectangle(cornerRadius: Look.corner)
                    .strokeBorder(Look.cardBorder, lineWidth: Look.borderWidth)
            )
    }
}

/// A button on a state screen.
struct StateButton: Identifiable {
    enum Kind {
        case primary
        case secondary
    }

    let title: String
    let kind: Kind
    let action: () -> Void

    var id: String { title }
}

/// Title, message and optional buttons: the shape of Ringing, Coming, No answer and Bell problem.
struct StateScreen: View {
    let title: String
    let message: String
    let theme: Theme
    var buttons: [StateButton] = []

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Look.zero) {
                ScreenTitle(text: title)
                Text(message)
                    .lookFont(.body)
                    .foregroundStyle(Look.text)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, Look.titleToBodySpacing)
                if !buttons.isEmpty {
                    VStack(spacing: Look.buttonSpacing) {
                        ForEach(buttons) { button in
                            switch button.kind {
                            case .primary:
                                Button(button.title, action: button.action)
                                    .buttonStyle(PrimaryButtonStyle(theme: theme))
                            case .secondary:
                                Button(button.title, action: button.action)
                                    .buttonStyle(SecondaryButtonStyle())
                            }
                        }
                    }
                    .padding(.top, Look.sectionSpacing)
                }
            }
            .padding(Look.screenPadding)
            .frame(maxWidth: Look.stateMaxWidth, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
    }
}
