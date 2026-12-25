import Foundation
import Testing
@testable import FrontBellCore

private func date(_ text: String) -> Date {
    ISO8601DateFormatter().date(from: text)!
}

private func settings(_ hours: [OpenHours], timeZone: String = "Pacific/Auckland") -> DoorSettings {
    DoorSettings(buildingName: "Harbour House", timeZone: timeZone, hours: hours, companies: [])
}

private func weekdays(_ days: [Weekday], from: String = "08:00", to: String = "17:00") -> [OpenHours] {
    days.map { OpenHours(day: $0, from: from, to: to) }
}

private let mondayMorning = date("2026-01-04T20:41:00Z") // Monday 09:41 in Auckland
private let sundayEvening = date("2026-01-04T06:00:00Z") // Sunday 19:00 in Auckland

@Test func sameSingleSpanOnWeekdaysSaysTheRange() {
    let line = BellHoursLine.text(
        settings: settings(weekdays([.mon, .tue, .wed, .thu, .fri])),
        at: mondayMorning
    )
    #expect(line == "Bells ring 8:00am to 5:00pm, Monday to Friday")
    #expect(BellHoursLine.text(settings: settings(weekdays([.mon, .tue, .wed, .thu, .fri])), at: sundayEvening)
        == "Bells ring 8:00am to 5:00pm, Monday to Friday")
}

@Test func sameSingleSpanOnEveryDaySaysMondayToSunday() {
    let line = BellHoursLine.text(settings: settings(weekdays(Weekday.allCases)), at: mondayMorning)
    #expect(line == "Bells ring 8:00am to 5:00pm, Monday to Sunday")
}

@Test func sameSingleSpanOnASingleDayNamesOnlyThatDay() {
    let line = BellHoursLine.text(settings: settings(weekdays([.wed])), at: mondayMorning)
    #expect(line == "Bells ring 8:00am to 5:00pm, Wednesday")
}

@Test func sameSingleSpanOnTheWeekendSaysSaturdayToSunday() {
    let line = BellHoursLine.text(settings: settings(weekdays([.sat, .sun])), at: mondayMorning)
    #expect(line == "Bells ring 8:00am to 5:00pm, Saturday to Sunday")
}

@Test func sameSingleSpanAcrossTheWeekEndWraps() {
    let line = BellHoursLine.text(settings: settings(weekdays([.fri, .sat, .sun, .mon])), at: mondayMorning)
    #expect(line == "Bells ring 8:00am to 5:00pm, Friday to Monday")
}

@Test func differentSpansSayTodayOnly() {
    let hours = weekdays([.mon, .tue], from: "08:00", to: "17:00") + weekdays([.wed], from: "09:00", to: "15:00")
    #expect(BellHoursLine.text(settings: settings(hours), at: mondayMorning)
        == "Bells ring today 8:00am to 5:00pm")
    let wednesday = date("2026-01-06T20:00:00Z") // Wednesday 09:00 in Auckland
    #expect(BellHoursLine.text(settings: settings(hours), at: wednesday)
        == "Bells ring today 9:00am to 3:00pm")
}

@Test func splitHoursTodayAreJoinedWithAnd() {
    let hours = [
        OpenHours(day: .mon, from: "08:00", to: "12:00"),
        OpenHours(day: .mon, from: "13:00", to: "17:00"),
    ]
    let line = BellHoursLine.text(settings: settings(hours), at: mondayMorning)
    #expect(line == "Bells ring today 8:00am to 12:00pm and 1:00pm to 5:00pm")
}

@Test func threeSpansTodayUseCommasAndAnd() {
    let hours = [
        OpenHours(day: .mon, from: "08:00", to: "10:00"),
        OpenHours(day: .mon, from: "11:00", to: "13:00"),
        OpenHours(day: .mon, from: "14:00", to: "17:00"),
    ]
    let line = BellHoursLine.text(settings: settings(hours), at: mondayMorning)
    #expect(line == "Bells ring today 8:00am to 10:00am, 11:00am to 1:00pm and 2:00pm to 5:00pm")
}

@Test func daysNotInARowSayTodayOnly() {
    let hours = weekdays([.mon, .wed])
    #expect(BellHoursLine.text(settings: settings(hours), at: mondayMorning)
        == "Bells ring today 8:00am to 5:00pm")
    let tuesday = date("2026-01-05T20:41:00Z") // Tuesday 09:41 in Auckland
    #expect(BellHoursLine.text(settings: settings(hours), at: tuesday) == nil)
}

@Test func closedTodaySaysNothingWhenTheLineIsTodayOnly() {
    #expect(BellHoursLine.text(settings: settings(weekdays([.mon, .wed])), at: sundayEvening) == nil)
    #expect(BellHoursLine.text(settings: settings([]), at: mondayMorning) == nil)
}

@Test func todayIsReadInTheDoorTimeZone() {
    // Monday 23:30 UTC is Tuesday 12:30 in Auckland.
    let instant = date("2026-01-05T23:30:00Z")
    let hours = weekdays([.mon], from: "08:00", to: "17:00") + weekdays([.tue], from: "09:00", to: "16:00")
    #expect(BellHoursLine.text(settings: settings(hours, timeZone: "Pacific/Auckland"), at: instant)
        == "Bells ring today 9:00am to 4:00pm")
    #expect(BellHoursLine.text(settings: settings(hours, timeZone: "UTC"), at: instant)
        == "Bells ring today 8:00am to 5:00pm")
}

@Test func twelveHourFormattingHandlesNoonAndMidnight() {
    let midnight = weekdays([.mon], from: "00:00", to: "00:30")
    #expect(BellHoursLine.text(settings: settings(midnight), at: mondayMorning)
        == "Bells ring 12:00am to 12:30am, Monday")
    let noon = weekdays([.mon], from: "12:00", to: "13:05")
    #expect(BellHoursLine.text(settings: settings(noon), at: mondayMorning)
        == "Bells ring 12:00pm to 1:05pm, Monday")
    let allDay = weekdays([.mon], from: "08:00", to: "24:00")
    #expect(BellHoursLine.text(settings: settings(allDay), at: mondayMorning)
        == "Bells ring 8:00am to 12:00am, Monday")
}

@Test func invalidSpansAreIgnored() {
    let hours = [
        OpenHours(day: .mon, from: "17:00", to: "08:00"),
        OpenHours(day: .mon, from: "08:00", to: "12:00"),
        OpenHours(day: .mon, from: "13:00", to: "17:00"),
    ]
    #expect(BellHoursLine.text(settings: settings(hours), at: mondayMorning)
        == "Bells ring today 8:00am to 12:00pm and 1:00pm to 5:00pm")
}
