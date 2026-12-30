import Foundation
import Testing
@testable import FrontBellCore

private func setupDirectory() -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent("own-setup-\(UUID().uuidString)", isDirectory: true)
}

private func sampleSetup() -> OwnSetup {
    OwnSetup(
        buildingName: "Harbour House",
        logoFile: "logo.png",
        color: "#0F6B4C",
        welcome: "Who are you visiting?",
        notice: "Please sign in at reception.",
        timeZone: "Pacific/Auckland",
        companies: [
            Company(id: "marlow-law", name: "Marlow Law", whereToFind: "Suite 4", bellID: "bell-marlow"),
            Company(id: "kauri-accounting", name: "Kauri Accounting", whereToFind: "Suite 5", bellID: "bell-kauri"),
        ],
        hours: [
            OpenHours(day: .mon, from: "08:00", to: "17:00"),
            OpenHours(day: .tue, from: "08:00", to: "17:00"),
        ],
        closedDates: ["2026-12-25"],
        mostShown: 6,
        mostVisitedIDs: ["marlow-law", "kauri-accounting"],
        waitSeconds: 45
    )
}

@Test func ownSetupProducesTheSameDoorSettings() {
    let setup = sampleSetup()
    let settings = setup.doorSettings()

    #expect(setup.version == OwnSetup.currentVersion)
    #expect(settings.buildingName == "Harbour House")
    #expect(settings.logoURL == nil)
    #expect(settings.color == "#0F6B4C")
    #expect(settings.welcome == "Who are you visiting?")
    #expect(settings.notice == "Please sign in at reception.")
    #expect(settings.timeZone == "Pacific/Auckland")
    #expect(settings.companies == setup.companies)
    #expect(settings.hours == setup.hours)
    #expect(settings.closedDates == ["2026-12-25"])
    #expect(settings.mostShown == 6)
    #expect(settings.shownLimit == 6)
    #expect(settings.commonCompanyIDs == ["marlow-law", "kauri-accounting"])
    #expect(settings.commonCompanies.map(\.id) == ["marlow-law", "kauri-accounting"])
    #expect(settings.waitSeconds == 45)
    #expect(SettingsRules.isValid(settings))

    let directory = setupDirectory()
    #expect(setup.logoFileURL(directory: directory) == directory.appendingPathComponent("logo.png"))
}

@Test func ownSetupUsesTheSameRulesAsASystem() async throws {
    let directory = setupDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = OwnSetupStore(directory: directory)
    let base = sampleSetup()

    var bad: [OwnSetup] = []
    var setup = base
    setup.buildingName = ""
    bad.append(setup)
    setup = base
    setup.buildingName = String(repeating: "a", count: 81)
    bad.append(setup)
    setup = base
    setup.color = "red"
    bad.append(setup)
    setup = base
    setup.welcome = String(repeating: "a", count: 81)
    bad.append(setup)
    setup = base
    setup.notice = String(repeating: "a", count: 201)
    bad.append(setup)
    setup = base
    setup.timeZone = "Mars/Olympus"
    bad.append(setup)
    setup = base
    setup.hours = [OpenHours(day: .mon, from: "17:00", to: "08:00")]
    bad.append(setup)
    setup = base
    setup.closedDates = ["2026-02-30"]
    bad.append(setup)
    setup = base
    setup.waitSeconds = 5
    bad.append(setup)
    setup = base
    setup.companies = [Company(id: "1", name: String(repeating: "a", count: 81))]
    bad.append(setup)
    setup = base
    setup.companies = (1...301).map { Company(id: "c\($0)", name: "Company \($0)") }
    bad.append(setup)

    for invalid in bad {
        #expect(!SettingsRules.isValid(invalid.doorSettings()))
        await #expect(throws: OwnSetupError.invalid) {
            try await store.save(invalid)
        }
    }
    #expect(await store.setup == nil)

    setup = base
    setup.logoFile = "../secret.png"
    await #expect(throws: OwnSetupError.invalid) {
        try await store.save(setup)
    }

    try await store.save(base)
    #expect(await store.setup == base)
}

@Test func ownSetupIsSavedAsOneVersionedFileExcludedFromBackup() async throws {
    let directory = setupDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = OwnSetupStore(directory: directory)
    let setup = sampleSetup()

    try await store.save(setup)
    #expect(await store.setup == setup)

    let files = try FileManager.default.contentsOfDirectory(atPath: directory.path)
    #expect(files == [OwnSetupStore.fileName])

    let data = try Data(contentsOf: store.fileURL)
    let json = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    #expect(json["version"] as? Int == OwnSetup.currentVersion)

    let values = try store.fileURL.resourceValues(forKeys: [.isExcludedFromBackupKey])
    #expect(values.isExcludedFromBackup == true)

    let reopened = OwnSetupStore(directory: directory)
    #expect(await reopened.setup == setup)

    await reopened.forget()
    #expect(await reopened.setup == nil)
    #expect(!FileManager.default.fileExists(atPath: store.fileURL.path))
    #expect(await OwnSetupStore(directory: directory).setup == nil)
}

@Test func ownSetupDefaultsAndPersistsRingLength() async throws {
    let directory = setupDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let original = sampleSetup()
    #expect(OwnSetup(buildingName: "Harbour House").ringSeconds == 5)

    var object = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(original)) as? [String: Any])
    object.removeValue(forKey: "ringSeconds")
    let legacyData = try JSONSerialization.data(withJSONObject: object)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let store = OwnSetupStore(directory: directory)
    try legacyData.write(to: store.fileURL)
    let legacy = try #require(await OwnSetupStore(directory: directory).setup)
    #expect(legacy.ringSeconds == 5)

    var chosen = legacy
    chosen.ringSeconds = 10
    try await OwnSetupStore(directory: directory).save(chosen)
    #expect(await OwnSetupStore(directory: directory).setup?.ringSeconds == 10)
}

@Test func ownSetupRejectsRingLengthsOutsideTheChoices() async throws {
    let store = OwnSetupStore(directory: setupDirectory())
    var setup = sampleSetup()
    setup.ringSeconds = 4
    await #expect(throws: OwnSetupError.invalid) { try await store.save(setup) }
}

@Test func brokenOrHalfWrittenSetupIsSetAsideAndStartsAgainWithPINIntact() async throws {
    let base = sampleSetup()
    var wrongVersion = base
    wrongVersion.version = 99
    var invalidSettings = base
    invalidSettings.color = "red"

    let contents: [Data] = [
        Data("not json".utf8),
        try JSONEncoder().encode(base).prefix(20),
        try JSONEncoder().encode(wrongVersion),
        try JSONEncoder().encode(invalidSettings),
    ]

    for broken in contents {
        let directory = setupDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let storage = InMemoryKeyStorage()
        let time = FakeTime()
        let pin = DoorPIN(keyStorage: storage, time: time)
        try await pin.set("482913")

        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let store = OwnSetupStore(directory: directory)
        try broken.write(to: store.fileURL)

        let reopened = OwnSetupStore(directory: directory)
        #expect(await reopened.setup == nil)
        #expect(!FileManager.default.fileExists(atPath: store.fileURL.path))
        #expect(FileManager.default.fileExists(atPath: reopened.asideURL.path))
        #expect(try Data(contentsOf: reopened.asideURL) == broken)

        let pinAfter = DoorPIN(keyStorage: storage, time: time)
        #expect(try await pinAfter.isSet())
        #expect(try await pinAfter.verify("482913") == .correct)
    }
}

@Test func anUnsupportedVersionIsNotSaved() async throws {
    let directory = setupDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = OwnSetupStore(directory: directory)
    var setup = sampleSetup()
    setup.version = 2
    await #expect(throws: OwnSetupError.unsupportedVersion(2)) {
        try await store.save(setup)
    }
    #expect(!FileManager.default.fileExists(atPath: store.fileURL.path))
}
