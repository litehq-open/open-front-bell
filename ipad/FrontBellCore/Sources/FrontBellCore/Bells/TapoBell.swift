import Foundation

/// What `get_device_info` says about one H100.
public struct TapoBellInfo: Sendable, Equatable {
    public let name: String
    public let id: String
    public let model: String
    public let firmware: String
    public let signal: Int
    public let rssi: Int?
    public var isRinging: Bool

    public init(
        name: String, id: String, model: String, firmware: String,
        signal: Int, rssi: Int?, isRinging: Bool
    ) {
        self.name = name
        self.id = id
        self.model = model
        self.firmware = firmware
        self.signal = signal
        self.rssi = rssi
        self.isRinging = isRinging
    }
}

/// One Tapo H100 as the app sees it: its name and own id, model, firmware,
/// signal, the sounds it offers, and whether it is ringing now.
public actor TapoBell {
    /// The 19 sounds an H100 offers. Used when the bell does not answer the
    /// sound-list request.
    public static let standardSounds: [String] = [
        "Alarm 1", "Alarm 2", "Alarm 3", "Alarm 4", "Alarm 5",
        "Connection 1", "Connection 2",
        "Doorbell Ring 1", "Doorbell Ring 2", "Doorbell Ring 3", "Doorbell Ring 4",
        "Doorbell Ring 5", "Doorbell Ring 6", "Doorbell Ring 7", "Doorbell Ring 8",
        "Doorbell Ring 9", "Doorbell Ring 10",
        "Dripping Tap", "Phone Ring",
    ]

    public nonisolated let address: TapoAddress
    private let connection: TapoConnection
    public private(set) var info: TapoBellInfo
    public private(set) var sounds: [String]

    init(address: TapoAddress, connection: TapoConnection, info: TapoBellInfo, sounds: [String]) {
        self.address = address
        self.connection = connection
        self.info = info
        self.sounds = sounds
    }

    /// Signs in, reads the bell's details and its sounds, and returns the
    /// bell ready to ring.
    public static func load(
        address: TapoAddress,
        account: TapoAccount,
        transport: any TapoTransport = URLSessionTapoTransport(),
        time: any TimeSource = SystemTime(),
        timeout: TimeInterval = 5
    ) async throws -> TapoBell {
        let connection = TapoConnection(
            address: address, account: account, transport: transport, time: time)
        try await connection.signIn(timeout: timeout)
        let info = try await fetchInfo(connection: connection, timeout: timeout)
        let sounds = (try? await fetchSounds(connection: connection, timeout: timeout))
            ?? standardSounds
        return TapoBell(address: address, connection: connection, info: info, sounds: sounds)
    }

    public var name: String { info.name }
    public var id: String { info.id }
    public var model: String { info.model }
    public var firmware: String { info.firmware }
    public var signal: Int { info.signal }
    public var isRinging: Bool { info.isRinging }

    /// Asks the bell now, so `isRinging` reflects what the bell itself says.
    @discardableResult
    public func refresh(timeout: TimeInterval = 5) async throws -> TapoBellInfo {
        let updated = try await Self.fetchInfo(connection: connection, timeout: timeout)
        info = updated
        return updated
    }

    @discardableResult
    public func refreshSounds(timeout: TimeInterval = 5) async throws -> [String] {
        let updated = try await Self.fetchSounds(connection: connection, timeout: timeout)
        sounds = updated
        return updated
    }

    /// Rings the bell for 1 to 60 seconds, or until `stop`. The length always
    /// goes with the ring, so a bell stops by itself if the app goes away.
    public func ring(
        sound: String,
        volume: TapoVolume = .normal,
        seconds: Int = TapoRinger.RingSettings.defaultSeconds,
        timeout: TimeInterval = 5
    ) async throws {
        guard TapoRinger.RingSettings.allowedSeconds.contains(seconds) else { throw TapoBellError.refused }
        let request = TapoRequest.playAlarm(
            sound: sound.isEmpty ? nil : sound, volume: volume, seconds: seconds)
        _ = try await connection.request(request, timeout: timeout)
        var updated = info
        updated.isRinging = true
        info = updated
    }

    public func stop(timeout: TimeInterval = 5) async throws {
        _ = try await connection.request(.stopAlarm, timeout: timeout)
        var updated = info
        updated.isRinging = false
        info = updated
    }

    // MARK: - Shared decoding

    static func fetchInfo(connection: TapoConnection, timeout: TimeInterval = 5) async throws -> TapoBellInfo {
        let data = try await connection.request(.getDeviceInfo, timeout: timeout)
        return try decodeInfo(data)
    }

    static func fetchSounds(connection: TapoConnection, timeout: TimeInterval = 5) async throws -> [String] {
        let data = try await connection.request(.getSupportedAlarmTypeList, timeout: timeout)
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let list = object["alarm_type_list"] as? [String],
              !list.isEmpty else {
            throw TapoBellError.badAnswer
        }
        return list
    }

    static func decodeInfo(_ data: Data) throws -> TapoBellInfo {
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let id = object["device_id"] as? String, !id.isEmpty,
              let model = object["model"] as? String, !model.isEmpty,
              let firmware = object["fw_ver"] as? String, !firmware.isEmpty,
              let signalNumber = object["signal_level"] as? NSNumber,
              let isRinging = object["in_alarm"] as? Bool else {
            throw TapoBellError.badAnswer
        }
        let rssi = (object["rssi"] as? NSNumber)?.intValue
        let rawNickname = object["nickname"] as? String ?? ""
        let decodedName = rawNickname.isEmpty ? "" : decodeBase64String(rawNickname)
        let name = decodedName.isEmpty ? id : decodedName
        return TapoBellInfo(
            name: name,
            id: id,
            model: model,
            firmware: firmware,
            signal: signalNumber.intValue,
            rssi: rssi,
            isRinging: isRinging)
    }

    static func decodeBase64String(_ raw: String) -> String {
        var candidate = raw
        let remainder = candidate.count % 4
        if remainder != 0 {
            candidate += String(repeating: "=", count: 4 - remainder)
        }
        if let data = Data(base64Encoded: candidate),
           let text = String(data: data, encoding: .utf8) {
            return text
        }
        return raw
    }
}
