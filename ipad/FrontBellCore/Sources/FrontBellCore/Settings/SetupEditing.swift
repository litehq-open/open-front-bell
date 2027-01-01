import Foundation

public enum SetupProblem: Equatable, Sendable {
    case emptyCompanyID
    case companyIDTooLong
    case duplicateCompanyID(String)
    case companyNotFound(id: String)
    case emptyCompanyName
    case companyNameTooLong
    case duplicateCompanyName(existingID: String, existingName: String)
    case tooManyCompanies
    case whereTooLong
    case phoneTooLong
    case bellIDTooLong
    case bellUsedBy(companyID: String, companyName: String)
    case invalidTime(from: String, to: String)
    case endNotAfterStart(from: String, to: String)
    case hoursOverlap(day: Weekday, from: String, to: String)
    case hourNotFound(index: Int)
    case invalidClosedDate(String)
    case duplicateClosedDate(String)
    case tooManyClosedDates
    case closedDateNotFound(String)
    case invalidRingLength
}

public enum SetupEditResult: Equatable, Sendable {
    case done(OwnSetup)
    case refused(SetupProblem)
}

/// Pure editing rules for an on-its-own setup.
public enum SetupEditing {
    public static let maxCompanies = 300
    public static let maxCompanyNameLength = 80
    public static let maxCompanyIDLength = 80
    public static let maxWhereLength = 80
    public static let maxBellIDLength = 80
    public static let maxClosedDates = 100

    public static func setRingSeconds(_ seconds: Int, in setup: OwnSetup) -> SetupEditResult {
        guard [3, 5, 10].contains(seconds) else { return .refused(.invalidRingLength) }
        var updated = setup
        updated.ringSeconds = seconds
        return .done(updated)
    }

    public static func addCompany(_ company: Company, to setup: OwnSetup) -> SetupEditResult {
        addCompany(
            id: company.id, name: company.name,
            whereToFind: company.whereToFind, bellID: company.bellID, to: setup
        )
    }

    public static func addCompany(
        id: String,
        name: String,
        whereToFind: String? = nil,
        bellID: String? = nil,
        to setup: OwnSetup
    ) -> SetupEditResult {
        let companyID = trimmed(id)
        guard !companyID.isEmpty else { return .refused(.emptyCompanyID) }
        guard companyID.count <= maxCompanyIDLength else { return .refused(.companyIDTooLong) }
        if setup.companies.contains(where: { $0.id == companyID }) {
            return .refused(.duplicateCompanyID(companyID))
        }

        let companyName = trimmed(name)
        guard !companyName.isEmpty else { return .refused(.emptyCompanyName) }
        guard companyName.count <= maxCompanyNameLength else { return .refused(.companyNameTooLong) }
        if let duplicate = duplicateCompanyName(companyName, ignoringID: nil, in: setup) {
            return .refused(.duplicateCompanyName(existingID: duplicate.id, existingName: duplicate.name))
        }
        guard setup.companies.count < maxCompanies else { return .refused(.tooManyCompanies) }

        let whereText = trimmedOptional(whereToFind)
        if let whereText, whereText.count > maxWhereLength { return .refused(.whereTooLong) }

        let bell = trimmedOptional(bellID)
        if let bell, bell.count > maxBellIDLength { return .refused(.bellIDTooLong) }
        if let bell, let owner = bellOwner(bell, ignoringID: nil, in: setup) {
            return .refused(.bellUsedBy(companyID: owner.id, companyName: owner.name))
        }

        var updated = setup
        updated.companies.append(Company(id: companyID, name: companyName, whereToFind: whereText, bellID: bell))
        return .done(updated)
    }

    public static func renameCompany(id: String, to newName: String, in setup: OwnSetup) -> SetupEditResult {
        guard let company = setup.companies.first(where: { $0.id == id }) else {
            return .refused(.companyNotFound(id: id))
        }
        return editCompany(id: id, name: newName, whereToFind: company.whereToFind, in: setup)
    }

    public static func editCompany(id: String, name newName: String, whereToFind: String?, in setup: OwnSetup) -> SetupEditResult {
        guard let index = setup.companies.firstIndex(where: { $0.id == id }) else {
            return .refused(.companyNotFound(id: id))
        }
        let name = trimmed(newName)
        guard !name.isEmpty else { return .refused(.emptyCompanyName) }
        guard name.count <= maxCompanyNameLength else { return .refused(.companyNameTooLong) }
        if let duplicate = duplicateCompanyName(name, ignoringID: id, in: setup) {
            return .refused(.duplicateCompanyName(existingID: duplicate.id, existingName: duplicate.name))
        }
        let whereText = trimmedOptional(whereToFind)
        if let whereText, whereText.count > maxWhereLength { return .refused(.whereTooLong) }
        var updated = setup
        updated.companies[index].name = name
        updated.companies[index].whereToFind = whereText
        return .done(updated)
    }

    public static func setWhereToFind(_ value: String?, for id: String, in setup: OwnSetup) -> SetupEditResult {
        guard let index = setup.companies.firstIndex(where: { $0.id == id }) else {
            return .refused(.companyNotFound(id: id))
        }
        let text = trimmedOptional(value)
        if let text, text.count > maxWhereLength { return .refused(.whereTooLong) }
        var updated = setup
        updated.companies[index].whereToFind = text
        return .done(updated)
    }

    public static func removeCompany(id: String, from setup: OwnSetup) -> SetupEditResult {
        guard let index = setup.companies.firstIndex(where: { $0.id == id }) else {
            return .refused(.companyNotFound(id: id))
        }
        var updated = setup
        updated.companies.remove(at: index)
        updated.mostVisitedIDs.removeAll { $0 == id }
        return .done(updated)
    }

    public static func assignBell(_ bellID: String?, to id: String, in setup: OwnSetup) -> SetupEditResult {
        guard let index = setup.companies.firstIndex(where: { $0.id == id }) else {
            return .refused(.companyNotFound(id: id))
        }
        let bell = trimmedOptional(bellID)
        if let bell, bell.count > maxBellIDLength { return .refused(.bellIDTooLong) }
        if let bell, let owner = bellOwner(bell, ignoringID: id, in: setup) {
            return .refused(.bellUsedBy(companyID: owner.id, companyName: owner.name))
        }
        var updated = setup
        updated.companies[index].bellID = bell
        return .done(updated)
    }

    public static func addHours(
        day: Weekday,
        from: String,
        to: String,
        to setup: OwnSetup
    ) -> SetupEditResult {
        guard let start = minutes(from, allow24: false),
              let end = minutes(to, allow24: true) else {
            return .refused(.invalidTime(from: from, to: to))
        }
        guard end > start else { return .refused(.endNotAfterStart(from: from, to: to)) }
        guard passesHoursRules(day: day, from: from, to: to) else {
            return .refused(.invalidTime(from: from, to: to))
        }
        for existing in setup.hours where existing.day == day {
            guard let existingStart = minutes(existing.from, allow24: false),
                  let existingEnd = minutes(existing.to, allow24: true) else { continue }
            if start < existingEnd && existingStart < end {
                return .refused(.hoursOverlap(day: day, from: existing.from, to: existing.to))
            }
        }
        var updated = setup
        updated.hours.append(OpenHours(day: day, from: from, to: to))
        return .done(updated)
    }

    public static func removeHours(at index: Int, from setup: OwnSetup) -> SetupEditResult {
        guard setup.hours.indices.contains(index) else {
            return .refused(.hourNotFound(index: index))
        }
        var updated = setup
        updated.hours.remove(at: index)
        return .done(updated)
    }

    public static func addClosedDate(_ date: String, to setup: OwnSetup) -> SetupEditResult {
        if setup.closedDates.contains(date) {
            return .refused(.duplicateClosedDate(date))
        }
        guard setup.closedDates.count < maxClosedDates else {
            return .refused(.tooManyClosedDates)
        }
        guard passesClosedDateRules(date) else {
            return .refused(.invalidClosedDate(date))
        }
        var updated = setup
        updated.closedDates.append(date)
        return .done(updated)
    }

    public static func removeClosedDate(_ date: String, from setup: OwnSetup) -> SetupEditResult {
        guard let index = setup.closedDates.firstIndex(of: date) else {
            return .refused(.closedDateNotFound(date))
        }
        var updated = setup
        updated.closedDates.remove(at: index)
        return .done(updated)
    }

    private static func duplicateCompanyName(
        _ name: String,
        ignoringID: String?,
        in setup: OwnSetup
    ) -> Company? {
        let wanted = normalizedName(name)
        return setup.companies.first { company in
            company.id != ignoringID && normalizedName(company.name) == wanted
        }
    }

    private static func bellOwner(_ bellID: String, ignoringID: String?, in setup: OwnSetup) -> Company? {
        setup.companies.first { company in
            company.id != ignoringID && trimmedOptional(company.bellID) == bellID
        }
    }

    private static func normalizedName(_ name: String) -> String {
        CompanySearch.normalized(name)
    }

    private static func trimmed(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func trimmedOptional(_ text: String?) -> String? {
        guard let text else { return nil }
        let value = trimmed(text)
        return value.isEmpty ? nil : value
    }

    private static func minutes(_ text: String, allow24: Bool) -> Int? {
        let parts = text.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2,
              parts[0].count == 2, parts[1].count == 2,
              parts[0].allSatisfy({ $0.isASCII && $0.isNumber }),
              parts[1].allSatisfy({ $0.isASCII && $0.isNumber }),
              let hour = Int(parts[0]), let minute = Int(parts[1]),
              minute < 60 else { return nil }
        if hour == 24 {
            guard allow24, minute == 0 else { return nil }
            return 24 * 60
        }
        guard (0..<24).contains(hour) else { return nil }
        return hour * 60 + minute
    }

    private static func passesHoursRules(day: Weekday, from: String, to: String) -> Bool {
        let candidate = DoorSettings(
            buildingName: "Harbour House", timeZone: "UTC",
            hours: [OpenHours(day: day, from: from, to: to)], companies: []
        )
        return SettingsRules.isValid(candidate)
    }

    private static func passesClosedDateRules(_ date: String) -> Bool {
        let candidate = DoorSettings(
            buildingName: "Harbour House", timeZone: "UTC", hours: [],
            closedDates: [date], companies: []
        )
        return SettingsRules.isValid(candidate)
    }
}
