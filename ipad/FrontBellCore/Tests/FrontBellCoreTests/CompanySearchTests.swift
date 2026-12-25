import Foundation
import Testing
@testable import FrontBellCore

private let marlow = Company(id: "marlow-law", name: "Marlow Law", whereToFind: "Suite 2")
private let cafe = Company(id: "cafe", name: "Café Crème", whereToFind: "Suite 5")
private let mason = Company(id: "mason", name: "Mason & Lee", whereToFind: "Suite 7")

@Test func searchFindsAnyPartOfAName() {
    #expect(CompanySearch.matches(marlow, query: "marlow"))
    #expect(CompanySearch.matches(marlow, query: "law"))
    #expect(CompanySearch.matches(marlow, query: "low l"))
    #expect(CompanySearch.matches(marlow, query: "MARLOW"))
    #expect(!CompanySearch.matches(marlow, query: "physio"))
    #expect(CompanySearch.matches(mason, query: "& lee"))
}

@Test func searchIgnoresCapitalsAndAccents() {
    #expect(CompanySearch.matches(cafe, query: "cafe"))
    #expect(CompanySearch.matches(cafe, query: "CRÈME"))
    #expect(CompanySearch.matches(cafe, query: "creme"))
    #expect(CompanySearch.matches(cafe, query: "CAFÉ"))
}

@Test func searchIgnoresSpacesAtTheEndsButNotEmpty() {
    #expect(CompanySearch.matches(marlow, query: "  marlow  "))
    #expect(CompanySearch.matches(marlow, query: "\nlaw\t"))
    #expect(CompanySearch.matches(marlow, query: "marlow law "))
    #expect(!CompanySearch.matches(marlow, query: "marlow  law"))
    #expect(CompanySearch.matches(marlow, query: ""))
    #expect(CompanySearch.matches(marlow, query: "   "))
}

@Test func searchLooksAtNamesOnlyNotWhere() {
    #expect(!CompanySearch.matches(marlow, query: "Suite"))
    #expect(!CompanySearch.matches(marlow, query: "2"))
}

@Test func filterKeepsOrderAndMatchesEverythingWhenEmpty() {
    let list = [marlow, cafe, mason]
    #expect(CompanySearch.filter(list, query: "").map(\.id) == ["marlow-law", "cafe", "mason"])
    #expect(CompanySearch.filter(list, query: "  ").map(\.id) == ["marlow-law", "cafe", "mason"])
    #expect(CompanySearch.filter(list, query: "le").map(\.id) == ["mason"])
    #expect(CompanySearch.filter(list, query: "zzz").isEmpty)
}
