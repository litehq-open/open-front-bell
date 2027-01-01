import Foundation
import Testing
@testable import OpenFrontBell

struct LookTests {
    @Test func defaultGreenGetsWhiteText() {
        #expect(Look.readableTextColor(onOwnerHex: "#0F6B4C") == Look.whiteRGB)
        #expect(Look.textContrast(onOwnerHex: "#0F6B4C") >= 4.5)
    }

    @Test func lightOwnerColorsGetBlackText() {
        #expect(Look.readableTextColor(onOwnerHex: "#FFFFFF") == Look.blackRGB)
        #expect(Look.readableTextColor(onOwnerHex: "#FFFF00") == Look.blackRGB)
    }

    @Test func darkOwnerColorsGetWhiteText() {
        #expect(Look.readableTextColor(onOwnerHex: "#000000") == Look.whiteRGB)
    }

    @Test func paleOwnerColorUsesTextColorOnWhite() {
        let pale = Theme(hex: "#FFFF00")
        #expect(pale.onCardRGB == Look.textRGB)
        #expect(Look.readableOnWhiteRGB(onOwnerHex: "#FFFF00") == Look.textRGB)
        #expect(RGB(hex: "#FFFF00")!.contrast(with: Look.whiteRGB) < 4.5)
    }

    @Test func darkOwnerColorUsesOwnerColorOnWhite() {
        let green = Theme(hex: "#0F6B4C")
        #expect(green.onCardRGB == Look.defaultOwnerRGB)
        #expect(Look.readableOnWhiteRGB(onOwnerHex: "#0F6B4C") == Look.defaultOwnerRGB)
        #expect(Look.defaultOwnerRGB.contrast(with: Look.whiteRGB) >= 4.5)
        #expect(Theme(hex: nil).onCardRGB == Look.defaultOwnerRGB)
        #expect(Theme(hex: "nope").onCardRGB == Look.defaultOwnerRGB)
    }

    @Test func everyGrayAndCubeColorGetsAtLeastFourPointFiveToOne() {
        for step in 0...255 {
            let hex = String(format: "#%02X%02X%02X", step, step, step)
            #expect(Look.textContrast(onOwnerHex: hex) >= 4.5, "gray \(hex)")
            let gray = RGB(red: Double(step) / 255, green: Double(step) / 255, blue: Double(step) / 255)
            let white = gray.contrast(with: Look.whiteRGB)
            let black = gray.contrast(with: Look.blackRGB)
            #expect(Look.readableTextColor(onOwnerHex: hex) == (white >= black ? Look.whiteRGB : Look.blackRGB), "gray \(hex)")
        }
        for r in stride(from: 0, through: 255, by: 17) {
            for g in stride(from: 0, through: 255, by: 17) {
                for b in stride(from: 0, through: 255, by: 17) {
                    let hex = String(format: "#%02X%02X%02X", r, g, b)
                    #expect(Look.textContrast(onOwnerHex: hex) >= 4.5, "color \(hex)")
                }
            }
        }
    }

    @Test func hexParsingRejectsAnythingButSixDigits() {
        #expect(RGB(hex: "#0f6b4c") == Look.defaultOwnerRGB)
        #expect(RGB(hex: "0F6B4C") == Look.defaultOwnerRGB)
        #expect(RGB(hex: " #0F6B4C ") == Look.defaultOwnerRGB)
        #expect(RGB(hex: "#12345") == nil)
        #expect(RGB(hex: "#1234567") == nil)
        #expect(RGB(hex: "#GGGGGG") == nil)
        #expect(RGB(hex: "green") == nil)
        #expect(RGB(hex: "") == nil)
    }

    @Test func missingOrInvalidOwnerColorFallsBackToDefaultGreen() {
        #expect(Look.ownerRGB(nil) == Look.defaultOwnerRGB)
        #expect(Look.ownerRGB("not a color") == Look.defaultOwnerRGB)
        #expect(Look.ownerRGB("#000000") == Look.blackRGB)
        #expect(Look.readableTextColor(onOwnerHex: nil) == Look.whiteRGB)
        #expect(Look.readableTextColor(onOwnerHex: "nope") == Look.whiteRGB)
    }

    @Test func themeUsesOwnerColorAndReadableText() {
        let green = Theme(hex: "#0F6B4C")
        #expect(green.ownerRGB == Look.defaultOwnerRGB)
        #expect(green.onOwnerRGB == Look.whiteRGB)
        let yellow = Theme(hex: "#FFFF00")
        #expect(yellow.ownerRGB == RGB(hex: "#FFFF00"))
        #expect(yellow.onOwnerRGB == Look.blackRGB)
        let missing = Theme(hex: nil)
        #expect(missing.ownerRGB == Look.defaultOwnerRGB)
        #expect(missing.onOwnerRGB == Look.whiteRGB)
    }

    @Test func designSizesAndColorsMatchTheDesign() {
        #expect(Look.titleSize == 44)
        #expect(Look.stateTitleSize == 48)
        #expect(Look.companyNameSize == 26)
        #expect(Look.bodySize == 20)
        #expect(Look.stateBodySize == 24)
        #expect(Look.smallestSize == 16)
        #expect(Look.logoSize == 40)
        #expect(Look.panelWidth == 372)
        #expect(Look.outerCircleSize == 250)
        #expect(Look.innerCircleSize == 164)
        #expect(Look.checkCircleSize == 88)
        #expect(Look.corner == 4)
        #expect(Look.borderWidth == 1)
        #expect(Look.targetHeight == 64)
        #expect(Look.setupTargetHeight == 44)
        #expect(Look.blockPadding == 40)
        #expect(Look.panelPadding == 32)
        #expect(Look.cardsPadding == 36)
        #expect(Look.searchHeight == 64)
        #expect(RGB(hex: "#F4F5F6") == Look.backgroundRGB)
        #expect(RGB(hex: "#FFFFFF") == Look.cardRGB)
        #expect(RGB(hex: "#D9DBDF") == Look.cardBorderRGB)
        #expect(RGB(hex: "#17181C") == Look.textRGB)
        #expect(RGB(hex: "#4A4B55") == Look.secondTextRGB)
        #expect(RGB(hex: "#0F6B4C") == Look.defaultOwnerRGB)
        #expect(RGB(hex: "#0A0B10") == Look.closedRGB)
        #expect(RGB(hex: "#9A9DA6") == Look.searchBorderRGB)
    }

    @Test func emptySearchBoxWordsUseTheHelperGrey() {
        #expect(Look.searchPromptRGB == Look.secondTextRGB)
        #expect(Look.searchPromptRGB.contrast(with: Look.cardRGB) >= Look.minimumContrast)
        #expect(Look.textRGB.contrast(with: Look.cardRGB) >= Look.minimumContrast)
    }

    @Test func cardsAreAtMost220HighOr260ForOneOrTwoCompanies() {
        #expect(Look.cardMaxHeight(companyCount: 1) == 260)
        #expect(Look.cardMaxHeight(companyCount: 2) == 260)
        #expect(Look.cardMaxHeight(companyCount: 3) == 220)
        #expect(Look.cardMaxHeight(companyCount: 6) == 220)
        #expect(Look.cardMaxHeight(companyCount: 30) == 220)
    }
}
