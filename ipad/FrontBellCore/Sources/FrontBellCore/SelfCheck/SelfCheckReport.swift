import Foundation

/// Everything `self-check.json` holds. Only facts about the app itself: never a
/// PIN, a key, an email, a password, a name or anything a visitor typed.
public struct SelfCheckReport: Codable, Equatable, Sendable {
    /// Where the setup that names the bell comes from.
    public enum BellSource: String, Codable, Sendable { case own, connected }

    public struct Bell: Codable, Equatable, Sendable {
        public let id: String
        public let source: BellSource
        public let answered: Bool
        /// How long the bell took to answer, or how long the app tried.
        public let milliseconds: Int

        public init(id: String, source: BellSource, answered: Bool, milliseconds: Int) {
            self.id = id
            self.source = source
            self.answered = answered
            self.milliseconds = milliseconds
        }
    }

    public let time: Date
    public let version: String
    public let build: String
    public let companies: Int
    public let companiesWithoutBell: Int
    public let pinSet: Bool
    public let bellAccountSaved: Bool
    public let waitingDetails: Bool
    /// The last time a connected system answered, or nil for none.
    public let lastContact: Date?
    public let bells: [Bell]

    public init(
        time: Date, version: AppVersion, companies: Int, companiesWithoutBell: Int,
        pinSet: Bool, bellAccountSaved: Bool, waitingDetails: Bool, lastContact: Date?, bells: [Bell]
    ) {
        self.time = time
        self.version = version.version
        self.build = version.build
        self.companies = companies
        self.companiesWithoutBell = companiesWithoutBell
        self.pinSet = pinSet
        self.bellAccountSaved = bellAccountSaved
        self.waitingDetails = waitingDetails
        self.lastContact = lastContact
        self.bells = bells
    }

    private enum CodingKeys: String, CodingKey {
        case time, version, build, companies, companiesWithoutBell, pinSet
        case bellAccountSaved, waitingDetails, lastContact, bells
    }

    /// Writes every key every time, so "no contact" is a clear `null`.
    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(time, forKey: .time)
        try values.encode(version, forKey: .version)
        try values.encode(build, forKey: .build)
        try values.encode(companies, forKey: .companies)
        try values.encode(companiesWithoutBell, forKey: .companiesWithoutBell)
        try values.encode(pinSet, forKey: .pinSet)
        try values.encode(bellAccountSaved, forKey: .bellAccountSaved)
        try values.encode(waitingDetails, forKey: .waitingDetails)
        try values.encode(lastContact, forKey: .lastContact)
        try values.encode(bells, forKey: .bells)
    }
}
