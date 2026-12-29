import SwiftUI
import FrontBellCore

struct SettingsScreen: View {
    let flow: SettingsFlow
    let onDone: () -> Void
    @State private var pinText = ""
    @State private var name = ""
    @State private var welcome = ""
    @State private var notice = ""
    @State private var newPIN = ""
    @State private var confirmPIN = ""
    @State private var localMessage: String?
    @State private var companyName = ""
    @State private var companyWhere = ""
    @State private var closedDate = Date()
    @State private var selectedDay: Weekday = .mon
    @State private var fromDate = SettingsScreen.defaultTime(hour: 9)
    @State private var toDate = SettingsScreen.defaultTime(hour: 17)
    @State private var renameID: String?
    @State private var showsTimeZonePicker = false

    private var colorBinding: Binding<Color> {
        Binding(
            get: { Look.ownerRGB(flow.setup.color).color },
            set: { color in
                Task {
                    let saved = await flow.edit { $0.color = RGB(color: color).hex }
                    localMessage = saved ? nil : flow.message
                }
            }
        )
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Look.sectionSpacing) {
                Text(flow.gate == .open ? "Settings" : "Enter your PIN")
                    .lookFont(.title).foregroundStyle(Look.text)
                if flow.gate != .open {
                    SecureField("", text: $pinText)
                        .keyboardType(.numberPad).privacySensitive()
                        .accessibilityLabel("Enter your 6-number PIN")
                    if case .waiting(let seconds) = flow.gate {
                        Text("Try again in \(seconds) seconds.").lookFont(.body)
                    } else if let message = flow.message { Text(message).lookFont(.body) }
                    Button("Continue") { let entered = pinText; pinText = ""; Task { _ = await flow.unlock(entered) } }
                        .buttonStyle(SetupPrimaryButtonStyle(theme: Theme(hex: flow.setup.color)))
                        .disabled(isWaiting)
                    Button("Cancel", action: onDone).buttonStyle(SetupSecondaryButtonStyle())
                } else {
                    section("Name and look") {
                        field("Building name", text: $name)
                        SetupLabeledField("Color", focused: false) {
                            ColorPicker("", selection: colorBinding, supportsOpacity: false)
                                .labelsHidden()
                                .frame(maxWidth: .infinity, minHeight: Look.setupTargetHeight, alignment: .leading)
                                .accessibilityLabel("Color")
                        }
                        field("Welcome words", text: $welcome)
                        field("Notice", text: $notice)
                        VStack(alignment: .leading, spacing: Look.detailsFieldSpacing) {
                            Text("Time zone").lookFont(.body).accessibilityHidden(true)
                            Button { showsTimeZonePicker = true } label: {
                                SetupMenuLabel(title: SetupTimeZone.name(for: flow.setup.timeZone))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Time zone")
                            .accessibilityValue(SetupTimeZone.name(for: flow.setup.timeZone))
                        }
                        Button("Save name and look") {
                            Task {
                                let saved = await flow.edit {
                                    $0.buildingName = name
                                    $0.welcome = welcome.isEmpty ? nil : welcome
                                    $0.notice = notice.isEmpty ? nil : notice
                                }
                                localMessage = saved ? nil : flow.message
                            }
                        }.buttonStyle(SetupSecondaryButtonStyle(fillsWidth: true))
                    }
                    section("Companies and bells") {
                        Button("Find bells") { Task { await flow.findBells() } }.buttonStyle(SetupSecondaryButtonStyle(fillsWidth: true))
                        if let problem = flow.bellProblem { Text(problem.message).lookFont(.small) }
                        ForEach(flow.setup.companies) { company in
                            VStack(alignment: .leading, spacing: Look.listSpacing) {
                                Text(company.name).lookFont(.body)
                                Text(company.whereToFind ?? "No location set").lookFont(.small)
                                Menu {
                                    Button(SetupFlow.noBellText) { Task { localMessage = await flow.edit(SetupEditing.assignBell(nil, to: company.id, in: flow.setup)) } }
                                    ForEach(flow.bellChoices(for: company.id)) { choice in
                                        Button(choice.name) { Task { localMessage = await flow.edit(SetupEditing.assignBell(choice.id, to: company.id, in: flow.setup)) } }.disabled(!choice.isAvailable)
                                    }
                                } label: { Text(company.bellID.flatMap { id in flow.foundBells.first(where: { $0.id == id })?.name } ?? SetupFlow.noBellText) }
                                HStack {
                                    Button("Rename") {
                                        companyName = company.name
                                        companyWhere = company.whereToFind ?? ""
                                        renameID = company.id
                                    }
                                    Button("Test bell") { if let id = company.bellID { Task { await flow.testBell(id) } } }.disabled(company.bellID == nil)
                                    Button("Remove") { Task { localMessage = await flow.edit(SetupEditing.removeCompany(id: company.id, from: flow.setup)) } }
                                }
                                if renameID == company.id {
                                    field("Company name", text: $companyName)
                                    field("Where to find them", text: $companyWhere)
                                    Button("Save company") { Task {
                                        let renamed = await flow.edit(SetupEditing.renameCompany(id: company.id, to: companyName, in: flow.setup))
                                        if renamed == nil {
                                            localMessage = await flow.edit(SetupEditing.setWhereToFind(companyWhere, for: company.id, in: flow.setup))
                                            if localMessage == nil { renameID = nil }
                                        } else { localMessage = renamed }
                                    } }
                                }
                            }.padding(.vertical, 4)
                        }
                        field("Company name", text: $companyName)
                        field("Where to find them", text: $companyWhere)
                        Button("Add company") {
                            let result = SetupEditing.addCompany(id: UUID().uuidString.lowercased(), name: companyName, whereToFind: companyWhere, to: flow.setup)
                            Task { localMessage = await flow.edit(result); if localMessage == nil { companyName = ""; companyWhere = "" } }
                        }.buttonStyle(SetupSecondaryButtonStyle(fillsWidth: true))
                        if let outcome = flow.lastTestOutcome { Text(outcome == .rang ? "It rang." : "The bell did not ring.").lookFont(.small) }
                    }
                    section("Opening hours and closed dates") {
                        ForEach(Array(flow.setup.hours.enumerated()), id: \.offset) { index, hours in
                            HStack {
                                Text("\(hours.day.rawValue) \(hours.from) to \(hours.to)").lookFont(.body)
                                Button("Remove") { Task { localMessage = await flow.edit(SetupEditing.removeHours(at: index, from: flow.setup)) } }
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
                            Button("Add \(hours.day.rawValue), 9:00 to 17:00") { Task { localMessage = await flow.edit(SetupEditing.addHours(day: hours.day, from: hours.from, to: hours.to, to: flow.setup)) } }
                        }
                        SetupLabeledField("Closed date", focused: false) {
                            SetupPickerField(title: "Closed date", value: SetupFieldValues.dateText(from: closedDate), identifier: "settings-closed-date", date: $closedDate, kind: .date)
                        }
                        Button("Add closed date") { Task { localMessage = await flow.edit(SetupEditing.addClosedDate(SetupFieldValues.dateText(from: closedDate), to: flow.setup)) } }
                        ForEach(flow.setup.closedDates, id: \.self) { date in
                            HStack { Text(date).lookFont(.body); Button("Remove") { Task { localMessage = await flow.edit(SetupEditing.removeClosedDate(date, from: flow.setup)) } } }
                        }
                    }
                    section("Change PIN") {
                        SecureField("New 6-number PIN", text: $newPIN).keyboardType(.numberPad).privacySensitive()
                        SecureField("Type the PIN again", text: $confirmPIN).keyboardType(.numberPad).privacySensitive()
                        Button("Change PIN") { let a = newPIN, b = confirmPIN; newPIN = ""; confirmPIN = ""; Task { localMessage = await flow.changePIN(a, confirmation: b) } }
                            .buttonStyle(SetupSecondaryButtonStyle(fillsWidth: true))
                    }
                    if let message = flow.message ?? localMessage { Text(message).lookFont(.body).foregroundStyle(Look.secondText) }
                    Button("Done", action: onDone).buttonStyle(SetupPrimaryButtonStyle(theme: Theme(hex: flow.setup.color)))
                }
            }
            .padding(Look.blockPadding)
        }
        .background(Look.background.ignoresSafeArea())
        .sheet(isPresented: $showsTimeZonePicker) {
            SetupTimeZonePicker(
                selectedIdentifier: flow.setup.timeZone,
                onChoose: { identifier in
                    Task {
                        let saved = await flow.edit { $0.timeZone = identifier }
                        localMessage = saved ? nil : flow.message
                        showsTimeZonePicker = false
                    }
                },
                onClose: { showsTimeZonePicker = false }
            )
        }
        .task {
            await flow.refreshWait()
            name = flow.setup.buildingName
            welcome = flow.setup.welcome ?? ""
            notice = flow.setup.notice ?? ""
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                await flow.refreshWait()
            }
        }
    }

    private var isWaiting: Bool { if case .waiting = flow.gate { true } else { false } }
    private func field(_ label: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading) { Text(label).lookFont(.body); TextField("", text: text).textInputAutocapitalization(.words).accessibilityLabel(label) }
    }
    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: Look.fieldGroupSpacing) { Text(title).lookFont(.companyName).accessibilityAddTraits(.isHeader); content() }
    }
    private func weekdayName(_ day: Weekday) -> String {
        ["mon": "Monday", "tue": "Tuesday", "wed": "Wednesday", "thu": "Thursday", "fri": "Friday", "sat": "Saturday", "sun": "Sunday"][day.rawValue] ?? day.rawValue
    }
    private func displayTime(_ time: String) -> String { time.hasPrefix("0") ? String(time.dropFirst()) : time }
    private static func defaultTime(hour: Int) -> Date {
        Calendar.current.date(from: DateComponents(hour: hour)) ?? Date()
    }
}
