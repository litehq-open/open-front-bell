import Foundation

public enum SetupStep: Int, CaseIterable, Equatable, Sendable {
    case nameAndLook = 0
    case companiesAndBells = 1
    case hoursAndPIN = 2
}

/// Which of the three set-up steps comes next for an iPad on its own, and
/// whether set-up is finished.
public struct SetupProgress: Equatable, Sendable {
    public let hasName: Bool
    public let hasCompany: Bool
    public let hasHours: Bool
    public let hasPIN: Bool
    public let nextStep: SetupStep?
    /// Companies without a bell are allowed, and listed so staff see them.
    public let companiesWithoutBell: [Company]
    public let missingBellMessage: String?

    public init(setup: OwnSetup?, hasPIN: Bool) {
        let name = setup?.buildingName.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let companies = setup?.companies ?? []
        let hasName = (1...80).contains(name.count)
        let hasCompany = !companies.isEmpty
        let hasHours = !(setup?.hours.isEmpty ?? true)

        self.hasName = hasName
        self.hasCompany = hasCompany
        self.hasHours = hasHours
        self.hasPIN = hasPIN
        self.companiesWithoutBell = companies.filter { company in
            let bell = company.bellID?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return bell.isEmpty
        }
        if companies.isEmpty || self.companiesWithoutBell.isEmpty {
            self.missingBellMessage = nil
        } else if self.companiesWithoutBell.count == companies.count {
            self.missingBellMessage = "No company has a bell yet."
        } else if self.companiesWithoutBell.count == 1 {
            self.missingBellMessage = "1 company has no bell yet."
        } else {
            self.missingBellMessage = "\(self.companiesWithoutBell.count) companies have no bell yet."
        }

        if !hasName {
            self.nextStep = .nameAndLook
        } else if !hasCompany {
            self.nextStep = .companiesAndBells
        } else if !hasHours || !hasPIN {
            self.nextStep = .hoursAndPIN
        } else {
            self.nextStep = nil
        }
    }

    public var isFinished: Bool {
        hasName && hasCompany && hasHours && hasPIN
    }
}
