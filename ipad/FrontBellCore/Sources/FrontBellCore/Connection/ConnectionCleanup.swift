import Foundation

public extension Notification.Name {
    /// Posted when the connected system switches this iPad's key off, so the
    /// app must go back to set-up. Nothing about the old connection is kept.
    /// The object is the connection's `SettingsStore`, so an old connection cannot end a newer one.
    static let frontBellNeedsSetup = Notification.Name("FrontBellNeedsSetup")
}

/// Cleans up everything tied to a connection when the system switches the key off.
public struct ConnectionCleanup: Sendable {
    private let keyStorage: any KeyStorage
    private let settings: SettingsStore
    private let outbox: DetailsOutbox

    public init(keyStorage: any KeyStorage, settings: SettingsStore, outbox: DetailsOutbox) {
        self.keyStorage = keyStorage
        self.settings = settings
        self.outbox = outbox
    }

    public func switchedOff() async {
        try? keyStorage.delete(.deviceLink)
        await settings.forget()
        await outbox.clear()
        NotificationCenter.default.post(name: .frontBellNeedsSetup, object: settings)
    }
}
