import SwiftUI
import FrontBellCore

/// Step 2: find and test the bells, then add the companies and choose their bells.
struct SetupBellsCompaniesView: View {
    static let title = "Companies and bells"

    let flow: SetupFlow

    private enum Field: Hashable {
        case email
        case password
        case companyName
        case companyWhere
        case companyPhone
        case rename
    }

    @FocusState private var focused: Field?
    @State private var email = ""
    @State private var password = ""
    @State private var companyName = ""
    @State private var companyWhere = ""
    @State private var companyPhone = ""
    @State private var selectedNewBellID: String?
    @State private var renamingID: String?
    @State private var renameText = ""
    @State private var companyToRemove: Company?
    @State private var actionMessage: String?

    var body: some View {
        SetupPage(
            title: Self.title,
            subtitle: "Step 2 of 3",
            keyboardButton: keyboardButton,
            keyboardAction: {
                switch focused {
                case .email: focused = .password
                case .companyName: focused = .companyWhere
                case .companyWhere: focused = .companyPhone
                case .password, .companyPhone, .rename, nil: focused = nil
                }
            }
        ) {
            VStack(alignment: .leading, spacing: Look.sectionSpacing) {
                bellsSection
                companiesSection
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
                Button("Continue") { Task { await flow.advance() } }
                    .buttonStyle(SetupPrimaryButtonStyle(theme: Theme(hex: flow.setup.color)))
                    .disabled(!flow.canContinue(from: .companiesAndBells))
            }
        }
        .alert(
            "Remove \(companyToRemove?.name ?? "company")?",
            isPresented: Binding(
                get: { companyToRemove != nil },
                set: { if !$0 { companyToRemove = nil } }
            )
        ) {
            Button("Remove", role: .destructive) {
                if let company = companyToRemove {
                    if let problem = flow.removeCompany(id: company.id) {
                        actionMessage = problem.message
                    } else {
                        actionMessage = nil
                    }
                }
                companyToRemove = nil
            }
            Button("Cancel", role: .cancel) {
                companyToRemove = nil
            }
        } message: {
            Text("Their bell can be used by another company.")
        }
    }

    // MARK: Your bells

    @ViewBuilder
    private var bellsSection: some View {
        VStack(alignment: .leading, spacing: Look.fieldGroupSpacing) {
            Text("Your bells")
                .lookFont(.companyName)
                .foregroundStyle(Look.text)
                .accessibilityAddTraits(.isHeader)

            if flow.bellsSkipped {
                SetupMessageText(text: "You can add bells later.")
                Button("Show bells") { flow.showBells() }
                    .buttonStyle(SetupSecondaryButtonStyle(fillsWidth: true))
            } else {
                Text("Use a bell account made only for the bells.")
                    .lookFont(.body)
                    .foregroundStyle(Look.secondText)
                    .fixedSize(horizontal: false, vertical: true)

                SetupLabeledField("Bell account email", focused: focused == .email) {
                    TextField("", text: $email)
                        .textContentType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.emailAddress)
                        .focused($focused, equals: .email)
                        .submitLabel(.next)
                        .onSubmit { focused = .password }
                        .accessibilityLabel("Bell account email")
                }

                SetupLabeledField("Bell account password", focused: focused == .password) {
                    SecureField("", text: $password)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($focused, equals: .password)
                        .submitLabel(.done)
                        .onSubmit { focused = nil }
                        .privacySensitive()
                        .accessibilityLabel("Bell account password")
                }

                Button {
                    findBells()
                } label: {
                    Text(flow.isFindingBells ? "Looking for bells…" : "Find bells")
                }
                .buttonStyle(SetupPrimaryButtonStyle(theme: Theme(hex: flow.setup.color)))
                .disabled(flow.isFindingBells || trimmedEmail.isEmpty || password.isEmpty)
                .accessibilityLabel(flow.isFindingBells ? "Looking for bells…" : "Find bells")

                if let problem = flow.bellProblem {
                    SetupMessageText(text: problem.message)
                }

                if !flow.foundBells.isEmpty {
                    foundBellsList
                }

                Button("Skip bells for now") { flow.skipBellsForNow() }
                    .buttonStyle(SetupSecondaryButtonStyle(fillsWidth: true))
            }
        }
    }

    private var foundBellsList: some View {
        LazyVStack(alignment: .leading, spacing: Look.listSpacing) {
            ForEach(flow.foundBells) { bell in
                VStack(alignment: .leading, spacing: Look.cardContentSpacing) {
                    HStack(alignment: .center, spacing: Look.listSpacing) {
                        Text(bell.name)
                            .lookFont(.listName)
                            .foregroundStyle(Look.text)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: Look.listSpacing)
                        Button("Test") {
                            Task { _ = await flow.testBell(bell.id) }
                        }
                        .buttonStyle(SetupSecondaryButtonStyle())
                        .disabled(flow.testingBellID != nil)
                        .accessibilityLabel("Test \(bell.name)")
                    }
                    if flow.testingBellID == bell.id {
                        Text("Ringing \(bell.name)…")
                            .lookFont(.small)
                            .foregroundStyle(Look.secondText)
                    } else if flow.lastTestedBellID == bell.id, let outcome = flow.lastTestOutcome {
                        Text(testOutcomeText(outcome))
                            .lookFont(.small)
                            .foregroundStyle(Look.secondText)
                    }
                }
                .padding(Look.cardPadding)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Look.card)
                .clipShape(RoundedRectangle(cornerRadius: Look.corner))
                .overlay(
                    RoundedRectangle(cornerRadius: Look.corner)
                        .strokeBorder(Look.cardBorder, lineWidth: Look.borderWidth)
                )
            }
        }
    }

    private func testOutcomeText(_ outcome: BellOutcome) -> String {
        switch outcome {
        case .rang: return "It rang."
        case .failed: return "The bell did not ring."
        case .none: return "No bell answered."
        }
    }

    // MARK: Companies

    @ViewBuilder
    private var companiesSection: some View {
        VStack(alignment: .leading, spacing: Look.fieldGroupSpacing) {
            Text("Companies")
                .lookFont(.companyName)
                .foregroundStyle(Look.text)
                .accessibilityAddTraits(.isHeader)

            if flow.setup.companies.isEmpty {
                SetupMessageText(text: "Add the companies visitors can choose.")
            } else {
                LazyVStack(alignment: .leading, spacing: Look.listSpacing) {
                    ForEach(flow.setup.companies) { company in
                        companyRow(company)
                    }
                }
            }

            VStack(alignment: .leading, spacing: Look.fieldGroupSpacing) {
                Text("Add a company")
                    .lookFont(.listName)
                    .foregroundStyle(Look.text)
                    .accessibilityAddTraits(.isHeader)

                SetupLabeledField("Company name (needed)", focused: focused == .companyName) {
                    TextField("", text: $companyName)
                        .textInputAutocapitalization(.words)
                        .autocorrectionDisabled()
                        .focused($focused, equals: .companyName)
                        .submitLabel(.next)
                        .onSubmit { focused = .companyWhere }
                        .accessibilityLabel("Company name (needed)")
                }

                SetupLabeledField("Where to find them", focused: focused == .companyWhere) {
                    TextField("", text: $companyWhere)
                        .textInputAutocapitalization(.words)
                        .autocorrectionDisabled()
                        .focused($focused, equals: .companyWhere)
                        .submitLabel(.next)
                        .onSubmit { focused = .companyPhone }
                        .accessibilityLabel("Where to find them")
                }

                SetupLabeledField("Company phone", focused: focused == .companyPhone) {
                    TextField("", text: $companyPhone)
                        .keyboardType(.numbersAndPunctuation)
                        .autocorrectionDisabled()
                        .focused($focused, equals: .companyPhone)
                        .submitLabel(.done)
                        .onSubmit { focused = nil }
                        .accessibilityLabel("Company phone")
                }
                Text("Visitors see it when nobody answers. Use the business number, not a person's.")
                    .lookFont(.small)
                    .foregroundStyle(Look.secondText)
                    .fixedSize(horizontal: false, vertical: true)

                VStack(alignment: .leading, spacing: Look.detailsFieldSpacing) {
                    Text("Bell for this company")
                        .lookFont(.body)
                        .foregroundStyle(Look.text)
                        .accessibilityHidden(true)
                    Menu {
                        Button(SetupFlow.noBellText) { selectedNewBellID = nil }
                        ForEach(flow.bellChoices(for: "new-company")) { choice in
                            Button(choiceTitle(choice)) { selectedNewBellID = choice.id }
                                .disabled(!choice.isAvailable)
                        }
                    } label: {
                        SetupMenuLabel(title: selectedNewBellName)
                    }
                    .accessibilityLabel("Bell for this company")
                    .accessibilityValue(selectedNewBellName)
                }

                Button("Add company") { addCompany() }
                    .buttonStyle(SetupSecondaryButtonStyle(fillsWidth: true))
                    .disabled(trimmedCompanyName.isEmpty)
            }

            if let actionMessage {
                SetupMessageText(text: actionMessage)
            }
        }
    }

    @ViewBuilder
    private func companyRow(_ company: Company) -> some View {
        let bellLabel = flow.companyBellLabel(company)
        VStack(alignment: .leading, spacing: Look.cardContentSpacing) {
            if renamingID == company.id {
                SetupLabeledField("Rename company", focused: focused == .rename) {
                    TextField("", text: $renameText)
                        .textInputAutocapitalization(.words)
                        .autocorrectionDisabled()
                        .focused($focused, equals: .rename)
                        .submitLabel(.done)
                        .onSubmit { focused = nil }
                        .accessibilityLabel("Rename company")
                }
                HStack(spacing: Look.listSpacing) {
                    Button("Save") { saveRename(company) }
                        .buttonStyle(SetupPrimaryButtonStyle(theme: Theme(hex: flow.setup.color)))
                    Button("Cancel") { cancelRename() }
                        .buttonStyle(SetupSecondaryButtonStyle())
                }
            } else {
                Text(company.name)
                    .lookFont(.listName)
                    .foregroundStyle(Look.text)
                    .fixedSize(horizontal: false, vertical: true)
                if let whereToFind = company.whereToFind, !whereToFind.isEmpty {
                    Text(whereToFind)
                        .lookFont(.body)
                        .foregroundStyle(Look.secondText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let phone = company.phoneToShow {
                    Text(phone)
                        .lookFont(.body)
                        .foregroundStyle(Look.secondText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text(bellLabel)
                    .lookFont(.body)
                    .foregroundStyle(Look.text)
                    .fixedSize(horizontal: false, vertical: true)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: Look.listSpacing) { companyActions(company, bellLabel: bellLabel) }
                    VStack(alignment: .leading, spacing: Look.listSpacing) { companyActions(company, bellLabel: bellLabel) }
                }
            }
        }
        .padding(Look.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Look.card)
        .clipShape(RoundedRectangle(cornerRadius: Look.corner))
        .overlay(
            RoundedRectangle(cornerRadius: Look.corner)
                .strokeBorder(Look.cardBorder, lineWidth: Look.borderWidth)
        )
    }

    @ViewBuilder
    private func companyActions(_ company: Company, bellLabel: String) -> some View {
        Menu {
            Button(SetupFlow.noBellText) { assignBell(nil, to: company) }
            ForEach(flow.bellChoices(for: company.id)) { choice in
                Button(choiceTitle(choice)) { assignBell(choice.id, to: company) }
                    .disabled(!choice.isAvailable)
            }
        } label: {
            SetupMenuLabel(title: bellLabel == SetupFlow.noBellText ? "Choose bell" : bellLabel)
        }
        .accessibilityLabel("Choose bell for \(company.name)")
        .accessibilityValue(bellLabel)

        Button("Rename") {
            renamingID = company.id
            renameText = company.name
            actionMessage = nil
            focused = .rename
        }
        .buttonStyle(SetupSecondaryButtonStyle())

        Button("Remove") {
            actionMessage = nil
            companyToRemove = company
        }
        .buttonStyle(SetupSecondaryButtonStyle())
    }

    // MARK: Actions

    private var keyboardButton: String? {
        switch focused {
        case nil: return nil
        case .email, .companyName, .companyWhere: return "Next"
        case .password, .companyPhone, .rename: return "Done"
        }
    }

    private var trimmedEmail: String {
        email.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var trimmedCompanyName: String {
        companyName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var selectedNewBellName: String {
        guard let selectedNewBellID else { return SetupFlow.noBellText }
        return flow.foundBells.first { $0.id == selectedNewBellID }?.name ?? SetupFlow.noBellText
    }

    private func choiceTitle(_ choice: SetupBellChoice) -> String {
        if let usedBy = choice.usedByCompanyName {
            return "\(choice.name) (used by \(usedBy))"
        }
        return choice.name
    }

    private func findBells() {
        let account = TapoAccount(email: trimmedEmail, password: password)
        // The password leaves the screen and this code as soon as Find bells is tapped.
        password = ""
        focused = nil
        Task {
            await flow.findBells(account: account)
        }
    }

    private func addCompany() {
        focused = nil
        let problem = flow.addCompany(
            name: trimmedCompanyName,
            whereToFind: companyWhere.trimmingCharacters(in: .whitespacesAndNewlines),
            phone: companyPhone,
            bellID: selectedNewBellID
        )
        actionMessage = problem?.message
        if problem == nil {
            companyName = ""
            companyWhere = ""
            companyPhone = ""
            selectedNewBellID = nil
        }
    }

    private func saveRename(_ company: Company) {
        if let problem = flow.renameCompany(id: company.id, to: renameText) {
            actionMessage = problem.message
        } else {
            actionMessage = nil
            renamingID = nil
            focused = nil
        }
    }

    private func cancelRename() {
        renamingID = nil
        renameText = ""
        focused = nil
    }

    private func assignBell(_ bellID: String?, to company: Company) {
        if let problem = flow.assignBell(bellID, to: company.id) {
            actionMessage = problem.message
        } else {
            actionMessage = nil
        }
    }
}
