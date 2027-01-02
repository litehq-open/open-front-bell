import SwiftUI
import FrontBellCore

/// The white logo square, 40 by 40, or the owner's own logo.
struct LogoView: View {
    let logoURL: URL?
    let buildingName: String
    let letterColor: Color

    var body: some View {
        Group {
            if let logoURL {
                AsyncImage(url: logoURL) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFit()
                    } else {
                        letterSquare
                    }
                }
            } else {
                letterSquare
            }
        }
        .frame(width: Look.logoSize, height: Look.logoSize)
        .accessibilityHidden(true)
    }

    private var letterSquare: some View {
        ZStack {
            Rectangle().fill(Look.card)
            Text(initial)
                .font(.system(size: 20, weight: .bold))
                .foregroundStyle(letterColor)
        }
    }

    private var initial: String {
        let trimmed = buildingName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = trimmed.first else { return "" }
        return String(first).uppercased()
    }
}

/// The block (upright) or left panel (on its side) on First, Find and Closed. It is the owner
/// colour, or light grey with a "Closed" mark while closed, whatever the owner colour is.
struct VisitorHeader: View {
    let buildingName: String
    let logoURL: URL?
    let time: String
    let theme: Theme
    let title: String
    let words: String
    let hoursLine: String?
    let wide: Bool
    let closed: Bool
    var onBack: (() -> Void)? = nil
    var onOpenSettings: (() -> Void)? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var background: Color { closed ? Look.closed : theme.owner }
    private var foreground: Color { closed ? Look.text : theme.onOwner }
    private var padding: CGFloat { wide ? Look.panelPadding : Look.blockPadding }

    var body: some View {
        if wide {
            VStack(alignment: .leading, spacing: 0) {
                topRow
                Spacer(minLength: Look.sectionSpacing)
                titleAndWords
                Spacer(minLength: Look.sectionSpacing)
                if onBack != nil {
                    backButton
                }
                if let hoursLine {
                    hoursText(hoursLine)
                        .padding(.top, onBack == nil ? 0 : Look.gridSpacing)
                }
            }
            .padding(padding)
            .frame(width: Look.panelWidth, alignment: .topLeading)
            .frame(maxHeight: .infinity, alignment: .topLeading)
            .background(background.ignoresSafeArea())
        } else {
            VStack(alignment: .leading, spacing: 0) {
                topRow
                titleAndWords
                    .padding(.top, 28)
                if onBack != nil {
                    backButton
                        .padding(.top, Look.gridSpacing)
                }
                if let hoursLine {
                    hoursText(hoursLine)
                        .padding(.top, Look.sectionSpacing)
                }
            }
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(background.ignoresSafeArea(edges: .top))
        }
    }

    private var topRow: some View {
        HStack(alignment: .center, spacing: 12) {
            LogoView(logoURL: logoURL, buildingName: buildingName, letterColor: theme.onCard)
                .contentShape(Rectangle())
                .onLongPressGesture(minimumDuration: 5, maximumDistance: 24) { onOpenSettings?() }
                .accessibilityAction(named: Text("Open settings")) { onOpenSettings?() }
                .transaction { if reduceMotion { $0.animation = nil } }
            Text(buildingName)
                .lookFont(.headerName)
                .foregroundStyle(foreground)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Spacer(minLength: 8)
            Text(time)
                .lookFont(.small)
                .monospacedDigit()
                .foregroundStyle(foreground)
                .fixedSize()
        }
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: Text("Open settings")) { onOpenSettings?() }
    }

    private var titleAndWords: some View {
        VStack(alignment: .leading, spacing: Look.titleToBodySpacing) {
            if closed {
                ClosedMark()
            }
            Text(title)
                .lookFont(.title)
                .foregroundStyle(foreground)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
            Text(words)
                .lookFont(.body)
                .foregroundStyle(foreground)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var backButton: some View {
        Button("Back") {
            onBack?()
        }
        .buttonStyle(OnOwnerOutlineButtonStyle(theme: theme))
    }

    private func hoursText(_ text: String) -> some View {
        Text(text)
            .lookFont(.small)
            .foregroundStyle(foreground)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The owner's notice in a bordered box above the cards. It wraps when it is long.
struct NoticeView: View {
    let text: String

    var body: some View {
        Text(text)
            .lookFont(.body)
            .foregroundStyle(Look.text)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Look.cardPadding)
            .padding(.vertical, Look.noticeVerticalPadding)
            .background(Look.card)
            .clipShape(RoundedRectangle(cornerRadius: Look.corner))
            .overlay(
                RoundedRectangle(cornerRadius: Look.corner)
                    .strokeBorder(Look.cardBorder, lineWidth: Look.borderWidth)
            )
    }
}
