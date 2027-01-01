import Foundation

public extension Notification.Name {
    /// Posted when the connected system switches this iPad's key off, so the
    /// app must go back to set-up. Nothing about the old connection is kept.
    /// The object is the connection's `SettingsStore`, so an old connection cannot end a newer one.
    static let frontBellNeedsSetup = Notification.Name("FrontBellNeedsSetup")
}

/// Which connection is the current one. One is shared by every connection of an
/// app run, so a late answer from an old connection cannot touch a newer one's
/// stored key, settings or waiting details.
public final class ConnectionOwner: @unchecked Sendable {
    private let lock = NSLock()
    private var current: ObjectIdentifier?

    public init() {}

    /// Makes `store` the current connection.
    public func claim(_ store: SettingsStore) {
        lock.withLock { current = ObjectIdentifier(store) }
    }

    /// Ends `store`'s claim, if it still holds it.
    public func release(_ store: SettingsStore) {
        lock.withLock {
            if current == ObjectIdentifier(store) { current = nil }
        }
    }

    /// True while `store` is still the current connection.
    public func isCurrent(_ store: SettingsStore) -> Bool {
        lock.withLock { current == ObjectIdentifier(store) }
    }
}

/// Cleans up everything tied to a connection when the system switches the key off.
public struct ConnectionCleanup: Sendable {
    private let keyStorage: any KeyStorage
    private let settings: SettingsStore
    private let outbox: DetailsOutbox
    private let owner: ConnectionOwner

    /// `owner` is shared by every connection of one app run. When it is left
    /// out, this cleanup owns itself, which suits a door with one connection.
    public init(
        keyStorage: any KeyStorage,
        settings: SettingsStore,
        outbox: DetailsOutbox,
        owner: ConnectionOwner = ConnectionOwner()
    ) {
        self.keyStorage = keyStorage
        self.settings = settings
        self.outbox = outbox
        self.owner = owner
        owner.claim(settings)
    }

    /// True while this cleanup still belongs to the current connection.
    public func isCurrent() -> Bool {
        owner.isCurrent(settings)
    }

    public func switchedOff() async {
        // An old connection's late 401 must not wipe a newer connection's key,
        // settings or queued details.
        guard owner.isCurrent(settings) else { return }
        try? keyStorage.delete(.deviceLink)
        guard owner.isCurrent(settings) else { return }
        await settings.forget()
        guard owner.isCurrent(settings) else { return }
        await outbox.clear()
        guard owner.isCurrent(settings) else { return }
        NotificationCenter.default.post(name: .frontBellNeedsSetup, object: settings)
        owner.release(settings)
    }
}
