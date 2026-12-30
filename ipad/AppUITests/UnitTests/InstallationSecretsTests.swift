import Foundation
import FrontBellCore
import Testing
@testable import OpenFrontBell

struct InstallationSecretsTests {
    @Test func updateFromOwnSetupKeepsEverySecretAndMarksInstallation() throws {
        let context = Context()
        defer { context.cleanUp() }
        try context.createFile("own-setup.json")
        try context.seedSecrets()

        #expect(try InstallationSecrets.prepare(
            defaults: context.defaults, keyStorage: context.storage, directory: context.directory
        ))
        try context.expectSecretsKept()
        #expect(context.defaults.bool(forKey: "installation-secrets-cleared-v1"))
    }

    @Test func updateFromConnectedSetupKeepsEverySecret() throws {
        let context = Context()
        defer { context.cleanUp() }
        try context.createFile("settings.json")
        try context.createFile("details.outbox")
        try context.seedSecrets()

        #expect(try InstallationSecrets.prepare(
            defaults: context.defaults, keyStorage: context.storage, directory: context.directory
        ))
        try context.expectSecretsKept()
    }

    @Test func freshInstallationClearsSecretsWhenFolderIsMissingOrEmpty() throws {
        for createDirectory in [false, true] {
            let context = Context()
            defer { context.cleanUp() }
            if createDirectory { try FileManager.default.createDirectory(at: context.directory, withIntermediateDirectories: true) }
            try context.seedSecrets()

            #expect(try InstallationSecrets.prepare(
                defaults: context.defaults, keyStorage: context.storage, directory: context.directory
            ))
            for key in SecretKey.allCases { #expect(try context.storage.load(key) == nil) }
            #expect(context.defaults.bool(forKey: "installation-secrets-cleared-v1"))
        }
    }

    @Test func unreadableFolderKeepsSecretsAndLeavesMarkerUnset() throws {
        let context = Context()
        defer { context.cleanUp() }
        try context.createFile("not-a-folder")
        try context.seedSecrets()

        #expect(!(try InstallationSecrets.prepare(
            defaults: context.defaults, keyStorage: context.storage, directory: context.directory.appendingPathComponent("not-a-folder")
        )))
        try context.expectSecretsKept()
        #expect(!context.defaults.bool(forKey: "installation-secrets-cleared-v1"))
    }

    @Test func deleteFailureKeepsMarkerUnsetAndPropagatesFromPrepare() throws {
        let context = Context(storage: ThrowingDeleteStorage())
        defer { context.cleanUp() }
        try context.seedSecrets()

        #expect(throws: TestDeleteError.failed) {
            try InstallationSecrets.prepare(
                defaults: context.defaults, keyStorage: context.storage, directory: context.directory
            )
        }
        try context.expectSecretsKept()
        #expect(!context.defaults.bool(forKey: "installation-secrets-cleared-v1"))
    }

    @Test func markedInstallationDoesNothingOnLaterStarts() throws {
        let context = Context()
        defer { context.cleanUp() }
        try context.seedSecrets()
        #expect(try InstallationSecrets.prepare(
            defaults: context.defaults, keyStorage: context.storage, directory: context.directory
        ))
        try context.storage.save(Data("kept".utf8), for: .bellAccount)

        #expect(!(try InstallationSecrets.prepare(
            defaults: context.defaults, keyStorage: context.storage, directory: context.directory
        )))
        #expect(try context.storage.load(.bellAccount) == Data("kept".utf8))
    }

    @Test func sixDigitPinFromPreviousVersionStillVerifiesAfterUpdate() async throws {
        let context = Context()
        defer { context.cleanUp() }
        try context.createFile("own-setup.json")
        let pin = DoorPIN(keyStorage: context.storage)
        try await pin.set("482913")

        #expect(try InstallationSecrets.prepare(
            defaults: context.defaults, keyStorage: context.storage, directory: context.directory
        ))
        #expect(try await pin.verify("482913") == .correct)
    }
}

private final class Context {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("installation-secrets-\(UUID().uuidString)", isDirectory: true)
    let storage: any KeyStorage
    let defaults: UserDefaults
    private let suite: String

    init(storage: any KeyStorage = InMemoryKeyStorage()) {
        self.storage = storage
        suite = "installation-secrets-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)!
    }

    func seedSecrets() throws {
        for key in SecretKey.allCases { try storage.save(Data(key.rawValue.utf8), for: key) }
    }

    func expectSecretsKept() throws {
        for key in SecretKey.allCases {
            #expect(try storage.load(key) == Data(key.rawValue.utf8))
        }
    }

    func createFile(_ name: String) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("test".utf8).write(to: directory.appendingPathComponent(name))
    }

    func cleanUp() {
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: directory)
    }
}

private enum TestDeleteError: Error {
    case failed
}

private struct ThrowingDeleteStorage: KeyStorage {
    func save(_ data: Data, for key: SecretKey) throws {}
    func load(_ key: SecretKey) throws -> Data? { Data(key.rawValue.utf8) }
    func delete(_ key: SecretKey) throws { throw TestDeleteError.failed }
}
