import Foundation

public enum SetupMode: String, Codable, Equatable, Sendable {
    case onItsOwn = "own"
    case connected
}

public enum SettingsArea: String, CaseIterable, Equatable, Sendable {
    case companies, hours, look
}

public extension SetupMode {
    /// When connected, companies, hours and look come from the system and are read only here.
    func isReadOnly(_ area: SettingsArea) -> Bool {
        self == .connected
    }

    func canEdit(_ area: SettingsArea) -> Bool {
        !isReadOnly(area)
    }
}

/// Clears the mode being left when connecting or leaving a system. The PIN is
/// kept in its own key and is never touched.
public struct SetupModeSwitcher: Sendable {
    private let keyStorage: any KeyStorage
    private let ownSetup: OwnSetupStore
    private let settings: SettingsStore
    private let outbox: DetailsOutbox?

    public init(
        keyStorage: any KeyStorage,
        ownSetup: OwnSetupStore,
        settings: SettingsStore,
        outbox: DetailsOutbox? = nil
    ) {
        self.keyStorage = keyStorage
        self.ownSetup = ownSetup
        self.settings = settings
        self.outbox = outbox
    }

    /// Call after connecting to a system. Clears the on-its-own setup; the PIN stays.
    public func didConnectToSystem() async {
        await ownSetup.forget()
    }

    /// Leaves the connected system. Clears its link, settings and waiting details; the PIN stays.
    public func didLeaveSystem() async throws {
        await settings.forget()
        if let outbox {
            await outbox.clear()
        }
        // Last, so a failure or a restart half way leaves the iPad connected and this can run again.
        try keyStorage.delete(.deviceLink)
    }
}
