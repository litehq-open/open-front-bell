import Foundation
import Testing
@testable import FrontBellCore

private let ringID = UUID(uuidString: "33333333-3333-3333-3333-333333333333")!
private let detailsID = UUID(uuidString: "44444444-4444-4444-4444-444444444444")!

private enum SwitchOffCall: CaseIterable {
    case ring, answer, settings, details, health

    func run(on client: SystemClient) async throws {
        switch self {
        case .ring:
            let ring = RingMessage(companyID: "company-1", rangAt: Date(timeIntervalSince1970: 0), bell: .none)
            _ = try await client.send(ring: ring, id: ringID)
        case .answer:
            _ = try await client.answer(ringID: ringID)
        case .settings:
            _ = try await client.settings()
        case .details:
            let details = VisitorDetails(companyID: "company-1", leftAt: Date(timeIntervalSince1970: 0), name: "Visitor")
            try await client.send(details: details, id: detailsID)
        case .health:
            try await client.health(HealthMessage(appVersion: "1.0", bells: []))
        }
    }
}

@Test func switchedOffEverywhereForgetsKeySettingsAndDetailsAndPublishes() async throws {
    for call in SwitchOffCall.allCases {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("switch-off-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let storage = InMemoryKeyStorage()
        let link = DeviceLinkRecord(address: "system.example", doorName: "Front door", key: "the-key")
        try storage.save(try JSONEncoder().encode(link), for: .deviceLink)
        let outbox = DetailsOutbox(keyStorage: storage, directory: directory, time: FakeTime())
        let details = VisitorDetails(companyID: "company-1", leftAt: Date(timeIntervalSince1970: 0), name: "Visitor")
        _ = try await outbox.add(details)
        #expect(await outbox.waitingCount == 1)

        let settingsFile = AppSupport.file(named: AppSupport.settingsFileName, directory: directory)
        try Data(sampleSettingsJSON.utf8).write(to: settingsFile)
        let settingsStore = SettingsStore(directory: directory)
        #expect(await settingsStore.settings?.buildingName == "Harbour House")

        let cleanup = ConnectionCleanup(keyStorage: storage, settings: settingsStore, outbox: outbox)
        let notified = LockedBox(false)
        let observer = NotificationCenter.default.addObserver(
            forName: .frontBellNeedsSetup, object: nil, queue: nil
        ) { _ in notified.set(true) }
        defer { NotificationCenter.default.removeObserver(observer) }

        let transport = FakeTransport { _ in reply(401) }
        let client = try SystemClient(
            address: "system.example", key: "the-key", transport: transport,
            onSwitchedOff: { await cleanup.switchedOff() }
        )
        await #expect(throws: SystemError.switchedOff) {
            try await call.run(on: client)
        }

        #expect(try storage.load(.deviceLink) == nil)
        #expect(try storage.load(.outboxKey) == nil)
        #expect(!FileManager.default.fileExists(atPath: settingsFile.path))
        #expect(await settingsStore.settings == nil)
        #expect(!FileManager.default.fileExists(atPath: outbox.fileURL.path))
        #expect(await outbox.waitingCount == 0)
        #expect(notified.get())
    }
}

@Test func staleClientLateSwitchOffLeavesTheCurrentConnectionIntact() async throws {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("switch-off-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

    let storage = InMemoryKeyStorage()
    let link = DeviceLinkRecord(address: "system.example", doorName: "Front door", key: String(repeating: "k", count: 32))
    try storage.save(try JSONEncoder().encode(link), for: .deviceLink)
    let settingsFile = AppSupport.file(named: AppSupport.settingsFileName, directory: directory)
    try Data(sampleSettingsJSON.utf8).write(to: settingsFile)

    let owner = ConnectionOwner()
    let oldSettings = SettingsStore(directory: directory)
    let oldOutbox = DetailsOutbox(keyStorage: storage, directory: directory, time: FakeTime())
    let oldCleanup = ConnectionCleanup(keyStorage: storage, settings: oldSettings, outbox: oldOutbox, owner: owner)

    // A newer connection takes over the same stored files.
    let newSettings = SettingsStore(directory: directory)
    let newOutbox = DetailsOutbox(keyStorage: storage, directory: directory, time: FakeTime())
    let newCleanup = ConnectionCleanup(keyStorage: storage, settings: newSettings, outbox: newOutbox, owner: owner)
    let details = VisitorDetails(companyID: "company-1", leftAt: Date(timeIntervalSince1970: 0), name: "Visitor")
    _ = try await newOutbox.add(details)
    #expect(await newOutbox.waitingCount == 1)
    #expect(await newSettings.settings?.buildingName == "Harbour House")

    let notified = LockedBox(false)
    let observer = NotificationCenter.default.addObserver(
        forName: .frontBellNeedsSetup, object: nil, queue: nil
    ) { _ in notified.set(true) }
    defer { NotificationCenter.default.removeObserver(observer) }

    // The old connection's late 401 ends neither the new connection nor its files.
    let oldClient = try SystemClient(
        address: "system.example", key: "old-key", transport: FakeTransport { _ in reply(401) },
        onSwitchedOff: { await oldCleanup.switchedOff() }
    )
    await #expect(throws: SystemError.switchedOff) {
        try await oldClient.health(HealthMessage(appVersion: "1.0", bells: []))
    }
    #expect(!notified.get())
    #expect(try storage.load(.deviceLink) != nil)
    #expect(FileManager.default.fileExists(atPath: settingsFile.path))
    #expect(await newSettings.settings?.buildingName == "Harbour House")
    #expect(try storage.load(.outboxKey) != nil)
    #expect(FileManager.default.fileExists(atPath: newOutbox.fileURL.path))
    #expect(await newOutbox.waitingCount == 1)

    // The current connection's own 401 still ends it and clears everything.
    let newClient = try SystemClient(
        address: "system.example", key: "new-key", transport: FakeTransport { _ in reply(401) },
        onSwitchedOff: { await newCleanup.switchedOff() }
    )
    await #expect(throws: SystemError.switchedOff) {
        try await newClient.health(HealthMessage(appVersion: "1.0", bells: []))
    }
    #expect(notified.get())
    #expect(try storage.load(.deviceLink) == nil)
    #expect(!FileManager.default.fileExists(atPath: settingsFile.path))
    #expect(await newSettings.settings == nil)
    #expect(try storage.load(.outboxKey) == nil)
    #expect(!FileManager.default.fileExists(atPath: newOutbox.fileURL.path))
    #expect(await newOutbox.waitingCount == 0)
}

@Test func switchedOffDuringOutboxFlushClearsWaitingDetails() async throws {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("switch-off-\(UUID().uuidString)", isDirectory: true)
    defer { try? FileManager.default.removeItem(at: directory) }

    let storage = InMemoryKeyStorage()
    let link = DeviceLinkRecord(address: "system.example", doorName: "Front door", key: "the-key")
    try storage.save(try JSONEncoder().encode(link), for: .deviceLink)
    let outbox = DetailsOutbox(keyStorage: storage, directory: directory, time: FakeTime())
    for company in ["company-1", "company-2"] {
        _ = try await outbox.add(
            VisitorDetails(companyID: company, leftAt: Date(timeIntervalSince1970: 0), name: "Visitor")
        )
    }

    let settingsStore = SettingsStore(directory: directory)
    let cleanup = ConnectionCleanup(keyStorage: storage, settings: settingsStore, outbox: outbox)
    let transport = FakeTransport { _ in reply(401) }
    let client = try SystemClient(
        address: "system.example", key: "the-key", transport: transport,
        onSwitchedOff: { await cleanup.switchedOff() }
    )
    await #expect(throws: SystemError.switchedOff) {
        _ = try await outbox.flush(using: client)
    }
    #expect(await outbox.waitingCount == 0)
    #expect(try storage.load(.deviceLink) == nil)
    #expect(try storage.load(.outboxKey) == nil)
}
