import SwiftUI
import FrontBellCore

/// Step 3: opening hours, closed dates and the 6-number door PIN.
struct SetupHoursPINView: View {
    static let title = "Opening hours and PIN"

    let flow: SetupFlow

    private enum Field: Hashable {
        case pin
        case pinAgain
    }

    @FocusState private var focused: Field?
    @State private var selectedDay: Weekday = .mon
    @State private var fromDate = SetupHoursPINView.defaultTime(hour: 9, minute: 0)
    @State private var toDate = SetupHoursPINView.defaultTime(hour: 17, minute: 0)
    @State private var closedDate = Date()
    @State private var pinText = ""
    @State private var pinAgain = ""
    @State private var pinMessage: String?
    @State private var actionMessage: String?
    @State private var closedDateActionMessage: String?

    var body: some View {
        SetupPage(
            title: Self.title,
            subtitle: "Step 3 of 3",
            keyboardButton: focused == nil ? nil : focused == .pin ? "Next" : "Done",
            keyboardAction: { focused = focused == .pin ? .pinAgain : nil }
        ) {
            VStack(alignment: .leading, spacing: Look.sectionSpacing) {
                if let missingBellMessage = flow.progress.missingBellMessage {
                    HStack(alignment: .firstTextBaseline, spacing: Look.listSpacing) {
                        Text(missingBellMessage)
                            .lookFont(.body)
                            .foregroundStyle(Look.secondText)
                        Button("Companies and bells") {
                            Task { await flow.goToCompaniesAndBells() }
                        }
                        .buttonStyle(SetupSecondaryButtonStyle())
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                hoursSection
                closedDatesSection
                pinSection
                if let message = flow.stepMessage {
                    SetupMessageText(text: message)
                }
                if let problem = flow.saveProblem {
                    SetupMessageText(text: problem)
                }
            }
        } footer: {
            SetupFooter {
                Button("Back") { flow.goBack() }
                    .buttonStyle(SetupSecondaryButtonStyle(fillsWidth: true))
            } trailing: {
                Button("Finish") { Task { await flow.advance() } }
                    .buttonStyle(SetupPrimaryButtonStyle(theme: Theme(hex: flow.setup.color)))
                    .disabled(!flow.canContinue(from: .hoursAndPIN))
            }
        }
    }

    // MARK: Opening hours

    @ViewBuilder
    private var hoursSection: some View {
        VStack(alignment: .leading, spacing: Look.fieldGroupSpacing) {
            Text("Opening hours")
                .lookFont(.companyName)
                .foregroundStyle(Look.text)
                .accessibilityAddTraits(.isHeader)

            let offers = flow.offeredHours.filter { offer in
                !flow.setup.hours.contains { saved in
                    saved.day == offer.day && saved.from == offer.from && saved.to == offer.to
                }
            }
            if !offers.isEmpty {
                Text("Tap a weekday to add 9:00 to 17:00.")
                    .lookFont(.body)
                    .foregroundStyle(Look.secondText)
                    .fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: Look.listSpacing) {
                    ForEach(offers, id: \.day) { offer in
                        Button(offeredTitle(offer)) {
                            actionMessage = flow.addOfferedHours(for: offer.day)?.message
                        }
                        .buttonStyle(SetupSecondaryButtonStyle(fillsWidth: true))
                    }
                }
            }

            if flow.setup.hours.isEmpty {
                SetupMessageText(text: "No opening hours yet.")
            } else {
                LazyVStack(alignment: .leading, spacing: Look.listSpacing) {
                    ForEach(Array(flow.setup.hours.enumerated()), id: \.offset) { index, hours in
                        hoursRow(hours, index: index)
                    }
                }
            }

            VStack(alignment: .leading, spacing: Look.fieldGroupSpacing) {
                Text("Add another time")
                    .lookFont(.listName)
                    .foregroundStyle(Look.text)
                    .accessibilityAddTraits(.isHeader)

                VStack(alignment: .leading, spacing: Look.detailsFieldSpacing) {
                    Text("Day")
                        .lookFont(.body)
                        .foregroundStyle(Look.text)
                        .accessibilityHidden(true)
                    Menu {
                        ForEach(Weekday.allCases, id: \.rawValue) { day in
                            Button(weekdayName(day)) { selectedDay = day }
                        }
                    } label: {
                        SetupMenuLabel(title: weekdayName(selectedDay))
                    }
                    .accessibilityLabel("Day")
                    .accessibilityValue(weekdayName(selectedDay))
                }

                HStack(alignment: .top, spacing: Look.buttonSpacing) {
                    SetupLabeledField("From", focused: false) {
                        SetupPickerField(
                            title: "From",
                            value: displayTime(SetupFieldValues.timeText(from: fromDate)),
                            identifier: "setup-from",
                            date: $fromDate,
                            kind: .time
                        )
                    }
                    SetupLabeledField("To", focused: false) {
                        SetupPickerField(
                            title: "To",
                            value: displayTime(SetupFieldValues.timeText(from: toDate)),
                            identifier: "setup-to",
                            date: $toDate,
                            kind: .time
                        )
                    }
                }

                Button("Add time") {
                    let from = SetupFieldValues.timeText(from: fromDate)
                    let to = SetupFieldValues.timeText(from: toDate)
                    actionMessage = flow.addHours(day: selectedDay, from: from, to: to)?.message
                }
                .buttonStyle(SetupSecondaryButtonStyle(fillsWidth: true))
            }

            if let actionMessage {
                SetupMessageText(text: actionMessage)
            }
        }
    }

    private func hoursRow(_ hours: OpenHours, index: Int) -> some View {
        let label = "\(weekdayName(hours.day)) \(displayTime(hours.from)) to \(displayTime(hours.to))"
        return HStack(alignment: .center, spacing: Look.listSpacing) {
            Text(label)
                .lookFont(.body)
                .foregroundStyle(Look.text)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: Look.listSpacing)
            Button("Remove") {
                actionMessage = flow.removeHours(at: index)?.message
            }
            .buttonStyle(SetupSecondaryButtonStyle())
            .accessibilityLabel("Remove \(label)")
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

    private func offeredTitle(_ hours: OpenHours) -> String {
        "Add \(weekdayName(hours.day)), \(displayTime(hours.from)) to \(displayTime(hours.to))"
    }

    // MARK: Closed dates

    @ViewBuilder
    private var closedDatesSection: some View {
        VStack(alignment: .leading, spacing: Look.fieldGroupSpacing) {
            Text("Closed dates")
                .lookFont(.companyName)
                .foregroundStyle(Look.text)
                .accessibilityAddTraits(.isHeader)
            Text("Add dates when the door is closed all day.")
                .lookFont(.body)
                .foregroundStyle(Look.secondText)
                .fixedSize(horizontal: false, vertical: true)

            SetupLabeledField("Closed date", focused: false) {
                SetupPickerField(
                    title: "Closed date",
                    value: SetupFieldValues.dateText(from: closedDate),
                    identifier: "setup-closed-date",
                    date: $closedDate,
                    kind: .date
                )
            }

            if let closedDateActionMessage {
                SetupMessageText(text: closedDateActionMessage)
            }

            Button("Add closed date") {
                closedDateActionMessage = flow.addClosedDate(SetupFieldValues.dateText(from: closedDate))?.message
            }
            .buttonStyle(SetupSecondaryButtonStyle(fillsWidth: true))

            if !flow.setup.closedDates.isEmpty {
                VStack(alignment: .leading, spacing: Look.listSpacing) {
                    ForEach(Array(flow.setup.closedDates.enumerated()), id: \.offset) { index, date in
                        HStack(alignment: .center, spacing: Look.listSpacing) {
                            Text(date)
                                .lookFont(.body)
                                .foregroundStyle(Look.text)
                            Spacer(minLength: Look.listSpacing)
                            Button("Remove") {
                                closedDateActionMessage = flow.removeClosedDate(date)?.message
                            }
                            .buttonStyle(SetupSecondaryButtonStyle())
                            .accessibilityLabel("Remove closed date \(date)")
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
            }
        }
    }

    // MARK: PIN

    @ViewBuilder
    private var pinSection: some View {
        VStack(alignment: .leading, spacing: Look.fieldGroupSpacing) {
            Text("Door PIN")
                .lookFont(.companyName)
                .foregroundStyle(Look.text)
                .accessibilityAddTraits(.isHeader)

            if flow.hasPIN {
                SetupMessageText(text: "PIN is set.")
            } else {
                Text("Choose 6 numbers and type them twice.")
                    .lookFont(.body)
                    .foregroundStyle(Look.secondText)
                    .fixedSize(horizontal: false, vertical: true)

                SetupLabeledField("PIN (6 numbers)", focused: focused == .pin) {
                    SecureField("", text: $pinText)
                        .textContentType(.oneTimeCode)
                        .keyboardType(.numbersAndPunctuation)
                        .focused($focused, equals: .pin)
                        .submitLabel(.next)
                        .onSubmit { focused = .pinAgain }
                        .privacySensitive()
                        .accessibilityLabel("PIN (6 numbers)")
                }

                SetupLabeledField("Type the PIN again", focused: focused == .pinAgain) {
                    SecureField("", text: $pinAgain)
                        .textContentType(.oneTimeCode)
                        .keyboardType(.numbersAndPunctuation)
                        .focused($focused, equals: .pinAgain)
                        .submitLabel(.done)
                        .onSubmit { focused = nil }
                        .privacySensitive()
                        .accessibilityLabel("Type the PIN again")
                }

                Button("Set PIN") {
                    setPIN()
                }
                .buttonStyle(SetupSecondaryButtonStyle(fillsWidth: true))
                .disabled(pinText.isEmpty || pinAgain.isEmpty)

                if let pinMessage {
                    SetupMessageText(text: pinMessage)
                }
            }
        }
    }

    private func setPIN() {
        let entered = pinText
        let again = pinAgain
        pinText = ""
        pinAgain = ""
        focused = nil
        Task {
            pinMessage = await flow.setPIN(entered, confirmation: again)
        }
    }

    // MARK: Words

    private static func defaultTime(hour: Int, minute: Int) -> Date {
        Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: Date()) ?? Date()
    }

    private func weekdayName(_ day: Weekday) -> String {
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

    private func displayTime(_ time: String) -> String {
        if time.count == 5, time.hasPrefix("0") {
            return String(time.dropFirst())
        }
        return time
    }
}

/// A 44-point field that opens the iPad's own date or time picker in a popover.
struct SetupPickerField: View {
    enum Kind {
        case time
        case date
    }

    let title: String
    let value: String
    let identifier: String
    @Binding var date: Date
    let kind: Kind

    @State private var isShowing = false

    var body: some View {
        Button {
            isShowing = true
        } label: {
            HStack(spacing: Look.listSpacing) {
                Text(value)
                    .lookFont(.body)
                    .foregroundStyle(Look.text)
                    .lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: "chevron.down")
                    .foregroundStyle(Look.secondText)
                    .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity, minHeight: Look.setupTargetHeight, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(value)
        .accessibilityIdentifier(identifier)
        .popover(isPresented: $isShowing) {
            picker
                .presentationCompactAdaptation(.popover)
        }
    }

    @ViewBuilder
    private var picker: some View {
        switch kind {
        case .time:
            DatePicker(title, selection: $date, displayedComponents: .hourAndMinute)
                .datePickerStyle(.wheel)
                .labelsHidden()
                .padding()
        case .date:
            DatePicker(title, selection: $date, displayedComponents: .date)
                .datePickerStyle(.graphical)
                .labelsHidden()
                .frame(width: 360)
                .padding()
        }
    }
}
