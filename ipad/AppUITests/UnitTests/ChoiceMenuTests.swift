import Foundation
import Testing
@testable import OpenFrontBell

struct ChoiceMenuTests {
    // MARK: Field and rows

    @Test func fieldAndRowSizesFollowTheDesign() {
        #expect(ChoiceMenuLogic.fieldHeight == 52)
        #expect(ChoiceMenuLogic.rowMinHeight == 56)
        #expect(Look.choiceMenuFieldHeight == 52)
        #expect(Look.choiceMenuRowMinHeight == 56)
        #expect(Look.choiceMenuChosenOpacity > 0 && Look.choiceMenuChosenOpacity < 1)
        #expect(Look.choiceMenuShadowOpacity > 0)
    }

    // MARK: Where the card goes

    @Test func cardOpensDownwardWhenThereIsRoomBelow() {
        let anchor = CGRect(x: 100, y: 100, width: 300, height: 52)
        let size = CGSize(width: 1024, height: 768)
        let placement = ChoiceMenuLogic.placement(anchor: anchor, preferredHeight: 300, in: size)
        #expect(!placement.opensUpward)
        #expect(placement.frame.minY == anchor.maxY + ChoiceMenuLogic.gap)
        #expect(placement.frame.maxY <= size.height - ChoiceMenuLogic.margin)
        #expect(!placement.frame.intersects(anchor))
    }

    @Test func cardOpensUpwardWhenThereIsNoRoomBelow() {
        let anchor = CGRect(x: 100, y: 750, width: 300, height: 52)
        let size = CGSize(width: 768, height: 1024)
        let placement = ChoiceMenuLogic.placement(anchor: anchor, preferredHeight: 300, in: size)
        #expect(placement.opensUpward)
        #expect(placement.frame.maxY == anchor.minY - ChoiceMenuLogic.gap)
        #expect(placement.frame.minY >= ChoiceMenuLogic.margin)
        #expect(!placement.frame.intersects(anchor))
    }

    @Test func cardNeverCoversItsOwnField() {
        let sizes = [
            CGSize(width: 768, height: 1024),
            CGSize(width: 1024, height: 768),
            CGSize(width: 320, height: 320),
        ]
        let heights: [CGFloat] = [60, 120, 300, 420]
        for size in sizes {
            for height in heights {
                for y in stride(from: CGFloat(0), through: size.height - 52, by: 23) {
                    let anchor = CGRect(x: 80, y: y, width: 240, height: 52)
                    let placement = ChoiceMenuLogic.placement(anchor: anchor, preferredHeight: height, in: size)
                    #expect(!placement.frame.intersects(anchor), "size \(size) height \(height) y \(y)")
                    #expect(placement.frame.minY >= 0, "size \(size) height \(height) y \(y)")
                    #expect(placement.frame.maxY <= size.height + 0.001, "size \(size) height \(height) y \(y)")
                }
            }
        }
    }

    @Test func cardChoosesTheLargerSideWhenNeitherSideFits() {
        let size = CGSize(width: 768, height: 500)
        let preferred: CGFloat = 400
        let low = CGRect(x: 100, y: 200, width: 300, height: 52)
        let lowPlacement = ChoiceMenuLogic.placement(anchor: low, preferredHeight: preferred, in: size)
        #expect(!lowPlacement.opensUpward)
        #expect(lowPlacement.frame.height == 500 - low.maxY - ChoiceMenuLogic.gap - ChoiceMenuLogic.margin)

        let high = CGRect(x: 100, y: 300, width: 300, height: 52)
        let highPlacement = ChoiceMenuLogic.placement(anchor: high, preferredHeight: preferred, in: size)
        #expect(highPlacement.opensUpward)
        #expect(highPlacement.frame.height == high.minY - ChoiceMenuLogic.gap - ChoiceMenuLogic.margin)
    }

    @Test func cardStaysInsideTheSideMarginsAndIsWideEnough() {
        let size = CGSize(width: 768, height: 1024)
        let preferred: CGFloat = 200
        let nearRight = CGRect(x: 700, y: 100, width: 60, height: 52)
        let right = ChoiceMenuLogic.placement(anchor: nearRight, preferredHeight: preferred, in: size)
        #expect(right.frame.maxX <= size.width - ChoiceMenuLogic.margin)
        #expect(right.frame.width >= ChoiceMenuLogic.minCardWidth)

        let nearLeft = CGRect(x: 2, y: 100, width: 60, height: 52)
        let left = ChoiceMenuLogic.placement(anchor: nearLeft, preferredHeight: preferred, in: size)
        #expect(left.frame.minX >= ChoiceMenuLogic.margin)

        let tiny = CGSize(width: 200, height: 400)
        let squeezed = ChoiceMenuLogic.placement(anchor: CGRect(x: 20, y: 100, width: 160, height: 52), preferredHeight: preferred, in: tiny)
        #expect(squeezed.frame.width <= tiny.width - ChoiceMenuLogic.margin * 2 + 0.001)
        #expect(squeezed.frame.minX >= ChoiceMenuLogic.margin)
    }

    @Test @MainActor func preferredCardHeightGrowsWithRowsAndIsCapped() {
        let row = ChoiceMenuLogic.rowHeight(hasSecondLine: false)
        let padding = ChoiceMenuLogic.cardPadding * 2
        let one = ChoiceMenuLogic.preferredCardHeight(choiceCount: 1)
        let seven = ChoiceMenuLogic.preferredCardHeight(choiceCount: 7)
        let many = ChoiceMenuLogic.preferredCardHeight(choiceCount: 100)
        #expect(row == ChoiceMenuLogic.rowMinHeight, "a single-line row is the 56 point minimum at the normal text size")
        #expect(abs(one - (row + padding)) < 0.001)
        #expect(abs(seven - (7 * row + padding)) < 0.001)
        #expect(abs(many - Look.choiceMenuMaxHeight) < 0.001)
    }

    @Test @MainActor func cardHeightIsTheHeightOfTheRowsItShows() {
        let padding = ChoiceMenuLogic.cardPadding * 2
        let plain = (0..<3).map { ChoiceMenuChoice(id: "\($0)", title: "Choice \($0)") }
        let plainRow = ChoiceMenuLogic.rowHeight(hasSecondLine: false)
        let plainHeight = ChoiceMenuLogic.preferredCardHeight(choices: plain)
        #expect(abs(plainHeight - (3 * plainRow + padding)) < 0.001)

        let detailed = [
            ChoiceMenuChoice(id: "a", title: "Bell A", detail: "Used by Bridge Physio"),
            ChoiceMenuChoice(id: "b", title: "Bell B"),
        ]
        let detailedRow = ChoiceMenuLogic.rowHeight(hasSecondLine: true)
        #expect(detailedRow >= ChoiceMenuLogic.rowMinHeight)
        let expected = detailedRow + plainRow + padding
        #expect(abs(ChoiceMenuLogic.preferredCardHeight(choices: detailed) - expected) < 0.001)

        let manyDetailed = (0..<100).map {
            ChoiceMenuChoice(id: "\($0)", title: "Choice \($0)", detail: "Second line")
        }
        #expect(abs(ChoiceMenuLogic.preferredCardHeight(choices: manyDetailed) - Look.choiceMenuMaxHeight) < 0.001)
    }

    // MARK: Taps while the card is open

    @Test func tapInsideTheCardStaysOpenAndTapsOutsideOrOnTheFieldCloseIt() {
        let card = CGRect(x: 100, y: 200, width: 300, height: 240)
        let field = CGRect(x: 100, y: 130, width: 300, height: 52)
        #expect(ChoiceMenuLogic.tapTarget(point: CGPoint(x: 150, y: 250), card: card, field: field) == .insideCard)
        #expect(ChoiceMenuLogic.tapTarget(point: CGPoint(x: 150, y: 150), card: card, field: field) == .onField)
        #expect(ChoiceMenuLogic.tapTarget(point: CGPoint(x: 700, y: 700), card: card, field: field) == .outside)
        #expect(ChoiceMenuLogic.tapTarget(point: CGPoint(x: 150, y: 130), card: card, field: field) == .onField)
        #expect(ChoiceMenuLogic.tapTarget(point: CGPoint(x: 399, y: 201), card: card, field: field) == .insideCard)
    }

    // MARK: Choices that cannot be taken

    @Test func aChoiceThatCannotBeTakenSaysWhyInItsSecondLine() {
        let free = ChoiceMenuChoice(id: "bell-a", title: "Bell A", detail: "Used by Marlow Law")
        #expect(free.isEnabled)
        #expect(free.secondLine == "Used by Marlow Law")

        let taken = ChoiceMenuChoice(id: "bell-a", title: "Bell A", detail: "Used by Marlow Law", cannotTakeReason: "Used by Marlow Law")
        #expect(!taken.isEnabled)
        #expect(taken.secondLine == "Used by Marlow Law")

        let plain = ChoiceMenuChoice(id: "none", title: "No bell")
        #expect(plain.isEnabled)
        #expect(plain.secondLine == nil)

        let blocked = ChoiceMenuChoice(id: "locked", title: "Locked", cannotTakeReason: "Turn on Third-Party Compatibility first.")
        #expect(!blocked.isEnabled)
        #expect(blocked.secondLine == "Turn on Third-Party Compatibility first.")
    }

    @Test func keyboardStepsSkipChoicesThatCannotBeTaken() {
        let choices = [
            ChoiceMenuChoice(id: "a", title: "A"),
            ChoiceMenuChoice(id: "b", title: "B", cannotTakeReason: "Taken"),
            ChoiceMenuChoice(id: "c", title: "C", cannotTakeReason: "Taken"),
            ChoiceMenuChoice(id: "d", title: "D"),
        ]
        #expect(ChoiceMenuLogic.nextEnabledIndex(from: nil, in: choices, direction: 1) == 0)
        #expect(ChoiceMenuLogic.nextEnabledIndex(from: 0, in: choices, direction: 1) == 3)
        #expect(ChoiceMenuLogic.nextEnabledIndex(from: 3, in: choices, direction: 1) == nil)
        #expect(ChoiceMenuLogic.nextEnabledIndex(from: nil, in: choices, direction: -1) == 3)
        #expect(ChoiceMenuLogic.nextEnabledIndex(from: 3, in: choices, direction: -1) == 0)
        #expect(ChoiceMenuLogic.nextEnabledIndex(from: 0, in: choices, direction: -1) == nil)
        #expect(ChoiceMenuLogic.nextEnabledIndex(from: 1, in: choices, direction: 1) == 3)

        let allBlocked = [
            ChoiceMenuChoice(id: "a", title: "A", cannotTakeReason: "Taken"),
            ChoiceMenuChoice(id: "b", title: "B", cannotTakeReason: "Taken"),
        ]
        #expect(ChoiceMenuLogic.nextEnabledIndex(from: nil, in: allBlocked, direction: 1) == nil)
        #expect(ChoiceMenuLogic.nextEnabledIndex(from: nil, in: [], direction: 1) == nil)
        #expect(ChoiceMenuLogic.nextEnabledIndex(from: 0, in: choices, direction: 0) == nil)
    }

    // MARK: Times in steps of 15 minutes

    @Test func timesAreInStepsOfFifteenMinutes() {
        let choices = ChoiceMenuLogic.timeChoices()
        #expect(choices.count == 97)
        #expect(choices.first?.id == "00:00")
        #expect(choices.first?.title == "12:00am")
        #expect(choices.last?.id == "24:00")
        #expect(choices.last?.title == "12:00am")
        let values = choices.compactMap { ChoiceMenuLogic.minutes(from: $0.id) }
        #expect(values.count == choices.count)
        for (earlier, later) in zip(values, values.dropFirst()) {
            #expect(later - earlier == 15)
        }
        #expect(choices.first(where: { $0.id == "09:00" })?.title == "9:00am")
        #expect(choices.first(where: { $0.id == "12:00" })?.title == "12:00pm")
        #expect(choices.first(where: { $0.id == "17:00" })?.title == "5:00pm")
        #expect(choices.first(where: { $0.id == "17:15" })?.title == "5:15pm")
    }

    @Test func timeChoicesStayInsideTheirRangeAndAlignToTheStep() {
        let day = ChoiceMenuLogic.timeChoices(from: 9 * 60, to: 17 * 60)
        #expect(day.first?.id == "09:00")
        #expect(day.last?.id == "17:00")
        #expect(day.count == 33)
        #expect(day.allSatisfy { choice in
            guard let value = ChoiceMenuLogic.minutes(from: choice.id) else { return false }
            return value >= 9 * 60 && value <= 17 * 60 && value % 15 == 0
        })

        let unaligned = ChoiceMenuLogic.timeChoices(from: 9 * 60 + 7, to: 10 * 60)
        #expect(unaligned.first?.id == "09:15")
        #expect(unaligned.last?.id == "10:00")

        let single = ChoiceMenuLogic.timeChoices(from: 9 * 60, to: 9 * 60)
        #expect(single.map(\.id) == ["09:00"])
    }

    @Test func timeLabelsAndTextRoundTrip() {
        #expect(ChoiceMenuLogic.timeLabel(minutes: 0) == "12:00am")
        #expect(ChoiceMenuLogic.timeLabel(minutes: 9 * 60) == "9:00am")
        #expect(ChoiceMenuLogic.timeLabel(minutes: 12 * 60) == "12:00pm")
        #expect(ChoiceMenuLogic.timeLabel(minutes: 13 * 60 + 5) == "1:05pm")
        #expect(ChoiceMenuLogic.timeLabel(minutes: 24 * 60) == "12:00am")
        #expect(ChoiceMenuLogic.timeLabel(from: "09:15") == "9:15am")
        #expect(ChoiceMenuLogic.timeText(minutes: 9 * 60 + 15) == "09:15")
        #expect(ChoiceMenuLogic.timeText(minutes: 24 * 60) == "24:00")
        #expect(ChoiceMenuLogic.minutes(from: "09:15") == 9 * 60 + 15)
        #expect(ChoiceMenuLogic.minutes(from: "24:00") == 24 * 60)
        #expect(ChoiceMenuLogic.minutes(from: "24:15") == nil)
        #expect(ChoiceMenuLogic.minutes(from: "25:00") == nil)
        #expect(ChoiceMenuLogic.minutes(from: "09:60") == nil)
        #expect(ChoiceMenuLogic.minutes(from: "9:00") == nil)
        #expect(ChoiceMenuLogic.minutes(from: "noon") == nil)
    }

    // MARK: The one open menu

    @Test @MainActor func openingAnotherMenuReplacesTheFirstAndTogglingTheSameOneClosesIt() {
        let host = ChoiceMenuHost()
        let first = UUID()
        let second = UUID()
        let field = CGRect(x: 100, y: 100, width: 300, height: 52)
        host.toggle(id: first, anchor: field, choices: [ChoiceMenuChoice(id: "a", title: "A")], selectedID: "a", ownerHex: nil, title: "Page", onSelect: { _ in })
        #expect(host.isOpen(first))
        #expect(!host.isOpen(second))

        host.toggle(id: second, anchor: field, choices: [ChoiceMenuChoice(id: "b", title: "B")], selectedID: nil, ownerHex: nil, title: nil, onSelect: { _ in })
        #expect(!host.isOpen(first))
        #expect(host.isOpen(second))

        host.toggle(id: second, anchor: field, choices: [ChoiceMenuChoice(id: "b", title: "B")], selectedID: nil, ownerHex: nil, title: nil, onSelect: { _ in })
        #expect(host.open == nil)
    }

    @Test @MainActor func choosingAClosesTheMenuAndReportsTheChoice() {
        let host = ChoiceMenuHost()
        let id = UUID()
        var picked: String?
        host.toggle(
            id: id,
            anchor: CGRect(x: 100, y: 100, width: 300, height: 52),
            choices: [ChoiceMenuChoice(id: "bells", title: "Bells"), ChoiceMenuChoice(id: "pin", title: "PIN")],
            selectedID: "bells",
            ownerHex: nil,
            title: "Page",
            onSelect: { picked = $0 }
        )
        host.select("pin")
        #expect(picked == "pin")
        #expect(host.open == nil)
    }

    @Test @MainActor func tapsCloseTheMenuOutsideOrOnItsFieldButNotInsideTheCard() {
        let host = ChoiceMenuHost()
        let id = UUID()
        let field = CGRect(x: 100, y: 100, width: 300, height: 52)
        let card = CGRect(x: 100, y: 160, width: 300, height: 240)
        host.toggle(id: id, anchor: field, choices: [ChoiceMenuChoice(id: "a", title: "A")], selectedID: nil, ownerHex: nil, title: nil, onSelect: { _ in })

        host.handleTap(at: CGPoint(x: 150, y: 250), cardFrame: card, fieldFrame: field)
        #expect(host.isOpen(id))

        host.handleTap(at: CGPoint(x: 700, y: 700), cardFrame: card, fieldFrame: field)
        #expect(host.open == nil)

        host.toggle(id: id, anchor: field, choices: [ChoiceMenuChoice(id: "a", title: "A")], selectedID: nil, ownerHex: nil, title: nil, onSelect: { _ in })
        host.handleTap(at: CGPoint(x: 150, y: 120), cardFrame: card, fieldFrame: field)
        #expect(host.open == nil)
    }

    @Test @MainActor func theAnchorFollowsTheFieldWhileTheMenuIsOpen() {
        let host = ChoiceMenuHost()
        let id = UUID()
        let other = UUID()
        let start = CGRect(x: 100, y: 100, width: 300, height: 52)
        let moved = CGRect(x: 120, y: 80, width: 300, height: 52)
        host.toggle(id: id, anchor: start, choices: [ChoiceMenuChoice(id: "a", title: "A")], selectedID: nil, ownerHex: nil, title: nil, onSelect: { _ in })
        host.move(id: id, to: moved)
        #expect(host.open?.anchor == moved)
        host.move(id: other, to: start)
        #expect(host.open?.anchor == moved)
    }
}
