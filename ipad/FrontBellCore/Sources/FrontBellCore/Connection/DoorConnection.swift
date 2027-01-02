import Foundation
import Observation

/// The running connection of this door. Every tick asks for the settings, sends
/// health, then sends the waiting details, and keeps what the Connection block shows.
@MainActor @Observable
public final class DoorConnection {
    /// The address people know the system by, without the technical parts.
    public let systemName: String
    public let doorName: String
    public private(set) var lastContact: Date?
    /// Nil until the bells have been looked at once.
    public private(set) var bells: [BellHealth]?
    public private(set) var waitingDetails = 0
    public private(set) var isUpdating = false

    /// Gets the last good settings after every tick, also when nothing changed.
    @ObservationIgnored public var onSettings: (@MainActor (DoorSettings) -> Void)?
    @ObservationIgnored private let client: SystemClient
    @ObservationIgnored private let settings: SettingsStore
    @ObservationIgnored private let outbox: DetailsOutbox
    @ObservationIgnored private var scheduler: HealthScheduler?

    public init(
        address: String,
        doorName: String,
        client: SystemClient,
        settings: SettingsStore,
        outbox: DetailsOutbox,
        time: any TimeSource = SystemTime(),
        appVersion: String,
        lookAtBells: @escaping @Sendable () async -> [BellHealth]
    ) {
        self.systemName = Self.systemName(from: address)
        self.doorName = doorName
        self.client = client
        self.settings = settings
        self.outbox = outbox
        self.scheduler = HealthScheduler(
            client: client,
            outbox: outbox,
            time: time,
            appVersion: appVersion,
            refreshSettings: { [weak self] in try await self?.fetchSettings() },
            bells: { [weak self] in
                let bells = await lookAtBells()
                await self?.show(bells)
                return bells
            },
            finished: { [weak self] in await self?.refreshStatus() }
        )
    }

    /// Ticks now and then every five minutes, until cancelled.
    public func run() async { await scheduler?.run() }

    /// Waits one interval and ticks once.
    public func waitAndTick() async { _ = await scheduler?.waitAndTick() }

    /// Ticks now: at start, when the app becomes active, after finding bells and
    /// for the button Update now.
    public func updateNow() async {
        isUpdating = true
        await scheduler?.tick()
        isUpdating = false
    }

    /// Reads the last contact and the waiting details again without asking the system.
    public func refreshStatus() async {
        lastContact = await client.lastContact
        waitingDetails = await outbox.waitingCount
    }

    private func fetchSettings() async throws {
        do {
            _ = try await settings.refresh(using: client)
        } catch SystemError.switchedOff {
            throw SystemError.switchedOff
        } catch {
            // The last good settings stay.
        }
        if let current = await settings.settings { onSettings?(current) }
    }

    private func show(_ bells: [BellHealth]) { self.bells = bells }

    private static func systemName(from address: String) -> String {
        let text = address.contains("://") ? address : "https://" + address
        return URLComponents(string: text)?.host ?? address
    }
}

/// The plain words about the connection.
public enum ConnectionWords {
    /// Shown before someone connects an iPad that already has its bells.
    public static let keepsBells = "This iPad keeps its bell account and its bells, and the companies will come from the system."

    public static func lastContact(_ date: Date?, now: Date) -> String {
        guard let date else { return "No contact yet since the app was opened" }
        let minutes = Int(max(0, now.timeIntervalSince(date)) / 60)
        switch minutes {
        case 0: return "Just now"
        case 1..<60: return count(minutes, "minute") + " ago"
        case 60..<(24 * 60): return count(minutes / 60, "hour") + " ago"
        default: return count(minutes / (24 * 60), "day") + " ago"
        }
    }

    public static func bells(_ bells: [BellHealth]?) -> String {
        guard let bells else { return "Checking the bells" }
        guard !bells.isEmpty else { return "No bells found yet" }
        let missing = bells.filter { !$0.reachable }
        guard !missing.isEmpty else {
            return bells.count == 1 ? "The bell can be reached" : "All \(bells.count) bells can be reached"
        }
        let names = missing.map { $0.name ?? "a bell without a name" }.joined(separator: ", ")
        return "\(bells.count - missing.count) of \(bells.count) can be reached. Not reached: \(names)"
    }

    public static func waitingDetails(_ waiting: Int) -> String {
        waiting == 0 ? "None waiting" : "\(waiting) waiting to be sent"
    }

    private static func count(_ number: Int, _ unit: String) -> String {
        "\(number) \(unit)\(number == 1 ? "" : "s")"
    }
}
