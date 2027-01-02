import Foundation
import FrontBellCore
import Testing
@testable import OpenFrontBell

struct SelfCheckRuntimeTests {
    /// A set-up file as the version before the self-check wrote it.
    private static let savedSetup = Data(##"{"version":1,"buildingName":"Harbour House","color":"#0F6B4C","timeZone":"Pacific\/Auckland","companies":[{"id":"one","name":"Marlow Law","where":"Suite 1","bell_id":"bell-a"},{"id":"two","name":"Kauri Accounting"}],"hours":[{"day":"mon","from":"08:00","to":"17:00"}],"closedDates":[],"mostShown":12,"mostVisitedIDs":[],"waitSeconds":45,"ringSeconds":10}"##.utf8)

    @Test @MainActor func startOpensTheSavedSetupAndWritesTheFileBesideIt() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let (runtime, store) = try await runtime(in: directory)

        await runtime.start()

        #expect(runtime.stage == .visitor)
        #expect(runtime.visitorModel?.settings?.companies.map(\.name) == ["Marlow Law", "Kauri Accounting"])
        let report = try #require(await firstReport(runtime))
        #expect(runtime.selfCheck.fileURL == directory.appendingPathComponent("self-check.json"))
        #expect(report.companies == 2)
        #expect(report.companiesWithoutBell == 1)
        #expect(report.pinSet)
        #expect(!report.bellAccountSaved)
        #expect(!report.waitingDetails)
        #expect(report.lastContact == nil)
        #expect(report.bells.map(\.id) == ["bell-a"])
        #expect(report.bells.map(\.source) == [.own])
        #expect(runtime.visitorModel?.session?.state == .idle)
        #expect(try Data(contentsOf: store.fileURL) == Self.savedSetup)
        let text = try String(contentsOf: runtime.selfCheck.fileURL, encoding: .utf8)
        #expect(!text.contains("395827"))
        #expect(!text.contains("Marlow Law"))
    }

    @Test @MainActor func theCheckScreenNeedsThePIN() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let (runtime, _) = try await runtime(in: directory)
        await runtime.start()
        #expect(runtime.makeSelfCheckModel() == nil)
        await runtime.openSettings()
        #expect(runtime.makeSelfCheckModel() == nil)
        #expect(await runtime.settingsFlow?.unlock("395827") == .open)
        let model = try #require(runtime.makeSelfCheckModel())
        await model.check()
        #expect(model.result?.namesWithoutBell == ["Kauri Accounting"])
        #expect(!model.isRinging)
    }

    @Test @MainActor func samplesStartWritesTheSelfCheckFile() async throws {
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let store = OwnSetupStore(directory: directory)
        let runtime = AppRuntime(launch: AppLaunch(samples: .setupOnly), store: store, keyStorage: InMemoryKeyStorage())

        await runtime.start()

        #expect(runtime.stage == .visitor)
        #expect(await firstReport(runtime) != nil)
        #expect(FileManager.default.fileExists(atPath: directory.appendingPathComponent("self-check.json").path))
    }

    @Test @MainActor func theVersionComesFromTheBundle() throws {
        let version = AppRuntime.appVersion
        #expect(version.version == Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String)
        #expect(version.build == Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String)
        #expect(version.version == "1.0")
        #expect(try #require(Int(version.build)) >= 1)
        #expect(version.words == "Version 1.0 (build \(version.build))")
    }

    @MainActor private func runtime(in directory: URL) async throws -> (AppRuntime, OwnSetupStore) {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let store = OwnSetupStore(directory: directory)
        try Self.savedSetup.write(to: store.fileURL)
        let storage = InMemoryKeyStorage()
        let pin = DoorPIN(keyStorage: storage)
        try await pin.set("395827")
        return (AppRuntime(store: store, keyStorage: storage, pin: pin), store)
    }

    @MainActor private func firstReport(_ runtime: AppRuntime) async -> SelfCheckReport? {
        for _ in 0..<100 {
            if let report = await runtime.selfCheck.savedReport() { return report }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return nil
    }

    private func temporaryDirectory() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("runtime-self-check-\(UUID().uuidString)", isDirectory: true)
    }
}
