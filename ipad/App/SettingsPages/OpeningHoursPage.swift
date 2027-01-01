import SwiftUI
import FrontBellCore

/// Opening hours: the weekly times the door is open and the closed dates.
struct OpeningHoursPage: View {
    let context: SettingsPageContext

    @State private var localMessage: String?
    @State private var closedDate = Date()
    @State private var selectedDay: Weekday = .mon
    @State private var fromDate = OpeningHoursPage.defaultTime(hour: 9)
    @State private var toDate = OpeningHoursPage.defaultTime(hour: 17)

    private var flow: SettingsFlow { context.flow }

    var body: some View {
        SettingsPageScaffold(
            context: context,
            page: .openingHours
        ) {
            VStack(alignment: .leading, spacing: Look.fieldGroupSpacing) {
                Text("Opening hours and closed dates")
                    .lookFont(.companyName)
                    .accessibilityAddTraits(.isHeader)
                Group {
                    ForEach(Array(flow.setup.hours.enumerated()), id: \.offset) { _, hours in
                        HStack {
                            Text("\(weekdayName(hours.day)) \(displayTime(hours.from)) to \(displayTime(hours.to))").lookFont(.body)
                            Button("Remove") { Task { localMessage = await flow.edit(SetupEditing.removeHours(at: flow.setup.hours.firstIndex(of: hours) ?? -1, from: flow.setup)) } }
                        }
                    }
                    VStack(alignment: .leading, spacing: Look.fieldGroupSpacing) {
                        Text("Add another time").lookFont(.listName)
                        SetupLabeledField("Day", focused: false) {
                            Menu {
                                ForEach(Weekday.allCases, id: \.rawValue) { day in
                                    Button(weekdayName(day)) { selectedDay = day }
                                }
                            } label: { SetupMenuLabel(title: weekdayName(selectedDay)) }
                            .accessibilityLabel("Day")
                            .accessibilityValue(weekdayName(selectedDay))
                        }
                        HStack(spacing: Look.buttonSpacing) {
                            SetupLabeledField("From", focused: false) {
                                SetupPickerField(title: "From", value: displayTime(SetupFieldValues.timeText(from: fromDate)), identifier: "settings-from", date: $fromDate, kind: .time)
                            }
                            SetupLabeledField("To", focused: false) {
                                SetupPickerField(title: "To", value: displayTime(SetupFieldValues.timeText(from: toDate)), identifier: "settings-to", date: $toDate, kind: .time)
                            }
                        }
                        Button("Add time") {
                            Task { localMessage = await flow.edit(SetupEditing.addHours(day: selectedDay, from: SetupFieldValues.timeText(from: fromDate), to: SetupFieldValues.timeText(from: toDate), to: flow.setup)) }
                        }.buttonStyle(SetupSecondaryButtonStyle(fillsWidth: true))
                    }
                    ForEach(SetupFlow.offeredWeekdays, id: \.day) { hours in
                        Button("Add \(weekdayName(hours.day)), \(displayTime(hours.from)) to \(displayTime(hours.to))") { Task { localMessage = await flow.edit(SetupEditing.addHours(day: hours.day, from: hours.from, to: hours.to, to: flow.setup)) } }
                    }
                    SetupLabeledField("Closed date", focused: false) {
                        SetupPickerField(title: "Closed date", value: SetupFieldValues.dateText(from: closedDate), identifier: "settings-closed-date", date: $closedDate, kind: .date)
                    }
                    Button("Add closed date") { Task { localMessage = await flow.edit(SetupEditing.addClosedDate(SetupFieldValues.dateText(from: closedDate), to: flow.setup)) } }
                    ForEach(flow.setup.closedDates, id: \.self) { date in
                        HStack { Text(date).lookFont(.body); Button("Remove") { Task { localMessage = await flow.edit(SetupEditing.removeClosedDate(date, from: flow.setup)) } } }
                    }
                }
                .disabled(flow.mode.isReadOnly(.hours))
                if let message = flow.message ?? localMessage {
                    Text(message).lookFont(.body).foregroundStyle(Look.secondText)
                }
            }
        }
    }

    private func weekdayName(_ day: Weekday) -> String {
        ["mon": "Monday", "tue": "Tuesday", "wed": "Wednesday", "thu": "Thursday", "fri": "Friday", "sat": "Saturday", "sun": "Sunday"][day.rawValue] ?? day.rawValue
    }

    private func displayTime(_ time: String) -> String { time.hasPrefix("0") ? String(time.dropFirst()) : time }

    private static func defaultTime(hour: Int) -> Date {
        Calendar.current.date(from: DateComponents(hour: hour)) ?? Date()
    }
}
