import Foundation

/// Everything the first screen and the bells need. Matches `Settings` in guide/openapi.yaml.
public struct DoorSettings: Codable, Equatable, Sendable {
    public var buildingName: String
    public var logoURL: URL?
    public var color: String?
    public var welcome: String?
    public var notice: String?
    public var timeZone: String
    public var hours: [OpenHours]
    public var closedDates: [String]?
    public var waitSeconds: Int?
    public var ask: DetailsQuestions?
    public var privacyText: String?
    public var mostShown: Int?
    public var commonCompanyIDs: [String]?
    public var companies: [Company]

    public init(
        buildingName: String, logoURL: URL? = nil, color: String? = nil, welcome: String? = nil,
        notice: String? = nil, timeZone: String, hours: [OpenHours], closedDates: [String]? = nil,
        waitSeconds: Int? = nil, ask: DetailsQuestions? = nil, privacyText: String? = nil,
        mostShown: Int? = nil, commonCompanyIDs: [String]? = nil, companies: [Company]
    ) {
        self.buildingName = buildingName
        self.logoURL = logoURL
        self.color = color
        self.welcome = welcome
        self.notice = notice
        self.timeZone = timeZone
        self.hours = hours
        self.closedDates = closedDates
        self.waitSeconds = waitSeconds
        self.ask = ask
        self.privacyText = privacyText
        self.mostShown = mostShown
        self.commonCompanyIDs = commonCompanyIDs
        self.companies = companies
    }

    enum CodingKeys: String, CodingKey {
        case buildingName = "building_name", logoURL = "logo_url", color, welcome, notice
        case timeZone = "time_zone", hours, closedDates = "closed_dates", waitSeconds = "wait_seconds"
        case ask, privacyText = "privacy_text"
        case mostShown = "most_shown", commonCompanyIDs = "common_company_ids", companies
    }

    /// The values `most_shown` may take in the guide.
    public static let allowedMostShown = [4, 6, 8, 12]
    public static let defaultMostShown = 12
    /// The most common companies the guide allows.
    public static let maxCommonCompanies = 8

    /// The most company cards the first screen shows. An unknown or missing value means 12.
    public var shownLimit: Int {
        guard let mostShown, Self.allowedMostShown.contains(mostShown) else { return Self.defaultMostShown }
        return mostShown
    }

    /// The most visited companies, in the order the owner set them.
    /// Unknown and repeated ids are ignored, and at most 8 are used.
    public var commonCompanies: [Company] {
        Self.resolveCommonCompanies(in: companies, ids: commonCompanyIDs)
    }

    /// Resolves `common_company_ids` against a company list. Unknown and repeated ids are ignored.
    public static func resolveCommonCompanies(in companies: [Company], ids: [String]?) -> [Company] {
        guard let ids else { return [] }
        var byID: [String: Company] = [:]
        for company in companies where byID[company.id] == nil {
            byID[company.id] = company
        }
        var seen = Set<String>()
        var result: [Company] = []
        for id in ids {
            guard result.count < maxCommonCompanies else { break }
            guard let company = byID[id], seen.insert(id).inserted else { continue }
            result.append(company)
        }
        return result
    }
}

public struct Company: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var name: String
    /// For example "Suite 4".
    public var whereToFind: String?
    /// The bell's own device id, never its network address.
    public var bellID: String?
    /// The company's business number, never a person's. Shown when nobody answers.
    public var phone: String?

    public init(id: String, name: String, whereToFind: String? = nil, bellID: String? = nil, phone: String? = nil) {
        self.id = id
        self.name = name
        self.whereToFind = whereToFind
        self.bellID = bellID
        self.phone = phone
    }

    enum CodingKeys: String, CodingKey { case id, name, whereToFind = "where", bellID = "bell_id", phone }
}

public enum Weekday: String, Codable, CaseIterable, Sendable { case mon, tue, wed, thu, fri, sat, sun }

/// Times are "HH:mm" in the door's own time zone. `to` may be "24:00".
public struct OpenHours: Codable, Equatable, Sendable {
    public var day: Weekday
    public var from: String
    public var to: String
    public init(day: Weekday, from: String, to: String) { self.day = day; self.from = from; self.to = to }
}

public enum Ask: String, Codable, Sendable { case off, optional, required }

/// What "leave your details" asks for. The name is always asked.
public struct DetailsQuestions: Codable, Equatable, Sendable {
    public var enabled: Bool?
    public var phone: Ask?
    public var email: Ask?
    public var message: Ask?
    public init(enabled: Bool? = nil, phone: Ask? = nil, email: Ask? = nil, message: Ask? = nil) {
        self.enabled = enabled; self.phone = phone; self.email = email; self.message = message
    }
}
