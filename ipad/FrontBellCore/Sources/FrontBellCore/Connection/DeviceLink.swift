import Foundation

/// What the iPad stores after a successful connection.
public struct DeviceLinkRecord: Codable, Equatable, Sendable, CustomStringConvertible {
    public var address: String
    public var doorName: String
    public var key: String

    public init(address: String, doorName: String, key: String) {
        self.address = address
        self.doorName = doorName
        self.key = key
    }

    public var description: String { "DeviceLinkRecord(address: \(address), doorName: \(doorName))" }
}

public enum ConnectOutcome: Equatable, Sendable {
    case approved(doorName: String)
    case expired
    case cancelled
}

/// Runs the TV-style connection: asks for a code, shows it, then asks `claim`
/// at the server's interval until it is approved, runs out or is cancelled.
public actor DeviceLink {
    private let keyStorage: any KeyStorage
    private let time: any TimeSource
    private let transport: any HTTPTransport
    private var cancelled = false
    private var generation = 0

    public init(
        keyStorage: any KeyStorage,
        time: any TimeSource = SystemTime(),
        transport: any HTTPTransport = URLSessionTransport()
    ) {
        self.keyStorage = keyStorage
        self.time = time
        self.transport = transport
    }

    public func stored() throws -> DeviceLinkRecord? {
        guard let data = try keyStorage.load(.deviceLink) else { return nil }
        do {
            return try JSONDecoder().decode(DeviceLinkRecord.self, from: data)
        } catch {
            try? keyStorage.delete(.deviceLink)
            return nil
        }
    }

    /// The mode the app should use at launch: a stored link means connected.
    public func modeAtStart() throws -> SetupMode {
        try stored() == nil ? .onItsOwn : .connected
    }

    public func forget() throws {
        generation += 1
        try keyStorage.delete(.deviceLink)
    }

    public func cancel() {
        cancelled = true
        generation += 1
    }

    public func connect(
        address: String,
        onCode: @escaping @Sendable (ConnectStart) async -> Void = { _ in }
    ) async throws -> ConnectOutcome {
        let client = try SystemClient(address: address, transport: transport)
        cancelled = false
        generation += 1
        let attempt = generation
        let start = try await client.startConnect()
        if isCancelled(attempt) { return .cancelled }
        await onCode(start)
        if isCancelled(attempt) { return .cancelled }

        let trimmedAddress = address.trimmingCharacters(in: .whitespacesAndNewlines)
        let deadline = time.now().addingTimeInterval(TimeInterval(start.expiresIn))
        let baseInterval = TimeInterval(start.intervalSeconds)
        var wait = baseInterval

        while true {
            if isCancelled(attempt) { return .cancelled }
            if time.now() >= deadline { return .expired }
            do {
                try await time.sleep(for: .milliseconds(Int64((wait * 1000).rounded())))
            } catch {
                return .cancelled
            }
            if isCancelled(attempt) { return .cancelled }
            if time.now() >= deadline { return .expired }
            do {
                if let done = try await client.claim(start.claimToken) {
                    if isCancelled(attempt) { return .cancelled }
                    let record = DeviceLinkRecord(address: trimmedAddress, doorName: done.doorName, key: done.deviceKey)
                    let data = try JSONEncoder().encode(record)
                    try keyStorage.save(data, for: .deviceLink)
                    return .approved(doorName: done.doorName)
                }
                wait = baseInterval
            } catch SystemError.gone {
                if isCancelled(attempt) { return .cancelled }
                return .expired
            } catch SystemError.tooMany(let retryAfter) {
                wait = max(baseInterval, retryAfter ?? baseInterval)
            } catch SystemError.unavailable {
                wait = baseInterval
            }
        }
    }

    private func isCancelled(_ attempt: Int) -> Bool {
        cancelled || Task.isCancelled || generation != attempt
    }
}
