import Foundation
import FrontBellCore
import Testing
@testable import OpenFrontBell

struct AppRuntimeDisconnectTests {
    @Test @MainActor func successfulDisconnectReturnsAppToSetupStage() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("front-bell-runtime-disconnect-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let storage = InMemoryKeyStorage()
        let store = OwnSetupStore(directory: directory)
        let pin = DoorPIN(keyStorage: storage)
        try await store.save(OwnSetup(buildingName: "Harbour House"))
        let launch = AppLaunch(seedConnected: true, connectedTransport: PretendConnectedTransport())
        let runtime = AppRuntime(launch: launch, store: store, keyStorage: storage, pin: pin)

        await runtime.start()
        #expect(runtime.stage == .visitor)
        await runtime.openSettings()
        #expect(runtime.settingsFlow != nil)

        await runtime.disconnect()

        #expect(runtime.stage == .setup)
        #expect(runtime.setupFlow != nil)

        await runtime.closeSettings()
        #expect(runtime.stage == .setup)
        #expect(runtime.setupFlow != nil)
    }
}
