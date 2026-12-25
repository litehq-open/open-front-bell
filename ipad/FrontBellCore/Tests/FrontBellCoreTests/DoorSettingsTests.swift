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
}
