import Foundation

/// Asks a bell whether it is there, without ringing it.
///
/// It signs in the way the app does before a ring, then reads the bell's own
/// details. The read matters: a signed-in connection is kept for hours, so
/// signing in alone would say yes for a bell that lost its power since.
///
/// It keeps its own connections. A silent bell can hold up a check for the whole
/// time limit, and a visitor's ring must never wait behind that. Keeping them,
/// instead of signing in anew each time, leaves one extra session on each bell.
public actor BellProbe {
    private let keyStorage: any KeyStorage
    private let transport: any TapoTransport
    private let time: any TimeSource
    private var account: TapoAccount?
    private var connections: [String: TapoConnection] = [:]

    public init(
        keyStorage: any KeyStorage,
        transport: any TapoTransport = URLSessionTapoTransport(),
        time: any TimeSource = SystemTime()
    ) {
        self.keyStorage = keyStorage
        self.transport = transport
        self.time = time
    }

    /// Returns when this very bell answered, and throws when it did not.
    public func ask(bellID: String, timeout: TimeInterval = 5) async throws {
        guard let account = try TapoAccount.load(from: keyStorage) else { throw TapoBellError.wrongSignIn }
        if account != self.account {
            self.account = account
            connections = [:]
        }
        let finder = BellFinder(account: account, keyStorage: keyStorage, transport: transport)
        guard let address = try await finder.savedAddress(for: bellID) else { throw TapoBellError.notReachable }
        let connection: TapoConnection
        if let kept = connections[bellID], kept.address == address {
            connection = kept
        } else {
            connection = TapoConnection(address: address, account: account, transport: transport, time: time)
            connections[bellID] = connection
        }
        let info = try await TapoBell.fetchInfo(connection: connection, timeout: timeout)
        // Another bell may have taken over this address.
        guard info.id == bellID else { throw TapoBellError.notReachable }
    }
}
