import Foundation

/// The limits a `Settings` message must keep, from guide/openapi.yaml.
enum SettingsRules {
    static func isValid(_ settings: DoorSettings) -> Bool {
        guard (1...80).contains(settings.buildingName.count) else { return false }
        if let logo = settings.logoURL {
            guard logo.scheme?.lowercased() == "https", let host = logo.host, !host.isEmpty else { return false }
        }
        if let color = settings.color, !matches(color, "^#[0-9A-Fa-f]{6}$") { return false }
        if let welcome = settings.welcome, welcome.count > 80 { return false }
        if let notice = settings.notice, notice.count > 200 { return false }
        guard !settings.timeZone.isEmpty, TimeZone(identifier: settings.timeZone) != nil else { return false }
        for hours in settings.hours {
            guard matches(hours.from, "^([01][0-9]|2[0-3]):[0-5][0-9]$"),
                  matches(hours.to, "^(([01][0-9]|2[0-3]):[0-5][0-9]|24:00)$"),
                  hours.to > hours.from else { return false }
        }
        if let closed = settings.closedDates {
            guard closed.count <= 100, closed.allSatisfy(isDate) else { return false }
        }
        if let wait = settings.waitSeconds, !(10...120).contains(wait) { return false }
        if let privacy = settings.privacyText, privacy.count > 4000 { return false }
        if let mostShown = settings.mostShown, !DoorSettings.allowedMostShown.contains(mostShown) { return false }
        if let common = settings.commonCompanyIDs {
            guard common.count <= DoorSettings.maxCommonCompanies,
                  Set(common).count == common.count,
                  common.allSatisfy({ (1...80).contains($0.count) }) else { return false }
        }
        guard settings.companies.count <= 300 else { return false }
        for company in settings.companies {
            guard (1...80).contains(company.id.count), (1...80).contains(company.name.count) else { return false }
            if let whereToFind = company.whereToFind, whereToFind.count > 80 { return false }
            if let bellID = company.bellID, bellID.count > 80 { return false }
        }
        return true
    }

    private static func matches(_ text: String, _ pattern: String) -> Bool {
        text.range(of: pattern, options: .regularExpression) != nil
    }

    private static func isDate(_ text: String) -> Bool {
        guard matches(text, "^[0-9]{4}-[0-9]{2}-[0-9]{2}$") else { return false }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd"
        formatter.isLenient = false
        guard let date = formatter.date(from: text) else { return false }
        return formatter.string(from: date) == text
    }
}
