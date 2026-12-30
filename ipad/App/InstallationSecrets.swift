import Foundation
import FrontBellCore

enum InstallationSecrets {
    private static let marker = "installation-secrets-cleared-v1"

    /// Clears device secrets once per installation. UserDefaults is removed
    /// when the app is deleted, while this-device-only keychain items can stay.
    @discardableResult
    static func prepare(
        defaults: UserDefaults,
        keyStorage: any KeyStorage,
        directory: URL = (FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true))
            .appendingPathComponent("FrontBell", isDirectory: true)
    ) throws -> Bool {
        guard !defaults.bool(forKey: marker) else { return false }

        let files: [URL]
        do {
            files = try FileManager.default.contentsOfDirectory(
                at: directory, includingPropertiesForKeys: nil
            )
        } catch {
            let failure = error as NSError
            guard failure.domain == NSCocoaErrorDomain,
                  failure.code == NSFileNoSuchFileError ||
                    failure.code == NSFileReadNoSuchFileError else { return false }
            // A missing directory is a fresh installation. Other listing failures
            // preserve existing state and leave the marker unset.
            files = []
        }

        guard files.isEmpty else {
            defaults.set(true, forKey: marker)
            return true
        }

        for key in SecretKey.allCases {
            try keyStorage.delete(key)
        }
        defaults.set(true, forKey: marker)
        return true
    }
}
