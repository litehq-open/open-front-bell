import Foundation

public struct DoorHours: Sendable {
    public let mayRing: Bool
    public let nextOpen: Date?

    public init(settings: DoorSettings, at date: Date) {
        guard let zone = TimeZone(identifier: settings.timeZone) else {
            self.mayRing = false
            self.nextOpen = nil
            return
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let closed = Set(settings.closedDates ?? [])

        struct Entry {
            let from: Int
            let to: Int
        }

        func dayKey(_ day: Date) -> String? {
            let c = calendar.dateComponents([.year, .month, .day], from: day)
            guard let y = c.year, let m = c.month, let d = c.day else { return nil }
            return String(format: "%04d-%02d-%02d", y, m, d)
        }
        func weekday(_ day: Date) -> Weekday? {
            guard let w = calendar.dateComponents([.weekday], from: day).weekday,
                  (1...7).contains(w) else { return nil }
            return Weekday.allCases[(w + 5) % 7]
        }
        func secondsOfDay(_ instant: Date) -> Int? {
            let c = calendar.dateComponents([.hour, .minute, .second], from: instant)
            guard let h = c.hour, let m = c.minute, let s = c.second else { return nil }
            return h * 3600 + m * 60 + s
        }
        func entries(for day: Date) -> [Entry] {
            guard let key = dayKey(day), !closed.contains(key), let dayOfWeek = weekday(day) else { return [] }
            return settings.hours.filter { $0.day == dayOfWeek }.compactMap { hours in
                guard let from = DoorHours.parseTime(hours.from, allow24: false),
                      let to = DoorHours.parseTime(hours.to, allow24: true),
                      from < to else { return nil }
                return Entry(from: from, to: to)
            }
        }
        func isOpen(_ entry: Entry, at instant: Date) -> Bool {
            guard let seconds = secondsOfDay(instant) else { return false }
            return seconds >= entry.from * 60 && seconds < entry.to * 60
        }

        let today = calendar.startOfDay(for: date)
        let todayEntries = entries(for: today)
        let open = todayEntries.contains { entry in
            guard let seconds = secondsOfDay(date) else { return false }
            return seconds >= entry.from * 60 && seconds < entry.to * 60
        }
        self.mayRing = open
        if open {
            self.nextOpen = nil
            return
        }

        var next: Date?
        var day = today
        for offset in 0...14 {
            if offset > 0 {
                guard let following = calendar.date(byAdding: .day, value: 1, to: day) else { break }
                day = following
            }
            let dayEntries = offset == 0 ? todayEntries : entries(for: day)
            guard !dayEntries.isEmpty else { continue }
            var earliest: Date?
            for entry in dayEntries {
                for policy in [Calendar.RepeatedTimePolicy.first, .last] {
                    guard let candidate = calendar.date(
                        bySettingHour: entry.from / 60, minute: entry.from % 60, second: 0, of: day,
                        matchingPolicy: .nextTime, repeatedTimePolicy: policy, direction: .forward
                    ) else { continue }
                    guard candidate > date, isOpen(entry, at: candidate) else { continue }
                    if earliest == nil || candidate < earliest! { earliest = candidate }
                }
            }
            if let earliest {
                next = earliest
                break
            }
        }
        self.nextOpen = next
    }

    private static func parseTime(_ text: String, allow24: Bool) -> Int? {
        let parts = text.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, isTwoDigits(parts[0]), isTwoDigits(parts[1]),
              let hh = Int(parts[0]), let mm = Int(parts[1]), mm < 60 else { return nil }
        if hh == 24 {
            guard allow24, mm == 0 else { return nil }
            return 1440
        }
        guard (0..<24).contains(hh) else { return nil }
        return hh * 60 + mm
    }

    private static func isTwoDigits(_ text: Substring) -> Bool {
        text.count == 2 && text.allSatisfy { $0.isASCII && $0.isNumber }
    }
}
