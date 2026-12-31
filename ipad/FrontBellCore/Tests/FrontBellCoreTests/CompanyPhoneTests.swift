import Foundation
import Testing
@testable import FrontBellCore

/// `own-setup.json` as the app wrote it before companies had a phone. Never change it:
/// an iPad that is already on a wall holds a file like this one.
private let setupSavedBeforePhone = """
{"mostShown":12,"color":"#0F6B4C","version":1,"notice":"Please sign in at reception.",\
"companies":[{"id":"marlow-law","name":"Marlow Law","where":"Suite 4","bell_id":"bell-marlow"},\
{"id":"kauri-accounting","name":"Kauri Accounting"}],"ringSeconds":10,"buildingName":"Harbour House",\
"timeZone":"Pacific/Auckland","mostVisitedIDs":["marlow-law"],"closedDates":["2026-12-25"],\
"hours":[{"day":"mon","from":"08:00","to":"17:00"}],"waitSeconds":45,"logoFile":"logo.png"}
"""

private func temporaryDirectory() throws -> URL {
    let url = FileManager.default.temporaryDirectory
        .appendingPathComponent("company-phone-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

private func baseSetup() -> OwnSetup {
    OwnSetup(
        buildingName: "Harbour House",
        timeZone: "Pacific/Auckland",
        companies: [Company(id: "c1", name: "Marlow Law", whereToFind: "Suite 4", bellID: "bell-1", phone: "555 0100")]
    )
}

private func done(_ result: SetupEditResult) -> OwnSetup? {
    if case .done(let value) = result { return value }
    return nil
}

private func refused(_ result: SetupEditResult) -> SetupProblem? {
    if case .refused(let problem) = result { return problem }
    return nil
}

@Test func aSetupSavedBeforeCompaniesHadAPhoneStillOpensAndKeepsEverything() async throws {
    let directory = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = OwnSetupStore(directory: directory)
    try Data(setupSavedBeforePhone.utf8).write(to: store.fileURL)

    let expected = OwnSetup(
        buildingName: "Harbour House",
        logoFile: "logo.png",
        color: "#0F6B4C",
        notice: "Please sign in at reception.",
        timeZone: "Pacific/Auckland",
        companies: [
            Company(id: "marlow-law", name: "Marlow Law", whereToFind: "Suite 4", bellID: "bell-marlow"),
            Company(id: "kauri-accounting", name: "Kauri Accounting"),
        ],
        hours: [OpenHours(day: .mon, from: "08:00", to: "17:00")],
        closedDates: ["2026-12-25"],
        mostShown: 12,
        mostVisitedIDs: ["marlow-law"],
        waitSeconds: 45,
        ringSeconds: 10
    )
    let opened = try #require(await store.setup)
    #expect(opened == expected)
    #expect(opened.companies.allSatisfy { $0.phoneToShow == nil })
    #expect(!FileManager.default.fileExists(atPath: store.asideURL.path))

    let withPhone = try #require(done(SetupEditing.setPhone("555 0100", for: "marlow-law", in: opened)))
    try await store.save(withPhone)
    let again = try #require(await OwnSetupStore(directory: directory).setup)
    #expect(again == withPhone)
    #expect(again.doorSettings().companies.first?.phone == "555 0100")
}

@Test @MainActor func aPhoneAddedInSetupIsSavedWithTheDoor() async throws {
    let directory = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let storage = InMemoryKeyStorage()
    let flow = SetupFlow(
        store: OwnSetupStore(directory: directory),
        pin: DoorPIN(keyStorage: storage, time: FakeTime()),
        keyStorage: storage,
        findBells: { _ in [] },
        testBell: { _ in .none }
    )
    await flow.open()
    flow.setBuildingName("Harbour House")
    #expect(flow.addCompany(name: "Marlow Law", phone: String(repeating: "5", count: 41)) == .phoneTooLong)
    #expect(flow.addCompany(name: "Marlow Law", phone: " 555 0100 ") == nil)
    await flow.waitForPendingSaves()
    let saved = try #require(await OwnSetupStore(directory: directory).setup)
    #expect(saved.companies.map(\.phone) == ["555 0100"])
}

@Test func companyPhoneUsesTheNameInTheGuide() throws {
    let company = try JSONDecoder().decode(
        Company.self, from: Data(#"{"id":"1","name":"Marlow Law","phone":"555 0100"}"#.utf8)
    )
    #expect(company.phone == "555 0100")
    let json = try #require(
        JSONSerialization.jsonObject(with: JSONEncoder().encode(company)) as? [String: Any]
    )
    #expect(json["phone"] as? String == "555 0100")
}

@Test func companyPhoneIsAtMostFortyCharacters() {
    var setup = baseSetup()
    setup.companies[0].phone = String(repeating: "5", count: 40)
    #expect(SettingsRules.isValid(setup.doorSettings()))
    setup.companies[0].phone = String(repeating: "5", count: 41)
    #expect(!SettingsRules.isValid(setup.doorSettings()))
}

@Test func aBlankPhoneIsNotShown() {
    #expect(Company(id: "1", name: "Marlow Law").phoneToShow == nil)
    #expect(Company(id: "1", name: "Marlow Law", phone: "  ").phoneToShow == nil)
    #expect(Company(id: "1", name: "Marlow Law", phone: " 555 0100 ").phoneToShow == "555 0100")
}

@Test func phoneIsAddedChangedTrimmedAndCleared() {
    let setup = baseSetup()
    let added = done(SetupEditing.addCompany(
        id: "c2", name: "Bridge Physio", whereToFind: nil, phone: " 555 0101 ", bellID: "bell-2", to: setup
    ))
    #expect(added?.companies.last == Company(id: "c2", name: "Bridge Physio", bellID: "bell-2", phone: "555 0101"))

    let edited = done(SetupEditing.editCompany(
        id: "c1", name: "Marlow Law", whereToFind: "Suite 9", phone: "555 0102", in: setup
    ))
    #expect(edited?.companies == [
        Company(id: "c1", name: "Marlow Law", whereToFind: "Suite 9", bellID: "bell-1", phone: "555 0102"),
    ])
    #expect(done(SetupEditing.setPhone(" ", for: "c1", in: setup))?.companies[0].phone == nil)
    #expect(done(SetupEditing.renameCompany(id: "c1", to: "Harbour Legal", in: setup))?.companies[0].phone == "555 0100")
}

@Test func aPhoneThatIsTooLongIsRefusedAndNothingElseChanges() {
    let setup = baseSetup()
    let long = String(repeating: "5", count: 41)
    #expect(refused(SetupEditing.setPhone(long, for: "c1", in: setup)) == .phoneTooLong)
    #expect(refused(SetupEditing.addCompany(
        id: "c2", name: "Bridge Physio", whereToFind: nil, phone: long, to: setup
    )) == .phoneTooLong)
    #expect(refused(SetupEditing.editCompany(
        id: "c1", name: "Harbour Legal", whereToFind: nil, phone: long, in: setup
    )) == .phoneTooLong)
    #expect(refused(SetupEditing.setPhone("555 0100", for: "missing", in: setup)) == .companyNotFound(id: "missing"))
}
