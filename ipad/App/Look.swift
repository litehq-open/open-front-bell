import SwiftUI
import UIKit

/// A colour in sRGB, 0 to 1 per channel.
struct RGB: Equatable, Sendable {
    let red: Double
    let green: Double
    let blue: Double

    init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    /// Reads "#RRGGBB" or "RRGGBB". Returns nil for anything else.
    init?(hex: String) {
        var text = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.hasPrefix("#") { text.removeFirst() }
        guard text.count == 6, text.allSatisfy({ $0.isASCII && $0.isHexDigit }),
              let value = UInt32(text, radix: 16) else { return nil }
        self.red = Double((value >> 16) & 0xFF) / 255
        self.green = Double((value >> 8) & 0xFF) / 255
        self.blue = Double(value & 0xFF) / 255
    }

    var color: Color {
        Color(.sRGB, red: red, green: green, blue: blue, opacity: 1)
    }

    /// Reads a SwiftUI colour as sRGB. Falls back to the default owner colour.
    init(color: Color) {
        let ui = UIColor(color)
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        if ui.getRed(&red, green: &green, blue: &blue, alpha: &alpha) {
            self.init(red: Double(red), green: Double(green), blue: Double(blue))
        } else {
            self = Look.defaultOwnerRGB
        }
    }

    /// "#RRGGBB" for saving.
    var hex: String {
        func byte(_ value: Double) -> Int {
            min(255, max(0, Int((value * 255).rounded())))
        }
        return String(format: "#%02X%02X%02X", byte(red), byte(green), byte(blue))
    }

    /// Relative luminance as WCAG 2.x defines it.
    var luminance: Double {
        func linear(_ channel: Double) -> Double {
            channel <= 0.04045 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    /// WCAG contrast ratio, from 1 to 21.
    func contrast(with other: RGB) -> Double {
        let a = luminance
        let b = other.luminance
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }
}

/// Every colour, size, corner and spacing the app uses. Nothing else names one.
enum Look {
    // MARK: Colours

    static let backgroundRGB = RGB(hex: "#F4F5F6")!
    static let cardRGB = RGB(hex: "#FFFFFF")!
    static let cardBorderRGB = RGB(hex: "#D9DBDF")!
    static let textRGB = RGB(hex: "#17181C")!
    static let secondTextRGB = RGB(hex: "#4A4B55")!
    static let defaultOwnerHex = "#0F6B4C"
    static let defaultOwnerRGB = RGB(hex: "#0F6B4C")!
    static let whiteRGB = RGB(hex: "#FFFFFF")!
    static let blackRGB = RGB(hex: "#000000")!
    static let pressedCardRGB = RGB(hex: "#E6E8EB")!
    static let disabledCardRGB = RGB(hex: "#ECEEF1")!
    static let closedRGB = RGB(hex: "#DDDFE3")!
    static let searchBorderRGB = RGB(hex: "#9A9DA6")!
    /// The words in an empty search box: the same helper grey as the other secondary text,
    /// not the system's fainter placeholder grey.
    static let searchPromptRGB = secondTextRGB

    static var background: Color { backgroundRGB.color }
    static var card: Color { cardRGB.color }
    static var cardBorder: Color { cardBorderRGB.color }
    static var text: Color { textRGB.color }
    static var secondText: Color { secondTextRGB.color }
    static var pressedCard: Color { pressedCardRGB.color }
    static var disabledCard: Color { disabledCardRGB.color }
    static var white: Color { whiteRGB.color }
    static var closed: Color { closedRGB.color }
    static var searchBorder: Color { searchBorderRGB.color }
    static var searchPrompt: Color { searchPromptRGB.color }

    /// The owner colour as sRGB. Falls back to the default green when missing or invalid.
    static func ownerRGB(_ hex: String?) -> RGB {
        guard let hex, let rgb = RGB(hex: hex) else { return defaultOwnerRGB }
        return rgb
    }

    /// The least contrast text or a symbol needs on its background.
    static let minimumContrast: Double = 4.5

    /// The owner colour for text or a symbol on white: the owner colour when it has at least
    /// 4.5 to 1 contrast on white, otherwise the normal text colour.
    static func readableOnWhiteRGB(onOwnerHex hex: String?) -> RGB {
        let owner = ownerRGB(hex)
        return owner.contrast(with: whiteRGB) >= minimumContrast ? owner : textRGB
    }

    /// White or black text on the owner colour, whichever contrasts more. White wins a tie.
    static func readableTextColor(onOwnerHex hex: String?) -> RGB {
        let owner = ownerRGB(hex)
        return owner.contrast(with: whiteRGB) >= owner.contrast(with: blackRGB) ? whiteRGB : blackRGB
    }

    /// The contrast ratio of the text colour the rule picks on the owner colour. Always at least 4.5.
    static func textContrast(onOwnerHex hex: String?) -> Double {
        ownerRGB(hex).contrast(with: readableTextColor(onOwnerHex: hex))
    }

    // MARK: Sizes

    static let titleSize: CGFloat = 44
    static let stateTitleSize: CGFloat = 48
    static let companyNameSize: CGFloat = 26
    static let bodySize: CGFloat = 20
    static let stateBodySize: CGFloat = 24
    static let smallestSize: CGFloat = 16
    static let corner: CGFloat = 4
    static let borderWidth: CGFloat = 1
    static let pressedBorderWidth: CGFloat = 2
    static let targetHeight: CGFloat = 64
    static let setupTargetHeight: CGFloat = 44
    static let setupButtonVerticalPadding: CGFloat = 8
    static let setupFieldVerticalPadding: CGFloat = 12
    static let setupRowVerticalPadding: CGFloat = 10
    static let setupStartMinHeight: CGFloat = 520
    static let setupStartMaxWidth: CGFloat = 560
    static let setupNoticeBackMaxWidth: CGFloat = 320
    static let zero: CGFloat = 0
    static let logoSize: CGFloat = 40
    static let panelWidth: CGFloat = 372
    static let outerCircleSize: CGFloat = 250
    static let innerCircleSize: CGFloat = 164
    static let checkCircleSize: CGFloat = 88
    static let symbolSize: CGFloat = 76
    static let cardMaxHeight: CGFloat = 220
    static let largeCardMaxHeight: CGFloat = 260

    // MARK: Details

    static let detailsSymbolOuterSize: CGFloat = 140
    static let detailsSymbolInnerSize: CGFloat = 92
    static let detailsSymbolGlyphSize: CGFloat = 44
    static let detailsCompactSymbolOuterSize: CGFloat = 72
    static let detailsCompactSymbolInnerSize: CGFloat = 48
    static let detailsCompactSymbolGlyphSize: CGFloat = 24
    static let detailsOwnerPadding: CGFloat = 24
    static let detailsCompactPadding: CGFloat = 16
    static let detailsCompactSpacing: CGFloat = 8
    static let detailsFieldSpacing: CGFloat = 8
    static let detailsFieldVerticalPadding: CGFloat = 12
    static let detailsMessageMinHeight: CGFloat = 120
    static let detailsFormMaxWidth: CGFloat = 720
    static let detailsDisabledOpacity: Double = 0.45
    static let detailsKeyboardMinHeight: CGFloat = 120

    // MARK: Spacing

    static let screenPadding: CGFloat = 32
    static let blockPadding: CGFloat = 40
    static let panelPadding: CGFloat = 32
    static let cardsPadding: CGFloat = 36
    static let headerPadding: CGFloat = 20
    static let cardPadding: CGFloat = 20
    static let gridSpacing: CGFloat = 16
    static let listSpacing: CGFloat = 8
    static let fieldGroupSpacing: CGFloat = 16
    static let sectionSpacing: CGFloat = 24
    static let titleToBodySpacing: CGFloat = 12
    static let cardContentSpacing: CGFloat = 8
    static let buttonSpacing: CGFloat = 16
    static let buttonHorizontalPadding: CGFloat = 28
    static let buttonVerticalPadding: CGFloat = 12
    static let badgeHorizontalPadding: CGFloat = 16
    static let badgeVerticalPadding: CGFloat = 6
    static let headerSpacing: CGFloat = 16
    static let contentMaxWidth: CGFloat = 1120
    static let stateMaxWidth: CGFloat = 720
    static let searchHeight: CGFloat = 64
    static let noticeVerticalPadding: CGFloat = 12

    // MARK: Choice menu and Settings pages

    /// A choice menu field is 52 points high at the normal text sizes and grows with the text.
    static let choiceMenuFieldHeight: CGFloat = 52
    /// A row in a choice menu is at least 56 points high.
    static let choiceMenuRowMinHeight: CGFloat = 56
    static let choiceMenuRowVerticalPadding: CGFloat = 6
    static let choiceMenuGap: CGFloat = 8
    static let choiceMenuCardPadding: CGFloat = 8
    static let choiceMenuMaxHeight: CGFloat = 480
    static let choiceMenuMinWidth: CGFloat = 300
    static let choiceMenuMaxWidth: CGFloat = 420
    static let choiceMenuMargin: CGFloat = 16
    /// The tint on the chosen row is the owner colour at this opacity.
    static let choiceMenuChosenOpacity: Double = 0.12
    /// The soft shadow under a choice menu card.
    static let choiceMenuShadowRadius: CGFloat = 16
    static let choiceMenuShadowY: CGFloat = 8
    static let choiceMenuShadowOpacity: Double = 0.16

    /// The side menu is 292 points wide; a row is at least 72 points high.
    static let settingsMenuWidth: CGFloat = 292
    static let settingsMenuRowMinHeight: CGFloat = 72
    static let settingsMenuRowHorizontalPadding: CGFloat = 24
    static let settingsMenuRowVerticalPadding: CGFloat = 13
    static let settingsArrowWidth: CGFloat = 52
    /// A swipe must start at least this far from every screen edge, away from iPadOS gestures.
    static let swipeEdgeMargin: CGFloat = 24
    /// A swipe must travel at least this far sideways.
    static let swipeMinDistance: CGFloat = 60

    // MARK: Rules

    /// Cards show a press state by going a shade darker and a thicker border.
    static let pressedOpacity: Double = 0.75

    /// Cards are at most 260 high for one or two companies and 220 otherwise.
    static func cardMaxHeight(companyCount: Int) -> CGFloat {
        companyCount <= 2 ? largeCardMaxHeight : cardMaxHeight
    }
}

/// The owner colour, the text colour that reads on it, and the owner colour that reads on white.
struct Theme: Equatable, Sendable {
    let ownerRGB: RGB
    let onOwnerRGB: RGB
    let onCardRGB: RGB

    init(hex: String?) {
        ownerRGB = Look.ownerRGB(hex)
        onOwnerRGB = Look.readableTextColor(onOwnerHex: hex)
        onCardRGB = Look.readableOnWhiteRGB(onOwnerHex: hex)
    }

    var owner: Color { ownerRGB.color }
    var onOwner: Color { onOwnerRGB.color }
    var onCard: Color { onCardRGB.color }
}

/// The text sizes in the design. Each one scales with the iPad's text size.
struct TextRole: Sendable {
    let size: CGFloat
    let weight: Font.Weight
    let relativeTo: Font.TextStyle

    static let title = TextRole(size: Look.titleSize, weight: .bold, relativeTo: .largeTitle)
    static let stateTitle = TextRole(size: Look.stateTitleSize, weight: .bold, relativeTo: .largeTitle)
    static let companyName = TextRole(size: Look.companyNameSize, weight: .bold, relativeTo: .title2)
    static let headerName = TextRole(size: Look.bodySize, weight: .bold, relativeTo: .headline)
    static let listName = TextRole(size: Look.bodySize, weight: .bold, relativeTo: .headline)
    static let stateBody = TextRole(size: Look.stateBodySize, weight: .regular, relativeTo: .title3)
    static let body = TextRole(size: Look.bodySize, weight: .regular, relativeTo: .body)
    static let small = TextRole(size: Look.smallestSize, weight: .regular, relativeTo: .callout)
    static let smallBold = TextRole(size: Look.smallestSize, weight: .semibold, relativeTo: .callout)
    static let button = TextRole(size: Look.bodySize, weight: .semibold, relativeTo: .body)
    static let cardAction = TextRole(size: Look.smallestSize, weight: .semibold, relativeTo: .callout)

    /// Company names on cards use the size the directory layout picks for the number of companies.
    static func companyName(size: CGFloat) -> TextRole {
        TextRole(size: size, weight: .bold, relativeTo: .title2)
    }
}

private struct LookFontModifier: ViewModifier {
    let role: TextRole
    @ScaledMetric private var size: CGFloat

    init(role: TextRole) {
        self.role = role
        _size = ScaledMetric(wrappedValue: role.size, relativeTo: role.relativeTo)
    }

    func body(content: Content) -> some View {
        content.font(.system(size: size, weight: role.weight))
    }
}

extension View {
    func lookFont(_ role: TextRole) -> some View {
        modifier(LookFontModifier(role: role))
    }
}

/// Main button: filled with the owner colour.
struct PrimaryButtonStyle: ButtonStyle {
    let theme: Theme

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .lookFont(.button)
            .foregroundStyle(theme.onOwner)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, Look.buttonHorizontalPadding)
            .padding(.vertical, Look.buttonVerticalPadding)
            .frame(minHeight: Look.targetHeight)
            .background(theme.owner.opacity(configuration.isPressed ? Look.pressedOpacity : 1))
            .clipShape(RoundedRectangle(cornerRadius: Look.corner))
    }
}

/// Second button: white card with a border. Pass `fillsWidth: true` for a full-width button.
struct SecondaryButtonStyle: ButtonStyle {
    var fillsWidth = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .lookFont(.button)
            .foregroundStyle(Look.text)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, Look.buttonHorizontalPadding)
            .padding(.vertical, Look.buttonVerticalPadding)
            .frame(maxWidth: fillsWidth ? .infinity : nil, minHeight: Look.targetHeight)
            .background(configuration.isPressed ? Look.pressedCard : Look.card)
            .clipShape(RoundedRectangle(cornerRadius: Look.corner))
            .overlay(
                RoundedRectangle(cornerRadius: Look.corner)
                    .strokeBorder(
                        configuration.isPressed ? Look.text : Look.cardBorder,
                        lineWidth: configuration.isPressed ? Look.pressedBorderWidth : Look.borderWidth
                    )
            )
    }
}

/// Set-up main button: 44 pt high, filled with the owner colour. Pass `fillsWidth: false`
/// for a compact button beside other controls, such as Back to the front door in Settings.
struct SetupPrimaryButtonStyle: ButtonStyle {
    let theme: Theme
    var fillsWidth = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .lookFont(.button)
            .foregroundStyle(theme.onOwner)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, Look.buttonHorizontalPadding)
            .padding(.vertical, Look.setupButtonVerticalPadding)
            .frame(maxWidth: fillsWidth ? .infinity : nil, minHeight: Look.setupTargetHeight)
            .background(theme.owner.opacity(configuration.isPressed ? Look.pressedOpacity : 1))
            .clipShape(RoundedRectangle(cornerRadius: Look.corner))
    }
}

/// Set-up second button: 44 pt high, white with a border.
struct SetupSecondaryButtonStyle: ButtonStyle {
    var fillsWidth = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .lookFont(.button)
            .foregroundStyle(Look.text)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, Look.buttonHorizontalPadding)
            .padding(.vertical, Look.setupButtonVerticalPadding)
            .frame(maxWidth: fillsWidth ? .infinity : nil, minHeight: Look.setupTargetHeight)
            .background(configuration.isPressed ? Look.pressedCard : Look.card)
            .clipShape(RoundedRectangle(cornerRadius: Look.corner))
            .overlay(
                RoundedRectangle(cornerRadius: Look.corner)
                    .strokeBorder(
                        configuration.isPressed ? Look.text : Look.cardBorder,
                        lineWidth: configuration.isPressed ? Look.pressedBorderWidth : Look.borderWidth
                    )
            )
    }
}

/// A button on the owner-colour screens that is transparent with a border, like Cancel and Choose another company.
struct OnOwnerOutlineButtonStyle: ButtonStyle {
    let theme: Theme

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .lookFont(.button)
            .foregroundStyle(theme.onOwner)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, Look.buttonHorizontalPadding)
            .padding(.vertical, Look.buttonVerticalPadding)
            .frame(minHeight: Look.targetHeight)
            .background(theme.onOwner.opacity(configuration.isPressed ? 0.18 : 0))
            .clipShape(RoundedRectangle(cornerRadius: Look.corner))
            .overlay(
                RoundedRectangle(cornerRadius: Look.corner)
                    .strokeBorder(
                        theme.onOwner,
                        lineWidth: configuration.isPressed ? Look.pressedBorderWidth : Look.borderWidth
                    )
            )
    }
}

/// A button on the owner-colour screens filled white, like Ring again.
struct OnOwnerFilledButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .lookFont(.button)
            .foregroundStyle(Look.text)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, Look.buttonHorizontalPadding)
            .padding(.vertical, Look.buttonVerticalPadding)
            .frame(minHeight: Look.targetHeight)
            .background(configuration.isPressed ? Look.pressedCard : Look.card)
            .clipShape(RoundedRectangle(cornerRadius: Look.corner))
    }
}

/// A company card. The whole card is one button.
struct CardButtonStyle: ButtonStyle {
    var height: CGFloat? = nil

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(Look.cardPadding)
            .frame(
                maxWidth: .infinity,
                minHeight: height ?? Look.targetHeight,
                maxHeight: height,
                alignment: .topLeading
            )
            .background(configuration.isPressed ? Look.pressedCard : Look.card)
            .clipShape(RoundedRectangle(cornerRadius: Look.corner))
            .overlay(
                RoundedRectangle(cornerRadius: Look.corner)
                    .strokeBorder(
                        configuration.isPressed ? Look.text : Look.cardBorder,
                        lineWidth: configuration.isPressed ? Look.pressedBorderWidth : Look.borderWidth
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: Look.corner))
    }
}

/// A row in the full list or Find a company. The whole row is one button.
struct ListRowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, Look.cardPadding)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: Look.targetHeight, alignment: .leading)
            .background(configuration.isPressed ? Look.pressedCard : Look.card)
            .clipShape(RoundedRectangle(cornerRadius: Look.corner))
            .overlay(
                RoundedRectangle(cornerRadius: Look.corner)
                    .strokeBorder(
                        configuration.isPressed ? Look.text : Look.cardBorder,
                        lineWidth: configuration.isPressed ? Look.pressedBorderWidth : Look.borderWidth
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: Look.corner))
    }
}
