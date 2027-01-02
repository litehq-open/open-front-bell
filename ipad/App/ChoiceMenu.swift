import SwiftUI
import UIKit
import Observation

/// One line in a choice menu.
struct ChoiceMenuChoice: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    /// A second small line, such as "Used by Marlow Law" or "1 without a bell".
    var detail: String? = nil
    /// Why this choice cannot be taken. Nil means it can be taken.
    var cannotTakeReason: String? = nil

    init(id: String, title: String, detail: String? = nil, cannotTakeReason: String? = nil) {
        self.id = id
        self.title = title
        self.detail = detail
        self.cannotTakeReason = cannotTakeReason
    }

    var isEnabled: Bool { cannotTakeReason == nil }

    /// The small second line under the title. A choice that cannot be taken says why.
    var secondLine: String? {
        if let cannotTakeReason, !cannotTakeReason.isEmpty { return cannotTakeReason }
        return detail
    }
}

/// The rules of the choice menu, kept apart from the screen so they can be tested without one.
enum ChoiceMenuLogic {
    static let fieldHeight = Look.choiceMenuFieldHeight
    static let rowMinHeight = Look.choiceMenuRowMinHeight
    static let gap = Look.choiceMenuGap
    static let cardPadding = Look.choiceMenuCardPadding
    static let maxCardHeight = Look.choiceMenuMaxHeight
    static let minCardWidth = Look.choiceMenuMinWidth
    static let maxCardWidth = Look.choiceMenuMaxWidth
    static let margin = Look.choiceMenuMargin
    static let timeStepMinutes = 15

    struct Placement: Equatable, Sendable {
        let opensUpward: Bool
        let frame: CGRect
    }

    /// The space between a row's title and its second line.
    static let rowSpacing: CGFloat = 2

    /// The height one row takes at the current text size: the 56 point minimum, or taller
    /// when the text is large or the row has a second line.
    @MainActor
    static func rowHeight(hasSecondLine: Bool) -> CGFloat {
        let title = scaledLineHeight(Look.bodySize, weight: .bold, relativeTo: .headline)
        let verticalPadding = Look.choiceMenuRowVerticalPadding * 2
        guard hasSecondLine else {
            return max(rowMinHeight, title + verticalPadding)
        }
        let second = scaledLineHeight(Look.smallestSize, weight: .regular, relativeTo: .callout)
        return max(rowMinHeight, title + rowSpacing + second + verticalPadding)
    }

    /// The line height of the system font the rows use, scaled the same way as the text.
    @MainActor
    private static func scaledLineHeight(
        _ size: CGFloat,
        weight: UIFont.Weight,
        relativeTo style: UIFont.TextStyle
    ) -> CGFloat {
        let scaled = UIFontMetrics(forTextStyle: style).scaledValue(for: size)
        return UIFont.systemFont(ofSize: scaled, weight: weight).lineHeight
    }

    /// The height the card wants for a number of single-line choices, before the room on
    /// screen is known.
    @MainActor
    static func preferredCardHeight(choiceCount: Int) -> CGFloat {
        let rows = max(1, choiceCount)
        return min(maxCardHeight, CGFloat(rows) * rowHeight(hasSecondLine: false) + cardPadding * 2)
    }

    /// The height the card wants for the choices it shows: the rows' own heights plus the
    /// card padding, before the room on screen is known.
    @MainActor
    static func preferredCardHeight(choices: [ChoiceMenuChoice]) -> CGFloat {
        let rowsHeight: CGFloat
        if choices.isEmpty {
            rowsHeight = rowHeight(hasSecondLine: false)
        } else {
            rowsHeight = choices.reduce(0) { total, choice in
                total + rowHeight(hasSecondLine: choice.secondLine != nil)
            }
        }
        return min(maxCardHeight, rowsHeight + cardPadding * 2)
    }

    /// Where the white card goes for a field at `anchor`.
    /// It opens downward when it fits below, otherwise upward. It never covers its own field.
    static func placement(
        anchor: CGRect,
        preferredHeight: CGFloat,
        in size: CGSize,
        gap: CGFloat = gap,
        margin: CGFloat = margin
    ) -> Placement {
        let spaceBelow = max(0, size.height - anchor.maxY - gap - margin)
        let spaceAbove = max(0, anchor.minY - gap - margin)
        let opensUpward: Bool
        if spaceBelow >= preferredHeight {
            opensUpward = false
        } else if spaceAbove >= preferredHeight {
            opensUpward = true
        } else {
            opensUpward = spaceAbove > spaceBelow
        }
        let available = opensUpward ? spaceAbove : spaceBelow
        let height = min(preferredHeight, max(0, available))
        let usableWidth = max(0, size.width - margin * 2)
        let wantedWidth = min(max(anchor.width, minCardWidth), maxCardWidth)
        let width = min(wantedWidth, usableWidth)
        let x = min(max(anchor.minX, margin), max(margin, size.width - margin - width))
        let y = opensUpward ? anchor.minY - gap - height : anchor.maxY + gap
        return Placement(opensUpward: opensUpward, frame: CGRect(x: x, y: y, width: width, height: height))
    }

    enum TapTarget: Equatable, Sendable {
        case insideCard
        case onField
        case outside
    }

    /// What a tap at `point` lands on while the card is open.
    static func tapTarget(point: CGPoint, card: CGRect, field: CGRect) -> TapTarget {
        if card.contains(point) { return .insideCard }
        if field.contains(point) { return .onField }
        return .outside
    }

    // MARK: Times, in steps of 15 minutes

    /// Minutes after midnight for an "HH:mm" time. "24:00" is the end of the day.
    static func minutes(from text: String) -> Int? {
        let parts = text.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, parts[0].count == 2, parts[1].count == 2,
              parts[0].allSatisfy({ $0.isASCII && $0.isNumber }),
              parts[1].allSatisfy({ $0.isASCII && $0.isNumber }),
              let hour = Int(parts[0]), let minute = Int(parts[1]), minute < 60 else { return nil }
        if hour == 24 { return minute == 0 ? 24 * 60 : nil }
        guard (0..<24).contains(hour) else { return nil }
        return hour * 60 + minute
    }

    /// The "HH:mm" value stored in the setup for minutes after midnight.
    static func timeText(minutes: Int) -> String {
        let clamped = min(24 * 60, max(0, minutes))
        return String(format: "%02d:%02d", clamped / 60, clamped % 60)
    }

    /// The words on a time choice: "9:00am", "5:15pm", and "12:00am" at the end of the day.
    static func timeLabel(minutes: Int) -> String {
        let clamped = min(24 * 60, max(0, minutes))
        let hour24 = (clamped / 60) % 24
        let minute = clamped % 60
        let hour12 = hour24 % 12 == 0 ? 12 : hour24 % 12
        let suffix = hour24 < 12 ? "am" : "pm"
        return String(format: "%d:%02d%@", hour12, minute, suffix)
    }

    static func timeLabel(from text: String) -> String {
        guard let value = minutes(from: text) else { return text }
        return timeLabel(minutes: value)
    }

    /// Every time from `startMinutes` to `endMinutes` in steps of 15 minutes.
    /// Ids are the stored "HH:mm" values, so the choice id can be saved as it is.
    static func timeChoices(from startMinutes: Int = 0, to endMinutes: Int = 24 * 60) -> [ChoiceMenuChoice] {
        let start = max(0, min(24 * 60, startMinutes))
        let end = max(start, min(24 * 60, endMinutes))
        let remainder = start % timeStepMinutes
        let alignedStart = remainder == 0 ? start : start - remainder + timeStepMinutes
        var choices: [ChoiceMenuChoice] = []
        var value = alignedStart
        while value <= end {
            choices.append(ChoiceMenuChoice(id: timeText(minutes: value), title: timeLabel(minutes: value)))
            value += timeStepMinutes
        }
        return choices
    }

    /// The next choice the keyboard can take, skipping choices that cannot be taken.
    static func nextEnabledIndex(from index: Int?, in choices: [ChoiceMenuChoice], direction: Int) -> Int? {
        guard !choices.isEmpty, direction != 0 else { return nil }
        let step = direction > 0 ? 1 : -1
        var candidate = index ?? (step > 0 ? -1 : choices.count)
        for _ in 0..<choices.count {
            candidate += step
            guard choices.indices.contains(candidate) else { return nil }
            if choices[candidate].isEnabled { return candidate }
        }
        return nil
    }
}

/// Holds the one open choice menu for a screen. Install it once with `.environment(host)`;
/// every `ChoiceMenu` below shares it, so only one card is open at a time.
@MainActor @Observable
final class ChoiceMenuHost {
    struct Open {
        let id: UUID
        var anchor: CGRect
        let choices: [ChoiceMenuChoice]
        let selectedID: String?
        let ownerHex: String?
        let title: String?
        let onSelect: (String) -> Void
    }

    var open: Open?

    func isOpen(_ id: UUID) -> Bool { open?.id == id }

    func toggle(
        id: UUID,
        anchor: CGRect,
        choices: [ChoiceMenuChoice],
        selectedID: String?,
        ownerHex: String?,
        title: String?,
        onSelect: @escaping (String) -> Void
    ) {
        if open?.id == id {
            open = nil
        } else {
            open = Open(
                id: id,
                anchor: anchor,
                choices: choices,
                selectedID: selectedID,
                ownerHex: ownerHex,
                title: title,
                onSelect: onSelect
            )
        }
    }

    func close() {
        open = nil
    }

    func move(id: UUID, to anchor: CGRect) {
        guard open?.id == id else { return }
        open?.anchor = anchor
    }

    func select(_ choiceID: String) {
        guard let current = open else { return }
        let action = current.onSelect
        open = nil
        action(choiceID)
    }

    func handleTap(at point: CGPoint, cardFrame: CGRect, fieldFrame: CGRect) {
        guard open != nil else { return }
        switch ChoiceMenuLogic.tapTarget(point: point, card: cardFrame, field: fieldFrame) {
        case .insideCard:
            break
        case .onField, .outside:
            open = nil
        }
    }
}

/// A field that opens the one shared choice menu.
///
/// Put `.environment(ChoiceMenuHost())` on the screen that holds the menus, and
/// `.overlay { ChoiceMenuOverlay(host: host) }` above it. The field shows the
/// chosen title in bold with an arrow that turns while the card is open.
struct ChoiceMenu: View {
    @Environment(ChoiceMenuHost.self) private var host

    /// The name VoiceOver says for the field, for example "Day". Nil uses the value.
    let title: String?
    let choices: [ChoiceMenuChoice]
    @Binding var selection: String?
    var placeholder: String = "Choose"
    /// Words shown in the field instead of the chosen choice's title.
    var displayValue: String? = nil
    var ownerHex: String? = nil
    var identifier: String? = nil
    var fillsWidth: Bool = true
    var showsFieldBorder: Bool = true

    @State private var menuID = UUID()
    @State private var fieldFrame: CGRect = .zero

    private var chosenID: String? {
        if let selection, choices.contains(where: { $0.id == selection }) { return selection }
        if selection == nil, choices.contains(where: { $0.id == "" }) { return "" }
        return selection
    }

    private var valueText: String {
        if let displayValue { return displayValue }
        if let chosenID, let choice = choices.first(where: { $0.id == chosenID }) { return choice.title }
        if let selection, !selection.isEmpty { return selection }
        return placeholder
    }

    private var isOpen: Bool { host.isOpen(menuID) }
    private var theme: Theme { Theme(hex: ownerHex) }

    var body: some View {
        Button {
            host.toggle(
                id: menuID,
                anchor: fieldFrame,
                choices: choices,
                selectedID: chosenID,
                ownerHex: ownerHex,
                title: title,
                onSelect: { picked in selection = picked }
            )
        } label: {
            HStack(spacing: Look.listSpacing) {
                Text(valueText)
                    .lookFont(.listName)
                    .foregroundStyle(Look.text)
                    .lineLimit(fillsWidth ? 2 : nil)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                if fillsWidth {
                    Spacer(minLength: Look.listSpacing)
                }
                Image(systemName: "chevron.down")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Look.text)
                    .rotationEffect(.degrees(isOpen ? 180 : 0))
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, Look.cardPadding)
            .padding(.vertical, Look.setupFieldVerticalPadding)
            .frame(maxWidth: fillsWidth ? .infinity : nil, minHeight: Look.choiceMenuFieldHeight, alignment: .leading)
            .background(Look.card)
            .clipShape(RoundedRectangle(cornerRadius: Look.corner))
            .overlay {
                if showsFieldBorder {
                    RoundedRectangle(cornerRadius: Look.corner)
                        .strokeBorder(
                            isOpen ? theme.owner : Look.searchBorder,
                            lineWidth: isOpen ? Look.pressedBorderWidth : Look.borderWidth
                        )
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title ?? valueText)
        .accessibilityValue(title == nil ? "" : valueText)
        .accessibilityIdentifier(identifier ?? "")
        .background(
            GeometryReader { proxy in
                Color.clear
                    .onAppear { fieldFrame = proxy.frame(in: .global) }
                    .onChange(of: proxy.frame(in: .global)) { _, newFrame in
                        fieldFrame = newFrame
                        host.move(id: menuID, to: newFrame)
                    }
            }
        )
    }
}

/// Draws the open choice menu above everything else on the screen. It sits at the root of a
/// screen, not inside a scrolling page, so it can never be cut off or cover its own field.
struct ChoiceMenuOverlay: View {
    let host: ChoiceMenuHost

    var body: some View {
        GeometryReader { proxy in
            if let open = host.open {
                let origin = proxy.frame(in: .global).origin
                let fieldFrame = open.anchor.offsetBy(dx: -origin.x, dy: -origin.y)
                let placement = ChoiceMenuLogic.placement(
                    anchor: fieldFrame,
                    preferredHeight: ChoiceMenuLogic.preferredCardHeight(choices: open.choices),
                    in: proxy.size
                )
                ZStack(alignment: .topLeading) {
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture(coordinateSpace: .global) { point in
                            host.handleTap(
                                at: CGPoint(x: point.x - origin.x, y: point.y - origin.y),
                                cardFrame: placement.frame,
                                fieldFrame: fieldFrame
                            )
                        }
                    ChoiceMenuCard(host: host, open: open)
                        .frame(width: placement.frame.width, height: placement.frame.height)
                        .position(x: placement.frame.midX, y: placement.frame.midY)
                }
                .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
            }
        }
        .allowsHitTesting(host.open != nil)
    }
}

/// The white card of choices: a soft shadow, rows at least 56 points high, the chosen row
/// tinted in the owner colour with a check mark, and choices that cannot be taken greyed
/// with the reason as their second line.
struct ChoiceMenuCard: View {
    let host: ChoiceMenuHost
    let open: ChoiceMenuHost.Open

    @State private var highlighted: String?
    @FocusState private var cardFocused: Bool

    private var theme: Theme { Theme(hex: open.ownerHex) }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(open.choices) { choice in
                        row(choice)
                            .id(choice.id)
                    }
                }
                .padding(Look.choiceMenuCardPadding)
            }
            .scrollBounceBehavior(.basedOnSize)
            .onAppear {
                highlighted = open.selectedID
                if let selected = open.selectedID {
                    proxy.scrollTo(selected, anchor: .center)
                }
            }
        }
        .background(Look.card)
        .clipShape(RoundedRectangle(cornerRadius: Look.corner))
        .overlay(
            RoundedRectangle(cornerRadius: Look.corner)
                .strokeBorder(Look.cardBorder, lineWidth: Look.borderWidth)
        )
        .shadow(
            color: Look.text.opacity(Look.choiceMenuShadowOpacity),
            radius: Look.choiceMenuShadowRadius,
            x: 0,
            y: Look.choiceMenuShadowY
        )
        .focusable()
        .focused($cardFocused)
        .onAppear { cardFocused = true }
        .onKeyPress(.escape) {
            host.close()
            return .handled
        }
        .onKeyPress(.downArrow) {
            moveHighlight(1)
            return .handled
        }
        .onKeyPress(.upArrow) {
            moveHighlight(-1)
            return .handled
        }
        .onKeyPress(.return) {
            pickHighlighted()
            return .handled
        }
    }

    private func row(_ choice: ChoiceMenuChoice) -> some View {
        let isChosen = choice.id == open.selectedID
        let isHighlighted = choice.id == highlighted
        return Button {
            host.select(choice.id)
        } label: {
            HStack(alignment: .center, spacing: Look.listSpacing) {
                VStack(alignment: .leading, spacing: ChoiceMenuLogic.rowSpacing) {
                    Text(choice.title)
                        .lookFont(.listName)
                        .foregroundStyle(choice.isEnabled ? Look.text : Look.secondText)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    if let second = choice.secondLine {
                        Text(second)
                            .lookFont(.small)
                            .foregroundStyle(Look.secondText)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: Look.listSpacing)
                if isChosen {
                    Image(systemName: "checkmark")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(theme.onCard)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, Look.gridSpacing)
            .padding(.vertical, Look.choiceMenuRowVerticalPadding)
            .frame(maxWidth: .infinity, minHeight: Look.choiceMenuRowMinHeight, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: Look.corner)
                    .fill(isChosen
                          ? theme.owner.opacity(Look.choiceMenuChosenOpacity)
                          : (isHighlighted ? Look.pressedCard : Color.clear))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!choice.isEnabled)
        .accessibilityLabel(choice.title)
        .accessibilityValue(choice.secondLine ?? "")
        .accessibilityAddTraits(isChosen ? .isSelected : [])
        .accessibilityIdentifier("choice-\(choice.id)")
    }

    private func moveHighlight(_ direction: Int) {
        let current = open.choices.firstIndex { $0.id == highlighted }
        if let next = ChoiceMenuLogic.nextEnabledIndex(from: current, in: open.choices, direction: direction) {
            highlighted = open.choices[next].id
        }
    }

    private func pickHighlighted() {
        guard let id = highlighted,
              let choice = open.choices.first(where: { $0.id == id }),
              choice.isEnabled else { return }
        host.select(choice.id)
    }
}
