import SwiftUI
import FrontBellCore

/// The rules of the Opening hours page, kept apart from the screen so they can be tested
/// without one. Every change still goes through `SetupEditing`, so the rules stay in one place.
enum OpeningHoursLogic {
    static let subtitle = "Outside these hours visitors see that the door is closed."
    static let readOnlyNote = "Opening hours come from the system. Change them there."
    /// Why a time in a day's From or To menu cannot be taken.
    static let overlapReason = "Overlaps another time"
    static let defaultFrom = "09:00"
    static let defaultTo = "17:00"

    /// The hours the week button sets: Monday to Friday, 9:00am to 5:00pm.
    static let weekHours: [OpenHours] = [
        OpenHours(day: .mon, from: "09:00", to: "17:00"),
        OpenHours(day: .tue, from: "09:00", to: "17:00"),
        OpenHours(day: .wed, from: "09:00", to: "17:00"),
        OpenHours(day: .thu, from: "09:00", to: "17:00"),
        OpenHours(day: .fri, from: "09:00", to: "17:00"),
    ]

    static func weekdayName(_ day: Weekday) -> String {
        switch day {
        case .mon: return "Monday"
        case .tue: return "Tuesday"
        case .wed: return "Wednesday"
        case .thu: return "Thursday"
        case .fri: return "Friday"
        case .sat: return "Saturday"
        case .sun: return "Sunday"
        }
    }

    static func nextDay(_ day: Weekday) -> Weekday? {
        let days = Weekday.allCases
        guard let index = days.firstIndex(of: day), index + 1 < days.count else { return nil }
        return days[index + 1]
    }

    /// The week in one line on the button at the top of the page, for example
    /// "Monday to Friday, 9:00am to 5:00pm". Days that are not the same times, or not next to
    /// each other, are said plainly as "5 days a week".
    static func weekSummary(hours: [OpenHours]) -> String {
        let openDays = Weekday.allCases.filter { day in hours.contains { $0.day == day } }
        guard !openDays.isEmpty else { return "No open days" }
        let intervals = openDays.map { day in
            hours.filter { $0.day == day }.sorted { $0.from < $1.from }
        }
        let single = intervals.first?.first
        let sameTimes = intervals.allSatisfy { dayIntervals in
            dayIntervals.count == 1 && dayIntervals[0].from == single?.from && dayIntervals[0].to == single?.to
        }
        let nextToEachOther = zip(openDays, openDays.dropFirst()).allSatisfy { pair in
            nextDay(pair.0) == pair.1
        }
        guard sameTimes, nextToEachOther, let single else {
            return "\(openDays.count) \(openDays.count == 1 ? "day" : "days") a week"
        }
        let daysText: String
        if openDays.count == 1 {
            daysText = weekdayName(openDays[0])
        } else {
            daysText = "\(weekdayName(openDays[0])) to \(weekdayName(openDays[openDays.count - 1]))"
        }
        let timesText: String
        if single.from == "00:00" && single.to == "24:00" {
            timesText = "all day"
        } else {
            timesText = "\(ChoiceMenuLogic.timeLabel(from: single.from)) to \(ChoiceMenuLogic.timeLabel(from: single.to))"
        }
        return "\(daysText), \(timesText)"
    }

    /// Sets the week to Monday to Friday, 9:00am to 5:00pm, through the same rules as every
    /// other change.
    static func applyWeek(to setup: OwnSetup) -> SetupEditResult {
        var updated = setup
        updated.hours = []
        for hours in weekHours {
            switch SetupEditing.addHours(day: hours.day, from: hours.from, to: hours.to, to: updated) {
            case .done(let next): updated = next
            case .refused(let problem): return .refused(problem)
            }
        }
        return .done(updated)
    }

    /// Changes one saved time of one day, keeping the day's times in the same order.
    static func changeTime(
        at index: Int,
        from newFrom: String? = nil,
        to newTo: String? = nil,
        in setup: OwnSetup
    ) -> SetupEditResult {
        guard setup.hours.indices.contains(index) else { return .refused(.hourNotFound(index: index)) }
        let old = setup.hours[index]
        var without = setup
        without.hours.remove(at: index)
        switch SetupEditing.addHours(day: old.day, from: newFrom ?? old.from, to: newTo ?? old.to, to: without) {
        case .done(var updated):
            let added = updated.hours.removeLast()
            updated.hours.insert(added, at: min(index, updated.hours.count))
            return .done(updated)
        case .refused(let problem):
            return .refused(problem)
        }
    }

    /// The From choices for one saved time: every 15 minutes before its closing time.
    /// A time that would overlap another time on the same day cannot be taken and says why.
    static func fromChoices(day: Weekday, index: Int, in hours: [OpenHours]) -> [ChoiceMenuChoice] {
        guard hours.indices.contains(index),
              let to = ChoiceMenuLogic.minutes(from: hours[index].to) else { return [] }
        let others = otherHours(on: day, besides: index, in: hours)
        return ChoiceMenuLogic.timeChoices(from: 0, to: to - ChoiceMenuLogic.timeStepMinutes).map { choice in
            let start = ChoiceMenuLogic.minutes(from: choice.id) ?? 0
            let overlaps = others.contains { other in
                guard let otherStart = ChoiceMenuLogic.minutes(from: other.from),
                      let otherEnd = ChoiceMenuLogic.minutes(from: other.to) else { return false }
                return start < otherEnd && otherStart < to
            }
            return ChoiceMenuChoice(id: choice.id, title: choice.title, cannotTakeReason: overlaps ? overlapReason : nil)
        }
    }

    /// The To choices for one saved time: every 15 minutes after its opening time, up to 24:00.
    static func toChoices(day: Weekday, index: Int, in hours: [OpenHours]) -> [ChoiceMenuChoice] {
        guard hours.indices.contains(index),
              let from = ChoiceMenuLogic.minutes(from: hours[index].from) else { return [] }
        let others = otherHours(on: day, besides: index, in: hours)
        return ChoiceMenuLogic.timeChoices(from: from + ChoiceMenuLogic.timeStepMinutes, to: 24 * 60).map { choice in
            let end = ChoiceMenuLogic.minutes(from: choice.id) ?? 0
            let overlaps = others.contains { other in
                guard let otherStart = ChoiceMenuLogic.minutes(from: other.from),
                      let otherEnd = ChoiceMenuLogic.minutes(from: other.to) else { return false }
                return from < otherEnd && otherStart < end
            }
            return ChoiceMenuChoice(id: choice.id, title: choice.title, cannotTakeReason: overlaps ? overlapReason : nil)
        }
    }

    /// The From and To times the "Add another time" form starts with for a day: right after
    /// the day's last saved time when there is room, otherwise 9:00am to 5:00pm.
    static func suggestedTimes(for day: Weekday, in hours: [OpenHours]) -> (from: String, to: String) {
        let dayHours = hours.filter { $0.day == day }
        guard !dayHours.isEmpty else { return (defaultFrom, defaultTo) }
        let latest = dayHours.compactMap { ChoiceMenuLogic.minutes(from: $0.to) }.max() ?? 0
        guard latest < 24 * 60 else { return (defaultFrom, defaultTo) }
        let step = ChoiceMenuLogic.timeStepMinutes
        let remainder = latest % step
        let start = remainder == 0 ? latest : latest - remainder + step
        guard start < 24 * 60 else { return (defaultFrom, defaultTo) }
        return (
            from: ChoiceMenuLogic.timeText(minutes: start),
            to: ChoiceMenuLogic.timeText(minutes: min(24 * 60, start + 60))
        )
    }

    /// A closed date in words, for example "Friday 26 March". Anything that is not a real
    /// "YYYY-MM-DD" date is shown as it is stored.
    static func closedDateText(_ stored: String) -> String {
        let parts = stored.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3,
              parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              let year = Int(parts[0]), let month = Int(parts[1]), let day = Int(parts[2]),
              (1...12).contains(month), (1...31).contains(day) else { return stored }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        guard let date = calendar.date(from: DateComponents(year: year, month: month, day: day)) else { return stored }
        let components = calendar.dateComponents([.year, .month, .day, .weekday], from: date)
        guard components.year == year, components.month == month, components.day == day,
              let weekday = components.weekday else { return stored }
        let weekdayNames = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
        let monthNames = ["January", "February", "March", "April", "May", "June", "July",
                          "August", "September", "October", "November", "December"]
        let weekdayName = weekdayNames[(weekday - 1 + 7) % 7]
        let monthName = monthNames[month - 1]
        return "\(weekdayName) \(day) \(monthName)"
    }

    private static func otherHours(on day: Weekday, besides index: Int, in hours: [OpenHours]) -> [OpenHours] {
        hours.enumerated()
            .filter { $0.offset != index && $0.element.day == day }
            .map(\.element)
    }
}

/// Opening hours: the week in one line, seven rows with a switch and the times, a second
/// time on a day, and the closed dates.
struct OpeningHoursPage: View {
    let context: SettingsPageContext

    @State private var localMessage: String?
    @State private var closedDate = Date()
    @State private var selectedDay: Weekday = .mon
    @State private var fromTime = OpeningHoursLogic.defaultFrom
    @State private var toTime = OpeningHoursLogic.defaultTo

    private var flow: SettingsFlow { context.flow }

    var body: some View {
        SettingsPageScaffold(
            context: context,
            page: .openingHours,
            subtitle: OpeningHoursLogic.subtitle
        ) {
            VStack(alignment: .leading, spacing: Look.sectionSpacing) {
                if flow.mode.isReadOnly(.hours) {
                    Text(OpeningHoursLogic.readOnlyNote)
                        .lookFont(.body)
                        .foregroundStyle(Look.secondText)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("readOnlyNote")
                }
                VStack(alignment: .leading, spacing: Look.sectionSpacing) {
                    VStack(alignment: .leading, spacing: Look.fieldGroupSpacing) {
                        weekButton
                        daysCard
                        addAnotherTime
                    }
                    closedDatesSection
                }
                .disabled(flow.mode.isReadOnly(.hours))
                if let message = flow.message ?? localMessage {
                    Text(message).lookFont(.body).foregroundStyle(Look.secondText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .task {
            let suggested = OpeningHoursLogic.suggestedTimes(for: selectedDay, in: flow.setup.hours)
            fromTime = suggested.from
            toTime = suggested.to
        }
    }

    // MARK: The week in one line

    private var weekButton: some View {
        Button(OpeningHoursLogic.weekSummary(hours: flow.setup.hours)) {
            Task { localMessage = await flow.edit(OpeningHoursLogic.applyWeek(to: flow.setup)) }
        }
        .buttonStyle(SetupSecondaryButtonStyle(fillsWidth: true))
        .accessibilityIdentifier("openingHoursWeek")
    }

    // MARK: Seven rows with a switch and the times

    private var daysCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(Weekday.allCases.enumerated()), id: \.element.rawValue) { position, day in
                if position > 0 {
                    Rectangle()
                        .fill(Look.cardBorder)
                        .frame(height: Look.borderWidth)
                }
                dayRow(day)
            }
        }
        .background(Look.card)
        .clipShape(RoundedRectangle(cornerRadius: Look.corner))
        .overlay(
            RoundedRectangle(cornerRadius: Look.corner)
                .strokeBorder(Look.cardBorder, lineWidth: Look.borderWidth)
        )
    }

    private func dayRow(_ day: Weekday) -> some View {
        let intervals = flow.setup.hours.enumerated()
            .filter { $0.element.day == day }
            .sorted { (ChoiceMenuLogic.minutes(from: $0.element.from) ?? 0) < (ChoiceMenuLogic.minutes(from: $1.element.from) ?? 0) }
        return VStack(alignment: .leading, spacing: Look.listSpacing) {
            HStack(alignment: .center, spacing: Look.listSpacing) {
                Text(OpeningHoursLogic.weekdayName(day))
                    .lookFont(.listName)
                    .foregroundStyle(Look.text)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: Look.listSpacing)
                Toggle(OpeningHoursLogic.weekdayName(day), isOn: dayBinding(day))
                    .labelsHidden()
                    .tint(context.theme.owner)
                    .accessibilityLabel(OpeningHoursLogic.weekdayName(day))
                    .accessibilityIdentifier("daySwitch-\(day.rawValue)")
            }
            if intervals.isEmpty {
                Text("Closed")
                    .lookFont(.body)
                    .foregroundStyle(Look.secondText)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("dayClosed-\(day.rawValue)")
            } else {
                ForEach(Array(intervals.enumerated()), id: \.offset) { position, item in
                    intervalRow(day: day, index: item.offset, hours: item.element, position: position)
                }
            }
        }
        .padding(.horizontal, Look.cardPadding)
        .padding(.vertical, Look.setupRowVerticalPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func intervalRow(day: Weekday, index: Int, hours: OpenHours, position: Int) -> some View {
        let fromMenu = ChoiceMenu(
            title: "From \(OpeningHoursLogic.weekdayName(day))",
            choices: OpeningHoursLogic.fromChoices(day: day, index: index, in: flow.setup.hours),
            selection: Binding(
                get: { flow.setup.hours.indices.contains(index) ? flow.setup.hours[index].from : hours.from },
                set: { value in
                    if let value { changeTime(index: index, from: value) }
                }
            ),
            ownerHex: flow.setup.color,
            identifier: "dayFrom-\(day.rawValue)-\(position)",
            fillsWidth: false
        )
        let toMenu = ChoiceMenu(
            title: "To \(OpeningHoursLogic.weekdayName(day))",
            choices: OpeningHoursLogic.toChoices(day: day, index: index, in: flow.setup.hours),
            selection: Binding(
                get: { flow.setup.hours.indices.contains(index) ? flow.setup.hours[index].to : hours.to },
                set: { value in
                    if let value { changeTime(index: index, to: value) }
                }
            ),
            ownerHex: flow.setup.color,
            identifier: "dayTo-\(day.rawValue)-\(position)",
            fillsWidth: false
        )
        let toText = Text("to")
            .lookFont(.body)
            .foregroundStyle(Look.text)
        return ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: Look.listSpacing) {
                fromMenu.fixedSize(horizontal: true, vertical: false)
                toText.fixedSize(horizontal: true, vertical: false)
                toMenu.fixedSize(horizontal: true, vertical: false)
                Spacer(minLength: Look.listSpacing)
                removeButton(day: day, index: index, hours: hours, position: position)
            }
            VStack(alignment: .leading, spacing: Look.listSpacing) {
                HStack(alignment: .center, spacing: Look.listSpacing) {
                    fromMenu
                    toText
                    toMenu
                }
                removeButton(day: day, index: index, hours: hours, position: position)
            }
        }
    }

    private func removeButton(day: Weekday, index: Int, hours: OpenHours, position: Int) -> some View {
        Button("Remove") {
            Task { localMessage = await flow.edit(SetupEditing.removeHours(at: index, from: flow.setup)) }
        }
        .buttonStyle(SetupSecondaryButtonStyle())
        .accessibilityLabel(
            "Remove \(OpeningHoursLogic.weekdayName(day)) \(ChoiceMenuLogic.timeLabel(from: hours.from)) to \(ChoiceMenuLogic.timeLabel(from: hours.to))"
        )
        .accessibilityIdentifier("removeHours-\(day.rawValue)-\(position)")
    }

    private func dayBinding(_ day: Weekday) -> Binding<Bool> {
        Binding(
            get: { flow.setup.hours.contains { $0.day == day } },
            set: { isOn in setDay(day, on: isOn) }
        )
    }

    private func setDay(_ day: Weekday, on isOn: Bool) {
        Task {
            if isOn {
                localMessage = await flow.edit(
                    SetupEditing.addHours(
                        day: day,
                        from: OpeningHoursLogic.defaultFrom,
                        to: OpeningHoursLogic.defaultTo,
                        to: flow.setup
                    )
                )
            } else {
                var message: String?
                while let index = flow.setup.hours.lastIndex(where: { $0.day == day }) {
                    message = await flow.edit(SetupEditing.removeHours(at: index, from: flow.setup))
                    if message != nil { break }
                }
                localMessage = message
            }
        }
    }

    private func changeTime(index: Int, from newFrom: String? = nil, to newTo: String? = nil) {
        Task {
            localMessage = await flow.edit(
                OpeningHoursLogic.changeTime(at: index, from: newFrom, to: newTo, in: flow.setup)
            )
        }
    }

    // MARK: Add another time

    private var addAnotherTime: some View {
        VStack(alignment: .leading, spacing: Look.fieldGroupSpacing) {
            Text("Add another time")
                .lookFont(.listName)
                .foregroundStyle(Look.text)
                .accessibilityAddTraits(.isHeader)
            labeledMenu("Day") {
                ChoiceMenu(
                    title: "Day",
                    choices: dayChoices,
                    selection: daySelection,
                    ownerHex: flow.setup.color,
                    identifier: "addHoursDay"
                )
            }
            labeledMenu("From") {
                ChoiceMenu(
                    title: "From",
                    choices: ChoiceMenuLogic.timeChoices(from: 0, to: 24 * 60 - ChoiceMenuLogic.timeStepMinutes),
                    selection: fromSelection,
                    ownerHex: flow.setup.color,
                    identifier: "addHoursFrom"
                )
            }
            labeledMenu("To") {
                ChoiceMenu(
                    title: "To",
                    choices: ChoiceMenuLogic.timeChoices(
                        from: (ChoiceMenuLogic.minutes(from: fromTime) ?? 9 * 60) + ChoiceMenuLogic.timeStepMinutes,
                        to: 24 * 60
                    ),
                    selection: toSelection,
                    ownerHex: flow.setup.color,
                    identifier: "addHoursTo"
                )
            }
            Button("Add time") {
                Task {
                    localMessage = await flow.edit(
                        SetupEditing.addHours(day: selectedDay, from: fromTime, to: toTime, to: flow.setup)
                    )
                }
            }
            .buttonStyle(SetupSecondaryButtonStyle(fillsWidth: true))
        }
    }

    private func labeledMenu<Content: View>(_ label: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Look.detailsFieldSpacing) {
            Text(label)
                .lookFont(.body)
                .foregroundStyle(Look.text)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityHidden(true)
            content()
        }
    }

    private var dayChoices: [ChoiceMenuChoice] {
        Weekday.allCases.map { ChoiceMenuChoice(id: $0.rawValue, title: OpeningHoursLogic.weekdayName($0)) }
    }

    private var daySelection: Binding<String?> {
        Binding(
            get: { selectedDay.rawValue },
            set: { value in
                guard let value, let day = Weekday(rawValue: value), day != selectedDay else { return }
                selectedDay = day
                let suggested = OpeningHoursLogic.suggestedTimes(for: day, in: flow.setup.hours)
                fromTime = suggested.from
                toTime = suggested.to
            }
        )
    }

    private var fromSelection: Binding<String?> {
        Binding(
            get: { fromTime },
            set: { value in
                guard let value, let fromMinutes = ChoiceMenuLogic.minutes(from: value) else { return }
                fromTime = value
                if let toMinutes = ChoiceMenuLogic.minutes(from: toTime), toMinutes <= fromMinutes {
                    toTime = ChoiceMenuLogic.timeText(minutes: min(24 * 60, fromMinutes + 60))
                }
            }
        )
    }

    private var toSelection: Binding<String?> {
        Binding(
            get: { toTime },
            set: { value in
                if let value { toTime = value }
            }
        )
    }

    // MARK: Closed dates

    private var closedDatesSection: some View {
        VStack(alignment: .leading, spacing: Look.fieldGroupSpacing) {
            Text("Closed dates")
                .lookFont(.companyName)
                .foregroundStyle(Look.text)
                .accessibilityAddTraits(.isHeader)
            SetupLabeledField("Closed date", focused: false) {
                SetupPickerField(
                    title: "Closed date",
                    value: SetupFieldValues.dateText(from: closedDate),
                    identifier: "settings-closed-date",
                    date: $closedDate,
                    kind: .date
                )
            }
            Button("Add closed date") {
                Task {
                    localMessage = await flow.edit(
                        SetupEditing.addClosedDate(SetupFieldValues.dateText(from: closedDate), to: flow.setup)
                    )
                }
            }
            .buttonStyle(SetupSecondaryButtonStyle(fillsWidth: true))
            ForEach(flow.setup.closedDates, id: \.self) { date in
                closedDateRow(date)
            }
        }
    }

    private func closedDateRow(_ date: String) -> some View {
        let words = OpeningHoursLogic.closedDateText(date)
        return HStack(alignment: .center, spacing: Look.listSpacing) {
            Text(words)
                .lookFont(.body)
                .foregroundStyle(Look.text)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("closedDate-\(date)")
            Spacer(minLength: Look.listSpacing)
            Button("Remove") {
                Task { localMessage = await flow.edit(SetupEditing.removeClosedDate(date, from: flow.setup)) }
            }
            .buttonStyle(SetupSecondaryButtonStyle())
            .accessibilityLabel("Remove \(words)")
            .accessibilityIdentifier("removeClosedDate-\(date)")
        }
        .padding(.horizontal, Look.cardPadding)
        .padding(.vertical, Look.setupRowVerticalPadding)
        .frame(maxWidth: .infinity, minHeight: Look.setupTargetHeight, alignment: .leading)
        .background(Look.card)
        .clipShape(RoundedRectangle(cornerRadius: Look.corner))
        .overlay(
            RoundedRectangle(cornerRadius: Look.corner)
                .strokeBorder(Look.cardBorder, lineWidth: Look.borderWidth)
        )
    }
}
