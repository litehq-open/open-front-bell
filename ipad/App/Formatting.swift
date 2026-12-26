import Foundation
import FrontBellCore

/// Small text helpers shared by the screens.
enum Formatting {
    /// Companies in name order, whatever order the settings give.
    static func sortedCompanies(_ companies: [Company]) -> [Company] {
        DirectoryLayout.sortedByName(companies)
    }

    /// True when the company's name contains the query, ignoring capitals, accents and spaces
    /// at the ends. Names only, never where-to-find. An empty query matches all.
    static func matches(_ company: Company, query: String) -> Bool {
        CompanySearch.matches(company, query: query)
    }

    /// What VoiceOver reads for a company card: "Ring Marlow Law, Level 1, Suite 2".
    /// Closed cards do not ring, so they leave "Ring" out.
    static func cardLabel(_ company: Company, ringing: Bool = true) -> String {
        let name = ringing ? "Ring \(company.name)" : company.name
        if let whereToFind = company.whereToFind, !whereToFind.isEmpty {
            return "\(name), \(whereToFind)"
        }
        return name
    }

    /// The door's time zone, or UTC when the setting is missing or wrong.
    static func timeZone(_ identifier: String) -> TimeZone {
        TimeZone(identifier: identifier) ?? TimeZone(identifier: "UTC") ?? .current
    }

    /// "9:41am", "8:00am", "7:00pm" in the given time zone.
    static func timeString(_ date: Date, timeZone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        let hour24 = parts.hour ?? 0
        let minute = parts.minute ?? 0
        let suffix = hour24 < 12 ? "am" : "pm"
        var hour = hour24 % 12
        if hour == 0 { hour = 12 }
        return String(format: "%d:%02d%@", hour, minute, suffix)
    }

    /// The full English weekday name in the given time zone.
    static func weekdayName(_ date: Date, timeZone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let weekday = calendar.component(.weekday, from: date)
        let names = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
        return names[(weekday - 1 + 7) % 7]
    }

    /// "Open again Monday at 8:00am." in the door's time zone.
    static func nextOpenText(nextOpen: Date?, timeZone: TimeZone) -> String {
        guard let nextOpen else { return "Please come back later." }
        return "Open again \(weekdayName(nextOpen, timeZone: timeZone)) at \(timeString(nextOpen, timeZone: timeZone))."
    }
}
