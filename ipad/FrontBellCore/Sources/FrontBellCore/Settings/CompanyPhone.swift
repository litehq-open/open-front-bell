import Foundation

public extension Company {
    /// The longest business number the guide allows.
    static let maxPhoneLength = 40

    /// The business number to show a visitor, or nil when there is none.
    var phoneToShow: String? {
        guard let text = phone?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        return text
    }
}

/// The optional business number in an on-its-own setup.
public extension SetupEditing {
    static func setPhone(_ value: String?, for id: String, in setup: OwnSetup) -> SetupEditResult {
        guard let index = setup.companies.firstIndex(where: { $0.id == id }) else {
            return .refused(.companyNotFound(id: id))
        }
        var updated = setup
        updated.companies[index].phone = value
        let phone = updated.companies[index].phoneToShow
        if let phone, phone.count > Company.maxPhoneLength { return .refused(.phoneTooLong) }
        updated.companies[index].phone = phone
        return .done(updated)
    }

    /// Adds a company together with its business number, or refuses both.
    static func addCompany(
        id: String, name: String, whereToFind: String?, phone: String?, bellID: String? = nil, to setup: OwnSetup
    ) -> SetupEditResult {
        let added = addCompany(id: id, name: name, whereToFind: whereToFind, bellID: bellID, to: setup)
        guard case .done(let updated) = added, let company = updated.companies.last else { return added }
        return setPhone(phone, for: company.id, in: updated)
    }

    /// Changes a company's name, place and business number together, or refuses all three.
    static func editCompany(
        id: String, name: String, whereToFind: String?, phone: String?, in setup: OwnSetup
    ) -> SetupEditResult {
        let edited = editCompany(id: id, name: name, whereToFind: whereToFind, in: setup)
        guard case .done(let updated) = edited else { return edited }
        return setPhone(phone, for: id, in: updated)
    }
}
