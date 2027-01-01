import SwiftUI
import FrontBellCore

/// Bells: the bell account, which bell each company rings, and how long a bell rings.
struct BellsPage: View {
    let context: SettingsPageContext

    @State private var localMessage: String?
    @State private var bellEmail = ""
    @State private var bellPassword = ""
    @FocusState private var bellFieldFocused: Bool

    private var flow: SettingsFlow { context.flow }

    var body: some View {
        SettingsPageScaffold(
            context: context,
            page: .bells
        ) {
            VStack(alignment: .leading, spacing: Look.sectionSpacing) {
                VStack(alignment: .leading, spacing: Look.fieldGroupSpacing) {
                    if flow.showsBellAccountFields {
                        SetupLabeledField("Bell account email", focused: false) {
                            TextField("", text: $bellEmail)
                                .textContentType(.emailAddress)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .keyboardType(.emailAddress)
                                .focused($bellFieldFocused)
                                .accessibilityLabel("Bell account email")
                                .onChange(of: bellEmail) { _, _ in flow.touch() }
                        }
                        SetupLabeledField("Bell account password", focused: false) {
                            SecureField("", text: $bellPassword)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .privacySensitive()
                                .focused($bellFieldFocused)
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
                }
                VStack(alignment: .leading, spacing: Look.fieldGroupSpacing) {
                    Text("Bell")
                        .lookFont(.companyName)
                        .accessibilityAddTraits(.isHeader)
                    Group {
                        ForEach(flow.setup.companies) { company in
                            let choices = flow.bellChoices(for: company.id)
                            VStack(alignment: .leading, spacing: Look.listSpacing) {
                                Text(company.name).lookFont(.body)
                                Menu {
                                    Button(SetupFlow.noBellText) { Task { localMessage = await flow.edit(SetupEditing.assignBell(nil, to: company.id, in: flow.setup)) } }
                                    ForEach(choices) { choice in
                                        Button(choice.name) { Task { localMessage = await flow.edit(SetupEditing.assignBell(choice.id, to: company.id, in: flow.setup)) } }.disabled(!choice.isAvailable)
                                    }
                                } label: { Text(company.bellID.flatMap { id in flow.foundBells.first(where: { $0.id == id })?.name } ?? SetupFlow.noBellText) }
                                HStack {
                                    Button("Test bell") { if let id = company.bellID { Task { await flow.testBell(id) } } }.disabled(company.bellID == nil)
                                }
                            }.padding(.vertical, 4)
                        }
                        if let outcome = flow.lastTestOutcome { Text(outcome == .rang ? "It rang." : "The bell did not ring.").lookFont(.small) }
                    }
                    .disabled(flow.mode.isReadOnly(.companies))
                }
                VStack(alignment: .leading, spacing: Look.fieldGroupSpacing) {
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
                if let message = flow.message ?? localMessage {
                    Text(message).lookFont(.body).foregroundStyle(Look.secondText)
                }
            }
        }
        .onChange(of: bellFieldFocused) { _, value in context.pages.isTyping = value }
        .onDisappear { context.pages.isTyping = false }
    }

    private func findBells() {
        let email = bellEmail.trimmingCharacters(in: .whitespacesAndNewlines)
        let password = bellPassword
        bellEmail = ""
        bellPassword = ""
        let account = TapoAccount(email: email, password: password)
        Task { await flow.findBells(account: account) }
    }
}
