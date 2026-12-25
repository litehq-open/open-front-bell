import Foundation

public extension Notification.Name {
    /// Posted when the connected system switches this iPad's key off, so the
    /// app must go back to set-up. Nothing about the old connection is kept.
    static let frontBellNeedsSetup = Notification.Name("FrontBellNeedsSetup")
}

/// Cleans up everything tied to a connection when the system switches the key off.
public struct ConnectionCleanup: Sendable {
    private let keyStorage: any KeyStorage
    private let outbox: DetailsOutbox
    private let settingsFile: URL

    public init(
        keyStorage: any KeyStorage,
        outbox: DetailsOutbox,
        settingsDirectory: URL? = nil
    ) {
        self.keyStorage = keyStorage
        self.outbox = outbox
        self.settingsFile = AppSupport.file(named: AppSupport.settingsFileName, directory: settingsDirectory)
    }

    public func switchedOff() async {
        try? keyStorage.delete(.deviceLink)
        try? FileManager.default.removeItem(at: settingsFile)
        await outbox.clear()
        NotificationCenter.default.post(name: .frontBellNeedsSetup, object: nil)
    }
}
