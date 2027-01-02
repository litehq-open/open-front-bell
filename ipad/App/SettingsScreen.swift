import SwiftUI
import FrontBellCore

struct SettingsScreen: View {
    private enum Field: Hashable {
        case pinText
        case buildingName, welcome, notice
        case addCompanyName, addCompanyWhere, addCompanyPhone
        case renameCompanyName, renameCompanyWhere, renameCompanyPhone
        case newPIN, confirmPIN
    }

    let flow: SettingsFlow
    let onDone: () -> Void
    let onDisconnect: () -> Void
    let onConnect: () -> Void
    var connection: DoorConnection? = nil
    let makeSelfCheck: () -> SelfCheckModel?
    @State private var pinText = ""
    @State private var name = ""
    @State private var welcome = ""
    @State private var notice = ""
    @State private var newPIN = ""
    @State private var confirmPIN = ""
    @State private var localMessage: String?
    @State private var addCompanyName = ""
    @State private var addCompanyWhere = ""
    @State private var addCompanyPhone = ""
    @State private var renameCompanyName = ""
    @State private var renameCompanyWhere = ""
    @State private var renameCompanyPhone = ""
    @State private var closedDate = Date()
    @State private var selectedDay: Weekday = .mon
    @State private var fromDate = SettingsScreen.defaultTime(hour: 9)
    @State private var toDate = SettingsScreen.defaultTime(hour: 17)
    @State private var renameID: String?
    @State private var companyToRemove: Company?
    @State private var showsTimeZonePicker = false
    @State private var confirmsDisconnect = false
    @State private var bellEmail = ""
    @State private var bellPassword = ""
    @FocusState private var focused: Field?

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
                        .textContentType(.oneTimeCode)
                        .keyboardType(.numbersAndPunctuation).privacySensitive()
                        .focused($focused, equals: .pinText)
                        .accessibilityLabel("Enter your 6-number PIN")
                        .onChange(of: pinText) { _, _ in flow.touch() }
                    if case .waiting(let seconds) = flow.gate {
                        Text("Try again in \(seconds) seconds.").lookFont(.body)
                    } else if let message = flow.message { Text(message).lookFont(.body) }
                    Button("Continue") { let entered = pinText; pinText = ""; Task { _ = await flow.unlock(entered) } }
                        .buttonStyle(SetupPrimaryButtonStyle(theme: Theme(hex: flow.setup.color)))
                        .disabled(isWaiting)
                    Button("Cancel", action: onDone).buttonStyle(SetupSecondaryButtonStyle())
                } else {
                    if let connection { ConnectionBlock(connection: connection) }
                    section("Name and look") {
                        field("Building name", text: $name, focus: .buildingName)
                        SetupLabeledField("Color", focused: false) {
                            ColorPicker("", selection: colorBinding, supportsOpacity: false)
                                .labelsHidden()
                                .frame(maxWidth: .infinity, minHeight: Look.setupTargetHeight, alignment: .leading)
                                .accessibilityLabel("Color")
                        }
                        field("Welcome words", text: $welcome, focus: .welcome)
                        field("Notice", text: $notice, focus: .notice)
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
                            focused = nil
                            Task {
                                let saved = await flow.edit {
                                    $0.buildingName = name
                                    $0.welcome = welcome.isEmpty ? nil : welcome
                                    $0.notice = notice.isEmpty ? nil : notice
                                }
                                localMessage = saved ? nil : flow.message
                            }
                        }.buttonStyle(SetupSecondaryButtonStyle(fillsWidth: true))
                    }.disabled(flow.mode.isReadOnly(.look))
                    section("Companies and bells") {
                        if flow.showsBellAccountFields {
                            SetupLabeledField("Bell account email", focused: false) {
                                TextField("", text: $bellEmail)
                                    .textContentType(.emailAddress)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                    .keyboardType(.emailAddress)
                                    .accessibilityLabel("Bell account email")
                                    .onChange(of: bellEmail) { _, _ in flow.touch() }
                            }
                            SetupLabeledField("Bell account password", focused: false) {
                                SecureField("", text: $bellPassword)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                    .privacySensitive()
                                    .accessibilityLabel("Bell account password")
                                    .onChange(of: bellPassword) { _, _ in flow.touch() }
                            }
                            Button("Find bells") { findBells() }
                                .buttonStyle(SetupSecondaryButtonStyle(fillsWidth: true))
                                .disabled(bellEmail.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || bellPassword.isEmpty)
                            if flow.hasBellAccount {
                                Button("Use another bell account") {
                                    bellEmail = ""
                                    bellPassword = ""
                                    flow.useAnotherBellAccount()
                                }.buttonStyle(SetupSecondaryButtonStyle(fillsWidth: true))
                            }
                        } else {
                            Button("Use another bell account") {
                                bellEmail = ""
                                bellPassword = ""
                                flow.useAnotherBellAccount()
                            }.buttonStyle(SetupSecondaryButtonStyle(fillsWidth: true))
                            Button("Find bells") { Task { await flow.findBells() } }
                                .buttonStyle(SetupSecondaryButtonStyle(fillsWidth: true))
                        }
                        if let problem = flow.bellProblem {
                            Text(problem.message).lookFont(.small)
                            if let message = flow.bellAccountKeptMessage { Text(message).lookFont(.small) }
                        }
                        if flow.mode == .connected { FoundBellsList(bells: flow.foundBells) }
                        // When connected, only the bells are looked after here.
                        Group {
                        ForEach(flow.setup.companies) { company in
                            let choices = flow.bellChoices(for: company.id)
                            VStack(alignment: .leading, spacing: Look.listSpacing) {
                                Text(company.name).lookFont(.body)
                                Text(company.whereToFind ?? "No location set").lookFont(.small)
                                if let phone = company.phoneToShow { Text(phone).lookFont(.small) }
                                Menu {
                                    Button(SetupFlow.noBellText) { Task { localMessage = await flow.edit(SetupEditing.assignBell(nil, to: company.id, in: flow.setup)) } }
                                    ForEach(choices) { choice in
                                        Button(choice.name) { Task { localMessage = await flow.edit(SetupEditing.assignBell(choice.id, to: company.id, in: flow.setup)) } }.disabled(!choice.isAvailable)
                                    }
                                } label: { Text(company.bellID.flatMap { id in flow.foundBells.first(where: { $0.id == id })?.name } ?? SetupFlow.noBellText) }
                                HStack {
                                    Button("Rename") {
                                        renameCompanyName = company.name
                                        renameCompanyWhere = company.whereToFind ?? ""
                                        renameCompanyPhone = company.phone ?? ""
                                        renameID = company.id
                                    }
                                    Button("Test bell") { if let id = company.bellID { Task { await flow.testBell(id) } } }.disabled(company.bellID == nil)
                                    Button("Remove") { companyToRemove = company }
                                }
                                if renameID == company.id {
                                    field("Rename company", text: $renameCompanyName, focus: .renameCompanyName)
                                    field("Where to find them", text: $renameCompanyWhere, focus: .renameCompanyWhere)
                                    field("Company phone", text: $renameCompanyPhone, focus: .renameCompanyPhone)
                                        .keyboardType(.numbersAndPunctuation)
                                    Button("Save company") { Task {
                                        localMessage = await flow.edit(SetupEditing.editCompany(id: company.id, name: renameCompanyName, whereToFind: renameCompanyWhere, phone: renameCompanyPhone, in: flow.setup))
                                        if localMessage == nil { renameID = nil; renameCompanyName = ""; renameCompanyWhere = ""; renameCompanyPhone = "" }
                                    } }
                                }
                            }.padding(.vertical, 4)
                        }
                        field("Company name", text: $addCompanyName, focus: .addCompanyName)
                        field("Where to find them", text: $addCompanyWhere, focus: .addCompanyWhere)
                        field("Company phone", text: $addCompanyPhone, focus: .addCompanyPhone)
                            .keyboardType(.numbersAndPunctuation)
                        Text("Visitors see it when nobody answers. Use the business number, not a person's.").lookFont(.small)
                        Button("Add company") {
                            focused = nil
                            let name = addCompanyName, whereToFind = addCompanyWhere, phone = addCompanyPhone
                            Task { localMessage = await flow.edit(SetupEditing.addCompany(id: UUID().uuidString.lowercased(), name: name, whereToFind: whereToFind, phone: phone, to: flow.setup)); if localMessage == nil { addCompanyName = ""; addCompanyWhere = ""; addCompanyPhone = "" } }
                        }.buttonStyle(SetupSecondaryButtonStyle(fillsWidth: true))
                        if let outcome = flow.lastTestOutcome { Text(outcome == .rang ? "It rang." : "The bell did not ring.").lookFont(.small) }
                        }.disabled(flow.mode.isReadOnly(.companies))
                    }
                    section("Bell") {
                        Text("How long the bell rings").lookFont(.body)
                        Picker("How long the bell rings", selection: Binding(
                            get: { flow.setup.ringSeconds },
                            set: { seconds in
                                Task {
                                    let saved = await flow.setRingSeconds(seconds)
                                    localMessage = saved ? nil : flow.message
                                }
                            }
                        )) {
                            ForEach([3, 5, 10], id: \.self) { seconds in
                                Text("\(seconds) seconds").tag(seconds)
                            }
                        }
                        .pickerStyle(.segmented)
                        .accessibilityLabel("How long the bell rings")
                    }
                    section("Opening hours and closed dates") {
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
                    }.disabled(flow.mode.isReadOnly(.hours))
                    section("Change PIN") {
                        SecureField("New 6-number PIN", text: $newPIN).keyboardType(.numbersAndPunctuation).textContentType(.oneTimeCode).focused($focused, equals: .newPIN).submitLabel(.next).onSubmit { focused = .confirmPIN }.privacySensitive().onChange(of: newPIN) { _, _ in flow.touch() }
                        SecureField("Type the PIN again", text: $confirmPIN).keyboardType(.numbersAndPunctuation).textContentType(.oneTimeCode).focused($focused, equals: .confirmPIN).submitLabel(.done).onSubmit { focused = nil }.privacySensitive().onChange(of: confirmPIN) { _, _ in flow.touch() }
                        Button("Change PIN") { focused = nil; let a = newPIN, b = confirmPIN; newPIN = ""; confirmPIN = ""; Task { localMessage = await flow.changePIN(a, confirmation: b) } }
                            .buttonStyle(SetupSecondaryButtonStyle(fillsWidth: true))
                    }
                    SettingsCheckEverything(
                        theme: Theme(hex: flow.setup.color),
                        timeZone: flow.setup.timeZone,
                        makeModel: makeSelfCheck,
                        onTouch: { flow.touch() }
                    )
                    if flow.mode == .connected {
                        Button("Disconnect from this system") { confirmsDisconnect = true }
                            .buttonStyle(SetupSecondaryButtonStyle(fillsWidth: true))
                    } else {
                        Button("Connect it to a system", action: onConnect)
                            .buttonStyle(SetupSecondaryButtonStyle(fillsWidth: true))
                    }
                    if let message = flow.message ?? localMessage { Text(message).lookFont(.body).foregroundStyle(Look.secondText) }
                    Button("Done", action: onDone).buttonStyle(SetupPrimaryButtonStyle(theme: Theme(hex: flow.setup.color)))
                    SettingsVersionLine()
                }
            }
            .padding(Look.blockPadding)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let title = settingsNextField == nil ? (focused == nil ? nil : "Done") : "Next" {
                KeyboardNavigationBar(title: title) {
                    focused = settingsNextField
                }
            }
        }
        .background(Look.background.ignoresSafeArea())
        .simultaneousGesture(DragGesture(minimumDistance: 0).onEnded { _ in flow.touch() })
        .alert(companyToRemove.map { "Remove \($0.name)?" } ?? "Remove company?", isPresented: Binding(get: { companyToRemove != nil }, set: { if !$0 { companyToRemove = nil } })) {
            Button("Remove", role: .destructive) {
                guard let company = companyToRemove else { return }
                companyToRemove = nil
                Task { localMessage = await flow.edit(SetupEditing.removeCompany(id: company.id, from: flow.setup)) }
            }
            Button("Cancel", role: .cancel) { companyToRemove = nil }
        }
        .alert("Disconnect from this system?", isPresented: $confirmsDisconnect) {
            Button("Disconnect", role: .destructive) { onDisconnect() }
            Button("Cancel", role: .cancel) { confirmsDisconnect = false }
        } message: {
            Text("This iPad will return to its own front door if it has one.")
        }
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
                if flow.checkIdle() { onDone(); break }
                await flow.refreshWait()
            }
        }
    }

    private func findBells() {
        let email = bellEmail.trimmingCharacters(in: .whitespacesAndNewlines)
        let password = bellPassword
        bellEmail = ""
        bellPassword = ""
        let account = TapoAccount(email: email, password: password)
        Task { await flow.findBells(account: account) }
    }

    private var isWaiting: Bool { if case .waiting = flow.gate { true } else { false } }
    private var settingsNextField: Field? {
        switch focused {
        case .buildingName: return .welcome
        case .welcome: return .notice
        case .addCompanyName: return .addCompanyWhere
        case .addCompanyWhere: return .addCompanyPhone
        case .renameCompanyName: return .renameCompanyWhere
        case .renameCompanyWhere: return .renameCompanyPhone
        case .newPIN: return .confirmPIN
        case .notice, .addCompanyPhone, .renameCompanyPhone, .confirmPIN, .pinText, nil: return nil
        }
    }
    private func field(_ label: String, text: Binding<String>, focus: Field) -> some View {
        VStack(alignment: .leading) {
            Text(label).lookFont(.body)
            TextField("", text: text)
                .textInputAutocapitalization(.words)
                .focused($focused, equals: focus)
                .submitLabel(settingsNextField == nil ? .done : .next)
                .onSubmit { focused = settingsNextField }
                .accessibilityLabel(label)
                .onChange(of: text.wrappedValue) { _, _ in flow.touch() }
        }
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
