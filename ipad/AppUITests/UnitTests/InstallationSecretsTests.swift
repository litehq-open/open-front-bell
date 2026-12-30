import Foundation
import FrontBellCore
import Testing
@testable import OpenFrontBell

struct InstallationSecretsTests {
    @Test func firstStartClearsAllSecretsAndRelaunchKeepsSecrets() throws {
        let storage = InMemoryKeyStorage()
        for key in SecretKey.allCases { try storage.save(Data(key.rawValue.utf8), for: key) }
        let suite = "installation-secrets-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        #expect(try InstallationSecrets.prepare(defaults: defaults, keyStorage: storage))
        for key in SecretKey.allCases { #expect(try storage.load(key) == nil) }

        try storage.save(Data("kept".utf8), for: .bellAccount)
        #expect(try !InstallationSecrets.prepare(defaults: defaults, keyStorage: storage))
        #expect(try storage.load(.bellAccount) == Data("kept".utf8))
    }
}
