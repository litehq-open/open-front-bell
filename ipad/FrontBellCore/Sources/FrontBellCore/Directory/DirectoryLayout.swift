import Foundation

/// What the first screen shows for a list of companies, from docs/design.md
/// "Any number of companies". Pure: the screen passes the settings and whether it is wider than high.
public struct DirectoryLayout: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        /// Up to `most_shown` companies, all as cards with no search.
        case allCards
        /// More than `most_shown` companies and the owner chose some: search, the most visited, and a "See all" button.
        case mostVisited
        /// More than `most_shown` companies and none chosen: search and the full list, one per row.
        case fullList
    }

    public let kind: Kind
    public let columns: Int
    /// The company name size in points, before the iPad's text size scales it.
    public let nameSize: CGFloat
    public let companies: [Company]
    /// Every company in the settings, not only the ones on the first screen.
    public let total: Int

    public var showsSearch: Bool { kind != .allCards }
    public var showsSeeAll: Bool { kind == .mostVisited }

    public init(
        companies: [Company],
        mostShown: Int?,
        commonCompanyIDs: [String]?,
        wide: Bool,
        accessibility: Bool = false
    ) {
        let sorted = Self.sortedByName(companies)
        let limit: Int
        if let mostShown, DoorSettings.allowedMostShown.contains(mostShown) {
            limit = mostShown
        } else {
            limit = DoorSettings.defaultMostShown
        }
        total = companies.count

        if companies.count > limit {
            let common = DoorSettings.resolveCommonCompanies(in: companies, ids: commonCompanyIDs)
            if !common.isEmpty {
                kind = .mostVisited
                columns = accessibility ? 1 : 2
                nameSize = 23
                self.companies = Array(common.prefix(min(DoorSettings.maxCommonCompanies, limit)))
            } else {
                kind = .fullList
                columns = 1
                nameSize = 26
                self.companies = sorted
            }
        } else {
            kind = .allCards
            self.companies = sorted
            let normalColumns: Int
            switch companies.count {
            case 0...2:
                normalColumns = 1
                nameSize = 40
            case 3:
                normalColumns = 1
                nameSize = 34
            case 4:
                normalColumns = wide ? 2 : 1
                nameSize = 34
            case 5...8:
                normalColumns = 2
                nameSize = 28
            default:
                normalColumns = wide ? 3 : 2
                nameSize = 23
            }
            columns = accessibility ? 1 : normalColumns
        }
    }

    public init(settings: DoorSettings, wide: Bool, accessibility: Bool = false) {
        self.init(
            companies: settings.companies,
            mostShown: settings.mostShown,
            commonCompanyIDs: settings.commonCompanyIDs,
            wide: wide,
            accessibility: accessibility
        )
    }

    /// Companies in name order, whatever order the settings give. Ties fall back to the id.
    public static func sortedByName(_ companies: [Company]) -> [Company] {
        let locale = Locale(identifier: "en_US_POSIX")
        func key(_ company: Company) -> String {
            company.name.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: locale).lowercased()
        }
        let keyed = companies.map { ($0, key($0)) }
        return keyed.sorted { left, right in
            let order = left.1.compare(right.1, options: [.numeric], range: nil, locale: locale)
            if order != .orderedSame { return order == .orderedAscending }
            return left.0.id < right.0.id
        }.map(\.0)
    }
}
