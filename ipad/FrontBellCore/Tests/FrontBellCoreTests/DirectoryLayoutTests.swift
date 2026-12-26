import Foundation
import Testing
@testable import FrontBellCore

private func companies(_ count: Int) -> [Company] {
    (1...max(count, 1)).prefix(count).map { Company(id: "c\($0)", name: String(format: "Company %02d", $0)) }
}

private func layout(
    _ list: [Company],
    mostShown: Int? = nil,
    common: [String]? = nil,
    wide: Bool = false,
    accessibility: Bool = false
) -> DirectoryLayout {
    DirectoryLayout(
        companies: list, mostShown: mostShown, commonCompanyIDs: common,
        wide: wide, accessibility: accessibility
    )
}

@Test func upToMostShownShowsAllCardsInNameOrderWithoutSearch() {
    let list = companies(6).reversed()
    let result = layout(Array(list), mostShown: 12)
    #expect(result.kind == .allCards)
    #expect(!result.showsSearch)
    #expect(!result.showsSeeAll)
    #expect(result.total == 6)
    #expect(result.companies.map(\.name) == ["Company 01", "Company 02", "Company 03", "Company 04", "Company 05", "Company 06"])
    #expect(result.columns == 2)
    #expect(result.nameSize == 28)
}

@Test func oneAndTwoCompaniesAreOneLargeColumn() {
    for count in [1, 2] {
        for wide in [false, true] {
            let result = layout(companies(count), wide: wide)
            #expect(result.kind == .allCards)
            #expect(result.columns == 1, "\(count) wide \(wide)")
            #expect(result.nameSize == 40, "\(count) wide \(wide)")
            #expect(result.total == count)
        }
    }
}

@Test func threeCompaniesAreOneColumn() {
    for wide in [false, true] {
        let result = layout(companies(3), wide: wide)
        #expect(result.columns == 1)
        #expect(result.nameSize == 34)
    }
}

@Test func fourCompaniesAreOneColumnUprightAndTwoOnItsSide() {
    let upright = layout(companies(4), wide: false)
    #expect(upright.columns == 1)
    #expect(upright.nameSize == 34)
    let sideways = layout(companies(4), wide: true)
    #expect(sideways.columns == 2)
    #expect(sideways.nameSize == 34)
}

@Test func fiveToEightCompaniesAreTwoColumns() {
    for count in [5, 8] {
        for wide in [false, true] {
            let result = layout(companies(count), wide: wide)
            #expect(result.columns == 2, "\(count) wide \(wide)")
            #expect(result.nameSize == 28, "\(count) wide \(wide)")
        }
    }
}

@Test func nineToTwelveCompaniesAreSmallerWithTwoOrThreeColumns() {
    for count in [9, 12] {
        let upright = layout(companies(count), wide: false)
        #expect(upright.columns == 2)
        #expect(upright.nameSize == 23)
        let sideways = layout(companies(count), wide: true)
        #expect(sideways.columns == 3)
        #expect(sideways.nameSize == 23)
    }
}

@Test func mostVisitedShowsUpToEightInOwnerOrderWithRealTotal() {
    let list = companies(30)
    let common = ["c9", "c1", "c8", "c2", "c7", "c3", "c6", "c4"]
    let result = layout(list, mostShown: 12, common: common, wide: false)
    #expect(result.kind == .mostVisited)
    #expect(result.showsSearch)
    #expect(result.showsSeeAll)
    #expect(result.columns == 2)
    #expect(result.nameSize == 23)
    #expect(result.total == 30)
    #expect(result.companies.map(\.id) == common)
}

@Test func mostVisitedIsTheSameOnItsSide() {
    let list = companies(13)
    let common = ["c5", "c1", "c3"]
    for wide in [false, true] {
        let result = layout(list, mostShown: 12, common: common, wide: wide)
        #expect(result.kind == .mostVisited)
        #expect(result.columns == 2)
        #expect(result.total == 13)
        #expect(result.companies.map(\.id) == common)
    }
}

@Test func mostShownFourWithFiveCompaniesShowsOnlyFourMostVisited() {
    let list = companies(5)
    let common = ["c5", "c4", "c3", "c2", "c1"]
    let result = layout(list, mostShown: 4, common: common)
    #expect(result.kind == .mostVisited)
    #expect(result.total == 5)
    #expect(result.companies.map(\.id) == ["c5", "c4", "c3", "c2"])
    #expect(result.columns == 2)
    #expect(result.nameSize == 23)
}

@Test func neverShowsMoreMostVisitedThanMostShown() {
    let common = (1...8).map { "c\($0)" }
    for (limit, expected) in [(4, 4), (6, 6), (8, 8), (12, 8)] {
        let result = layout(companies(20), mostShown: limit, common: common)
        #expect(result.kind == .mostVisited)
        #expect(result.companies.count == expected, "limit \(limit)")
    }
}

@Test func mostShownFourWithFiveCompaniesAndNoneChosenShowsFullList() {
    let result = layout(companies(5), mostShown: 4)
    #expect(result.kind == .fullList)
    #expect(result.showsSearch)
    #expect(!result.showsSeeAll)
    #expect(result.columns == 1)
    #expect(result.nameSize == 26)
    #expect(result.total == 5)
    #expect(result.companies.count == 5)
    #expect(result.companies.map(\.name) == ["Company 01", "Company 02", "Company 03", "Company 04", "Company 05"])
}

@Test func noneChosenMeansNoChosenIdMatchesACompany() {
    let result = layout(companies(13), mostShown: 12, common: ["missing", "gone"])
    #expect(result.kind == .fullList)
    #expect(result.companies.count == 13)
    #expect(result.total == 13)
    #expect(!result.showsSeeAll)
}

@Test func mostVisitedOrderIsNotUsedAtOrBelowMostShown() {
    let list = companies(4)
    let result = layout(list, mostShown: 4, common: ["c4", "c1"])
    #expect(result.kind == .allCards)
    #expect(result.companies.map(\.id) == ["c1", "c2", "c3", "c4"])
    #expect(!result.showsSearch)
}

@Test func defaultMostShownIsTwelve() {
    #expect(layout(companies(12)).kind == .allCards)
    #expect(layout(companies(13)).kind == .fullList)
    #expect(layout(companies(13), mostShown: 5).kind == .fullList)
    #expect(layout(companies(13), mostShown: 5, common: ["c1"]).kind == .mostVisited)
}

@Test func accessibilityTextGoesToOneColumnEverywhere() {
    let cards = layout(companies(8), accessibility: true)
    #expect(cards.kind == .allCards)
    #expect(cards.columns == 1)
    #expect(cards.nameSize == 28)

    let four = layout(companies(4), wide: true, accessibility: true)
    #expect(four.columns == 1)

    let twelve = layout(companies(12), wide: true, accessibility: true)
    #expect(twelve.columns == 1)

    let common = (1...8).map { "c\($0)" }
    let mostVisited = layout(companies(30), common: common, accessibility: true)
    #expect(mostVisited.kind == .mostVisited)
    #expect(mostVisited.columns == 1)
}

@Test func fullListIsInNameOrderAndShowsEveryCompany() {
    let names = ["Mason & Lee", "alder & co", "Bridge Physio", "Harbour Legal", "Zephyr Studio"]
    let list = names.enumerated().map { Company(id: "\($0.offset)", name: $0.element) }
    let result = layout(list, mostShown: 4)
    #expect(result.kind == .fullList)
    #expect(result.companies.map(\.name) == ["alder & co", "Bridge Physio", "Harbour Legal", "Mason & Lee", "Zephyr Studio"])
    #expect(result.total == 5)
}

@Test func layoutReadsSettings() {
    let settings = DoorSettings(
        buildingName: "Harbour House", timeZone: "UTC", hours: [],
        mostShown: 4, commonCompanyIDs: ["c3", "c1"], companies: companies(5)
    )
    let result = DirectoryLayout(settings: settings, wide: false)
    #expect(result.kind == .mostVisited)
    #expect(result.companies.map(\.id) == ["c3", "c1"])
    #expect(result.total == 5)
}
