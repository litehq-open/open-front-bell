import SwiftUI
import FrontBellCore

/// What tapping a company does, said on the card itself.
enum CardAction: Equatable, Sendable {
    case ring
    case leaveMessage

    var title: String {
        switch self {
        case .ring: return "Ring"
        case .leaveMessage: return "Leave a message"
        }
    }

    var symbol: String {
        switch self {
        case .ring: return "bell"
        case .leaveMessage: return "envelope"
        }
    }

    /// What VoiceOver reads for the whole card.
    func label(for company: Company) -> String {
        switch self {
        case .ring: return Formatting.cardLabel(company)
        case .leaveMessage: return "Leave a message for \(Formatting.cardLabel(company, ringing: false))"
        }
    }
}

/// The symbol and words at the bottom right of a card, or the right of a row.
struct CardActionLabel: View {
    let action: CardAction
    let theme: Theme

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: action.symbol)
                .font(.system(size: 16, weight: .regular))
            Text(action.title)
                .lookFont(.cardAction)
        }
        .foregroundStyle(theme.onCard)
        .fixedSize()
    }
}
