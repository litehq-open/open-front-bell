import Foundation
import FrontBellCore
import Testing
@testable import OpenFrontBell

struct OpeningHoursLogicTests {
    private func setup(hours: [OpenHours]) -> OwnSetup {
        OwnSetup(buildingName: "Harbour House", timeZone: "UTC", companies: [], hours: hours)
    }

    private func weekdays(_ from: String = "09:00", _ to: String = "17:00") -> [OpenHours] {
        Weekday.allCases.prefix(5).map { OpenHours(day: $0, from: from, to: to) }
    }

    // MARK: The week in one line

    @Test func weekSummarySaysTheWeekInOneLine() {
        #expect(OpeningHoursLogic.weekSummary(hours: weekdays("09:00", "17:00")) == "Monday to Friday, 9:00am to 5:00pm")
        #expect(OpeningHoursLogic.weekSummary(hours: weekdays("08:00", "17:00")) == "Monday to Friday, 8:00am to 5:00pm")
        #expect(OpeningHoursLogic.weekSummary(hours: [OpenHours(day: .mon, from: "09:00", to: "12:30")]) == "Monday, 9:00am to 12:30pm")
        let allDay = Weekday.allCases.map { OpenHours(day: $0, from: "00:00", to: "24:00") }
        #expect(OpeningHoursLogic.weekSummary(hours: allDay) == "Monday to Sunday, all day")
        #expect(OpeningHoursLogic.weekSummary(hours: []) == "No open days")
    }

    @Test func weekSummaryCountsDaysWhenTheTimesDifferOrTheDaysAreApart() {
        var different = weekdays("09:00", "17:00")
        different[2] = OpenHours(day: .wed, from: "10:00", to: "17:00")
        #expect(OpeningHoursLogic.weekSummary(hours: different) == "5 days a week")
        let split = [OpenHours(day: .mon, from: "09:00", to: "12:00"), OpenHours(day: .mon, from: "13:00", to: "17:00")]
        #expect(OpeningHoursLogic.weekSummary(hours: split) == "1 day a week")
        let apart = [OpenHours(day: .mon, from: "09:00", to: "17:00"), OpenHours(day: .wed, from: "09:00", to: "17:00")]
        #expect(OpeningHoursLogic.weekSummary(hours: apart) == "2 days a week")
    }

    @Test func weekdayNamesAndTheNextDay() {
        #expect(
            Weekday.allCases.map(OpeningHoursLogic.weekdayName)
                == ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]
        )
        #expect(OpeningHoursLogic.nextDay(.mon) == .tue)
        #expect(OpeningHoursLogic.nextDay(.sun) == nil)
    }

    // MARK: Changing the hours

    @Test func applyWeekSetsMondayToFridayNineToFive() {
        let start = setup(hours: [OpenHours(day: .sat, from: "10:00", to: "12:00")])
        guard case .done(let updated) = OpeningHoursLogic.applyWeek(to: start) else {
            Issue.record("the week should be applied")
            return
        }
        #expect(updated.hours == OpeningHoursLogic.weekHours)
        #expect(OpeningHoursLogic.weekSummary(hours: updated.hours) == "Monday to Friday, 9:00am to 5:00pm")
    }

    @Test func changeTimeKeepsTheOrderAndUsesTheHoursRules() {
        let start = setup(hours: [
            OpenHours(day: .mon, from: "09:00", to: "17:00"),
            OpenHours(day: .mon, from: "18:00", to: "20:00"),
            OpenHours(day: .tue, from: "09:00", to: "17:00"),
        ])
        guard case .done(let changed) = OpeningHoursLogic.changeTime(at: 0, from: "08:15", in: start) else {
            Issue.record("the time should change")
            return
        }
        #expect(changed.hours[0] == OpenHours(day: .mon, from: "08:15", to: "17:00"))
        #expect(changed.hours[1] == OpenHours(day: .mon, from: "18:00", to: "20:00"))
        #expect(changed.hours[2] == OpenHours(day: .tue, from: "09:00", to: "17:00"))

        #expect(
            OpeningHoursLogic.changeTime(at: 0, to: "19:00", in: start)
                == .refused(.hoursOverlap(day: .mon, from: "18:00", to: "20:00"))
        )
        #expect(
            OpeningHoursLogic.changeTime(at: 1, from: "20:00", in: start)
                == .refused(.endNotAfterStart(from: "20:00", to: "20:00"))
        )
        #expect(OpeningHoursLogic.changeTime(at: 9, from: "10:00", in: start) == .refused(.hourNotFound(index: 9)))
    }

    @Test func fromAndToChoicesComeInFifteenMinuteSteps() {
        let hours = [
            OpenHours(day: .mon, from: "09:00", to: "12:00"),
            OpenHours(day: .mon, from: "13:00", to: "17:00"),
        ]

        let fromFirst = OpeningHoursLogic.fromChoices(day: .mon, index: 0, in: hours)
        let fromFirstSteps = fromFirst.allSatisfy { ChoiceMenuLogic.minutes(from: $0.id).map { $0 % 15 == 0 } ?? false }
        let fromFirstAllEnabled = fromFirst.allSatisfy(\.isEnabled)
        #expect(fromFirst.first?.id == "00:00")
        #expect(fromFirst.last?.id == "11:45")
        #expect(fromFirst.count == 48)
        #expect(fromFirstSteps)
        #expect(fromFirstAllEnabled)

        let fromSecond = OpeningHoursLogic.fromChoices(day: .mon, index: 1, in: hours)
        #expect(fromSecond.first?.id == "00:00")
        #expect(fromSecond.last?.id == "16:45")
        #expect(fromSecond.first { $0.id == "11:45" }?.cannotTakeReason == OpeningHoursLogic.overlapReason)
        #expect(fromSecond.first { $0.id == "12:00" }?.isEnabled == true)
        #expect(fromSecond.first { $0.id == "13:00" }?.isEnabled == true)

        let toFirst = OpeningHoursLogic.toChoices(day: .mon, index: 0, in: hours)
        #expect(toFirst.first?.id == "09:15")
        #expect(toFirst.last?.id == "24:00")
        #expect(toFirst.first { $0.id == "13:00" }?.isEnabled == true)
        #expect(toFirst.first { $0.id == "13:15" }?.cannotTakeReason == OpeningHoursLogic.overlapReason)

        let toSecond = OpeningHoursLogic.toChoices(day: .mon, index: 1, in: hours)
        let toSecondAllEnabled = toSecond.allSatisfy(\.isEnabled)
        #expect(toSecond.first?.id == "13:15")
        #expect(toSecond.last?.id == "24:00")
        #expect(toSecondAllEnabled)

        #expect(OpeningHoursLogic.fromChoices(day: .mon, index: 5, in: hours).isEmpty)
        #expect(OpeningHoursLogic.toChoices(day: .mon, index: 5, in: hours).isEmpty)
    }

    @Test func suggestedTimesStartAfterTheLastSavedTime() {
        let monday = [OpenHours(day: .mon, from: "09:00", to: "17:00")]
        let after = OpeningHoursLogic.suggestedTimes(for: .mon, in: monday)
        #expect(after.from == "17:00")
        #expect(after.to == "18:00")

        let late = [OpenHours(day: .mon, from: "20:00", to: "23:45")]
        let end = OpeningHoursLogic.suggestedTimes(for: .mon, in: late)
        #expect(end.from == "23:45")
        #expect(end.to == "24:00")

        let odd = [OpenHours(day: .mon, from: "09:00", to: "17:07")]
        let aligned = OpeningHoursLogic.suggestedTimes(for: .mon, in: odd)
        #expect(aligned.from == "17:15")
        #expect(aligned.to == "18:15")

        let none = OpeningHoursLogic.suggestedTimes(for: .sat, in: monday)
        #expect(none.from == "09:00")
        #expect(none.to == "17:00")

        let full = [OpenHours(day: .mon, from: "00:00", to: "24:00")]
        let fullDay = OpeningHoursLogic.suggestedTimes(for: .mon, in: full)
        #expect(fullDay.from == "09:00")
        #expect(fullDay.to == "17:00")
    }

    // MARK: Closed dates in words

    @Test func closedDatesAreWrittenAsAWeekdayAndADate() {
        #expect(OpeningHoursLogic.closedDateText("2027-03-26") == "Friday 26 March")
        #expect(OpeningHoursLogic.closedDateText("2026-12-25") == "Friday 25 December")
        #expect(OpeningHoursLogic.closedDateText("2026-01-01") == "Thursday 1 January")
        #expect(OpeningHoursLogic.closedDateText("2027-02-31") == "2027-02-31")
        #expect(OpeningHoursLogic.closedDateText("not a date") == "not a date")
    }
}

struct ConnectionPageWordsTests {
    @Test func onItsOwnAndConnectedWords() {
        #expect(ConnectionPageWords.title(connected: false) == "Works on its own")
        #expect(ConnectionPageWords.line(connected: false) == "Everything is kept on this iPad.")
        #expect(ConnectionPageWords.title(connected: true) == "Connected")
        #expect(
            ConnectionPageWords.line(connected: true)
                == "Companies, bells, hours and building come from the system. Change them there."
        )
        #expect(ConnectionPageWords.subtitle == "Whether this iPad works on its own or with a connected system.")
        #expect(ConnectionPageWords.appVersion == "App version")
        #expect(ConnectionPageWords.connect == "Connect it to a system")
        #expect(ConnectionPageWords.disconnect == "Disconnect from this system")
        #expect(ConnectionPageWords.disconnectQuestion == "Disconnect from this system?")
        #expect(ConnectionPageWords.disconnectMessage == "This iPad will return to its own front door if it has one.")
    }

    @Test func connectedLineSaysWhereToChangeThePages() {
        let line = ConnectionPageWords.line(connected: true)
        #expect(line.contains("come from the system"))
        #expect(line.contains("Change them there."))
    }
}

struct SettingsPageWordsTests {
    @Test func thePagesKeepTheirWords() {
        #expect(OpeningHoursLogic.subtitle == "Outside these hours visitors see that the door is closed.")
        #expect(OpeningHoursLogic.readOnlyNote == "Opening hours come from the system. Change them there.")
        #expect(BuildingPage.subtitle == "This is what visitors see first.")
        #expect(BuildingPage.readOnlyNote == "Name and look come from the system. Change them there.")
        #expect(PINPage.subtitle == "Only people with this PIN can open the settings.")
    }

    @Test func everyTimeZoneIsAChoiceWithItsCity() {
        let choices = BuildingPage.timeZoneChoices
        let ids = Set(choices.map(\.id))
        #expect(choices.count == SetupTimeZone.all.count)
        #expect(!choices.isEmpty)
        #expect(ids.count == choices.count)
        let london = choices.first { $0.id == "Europe/London" }
        #expect(london?.title == SetupTimeZone.name(for: "Europe/London"))
        #expect(london?.detail == "London")
        #expect(london?.isEnabled == true)
    }
}
