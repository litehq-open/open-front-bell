import Foundation
import Testing
@testable import FrontBellCore

private func instant(_ text: String) -> Date {
    ISO8601DateFormatter().date(from: text)!
}

private func door(
    zone: String,
    _ hours: [OpenHours],
    closedDates: [String]? = nil
) -> DoorSettings {
    DoorSettings(
        buildingName: "Harbour House",
        timeZone: zone,
        hours: hours,
        closedDates: closedDates,
        companies: []
    )
}

@Test func doorHoursUseSettingsZoneNotTheDeviceZone() {
    let hours = [OpenHours(day: .mon, from: "08:00", to: "17:00")]
    let moment = instant("2026-01-05T03:00:00Z") // Monday 16:00 in Auckland, 03:00 in UTC
    #expect(DoorHours(settings: door(zone: "Pacific/Auckland", hours), at: moment).mayRing)
    let utc = DoorHours(settings: door(zone: "UTC", hours), at: moment)
    #expect(!utc.mayRing)
    #expect(utc.nextOpen == instant("2026-01-05T08:00:00Z"))
}

@Test func doorHoursIncludeFromAndExcludeTo() {
    let settings = door(zone: "Pacific/Auckland", [OpenHours(day: .mon, from: "08:00", to: "17:00")])
    let opens = DoorHours(settings: settings, at: instant("2026-01-04T19:00:00Z")) // Monday 08:00
    #expect(opens.mayRing)
    #expect(opens.nextOpen == nil)

    let before = DoorHours(settings: settings, at: instant("2026-01-04T18:59:59Z")) // 07:59:59
    #expect(!before.mayRing)
    #expect(before.nextOpen == instant("2026-01-04T19:00:00Z"))

    let nearlyClosed = DoorHours(settings: settings, at: instant("2026-01-05T03:59:59Z")) // 16:59:59
    #expect(nearlyClosed.mayRing)

    let closes = DoorHours(settings: settings, at: instant("2026-01-05T04:00:00Z")) // 17:00
    #expect(!closes.mayRing)
    #expect(closes.nextOpen == instant("2026-01-11T19:00:00Z")) // next Monday 08:00
}

@Test func doorHoursAllow24Colon00AsEndOfDay() {
    let settings = door(zone: "Pacific/Auckland", [OpenHours(day: .mon, from: "08:00", to: "24:00")])
    #expect(DoorHours(settings: settings, at: instant("2026-01-04T19:00:00Z")).mayRing)
    #expect(DoorHours(settings: settings, at: instant("2026-01-05T10:59:59Z")).mayRing) // 23:59:59
    let midnight = DoorHours(settings: settings, at: instant("2026-01-05T11:00:00Z")) // Tuesday 00:00
    #expect(!midnight.mayRing)
    #expect(midnight.nextOpen == instant("2026-01-11T19:00:00Z"))
}

@Test func doorHoursClosedDatesWinOverHours() {
    let settings = door(
        zone: "Pacific/Auckland",
        [OpenHours(day: .mon, from: "08:00", to: "17:00")],
        closedDates: ["2026-01-05"]
    )
    let closed = DoorHours(settings: settings, at: instant("2026-01-04T20:00:00Z")) // Monday 09:00
    #expect(!closed.mayRing)
    #expect(closed.nextOpen == instant("2026-01-11T19:00:00Z"))
}

@Test func doorHoursTreatBadTimeZoneAsClosed() {
    for zone in ["Not/AZone", ""] {
        let hours = DoorHours(
            settings: door(zone: zone, [OpenHours(day: .mon, from: "08:00", to: "17:00")]),
            at: instant("2026-01-04T20:00:00Z")
        )
        #expect(!hours.mayRing)
        #expect(hours.nextOpen == nil)
    }
}

@Test func doorHoursTreatBadTimesAsClosedWithoutCrashing() {
    let badHours: [OpenHours] = [
        OpenHours(day: .mon, from: "25:00", to: "26:00"),
        OpenHours(day: .mon, from: "08:60", to: "17:00"),
        OpenHours(day: .mon, from: "8:00", to: "17:00"),
        OpenHours(day: .mon, from: "08:00", to: "24:01"),
        OpenHours(day: .mon, from: "24:00", to: "24:00"),
        OpenHours(day: .mon, from: "17:00", to: "08:00"),
        OpenHours(day: .mon, from: "08:00", to: "08:00"),
        OpenHours(day: .mon, from: "ab:cd", to: "17:00"),
    ]
    let onlyBad = DoorHours(
        settings: door(zone: "Pacific/Auckland", badHours),
        at: instant("2026-01-04T20:00:00Z") // Monday 09:00
    )
    #expect(!onlyBad.mayRing)
    #expect(onlyBad.nextOpen == nil)

    let mixed = DoorHours(
        settings: door(
            zone: "Pacific/Auckland",
            badHours + [OpenHours(day: .tue, from: "09:00", to: "10:00")]
        ),
        at: instant("2026-01-04T20:00:00Z")
    )
    #expect(!mixed.mayRing)
    #expect(mixed.nextOpen == instant("2026-01-05T20:00:00Z")) // Tuesday 09:00
}

@Test func doorHoursSearchStopsAfterFourteenDays() {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Pacific/Auckland")!
    let anchor = instant("2026-01-04T20:00:00Z") // Monday 09:00
    let closed = (0...14).compactMap { offset -> String? in
        guard let day = calendar.date(byAdding: .day, value: offset, to: anchor) else { return nil }
        let c = calendar.dateComponents([.year, .month, .day], from: day)
        guard let y = c.year, let m = c.month, let d = c.day else { return nil }
        return String(format: "%04d-%02d-%02d", y, m, d)
    }
    #expect(closed.count == 15)
    let settings = door(
        zone: "Pacific/Auckland",
        [OpenHours(day: .mon, from: "08:00", to: "17:00")],
        closedDates: closed
    )
    let hours = DoorHours(settings: settings, at: anchor)
    #expect(!hours.mayRing)
    #expect(hours.nextOpen == nil)

    let empty = DoorHours(settings: door(zone: "Pacific/Auckland", []), at: anchor)
    #expect(!empty.mayRing)
    #expect(empty.nextOpen == nil)
}

@Test func doorHoursAucklandSpringForward() {
    let zone = "Pacific/Auckland"
    let day = [OpenHours(day: .sun, from: "01:00", to: "04:00")]
    let settings = door(zone: zone, day)
    #expect(DoorHours(settings: settings, at: instant("2026-09-26T13:30:00Z")).mayRing) // 01:30 NZST
    #expect(DoorHours(settings: settings, at: instant("2026-09-26T14:00:00Z")).mayRing) // 03:00 NZDT
    #expect(DoorHours(settings: settings, at: instant("2026-09-26T14:30:00Z")).mayRing) // 03:30 NZDT
    let closed = DoorHours(settings: settings, at: instant("2026-09-26T15:00:00Z")) // 04:00 NZDT
    #expect(!closed.mayRing)
    #expect(closed.nextOpen == instant("2026-10-03T12:00:00Z")) // next Sunday 01:00 NZDT

    let gap = door(zone: zone, [OpenHours(day: .sun, from: "02:30", to: "03:30")])
    let beforeGap = DoorHours(settings: gap, at: instant("2026-09-26T13:59:59Z")) // 01:59:59 NZST
    #expect(!beforeGap.mayRing)
    #expect(beforeGap.nextOpen == instant("2026-09-26T14:00:00Z"))
    #expect(DoorHours(settings: gap, at: instant("2026-09-26T14:00:00Z")).mayRing) // 03:00 NZDT
    #expect(!DoorHours(settings: gap, at: instant("2026-09-26T14:30:00Z")).mayRing) // 03:30 NZDT

    let skipped = door(zone: zone, [OpenHours(day: .sun, from: "02:00", to: "02:30")])
    let none = DoorHours(settings: skipped, at: instant("2026-09-26T13:30:00Z"))
    #expect(!none.mayRing)
    #expect(none.nextOpen == instant("2026-10-03T13:00:00Z")) // next Sunday 02:00 NZDT

    let late = door(zone: zone, [OpenHours(day: .sun, from: "01:00", to: "24:00")])
    #expect(DoorHours(settings: late, at: instant("2026-09-27T10:30:00Z")).mayRing) // Sunday 23:30 NZDT
    let monday = DoorHours(settings: late, at: instant("2026-09-27T11:00:00Z")) // Monday 00:00 NZDT
    #expect(!monday.mayRing)
    #expect(monday.nextOpen == instant("2026-10-03T12:00:00Z"))
}

@Test func doorHoursAucklandFallBack() {
    let zone = "Pacific/Auckland"
    let day = [OpenHours(day: .sun, from: "01:00", to: "04:00")]
    let settings = door(zone: zone, day)
    #expect(DoorHours(settings: settings, at: instant("2026-04-04T12:30:00Z")).mayRing) // 01:30 NZDT
    #expect(DoorHours(settings: settings, at: instant("2026-04-04T13:30:00Z")).mayRing) // first 02:30 NZDT
    #expect(DoorHours(settings: settings, at: instant("2026-04-04T14:30:00Z")).mayRing) // second 02:30 NZST
    #expect(DoorHours(settings: settings, at: instant("2026-04-04T15:30:00Z")).mayRing) // 03:30 NZST
    let closed = DoorHours(settings: settings, at: instant("2026-04-04T16:00:00Z")) // 04:00 NZST
    #expect(!closed.mayRing)
    #expect(closed.nextOpen == instant("2026-04-11T13:00:00Z")) // next Sunday 01:00 NZST

    let repeated = door(zone: zone, [OpenHours(day: .sun, from: "02:00", to: "02:30")])
    #expect(DoorHours(settings: repeated, at: instant("2026-04-04T13:15:00Z")).mayRing) // first 02:15 NZDT
    let between = DoorHours(settings: repeated, at: instant("2026-04-04T13:45:00Z")) // first 02:45 NZDT
    #expect(!between.mayRing)
    #expect(between.nextOpen == instant("2026-04-04T14:00:00Z")) // second 02:00 NZST
    #expect(DoorHours(settings: repeated, at: instant("2026-04-04T14:15:00Z")).mayRing) // second 02:15 NZST
    let afterRepeat = DoorHours(settings: repeated, at: instant("2026-04-04T14:30:00Z")) // second 02:30
    #expect(!afterRepeat.mayRing)
    #expect(afterRepeat.nextOpen == instant("2026-04-11T14:00:00Z"))

    let late = door(zone: zone, [OpenHours(day: .sun, from: "01:00", to: "24:00")])
    #expect(DoorHours(settings: late, at: instant("2026-04-05T11:30:00Z")).mayRing) // Sunday 23:30 NZST
    let monday = DoorHours(settings: late, at: instant("2026-04-05T12:00:00Z")) // Monday 00:00 NZST
    #expect(!monday.mayRing)
    #expect(monday.nextOpen == instant("2026-04-11T13:00:00Z"))
}

@Test func doorHoursNewYorkSpringForward() {
    let zone = "America/New_York"
    let day = [OpenHours(day: .sun, from: "01:00", to: "04:00")]
    let settings = door(zone: zone, day)
    #expect(DoorHours(settings: settings, at: instant("2026-03-08T06:30:00Z")).mayRing) // 01:30 EST
    #expect(DoorHours(settings: settings, at: instant("2026-03-08T07:00:00Z")).mayRing) // 03:00 EDT
    #expect(DoorHours(settings: settings, at: instant("2026-03-08T07:30:00Z")).mayRing) // 03:30 EDT
    let closed = DoorHours(settings: settings, at: instant("2026-03-08T08:00:00Z")) // 04:00 EDT
    #expect(!closed.mayRing)
    #expect(closed.nextOpen == instant("2026-03-15T05:00:00Z")) // next Sunday 01:00 EDT

    let gap = door(zone: zone, [OpenHours(day: .sun, from: "02:30", to: "03:30")])
    let beforeGap = DoorHours(settings: gap, at: instant("2026-03-08T06:59:59Z")) // 01:59:59 EST
    #expect(!beforeGap.mayRing)
    #expect(beforeGap.nextOpen == instant("2026-03-08T07:00:00Z"))
    #expect(DoorHours(settings: gap, at: instant("2026-03-08T07:00:00Z")).mayRing) // 03:00 EDT
    #expect(!DoorHours(settings: gap, at: instant("2026-03-08T07:30:00Z")).mayRing) // 03:30 EDT

    let late = door(zone: zone, [OpenHours(day: .sun, from: "01:00", to: "24:00")])
    #expect(DoorHours(settings: late, at: instant("2026-03-09T03:30:00Z")).mayRing) // Sunday 23:30 EDT
    let monday = DoorHours(settings: late, at: instant("2026-03-09T04:00:00Z")) // Monday 00:00 EDT
    #expect(!monday.mayRing)
    #expect(monday.nextOpen == instant("2026-03-15T05:00:00Z"))
}
