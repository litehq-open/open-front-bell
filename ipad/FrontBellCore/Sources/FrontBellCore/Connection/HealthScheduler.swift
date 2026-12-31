import Foundation

/// Asks for settings, sends health and retries waiting visitor details, in that
/// order, on the same five-minute cadence.
/// Call `tick` when the app becomes active; `run` sends once at start and then waits.
public actor HealthScheduler {
    public static let interval: Duration = .seconds(300)

    private let client: SystemClient
    private let outbox: DetailsOutbox
    private let time: any TimeSource
    private let appVersion: String
    private let refreshSettings: @Sendable () async throws -> Void
    private let bells: @Sendable () async -> [BellHealth]
    private let finished: @Sendable () async -> Void
    private var tickTask: Task<Void, Never>?
    private var tickRequestedAgain = false

    public init(
        client: SystemClient,
        outbox: DetailsOutbox,
        time: any TimeSource = SystemTime(),
        appVersion: String,
        refreshSettings: @escaping @Sendable () async throws -> Void = {},
        bells: @escaping @Sendable () async -> [BellHealth],
        finished: @escaping @Sendable () async -> Void = {}
    ) {
        self.refreshSettings = refreshSettings
        self.finished = finished
        self.client = client
        self.outbox = outbox
        self.time = time
        self.appVersion = appVersion
        self.bells = bells
    }

    public func tick() async {
        if let tickTask {
            tickRequestedAgain = true
            await tickTask.value
            return
        }

        let task = Task { await self.runRequestedTicks() }
        tickTask = task
        await task.value
    }

    private func runRequestedTicks() async {
        repeat {
            tickRequestedAgain = false
            await performTick()
        } while tickRequestedAgain
        tickTask = nil
    }

    private func performTick() async {
        do { try await sendTick() } catch {}
        await finished()
    }

    /// One failing part never stops the next, except when the key was switched off.
    private func sendTick() async throws {
        do { try await refreshSettings() } catch SystemError.switchedOff { throw SystemError.switchedOff } catch {}
        let waiting = await outbox.waitingCount
        let savedBells = await bells()
        do {
            try await client.health(HealthMessage(appVersion: appVersion, waitingDetails: waiting, bells: savedBells))
        } catch SystemError.switchedOff { throw SystemError.switchedOff } catch {}
        _ = try await outbox.flushOnce(using: client)
    }

    /// Turns one bell preparation result into the guide's reachable flag.
    public nonisolated static func bellHealth(
        bellID: String,
        name: String? = nil,
        prepare: @Sendable () async throws -> Void
    ) async -> BellHealth {
        do {
            try await prepare()
            return BellHealth(bellID: bellID, name: name, reachable: true)
        } catch {
            return BellHealth(bellID: bellID, name: name, reachable: false)
        }
    }

    /// Waits one interval, then performs one health and outbox tick.
    @discardableResult
    public func waitAndTick() async -> Bool {
        do { try await time.sleep(for: Self.interval) } catch { return false }
        await tick()
        return true
    }

    public func run() async {
        await tick()
        while !Task.isCancelled {
            guard await waitAndTick() else { return }
        }
    }
}
