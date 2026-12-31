import Foundation
import FrontBellCore
import Testing
@testable import OpenFrontBell

private struct ApprovedConnectTransport: HTTPTransport, Sendable {
    func execute(_ request: HTTPRequest, timeout: TimeInterval) async throws -> HTTPReply {
        if request.url.path.hasSuffix("/connect") {
            return HTTPReply(status: 201, body: Data(#"{"code":"731204","claim_token":"cccccccccccccccccccccccccccccccc","expires_in":600,"interval_seconds":1}"#.utf8))
        }
        if request.url.path.hasSuffix("/claim") {
            return HTTPReply(status: 200, body: Data(#"{"device_key":"kkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkk","door_name":"Front door"}"#.utf8))
        }
        if request.url.path.hasSuffix("/settings") {
            let body = #"{"building_name":"Harbour House","time_zone":"Pacific/Auckland","hours":[{"day":"mon","from":"00:00","to":"24:00"}],"companies":[{"id":"system-one","name":"Harbour Legal"}]}"#
            return HTTPReply(status: 200, body: Data(body.utf8))
        }
        return HTTPReply(status: 204)
    }
}

struct RingLengthTests {
    @Test @MainActor func localVisitorUsesSavedRingLength() async throws {
        for seconds in [10, 3, 5] {
            let directory = temporaryDirectory()
            defer { try? FileManager.default.removeItem(at: directory) }

            let storage = InMemoryKeyStorage()
            try TapoAccount(email: "test.invalid", password: "example-password").save(to: storage)
            let store = OwnSetupStore(directory: directory)
            try await store.save(setup(ringSeconds: seconds))
            let pin = DoorPIN(keyStorage: storage)
            try await pin.set("395827")
            let runtime = AppRuntime(launch: AppLaunch(), store: store, keyStorage: storage, pin: pin)

            await runtime.start()

            #expect(runtime.stage == .visitor)
            #expect(await runtime.ringer?.currentSettings().seconds == seconds)
        }
    }

    @Test @MainActor func connectedVisitorUsesSavedRingLength() async throws {
        for seconds in [10, 5] {
            let directory = temporaryDirectory()
            defer { try? FileManager.default.removeItem(at: directory) }

            let storage = InMemoryKeyStorage()
            try TapoAccount(email: "test.invalid", password: "example-password").save(to: storage)
            let store = OwnSetupStore(directory: directory)
            try await store.save(setup(ringSeconds: seconds))
            let runtime = AppRuntime(
                launch: AppLaunch(seedConnected: true, connectedTransport: PretendConnectedTransport()),
                store: store,
                keyStorage: storage
            )

            await runtime.start()

            #expect(runtime.stage == .visitor)
            #expect(await runtime.ringer?.currentSettings().seconds == seconds)
        }
    }

    @Test @MainActor func approvedConnectKeepsOwnCompaniesAndLogoAfterConnectedRingChange() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let storage = InMemoryKeyStorage()
        try TapoAccount(email: "test.invalid", password: "example-password").save(to: storage)
        let store = OwnSetupStore(directory: directory)
        let own = setup(ringSeconds: 5)
        var twoCompanies = own
        twoCompanies.logoFile = "logo.png"
        twoCompanies.companies.append(Company(id: "marlow", name: "Marlow Law"))
        try await store.save(twoCompanies)
        let logoURL = directory.appendingPathComponent("logo.png")
        try Data("picture".utf8).write(to: logoURL)
        let pin = DoorPIN(keyStorage: storage)
        try await pin.set("395827")
        let runtime = AppRuntime(
            launch: AppLaunch(connectTransport: ApprovedConnectTransport(), connectedTransport: ApprovedConnectTransport()),
            store: store, keyStorage: storage, pin: pin
        )
        await runtime.start()
        runtime.connect(address: "https://system.example")
        for _ in 0..<100 where runtime.stage != .visitor {
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(runtime.stage == .visitor)
        #expect(await store.setup?.companies == twoCompanies.companies)
        #expect(FileManager.default.fileExists(atPath: logoURL.path))
        let connectedDiskSetup = try JSONDecoder().decode(OwnSetup.self, from: Data(contentsOf: store.fileURL))
        #expect(connectedDiskSetup.companies == twoCompanies.companies)

        await runtime.openSettings()
        #expect(await runtime.settingsFlow?.unlock("395827") == .open)
        #expect(await runtime.settingsFlow?.setRingSeconds(10) == true)
        #expect(await store.setup?.companies == twoCompanies.companies)
        await runtime.closeSettings()
        #expect(await runtime.ringer?.currentSettings().seconds == 10)

        let diskSetup = try JSONDecoder().decode(OwnSetup.self, from: Data(contentsOf: store.fileURL))
        #expect(diskSetup.companies == twoCompanies.companies)
        #expect(!diskSetup.companies.contains { $0.id == "system-one" })
        #expect(FileManager.default.fileExists(atPath: logoURL.path))
    }

    @Test @MainActor func settingsTestRingerAlwaysUsesThreeSeconds() async throws {
        for savedSeconds in [10, 5] {
            let storage = InMemoryKeyStorage()
            let account = TapoAccount(email: "test.invalid", password: "example-password")
            let setup = setup(ringSeconds: savedSeconds)
            let directory = temporaryDirectory()
            defer { try? FileManager.default.removeItem(at: directory) }
            let store = OwnSetupStore(directory: directory)
            try await store.save(setup)
            let finder = BellFinder(account: account, keyStorage: storage)

            let ringer = AppRuntime.settingsTestRinger(account: account, finder: finder)

            #expect((await store.setup)?.ringSeconds == savedSeconds)
            #expect(await ringer.currentSettings().seconds == 3)
        }
    }

    private func temporaryDirectory() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("front-bell-ring-length-\(UUID().uuidString)", isDirectory: true)
    }

    private func setup(ringSeconds: Int) -> OwnSetup {
        OwnSetup(
            buildingName: "Harbour House",
            companies: [Company(id: "northlight", name: "Northlight Studio")],
            hours: [OpenHours(day: .mon, from: "09:00", to: "17:00")],
            ringSeconds: ringSeconds
        )
    }
}
