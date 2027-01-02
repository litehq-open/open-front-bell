import Foundation
import FrontBellCore
import Testing
@testable import OpenFrontBell

/// A connected system the tests can change while the app runs.
private final class ChangingSystem: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var companies = ["Marlow Law"]
    private var online = true

    func set(companies: [String]) { lock.withLock { self.companies = companies } }
    func set(online: Bool) { lock.withLock { self.online = online } }

    func execute(_ request: HTTPRequest, timeout: TimeInterval) async throws -> HTTPReply {
        let (names, isOnline) = lock.withLock { (companies, online) }
        guard isOnline else { throw URLError(.notConnectedToInternet) }
        let path = request.url.path
        if path.hasSuffix("/connect") {
            return HTTPReply(status: 201, body: Data(#"{"code":"731204","claim_token":"cccccccccccccccccccccccccccccccc","expires_in":600,"interval_seconds":2}"#.utf8))
        }
        if path.hasSuffix("/claim") {
            return HTTPReply(status: 200, body: Data(#"{"device_key":"kkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkk","door_name":"Front door"}"#.utf8))
        }
        if path.hasSuffix("/settings") {
            let list = names.map { #"{"id":"\#($0)","name":"\#($0)"}"# }.joined(separator: ",")
            return HTTPReply(status: 200, body: Data(#"{"building_name":"Harbour House","time_zone":"Pacific/Auckland","hours":[],"companies":[\#(list)]}"#.utf8))
        }
        if path.contains("/rings/") {
            return HTTPReply(status: 200, body: Data(#"{"state":"waiting"}"#.utf8))
        }
        return HTTPReply(status: 204)
    }
}

private actor RecordingSystem: ConnectedSystem {
    let reply: RingAnswer
    private(set) var cancelled: [UUID] = []
    private(set) var sent = 0
    init(reply: RingAnswer) { self.reply = reply }
    func send(ring: RingMessage, id: UUID) async throws -> RingAnswer { sent += 1; return reply }
    func answer(ringID: UUID) async throws -> RingAnswer { reply }
    func cancel(ringID: UUID) async throws { cancelled.append(ringID) }
}

struct AppRuntimeConnectionTests {
    @Test @MainActor func withoutFirstSettingsTheAppWaitsAndTryAgainOpensTheDoor() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let system = ChangingSystem()
        system.set(online: false)
        let runtime = connectedRuntime(system, directory: directory)
        await runtime.start()
        #expect(runtime.stage == .waitingForSettings)
        #expect(runtime.setupFlow == nil)
        let wait = try #require(runtime.firstSettingsWait)

        system.set(online: true)
        await wait.tryAgain()
        #expect(await eventually { runtime.stage == .visitor })
        #expect(runtime.visitorModel?.settings?.companies.map(\.name) == ["Marlow Law"])
        #expect(runtime.firstSettingsWait == nil)
        await runtime.disconnect()
    }

    @Test @MainActor func newSettingsWaitWhileRingingAndTypingThenShow() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let system = ChangingSystem()
        let runtime = connectedRuntime(system, directory: directory)
        await runtime.start()
        let model = try #require(runtime.visitorModel)
        let company = try #require(model.settings?.companies.first)

        model.ring(company)
        #expect(model.isInUse)
        system.set(companies: ["Marlow Law", "Bridge Physio"])
        await runtime.connection?.updateNow()
        #expect(runtime.visitorModel === model)
        model.isSearching = true
        model.cancelRing()
        await runtime.connection?.updateNow()
        #expect(runtime.visitorModel === model)

        model.isSearching = false
        #expect(await eventually { runtime.visitorModel?.settings?.companies.count == 2 })
        await runtime.disconnect()
    }

    @Test @MainActor func foundBellsRingAndAreReportedWithoutARestart() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let storage = InMemoryKeyStorage()
        let runtime = connectedRuntime(ChangingSystem(), directory: directory, storage: storage)
        await runtime.start()
        #expect(runtime.ringer == nil)
        await runtime.openSettings()
        let flow = try #require(runtime.settingsFlow)
        try TapoAccount(email: "test.invalid", password: "example-password").save(to: storage)
        flow.onBellsFound?()
        #expect(runtime.ringer != nil)
        await runtime.closeSettings()
        #expect(runtime.stage == .visitor)
        #expect(runtime.ringer != nil)
        await runtime.disconnect()

        let pretend = connectedRuntime(ChangingSystem(), directory: temporaryDirectory(), finder: .three)
        await pretend.start()
        await pretend.openSettings()
        await pretend.settingsFlow?.findBells(account: TapoAccount(email: "test.invalid", password: "example-password"))
        #expect(await eventually { pretend.connection?.bells?.compactMap(\.name) == ["Bell A", "Bell B", "Bell C"] })
        await pretend.disconnect()
    }

    @Test @MainActor func connectingWithoutAPINAsksForOneFirst() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let storage = InMemoryKeyStorage()
        let system = ChangingSystem()
        let runtime = AppRuntime(
            launch: AppLaunch(connectTransport: system, connectedTransport: system),
            store: OwnSetupStore(directory: directory), keyStorage: storage
        )
        await runtime.start()
        runtime.openConnect()
        #expect(runtime.connectNote == nil)
        runtime.connect(address: "https://system.example")
        #expect(await eventually { runtime.stage == .choosingPIN })
        #expect(await runtime.choosePIN("395827", confirmation: "395828") != nil)
        #expect(runtime.stage == .choosingPIN)
        #expect(await runtime.choosePIN("395827", confirmation: "395827") == nil)
        #expect(runtime.stage == .visitor)
        #expect(try storage.load(.doorPIN) != nil)

        runtime.openConnect(fromSettings: true)
        #expect(runtime.connectNote == ConnectionWords.keepsBells)
        await runtime.disconnect()
    }

    @Test @MainActor func startingWithAStoredLinkAndNoPINStillAsksForOne() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let storage = InMemoryKeyStorage()
        let system = ChangingSystem()
        let first = AppRuntime(
            launch: AppLaunch(connectTransport: system, connectedTransport: system),
            store: OwnSetupStore(directory: directory), keyStorage: storage
        )
        await first.start()
        first.openConnect()
        first.connect(address: "https://system.example")
        #expect(await eventually { first.stage == .choosingPIN })
        #expect(try storage.load(.deviceLink) != nil)

        // Relaunching before a PIN is chosen keeps the record and asks again.
        let relaunched = AppRuntime(
            launch: AppLaunch(connectTransport: system, connectedTransport: system),
            store: OwnSetupStore(directory: directory), keyStorage: storage
        )
        await relaunched.start()
        #expect(relaunched.stage == .choosingPIN)
        #expect(try storage.load(.deviceLink) != nil)
        #expect(await relaunched.choosePIN("395827", confirmation: "395827") == nil)
        #expect(relaunched.stage == .visitor)
        await relaunched.disconnect()
    }

    @Test @MainActor func onlyCancelAndChooseAnotherTellTheSystem() async throws {
        let cases: [(RingAnswer, @MainActor (AppModel) -> Void, Int)] = [
            (RingAnswer.waiting, { @MainActor model in model.cancelRing() }, 1),
            (.cannotCome, { @MainActor model in model.chooseAnother() }, 1),
            (.coming, { @MainActor model in model.comingDone() }, 0),
        ]
        for (reply, leave, told) in cases {
            let system = RecordingSystem(reply: reply)
            let model = AppModel(configuration: AppConfiguration(
                settings: Samples.settings, bell: PretendBell(), system: system, details: nil,
                time: SystemTime(), waitSeconds: 45
            ))
            model.ring(Samples.companies[0])
            for _ in 0..<100 where await system.sent == 0 { try await Task.sleep(for: .milliseconds(50)) }
            leave(model)
            for _ in 0..<100 where await system.cancelled.count < told { try await Task.sleep(for: .milliseconds(50)) }
            #expect(await system.cancelled.count == told)
            #expect(model.session?.state == .idle)
        }
    }

    @MainActor private func connectedRuntime(
        _ system: ChangingSystem, directory: URL, storage: InMemoryKeyStorage = InMemoryKeyStorage(),
        finder: SetupFinderMode? = nil
    ) -> AppRuntime {
        AppRuntime(
            launch: AppLaunch(finderMode: finder, seedConnected: true, connectedTransport: system),
            store: OwnSetupStore(directory: directory), keyStorage: storage
        )
    }

    private func temporaryDirectory() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("runtime-connection-\(UUID().uuidString)", isDirectory: true)
    }

    @MainActor private func eventually(_ condition: () -> Bool) async -> Bool {
        for _ in 0..<120 {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return condition()
    }
}
