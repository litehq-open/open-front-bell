import Foundation

/// The real bell behind the `BellRinging` seam.
///
/// It keeps a signed-in connection for each bell ready, so a ring is one
/// encrypted request and normally well under a second. Each bell has its own
/// connection and its own one-at-a-time queue, so two companies' bells never
/// wait for each other. It signs in again by itself when a session has ended
/// or the bell has restarted.
///
/// `ring` returns `.rang` only after the bell accepted `play_alarm`. It tries
/// a second time only when the first request was surely never sent: either
/// the connection could not be made, or the bell explicitly refused the
/// request because the session had ended. It never retries after a timeout, a
/// lost connection, a damaged answer, or a refusal of the ring itself.
public actor TapoRinger: BellRinging {
    public struct RingSettings: Sendable, Equatable {
        public var sound: String
        public var volume: TapoVolume
        /// How long one press rings, 1 to 60 seconds. Always sent to the bell, so a bell can
        /// never keep ringing because the iPad went away before it could say stop.
        public var seconds: Int {
            didSet { seconds = Self.allowed(seconds) }
        }

        public static let defaultSeconds = 5
        public static let allowedSeconds = 1...60
        public static let settingsTest = RingSettings(seconds: 3)

        public init(sound: String = "Doorbell Ring 1", volume: TapoVolume = .normal, ownSetup: OwnSetup) {
            self.init(sound: sound, volume: volume, seconds: ownSetup.ringSeconds)
        }

        private static func allowed(_ seconds: Int) -> Int {
            min(max(seconds, allowedSeconds.lowerBound), allowedSeconds.upperBound)
        }

        public init(
            sound: String = "Doorbell Ring 1",
            volume: TapoVolume = .normal,
            seconds: Int = RingSettings.defaultSeconds
        ) {
            self.sound = sound
            self.volume = volume
            self.seconds = Self.allowed(seconds)
        }
    }

    private struct CachedConnection {
        let address: TapoAddress
        let connection: TapoConnection
    }

    private let account: TapoAccount
    private let finder: BellFinder
    private let transport: any TapoTransport
    private let time: any TimeSource
    private var settings: RingSettings
    private var connections: [String: CachedConnection] = [:]

    public init(
        account: TapoAccount,
        finder: BellFinder,
        transport: any TapoTransport = URLSessionTapoTransport(),
        time: any TimeSource = SystemTime(),
        settings: RingSettings = RingSettings()
    ) {
        self.account = account
        self.finder = finder
        self.transport = transport
        self.time = time
        self.settings = settings
    }

    public func setSettings(_ settings: RingSettings) {
        self.settings = settings
    }

    public func currentSettings() -> RingSettings {
        settings
    }

    /// Signs in ahead of time so the next ring is one request. Safe to call
    /// again; an existing live session is reused.
    public func prepare(bellID: String, timeout: TimeInterval = 5) async throws {
        guard let address = try await finder.savedAddress(for: bellID) else {
            throw TapoBellError.notReachable
        }
        let connection = connection(for: bellID, address: address)
        try await connection.signIn(timeout: timeout)
    }

    /// Prepares every saved bell at once, each on its own connection.
    public func prepareAll(timeout: TimeInterval = 5) async {
        let saved = (try? await finder.savedBells()) ?? []
        await withTaskGroup(of: Void.self) { group in
            for bell in saved {
                group.addTask { [self] in
                    try? await self.prepare(bellID: bell.id, timeout: timeout)
                }
            }
        }
    }

    public func ring(bellID: String, timeout: Duration) async -> BellOutcome {
        let interval = Self.seconds(from: timeout)
        guard interval > 0 else { return .failed }
        let settings = self.settings
        let deadline = Date().addingTimeInterval(interval)

        let race = RingRace()
        let work = Task { [self] in
            let outcome = await self.performRing(
                bellID: bellID, settings: settings, deadline: deadline)
            await race.finish(outcome)
        }
        let timer = Task {
            do {
                try await Task.sleep(for: timeout)
            } catch {
                return
            }
            await race.finish(.failed)
        }

        let outcome = await race.wait()
        work.cancel()
        timer.cancel()
        return outcome
    }

    /// Stops the alarm on the same per-bell connection used by `ring`.
    /// The connection serializes this request with any in-flight ring request.
    public func stop(bellID: String) async -> Bool {
        do {
            guard let address = try await finder.savedAddress(for: bellID) else { return false }
            let connection = connection(for: bellID, address: address)
            try await connection.signIn(timeout: 5)
            _ = try await connection.request(.stopAlarm, timeout: 5)
            return true
        } catch {
            return false
        }
    }

    // MARK: - Ring

    private func performRing(
        bellID: String, settings: RingSettings, deadline: Date
    ) async -> BellOutcome {
        var initialSearchUsed = false
        var relocationUsed = false
        var networkRetryUsed = false

        while true {
            if Task.isCancelled || deadline.timeIntervalSinceNow <= 0 { return .failed }

            let address: TapoAddress
            do {
                if let saved = try await finder.savedAddress(for: bellID) {
                    address = saved
                } else {
                    guard !initialSearchUsed else { return .failed }
                    initialSearchUsed = true
                    guard let found = try await finder.relocate(
                        bellID: bellID, deadline: deadline) else {
                        return .failed
                    }
                    address = found
                }
            } catch {
                return .failed
            }

            if Task.isCancelled || deadline.timeIntervalSinceNow <= 0 { return .failed }
            let connection = connection(for: bellID, address: address)

            do {
                let signInRemaining = deadline.timeIntervalSinceNow
                guard signInRemaining > 0 else { return .failed }
                try await connection.signIn(timeout: signInRemaining)

                if Task.isCancelled || deadline.timeIntervalSinceNow <= 0 { return .failed }
                let sendRemaining = deadline.timeIntervalSinceNow
                guard sendRemaining > 0 else { return .failed }
                let request = TapoRequest.playAlarm(
                    sound: settings.sound.isEmpty ? nil : settings.sound,
                    volume: settings.volume,
                    seconds: settings.seconds)
                _ = try await connection.request(request, timeout: sendRemaining)
                return .rang
            } catch let error as TapoBellError {
                if Task.isCancelled || deadline.timeIntervalSinceNow <= 0 { return .failed }
                switch error {
                case .notReachable:
                    // The connection was never made, so nothing was sent.
                    // If the bell moved, search once more and use the new
                    // address. Otherwise one more try at the same place is
                    // still safe.
                    if networkRetryUsed { return .failed }
                    networkRetryUsed = true
                    evict(bellID: bellID)
                    if !relocationUsed {
                        relocationUsed = true
                        do {
                            guard try await finder.relocate(
                                bellID: bellID, deadline: deadline) != nil else {
                                return .failed
                            }
                        } catch {
                            return .failed
                        }
                    }
                    continue
                default:
                    // noAnswer, badAnswer, refused, wrongSignIn, locked,
                    // sessionEnded after the one safe sign-in retry: the first
                    // request may have rung the bell, so never try again.
                    return .failed
                }
            } catch {
                return .failed
            }
        }
    }

    private func connection(for bellID: String, address: TapoAddress) -> TapoConnection {
        if let cached = connections[bellID], cached.address == address {
            return cached.connection
        }
        let connection = TapoConnection(
            address: address, account: account, transport: transport, time: time)
        connections[bellID] = CachedConnection(address: address, connection: connection)
        return connection
    }

    private func evict(bellID: String) {
        connections[bellID] = nil
    }

    private static func seconds(from duration: Duration) -> TimeInterval {
        let components = duration.components
        return Double(components.seconds) + Double(components.attoseconds) / 1e18
    }
}

private actor RingRace {
    private var result: BellOutcome?
    private var waiters: [CheckedContinuation<BellOutcome, Never>] = []

    func finish(_ outcome: BellOutcome) {
        guard result == nil else { return }
        result = outcome
        let waiting = waiters
        waiters.removeAll()
        for waiter in waiting {
            waiter.resume(returning: outcome)
        }
    }

    func wait() async -> BellOutcome {
        if let result { return result }
        return await withCheckedContinuation { continuation in
            waiters.append(continuation)
        }
    }
}
