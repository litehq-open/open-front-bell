import Foundation
import FrontBellCore
import Testing
@testable import OpenFrontBell

private struct SettingsConnectTransport: HTTPTransport, Sendable {
    enum ClaimResult: Sendable { case approved, expired, unreachable }
    let claimResult: ClaimResult
    let switchesOff: Bool

    func execute(_ request: HTTPRequest, timeout: TimeInterval) async throws -> HTTPReply {
        if case .unreachable = claimResult { throw URLError(.cannotConnectToHost) }
        if switchesOff { return HTTPReply(status: 401, body: Data()) }
        if request.url.path.hasSuffix("/connect") {
            return HTTPReply(status: 201, body: Data(#"{"code":"731204","claim_token":"cccccccccccccccccccccccccccccccc","expires_in":600,"interval_seconds":2}"#.utf8))
        }
        if request.url.path.hasSuffix("/claim") {
            switch claimResult {
            case .approved:
                return HTTPReply(status: 200, body: Data(#"{"device_key":"kkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkk","door_name":"Front door"}"#.utf8))
            case .expired:
                return HTTPReply(status: 410, body: Data())
            case .unreachable:
                throw URLError(.cannotConnectToHost)
            }
        }
        if request.url.path.hasSuffix("/settings") {
            return HTTPReply(status: 200, body: Data(#"{"building_name":"Harbour House","time_zone":"Pacific/Auckland","hours":[{"day":"mon","from":"00:00","to":"24:00"}],"companies":[{"id":"remote","name":"Harbour Legal"}]}"#.utf8))
        }
        return HTTPReply(status: 204, body: Data())
    }
}

struct AppRuntimeConnectSettingsTests {
    @Test @MainActor func connectAndDisconnectRestoresCompleteOwnSetupUnchanged() async throws {
        let fixture = try await ownFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let setupData = try Data(contentsOf: fixture.store.fileURL)
        let logoData = try Data(contentsOf: fixture.directory.appendingPathComponent("logo.png"))
        let runtime = AppRuntime(
            launch: AppLaunch(connectTransport: SettingsConnectTransport(claimResult: .approved, switchesOff: false), connectedTransport: SettingsConnectTransport(claimResult: .approved, switchesOff: false)),
            store: fixture.store, keyStorage: fixture.storage, pin: fixture.pin
        )
        await runtime.start()
        await runtime.openSettings()
        #expect(await runtime.settingsFlow?.unlock("395827") == .open)
        runtime.openConnect(fromSettings: true)
        runtime.connect(address: "https://system.example")
        await waitForVisitor(runtime)
        #expect(runtime.settingsFlow == nil)
        #expect(runtime.visitorModel?.settings?.companies.map(\.name) == ["Harbour Legal"])
        #expect(try await fixture.store.setup == fixture.setup)
        #expect(try Data(contentsOf: fixture.store.fileURL) == setupData)

        await runtime.openSettings()
        #expect(await runtime.settingsFlow?.unlock("395827") == .open)
        await runtime.disconnect()

        #expect(runtime.stage == .visitor)
        #expect(runtime.visitorModel?.settings?.companies.map(\.name) == ["Northlight Studio"])
        #expect(try await fixture.store.setup == fixture.setup)
        #expect(try Data(contentsOf: fixture.store.fileURL) == setupData)
        #expect(try Data(contentsOf: fixture.directory.appendingPathComponent("logo.png")) == logoData)
        #expect(try fixture.storage.load(.deviceLink) == nil)
        #expect(try fixture.storage.load(.doorPIN) != nil)
        #expect(await SettingsStore(directory: fixture.directory).settings == nil)
        await runtime.openSettings()
        #expect(await runtime.settingsFlow?.unlock("395827") == .open)
        await runtime.closeSettings()
        #expect(runtime.stage == .visitor)
    }

    @Test @MainActor func closingSettingsSavesTheOpenPageBeforeTheGateLocks() async throws {
        let fixture = try await ownFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let runtime = AppRuntime(store: fixture.store, keyStorage: fixture.storage, pin: fixture.pin)
        await runtime.start()
        await runtime.openSettings()
        #expect(await runtime.settingsFlow?.unlock("395827") == .open)
        let flow = runtime.settingsFlow
        var gateWasOpen = false
        runtime.setSettingsSaveBeforeClose {
            gateWasOpen = flow?.gate == .open
            _ = await flow?.edit { $0.buildingName = "Harbour House East" }
        }
        await runtime.closeSettings()
        #expect(gateWasOpen, "the page save must run while the gate is still open")
        let saved = try await fixture.store.setup
        #expect(saved?.buildingName == "Harbour House East")
        #expect(flow?.gate == .locked)
        #expect(runtime.settingsFlow == nil)
    }

    @Test @MainActor func cancelFromSettingsKeepsSettingsAndOwnVisitor() async throws {
        let fixture = try await ownFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let data = try Data(contentsOf: fixture.store.fileURL)
        let runtime = AppRuntime(store: fixture.store, keyStorage: fixture.storage, pin: fixture.pin)
        await runtime.start()
        await runtime.openSettings()
        #expect(await runtime.settingsFlow?.unlock("395827") == .open)
        runtime.openConnect(fromSettings: true)
        runtime.cancelConnect()
        #expect(runtime.stage == .visitor)
        #expect(runtime.settingsFlow != nil)
        #expect(try Data(contentsOf: fixture.store.fileURL) == data)
        #expect(runtime.visitorModel?.settings?.companies.map(\.name) == ["Northlight Studio"])
        runtime.visitorModel?.ring(fixture.setup.companies[0])
        #expect(runtime.visitorModel?.session?.state == .ringing(fixture.setup.companies[0]))
    }

    @Test @MainActor func expiredCodeReturnsToSettingsAfterShowingMessage() async throws {
        let fixture = try await ownFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let data = try Data(contentsOf: fixture.store.fileURL)
        let runtime = AppRuntime(
            launch: AppLaunch(connectTransport: SettingsConnectTransport(claimResult: .expired, switchesOff: false)),
            store: fixture.store, keyStorage: fixture.storage, pin: fixture.pin
        )
        await runtime.start()
        await runtime.openSettings()
        #expect(await runtime.settingsFlow?.unlock("395827") == .open)
        runtime.openConnect(fromSettings: true)
        runtime.connect(address: "https://system.example")
        #expect(await waitForMessage(runtime, "That code ran out. Try again."))
        #expect(await waitForStage(runtime, .visitor))
        #expect(runtime.settingsFlow != nil)
        #expect(try Data(contentsOf: fixture.store.fileURL) == data)
    }

    @Test @MainActor func badAndUnreachableAddressesStayOnConnectScreenUntilCancel() async throws {
        let fixture = try await ownFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let runtime = AppRuntime(
            launch: AppLaunch(connectTransport: SettingsConnectTransport(claimResult: .unreachable, switchesOff: false)),
            store: fixture.store, keyStorage: fixture.storage, pin: fixture.pin
        )
        await runtime.start()
        await runtime.openSettings()
        #expect(await runtime.settingsFlow?.unlock("395827") == .open)
        runtime.openConnect(fromSettings: true)
        runtime.connect(address: "http://system.example")
        #expect(runtime.stage == .connecting)
        #expect(runtime.connectMessage == "Enter an address that starts with https://.")
        runtime.connect(address: "https://system.example")
        #expect(await waitForMessage(runtime, "The system could not be reached. Check the address and try again."))
        runtime.cancelConnect()
        #expect(runtime.stage == .visitor)
        #expect(runtime.settingsFlow != nil)
        #expect(try await fixture.store.setup == fixture.setup)
    }

    @Test @MainActor func switchOffRestoresOwnSetupOrStartScreen() async throws {
        let fixture = try await ownFixture()
        defer { try? FileManager.default.removeItem(at: fixture.directory) }
        let storage = InMemoryKeyStorage()
        let runtime = AppRuntime(
            launch: AppLaunch(seedConnected: true, connectedTransport: SettingsConnectTransport(claimResult: .approved, switchesOff: true)),
            store: fixture.store, keyStorage: storage
        )
        await runtime.start()
        #expect(await waitForStage(runtime, .visitor))
        for _ in 0..<100 where runtime.stage != .setup { try await Task.sleep(for: .milliseconds(50)) }
        #expect(runtime.stage == .visitor)
        #expect(runtime.visitorModel?.settings?.companies.map(\.name) == ["Northlight Studio"])
        #expect(try storage.load(.deviceLink) == nil)
        #expect(try storage.load(.doorPIN) != nil)

        let emptyDirectory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: emptyDirectory) }
        let emptyRuntime = AppRuntime(
            launch: AppLaunch(seedConnected: true, connectedTransport: SettingsConnectTransport(claimResult: .approved, switchesOff: true)),
            store: OwnSetupStore(directory: emptyDirectory), keyStorage: InMemoryKeyStorage()
        )
        await emptyRuntime.start()
        for _ in 0..<100 where emptyRuntime.stage != .setup { try await Task.sleep(for: .milliseconds(50)) }
        #expect(emptyRuntime.stage == .setup)
    }

    private struct Fixture {
        let directory: URL
        let setup: OwnSetup
        let store: OwnSetupStore
        let storage: InMemoryKeyStorage
        let pin: DoorPIN
    }

    private func ownFixture() async throws -> Fixture {
        let directory = temporaryDirectory()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let setup = OwnSetup(
            buildingName: "Harbour House", logoFile: "logo.png", color: "#0F6B4C",
            companies: [Company(id: "northlight", name: "Northlight Studio")],
            hours: [OpenHours(day: .mon, from: "00:00", to: "24:00")], ringSeconds: 10
        )
        let store = OwnSetupStore(directory: directory)
        try await store.save(setup)
        try Data("owned logo sample".utf8).write(to: directory.appendingPathComponent("logo.png"))
        let storage = InMemoryKeyStorage()
        let pin = DoorPIN(keyStorage: storage)
        try await pin.set("395827")
        return Fixture(directory: directory, setup: setup, store: store, storage: storage, pin: pin)
    }

    private func temporaryDirectory() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("runtime-settings-connect-\(UUID().uuidString)", isDirectory: true)
    }

    @MainActor private func waitForVisitor(_ runtime: AppRuntime) async {
        for _ in 0..<100 where runtime.stage != .visitor { try? await Task.sleep(for: .milliseconds(50)) }
    }

    @MainActor private func waitForMessage(_ runtime: AppRuntime, _ message: String) async -> Bool {
        for _ in 0..<120 {
            if runtime.connectMessage == message { return true }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return runtime.connectMessage == message
    }

    @MainActor private func waitForStage(_ runtime: AppRuntime, _ stage: AppRuntime.Stage) async -> Bool {
        for _ in 0..<120 {
            if runtime.stage == stage { return true }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return runtime.stage == stage
    }
}
