import Foundation

/// The settings of an iPad used on its own, without a connected system.
/// It keeps the local logo picture's file name, not a path, and turns into the
/// same `DoorSettings` the visitor screens use.
public struct OwnSetup: Codable, Equatable, Sendable {
    public static let currentVersion = 1
    public static let defaultColor = "#0F6B4C"
    public static let defaultWaitSeconds = 45
    public static let defaultMostShown = DoorSettings.defaultMostShown
    public static let defaultRingSeconds = 5

    public var version: Int
    public var buildingName: String
    /// The logo picture's file name inside the app's own folder.
    public var logoFile: String?
    public var color: String?
    public var welcome: String?
    public var notice: String?
    public var timeZone: String
    public var companies: [Company]
    public var hours: [OpenHours]
    public var closedDates: [String]
    public var mostShown: Int?
    /// The most visited company ids, in the order to show them.
    public var mostVisitedIDs: [String]
    public var waitSeconds: Int
    public var ringSeconds: Int

    public init(
        buildingName: String,
        logoFile: String? = nil,
        color: String? = OwnSetup.defaultColor,
        welcome: String? = nil,
        notice: String? = nil,
        timeZone: String = TimeZone.current.identifier,
        companies: [Company] = [],
        hours: [OpenHours] = [],
        closedDates: [String] = [],
        mostShown: Int? = OwnSetup.defaultMostShown,
        mostVisitedIDs: [String] = [],
        waitSeconds: Int = OwnSetup.defaultWaitSeconds,
        ringSeconds: Int = OwnSetup.defaultRingSeconds,
        version: Int = OwnSetup.currentVersion
    ) {
        self.version = version
        self.buildingName = buildingName
        self.logoFile = logoFile
        self.color = color
        self.welcome = welcome
        self.notice = notice
        self.timeZone = timeZone
        self.companies = companies
        self.hours = hours
        self.closedDates = closedDates
        self.mostShown = mostShown
        self.mostVisitedIDs = mostVisitedIDs
        self.waitSeconds = waitSeconds
        self.ringSeconds = ringSeconds
    }

    private enum CodingKeys: String, CodingKey {
        case version, buildingName, logoFile, color, welcome, notice, timeZone
        case companies, hours, closedDates, mostShown, mostVisitedIDs, waitSeconds, ringSeconds
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        version = try values.decode(Int.self, forKey: .version)
        buildingName = try values.decode(String.self, forKey: .buildingName)
        logoFile = try values.decodeIfPresent(String.self, forKey: .logoFile)
        color = try values.decodeIfPresent(String.self, forKey: .color)
        welcome = try values.decodeIfPresent(String.self, forKey: .welcome)
        notice = try values.decodeIfPresent(String.self, forKey: .notice)
        timeZone = try values.decode(String.self, forKey: .timeZone)
        companies = try values.decode([Company].self, forKey: .companies)
        hours = try values.decode([OpenHours].self, forKey: .hours)
        closedDates = try values.decode([String].self, forKey: .closedDates)
        mostShown = try values.decodeIfPresent(Int.self, forKey: .mostShown)
        mostVisitedIDs = try values.decode([String].self, forKey: .mostVisitedIDs)
        waitSeconds = try values.decode(Int.self, forKey: .waitSeconds)
        ringSeconds = try values.decodeIfPresent(Int.self, forKey: .ringSeconds) ?? Self.defaultRingSeconds
    }

    /// Where the local logo picture is kept, or nil when there is none.
    public func logoFileURL(directory: URL? = nil) -> URL? {
        guard let logoFile, !logoFile.isEmpty else { return nil }
        return AppSupport.file(named: logoFile, directory: directory)
    }

    /// The visitor screens' settings for this iPad. The local logo picture stays
    /// in `logoFile`, because system settings use an HTTPS `logo_url` instead.
    public func doorSettings() -> DoorSettings {
        DoorSettings(
            buildingName: buildingName,
            logoURL: nil,
            color: color,
            welcome: welcome,
            notice: notice,
            timeZone: timeZone,
            hours: hours,
            closedDates: closedDates.isEmpty ? nil : closedDates,
            waitSeconds: waitSeconds,
            ask: nil,
            privacyText: nil,
            mostShown: mostShown,
            commonCompanyIDs: mostVisitedIDs.isEmpty ? nil : mostVisitedIDs,
            companies: companies
        )
    }

    /// Builds the local setup used with connected settings while preserving the
    /// ring length saved on this iPad.
    public static func connected(from settings: DoorSettings, ringSeconds: Int = Self.defaultRingSeconds) -> OwnSetup {
        OwnSetup(
            buildingName: settings.buildingName,
            color: settings.color,
            welcome: settings.welcome,
            notice: settings.notice,
            timeZone: settings.timeZone,
            companies: settings.companies,
            hours: settings.hours,
            closedDates: settings.closedDates ?? [],
            mostShown: settings.mostShown,
            mostVisitedIDs: settings.commonCompanyIDs ?? [],
            waitSeconds: settings.waitSeconds ?? Self.defaultWaitSeconds,
            ringSeconds: ringSeconds
        )
    }

    /// Uses the same rules as settings from a connected system.
    public var isValid: Bool {
        guard version == Self.currentVersion else { return false }
        if let logoFile, !Self.isValidLogoFile(logoFile) { return false }
        return [3, 5, 10].contains(ringSeconds) && SettingsRules.isValid(doorSettings())
    }

    private static func isValidLogoFile(_ file: String) -> Bool {
        !file.isEmpty
            && file.count <= 255
            && file != "."
            && file != ".."
            && !file.contains("/")
            && !file.contains("\\")
            && !file.contains("\0")
    }
}
