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

    public func forget() throws {
        try keyStorage.delete(.deviceLink)
    }

    public func cancel() {
        cancelled = true
    }

    public func connect(
        address: String,
        onCode: @escaping @Sendable (ConnectStart) async -> Void = { _ in }
    ) async throws -> ConnectOutcome {
        let client = try SystemClient(address: address, transport: transport)
        cancelled = false
        let start = try await client.startConnect()
        if cancelled || Task.isCancelled { return .cancelled }
        await onCode(start)
        if cancelled || Task.isCancelled { return .cancelled }

        let trimmedAddress = address.trimmingCharacters(in: .whitespacesAndNewlines)
        let deadline = time.now().addingTimeInterval(TimeInterval(start.expiresIn))
        let baseInterval = TimeInterval(start.intervalSeconds)
        var wait = baseInterval

        while true {
            if cancelled || Task.isCancelled { return .cancelled }
            if time.now() >= deadline { return .expired }
            do {
                try await time.sleep(for: .milliseconds(Int64((wait * 1000).rounded())))
            } catch {
                return .cancelled
            }
            if cancelled || Task.isCancelled { return .cancelled }
            if time.now() >= deadline { return .expired }
            do {
                if let done = try await client.claim(start.claimToken) {
                    let record = DeviceLinkRecord(address: trimmedAddress, doorName: done.doorName, key: done.deviceKey)
                    let data = try JSONEncoder().encode(record)
                    try keyStorage.save(data, for: .deviceLink)
                    return .approved(doorName: done.doorName)
                }
                wait = baseInterval
            } catch SystemError.gone {
                return .expired
            } catch SystemError.tooMany(let retryAfter) {
                wait = max(baseInterval, retryAfter ?? baseInterval)
            } catch SystemError.unavailable {
                wait = baseInterval
            }
        }
    }
}
