import Foundation

public struct DoorHours: Sendable {
    public let mayRing: Bool
    public let nextOpen: Date?

    public init(settings: DoorSettings, at date: Date) {
        guard let zone = TimeZone(identifier: settings.timeZone) else { self.mayRing = false; self.nextOpen = nil; return }
        let cal = Calendar(identifier: .gregorian)
        var local = cal; local.timeZone = zone
        func intervals(_ day: Date) -> [(Date, Date)] {
            let c = local.dateComponents([.year, .month, .day, .weekday], from: day)
            let weekday = Weekday.allCases[(c.weekday! + 5) % 7]
            let key = String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
            guard !(settings.closedDates ?? []).contains(key) else { return [] }
            return settings.hours.filter { $0.day == weekday }.compactMap { h in
                func minute(_ s: String, end: Bool) -> Int? {
                    let p = s.split(separator: ":", omittingEmptySubsequences: false)
                    guard p.count == 2, let hh = Int(p[0]), let mm = Int(p[1]), mm < 60,
                          (hh < 24 || (end && hh == 24 && mm == 0)) else { return nil }
                    return hh * 60 + mm
                }
                guard let from = minute(h.from, end: false), let to = minute(h.to, end: true), from < to,
                      let start = local.date(bySettingHour: from / 60, minute: from % 60, second: 0, of: day),
                      let finish = to == 1440 ? local.date(byAdding: .day, value: 1, to: local.startOfDay(for: day)) : local.date(bySettingHour: to / 60, minute: to % 60, second: 0, of: day) else { return nil }
                return (start, finish)
            }
        }
        let today = local.startOfDay(for: date)
        let todayIntervals = intervals(today)
        self.mayRing = todayIntervals.contains { date >= $0.0 && date < $0.1 }
        if mayRing { self.nextOpen = nil; return }
        for offset in 0...14 {
            guard let day = local.date(byAdding: .day, value: offset, to: today) else { continue }
            if let open = intervals(day).map(\.0).filter({ $0 > date }).min() { self.nextOpen = open; return }
        }
        self.nextOpen = nil
    }
}
