import Foundation

/// Company search for the first screen and Find a company. Names only, any part of a name,
/// ignoring capitals, accents and spaces at the ends.
public enum CompanySearch {
    public static func normalized(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .lowercased()
    }

    public static func matches(_ company: Company, query: String) -> Bool {
        let wanted = normalized(query)
        if wanted.isEmpty { return true }
        return normalized(company.name).contains(wanted)
    }

    public static func filter(_ companies: [Company], query: String) -> [Company] {
        let wanted = normalized(query)
        if wanted.isEmpty { return companies }
        return companies.filter { normalized($0.name).contains(wanted) }
    }
}
