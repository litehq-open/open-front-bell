import Foundation
import FrontBellCore

enum InstallationSecrets {
    private static let marker = "installation-secrets-cleared-v1"

    /// Clears device secrets once per installation. UserDefaults is removed
    /// when the app is deleted, while this-device-only keychain items can stay.
    @discardableResult
    static func prepare(defaults: UserDefaults, keyStorage: any KeyStorage) throws -> Bool {
        guard !defaults.bool(forKey: marker) else { return false }
        for key in SecretKey.allCases {
            try keyStorage.delete(key)
        }
        defaults.set(true, forKey: marker)
        return true
    }
}
