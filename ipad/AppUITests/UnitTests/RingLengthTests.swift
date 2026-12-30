import Foundation
import FrontBellCore
import Testing
@testable import OpenFrontBell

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
