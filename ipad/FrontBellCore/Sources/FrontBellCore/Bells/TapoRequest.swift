import Foundation

/// A request the KLAP connection knows how to seal and send.
public enum TapoRequest: Sendable, Equatable {
    case getDeviceInfo
    case getSupportedAlarmTypeList
    case playAlarm(sound: String?, volume: TapoVolume?, seconds: Int?)
    case stopAlarm

    var method: String {
        switch self {
        case .getDeviceInfo: return "get_device_info"
        case .getSupportedAlarmTypeList: return "get_support_alarm_type_list"
        case .playAlarm: return "play_alarm"
        case .stopAlarm: return "stop_alarm"
        }
    }

    func jsonData() throws -> Data {
        var params: [String: Any] = [:]
        switch self {
        case .getDeviceInfo, .getSupportedAlarmTypeList, .stopAlarm:
            break
        case let .playAlarm(sound, volume, seconds):
            if let sound, !sound.isEmpty { params["alarm_type"] = sound }
            if let volume { params["alarm_volume"] = volume.rawValue }
            if let seconds {
                guard seconds >= 0 else { throw TapoBellError.refused }
                params["alarm_duration"] = seconds
            }
        }
        let body: [String: Any] = ["method": method, "params": params]
        guard JSONSerialization.isValidJSONObject(body) else { throw TapoBellError.refused }
        do {
            return try JSONSerialization.data(withJSONObject: body, options: [.sortedKeys])
        } catch {
            throw TapoBellError.refused
        }
    }
}
