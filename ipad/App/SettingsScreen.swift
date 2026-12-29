import SwiftUI
import FrontBellCore

struct SettingsScreen: View {
    let flow: SettingsFlow
    let onDone: () -> Void
    @State private var pinText = ""
    @State private var name = ""
    @State private var color = ""
    @State private var welcome = ""
    @State private var notice = ""
    @State private var newPIN = ""
    @State private var confirmPIN = ""
    @State private var localMessage: String?
    @State private var companyName = ""
    @State private var companyWhere = ""
    @State private var zone = ""
    @State private var closedDate = ""
    @State private var renameID: String?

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
                        field("Owner colour", text: $color)
                        field("Welcome words", text: $welcome)
                        field("Notice", text: $notice)
                        field("Time zone", text: $zone)
                        Button("Save name and look") { Task { _ = await flow.edit { $0.buildingName = name; $0.color = color; $0.welcome = welcome.isEmpty ? nil : welcome; $0.notice = notice.isEmpty ? nil : notice; $0.timeZone = zone } } }
                            .buttonStyle(SetupSecondaryButtonStyle(fillsWidth: true))
                    }
                    section("Companies and bells") {
                        Button("Find bells") { Task { await flow.findBells() } }.buttonStyle(SetupSecondaryButtonStyle(fillsWidth: true))
                        if let problem = flow.bellProblem { Text(problem.message).lookFont(.small) }
                        ForEach(flow.setup.companies) { company in
                            VStack(alignment: .leading, spacing: Look.listSpacing) {
                                Text(company.name).lookFont(.body)
                                Text(company.whereToFind ?? "No location set").lookFont(.small)
                                Menu {
                                    Button(SetupFlow.noBellText) { Task { _ = await flow.edit(SetupEditing.assignBell(nil, to: company.id, in: flow.setup)) } }
                                    ForEach(flow.bellChoices(for: company.id)) { choice in
                                        Button(choice.name) { Task { _ = await flow.edit(SetupEditing.assignBell(choice.id, to: company.id, in: flow.setup)) } }.disabled(!choice.isAvailable)
                                    }
                                } label: { Text(company.bellID.flatMap { id in flow.foundBells.first(where: { $0.id == id })?.name } ?? SetupFlow.noBellText) }
                                HStack {
                                    Button("Rename") { companyName = company.name; renameID = company.id }
                                    Button("Test bell") { if let id = company.bellID { Task { await flow.testBell(id) } } }.disabled(company.bellID == nil)
                                    Button("Remove") { Task { _ = await flow.edit(SetupEditing.removeCompany(id: company.id, from: flow.setup)) } }
                                }
                                if renameID == company.id {
                                    field("Company name", text: $companyName)
                                    field("Where to find them", text: $companyWhere)
                                    Button("Save company") { Task {
                                        localMessage = await flow.edit(SetupEditing.renameCompany(id: company.id, to: companyName, in: flow.setup))
                                        if localMessage == nil { localMessage = await flow.edit(SetupEditing.setWhereToFind(companyWhere, for: company.id, in: flow.setup)) }
                                        renameID = nil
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
                        ForEach(Array(flow.setup.hours.enumerated()), id: \.offset) { _, hours in
                            HStack {
                                Text("\(hours.day.rawValue) \(hours.from) to \(hours.to)").lookFont(.body)
                                Button("Remove") { let index = flow.setup.hours.firstIndex(of: hours) ?? 0; Task { _ = await flow.edit(SetupEditing.removeHours(at: index, from: flow.setup)) } }
                            }
                        }
                        ForEach(SetupFlow.offeredWeekdays, id: \.day) { hours in
                            Button("Add \(hours.day.rawValue), 9:00 to 17:00") { Task { _ = await flow.edit(SetupEditing.addHours(day: hours.day, from: hours.from, to: hours.to, to: flow.setup)) } }
                        }
                        field("Closed date (YYYY-MM-DD)", text: $closedDate)
                        Button("Add closed date") { Task { localMessage = await flow.edit(SetupEditing.addClosedDate(closedDate, to: flow.setup)); if localMessage == nil { closedDate = "" } } }
                        ForEach(flow.setup.closedDates, id: \.self) { date in
                            HStack { Text(date).lookFont(.body); Button("Remove") { Task { _ = await flow.edit(SetupEditing.removeClosedDate(date, from: flow.setup)) } } }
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
        .task {
            await flow.refreshWait()
            name = flow.setup.buildingName; color = flow.setup.color ?? OwnSetup.defaultColor
            welcome = flow.setup.welcome ?? ""; notice = flow.setup.notice ?? ""; zone = flow.setup.timeZone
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
}
