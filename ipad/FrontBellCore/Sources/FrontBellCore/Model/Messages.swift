import Foundation

/// What happened to the bell in the office. "rang" means the switch replied with success, not that anyone heard it.
public enum BellOutcome: String, Codable, Sendable { case rang, failed, none }

public enum RingAnswer: String, Codable, Sendable { case waiting, coming, cannotCome = "cannot_come" }

public struct RingMessage: Codable, Equatable, Sendable {
    public var companyID: String
    public var rangAt: Date
    public var bell: BellOutcome
    public var again: Bool
    public init(companyID: String, rangAt: Date, bell: BellOutcome, again: Bool = false) {
        self.companyID = companyID; self.rangAt = rangAt; self.bell = bell; self.again = again
    }
    enum CodingKeys: String, CodingKey { case companyID = "company_id", rangAt = "rang_at", bell, again }
}

public struct VisitorDetails: Codable, Equatable, Sendable {
    public var companyID: String
    public var ringID: UUID?
    public var leftAt: Date
    public var name: String
    public var phone: String?
    public var email: String?
    public var message: String?
    public init(companyID: String, ringID: UUID? = nil, leftAt: Date, name: String, phone: String? = nil, email: String? = nil, message: String? = nil) {
        self.companyID = companyID; self.ringID = ringID; self.leftAt = leftAt
        self.name = name; self.phone = phone; self.email = email; self.message = message
    }
    enum CodingKeys: String, CodingKey {
        case companyID = "company_id", ringID = "ring_id", leftAt = "left_at", name, phone, email, message
    }
}
