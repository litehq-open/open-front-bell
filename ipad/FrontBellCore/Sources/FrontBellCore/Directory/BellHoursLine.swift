import Foundation

/// The bell hours line in docs/design.md, in the door's own time zone.
///
/// If every open day has the same single span and the days are in a row:
/// "Bells ring 8:00am to 5:00pm, Monday to Friday".
/// Otherwise today only: "Bells ring today 8:00am to 12:00pm and 1:00pm to 5:00pm".
public enum BellHoursLine {
    private struct Span: Equatable {
        let from: Int
        let to: Int
    }

    public static func text(settings: DoorSettings, at date: Date) -> String? {
        var spansByDay: [Weekday: [Span]] = [:]
        for hours in settings.hours {
            guard let from = minutes(hours.from, endOfDay: false),
                  let to = minutes(hours.to, endOfDay: true),
                  to > from else { continue }
            spansByDay[hours.day, default: []].append(Span(from: from, to: to))
        }
        let openDays = Weekday.allCases.filter { !(spansByDay[$0] ?? []).isEmpty }
        guard !openDays.isEmpty else { return nil }

        let singleSpans = openDays.compactMap { day -> Span? in
            guard let spans = spansByDay[day], spans.count == 1 else { return nil }
            return spans[0]
        }
        if singleSpans.count == openDays.count,
           let span = singleSpans.first,
           singleSpans.allSatisfy({ $0 == span }),
           let range = consecutiveRange(openDays) {
            let days = range.count == 1 ? range.start.name : "\(range.start.name) to \(range.end.name)"
            return "Bells ring \(timeText(span.from)) to \(timeText(span.to)), \(days)"
        }

        let today = weekday(for: date, timeZone: settings.timeZone)
        guard let spans = spansByDay[today], !spans.isEmpty else { return nil }
        let parts = spans.sorted { $0.from < $1.from }.map { "\(timeText($0.from)) to \(timeText($0.to))" }
        let joined: String
        switch parts.count {
        case 1:
            joined = parts[0]
        case 2:
            joined = "\(parts[0]) and \(parts[1])"
        default:
            joined = parts.dropLast().joined(separator: ", ") + " and " + parts[parts.count - 1]
        }
        return "Bells ring today \(joined)"
    }

    private static func minutes(_ text: String, endOfDay: Bool) -> Int? {
        if endOfDay, text == "24:00" { return 24 * 60 }
        let parts = text.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2,
              parts[0].count == 2, parts[1].count == 2,
              parts[0].allSatisfy({ $0.isASCII && $0.isNumber }),
              parts[1].allSatisfy({ $0.isASCII && $0.isNumber }),
              let hour = Int(parts[0]), let minute = Int(parts[1]),
              (0...23).contains(hour), (0...59).contains(minute) else { return nil }
        return hour * 60 + minute
    }

    private static func timeText(_ totalMinutes: Int) -> String {
        let minutes = ((totalMinutes % (24 * 60)) + 24 * 60) % (24 * 60)
        let hour24 = minutes / 60
        let minute = minutes % 60
        let suffix = hour24 < 12 ? "am" : "pm"
        var hour = hour24 % 12
        if hour == 0 { hour = 12 }
        return String(format: "%d:%02d%@", hour, minute, suffix)
    }

    private static func consecutiveRange(_ days: [Weekday]) -> (start: Weekday, end: Weekday, count: Int)? {
        let all = Weekday.allCases
        let open = Set(days)
        guard !days.isEmpty, open.count == days.count else { return nil }
        if open.count == all.count { return (all[0], all[all.count - 1], all.count) }
        guard let startIndex = all.indices.first(where: {
            open.contains(all[$0]) && !open.contains(all[($0 + all.count - 1) % all.count])
        }) else { return nil }
        var count = 0
        while count < all.count, open.contains(all[(startIndex + count) % all.count]) {
            count += 1
        }
        guard count == open.count else { return nil }
        let endIndex = (startIndex + count - 1) % all.count
        return (all[startIndex], all[endIndex], count)
    }

    private static func weekday(for date: Date, timeZone identifier: String) -> Weekday {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: identifier) ?? TimeZone(secondsFromGMT: 0) ?? .current
        let index = calendar.component(.weekday, from: date)
        let order: [Weekday] = [.sun, .mon, .tue, .wed, .thu, .fri, .sat]
        return order[(index - 1 + 7) % 7]
    }
}

private extension Weekday {
    var name: String {
        switch self {
        case .mon: return "Monday"
        case .tue: return "Tuesday"
        case .wed: return "Wednesday"
        case .thu: return "Thursday"
        case .fri: return "Friday"
        case .sat: return "Saturday"
        case .sun: return "Sunday"
        }
    }
}
