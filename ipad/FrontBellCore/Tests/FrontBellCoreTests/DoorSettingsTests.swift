import Foundation
import Testing
@testable import FrontBellCore

@Test func settingsUseTheNamesInTheGuide() throws {
    let json = """
    {"building_name":"Harbour House","time_zone":"Pacific/Auckland","hours":[{"day":"mon","from":"08:00","to":"17:00"}],
     "ask":{"phone":"optional"},"companies":[{"id":"1","name":"Marlow Law","where":"Suite 1","bell_id":"bell-1"}],"added_later":true}
    """
    let settings = try JSONDecoder().decode(DoorSettings.self, from: Data(json.utf8))
    #expect(settings.companies == [Company(id: "1", name: "Marlow Law", whereToFind: "Suite 1", bellID: "bell-1")])
    #expect(settings.ask?.phone == .optional)
    let again = try JSONDecoder().decode(DoorSettings.self, from: JSONEncoder().encode(settings))
    #expect(again == settings)
    #expect(settings.mostShown == nil)
    #expect(settings.commonCompanyIDs == nil)
}

@Test func settingsReadMostShownAndCommonCompanyIds() throws {
    let json = """
    {"building_name":"Harbour House","time_zone":"Pacific/Auckland","hours":[{"day":"mon","from":"08:00","to":"17:00"}],
     "most_shown":8,"common_company_ids":["b","missing","a","b"],
     "companies":[{"id":"a","name":"Marlow Law"},{"id":"b","name":"Kauri Accounting"}]}
    """
    let settings = try JSONDecoder().decode(DoorSettings.self, from: Data(json.utf8))
    #expect(settings.mostShown == 8)
    #expect(settings.commonCompanyIDs == ["b", "missing", "a", "b"])
    #expect(settings.shownLimit == 8)
    #expect(settings.commonCompanies.map(\.id) == ["b", "a"])
    let again = try JSONDecoder().decode(DoorSettings.self, from: JSONEncoder().encode(settings))
    #expect(again == settings)
}

@Test func mostShownFallsBackToTwelve() {
    let base = DoorSettings(buildingName: "Harbour House", timeZone: "UTC", hours: [], companies: [])
    for value in [4, 6, 8, 12] {
        var settings = base
        settings.mostShown = value
        #expect(settings.shownLimit == value)
    }
    for value in [nil, 0, 3, 5, 7, 9, 24, -1] as [Int?] {
        var settings = base
        settings.mostShown = value
        #expect(settings.shownLimit == 12)
    }
}

@Test func commonCompaniesKeepOwnerOrderIgnoreUnknownAndRepeatsAndCapAtEight() {
    let companies = (1...10).map { Company(id: "c\($0)", name: "Company \($0)") }
    let ids = ["c3", "unknown", "c1", "c3", "c9", "c2", "c8", "c4", "c5", "c6", "c7", "c10"]
    let settings = DoorSettings(
        buildingName: "Harbour House", timeZone: "UTC", hours: [],
        commonCompanyIDs: ids, companies: companies
    )
    #expect(settings.commonCompanies.map(\.id) == ["c3", "c1", "c9", "c2", "c8", "c4", "c5", "c6"])

    var none = settings
    none.commonCompanyIDs = ["unknown", "missing"]
    #expect(none.commonCompanies.isEmpty)
    none.commonCompanyIDs = nil
    #expect(none.commonCompanies.isEmpty)
}
