import SwiftUI
import FrontBellCore

/// The words and choices of the Bells page, kept apart from the view so they can be
/// tested without a screen. Main-actor bound because the bell words come from `SetupFlow`.
@MainActor
enum BellsPageLogic {
    static let ringLengths = [3, 5, 10]

    static func trimmedBellID(_ bellID: String?) -> String {
        (bellID ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func hasNoBell(_ company: Company) -> Bool {
        trimmedBellID(company.bellID).isEmpty
    }

    /// The words in a company's bell field: the bell's name when it has been found, "Saved
    /// bell" for a saved bell the app has not found yet, and "No bell yet" when it has none.
    static func bellLabel(company: Company, foundBells: [SetupBell]) -> String {
        let bellID = trimmedBellID(company.bellID)
        guard !bellID.isEmpty else { return SetupFlow.noBellText }
        if let found = foundBells.first(where: { $0.id == bellID }) { return found.name }
        return SetupFlow.savedBellText
    }

    /// The choices in a company's bell field: no bell, then each bell that was found. A bell
    /// another company uses cannot be taken and its second line says which company has it.
    static func choices(noBellTitle: String, bells: [SetupBellChoice]) -> [ChoiceMenuChoice] {
        var choices = [ChoiceMenuChoice(id: "", title: noBellTitle)]
        for bell in bells {
            if bell.isAvailable {
                choices.append(ChoiceMenuChoice(id: bell.id, title: bell.name))
            } else {
                let reason = bell.usedByCompanyName.map { "Used by \($0)" } ?? "Used by another company"
                choices.append(ChoiceMenuChoice(id: bell.id, title: bell.name, cannotTakeReason: reason))
            }
        }
        return choices
    }

    /// The choices for how long a bell rings, in seconds.
    static func ringChoices() -> [ChoiceMenuChoice] {
        ringLengths.map { ChoiceMenuChoice(id: String($0), title: "\($0) seconds") }
    }
}

/// Bells: which bell each company rings, how long a bell rings, and the bell account.
///
/// Each company's bell is chosen from the one shared choice menu, with a Test button on the
/// same row. How long a bell rings and the bell account come after the companies.
struct BellsPage: View {
    let context: SettingsPageContext

    @State private var localMessage: String?
    @State private var bellEmail = ""
    @State private var bellPassword = ""
    @FocusState private var bellFieldFocused: Bool
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var flow: SettingsFlow { context.flow }

    var body: some View {
        SettingsPageScaffold(
            context: context,
            page: .bells,
            subtitle: "Choose which bell rings for which company."
        ) {
            VStack(alignment: .leading, spacing: Look.sectionSpacing) {
                companyBells
                ringLength
                bellAccount
                if let message = flow.message ?? localMessage {
                    Text(message)
                        .lookFont(.body)
                        .foregroundStyle(Look.secondText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .onChange(of: bellFieldFocused) { _, value in context.pages.isTyping = value }
        .onDisappear { context.pages.isTyping = false }
    }

    // MARK: One row per company

    private var companyBells: some View {
        VStack(alignment: .leading, spacing: Look.fieldGroupSpacing) {
            if flow.mode.isReadOnly(.companies) {
                Text("The connected system decides which company has which bell. Change it there.")
                    .lookFont(.body)
                    .foregroundStyle(Look.secondText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !flow.setup.companies.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(flow.setup.companies.enumerated()), id: \.element.id) { pair in
                        if pair.offset > 0 {
                            Rectangle()
                                .fill(Look.cardBorder)
                                .frame(height: Look.borderWidth)
                        }
                        companyRow(pair.element)
                            .padding(Look.cardPadding)
                    }
                }
                .background(Look.card)
                .clipShape(RoundedRectangle(cornerRadius: Look.corner))
                .overlay(
                    RoundedRectangle(cornerRadius: Look.corner)
                        .strokeBorder(Look.cardBorder, lineWidth: Look.borderWidth)
                )
                .disabled(flow.mode.isReadOnly(.companies))
            }
            if let outcome = flow.lastTestOutcome {
                Text(outcome == .rang ? "It rang." : "The bell did not ring.")
                    .lookFont(.small)
                    .foregroundStyle(Look.secondText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder
    private func companyRow(_ company: Company) -> some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: Look.listSpacing) {
                companyInfo(company)
                bellChoice(company, fillsWidth: true)
                testButton(company)
            }
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: Look.listSpacing) {
                    companyInfo(company)
                    Spacer(minLength: Look.listSpacing)
                    HStack(alignment: .center, spacing: Look.listSpacing) {
                        bellChoice(company, fillsWidth: false)
                        testButton(company)
                    }
                }
                VStack(alignment: .leading, spacing: Look.listSpacing) {
                    companyInfo(company)
                    bellChoice(company, fillsWidth: true)
                    testButton(company)
                }
            }
        }
    }

    private func companyInfo(_ company: Company) -> some View {
        VStack(alignment: .leading, spacing: Look.cardContentSpacing) {
            Text(company.name)
                .lookFont(.listName)
                .foregroundStyle(Look.text)
                .fixedSize(horizontal: false, vertical: true)
            if BellsPageLogic.hasNoBell(company) {
                Text(SetupFlow.noBellText)
                    .lookFont(.smallBold)
                    .foregroundStyle(Look.text)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func bellChoice(_ company: Company, fillsWidth: Bool) -> some View {
        let bellID = BellsPageLogic.trimmedBellID(company.bellID)
        return ChoiceMenu(
            title: "Bell for \(company.name)",
            choices: BellsPageLogic.choices(
                noBellTitle: SetupFlow.noBellText,
                bells: flow.bellChoices(for: company.id)
            ),
            selection: Binding(
                get: { bellID.isEmpty ? nil : bellID },
                set: { picked in assignBell(picked, to: company) }
            ),
            displayValue: BellsPageLogic.bellLabel(company: company, foundBells: flow.foundBells),
            ownerHex: flow.setup.color,
            identifier: "bellChoice-\(company.id)",
            fillsWidth: fillsWidth
        )
    }

    private func testButton(_ company: Company) -> some View {
        Button("Test") { testBell(company) }
            .buttonStyle(SetupSecondaryButtonStyle())
            .disabled(BellsPageLogic.hasNoBell(company))
            .accessibilityLabel("Test bell for \(company.name)")
            .accessibilityIdentifier("testBell-\(company.id)")
    }

    private func assignBell(_ picked: String?, to company: Company) {
        let bellID = BellsPageLogic.trimmedBellID(picked)
        Task {
            localMessage = await flow.edit(
                SetupEditing.assignBell(bellID.isEmpty ? nil : bellID, to: company.id, in: flow.setup)
            )
        }
    }

    private func testBell(_ company: Company) {
        let id = BellsPageLogic.trimmedBellID(company.bellID)
        guard !id.isEmpty else { return }
        Task { await flow.testBell(id) }
    }

    // MARK: How long a bell rings

    private var ringLength: some View {
        VStack(alignment: .leading, spacing: Look.fieldGroupSpacing) {
            Text("How long a bell rings")
                .lookFont(.companyName)
                .foregroundStyle(Look.text)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            ChoiceMenu(
                title: "How long a bell rings",
                choices: BellsPageLogic.ringChoices(),
                selection: Binding(
                    get: { String(flow.setup.ringSeconds) },
                    set: { picked in
                        guard let seconds = picked.flatMap({ Int($0) }) else { return }
                        setRingSeconds(seconds)
                    }
                ),
                ownerHex: flow.setup.color,
                identifier: "ringLength"
            )
        }
    }

    private func setRingSeconds(_ seconds: Int) {
        Task {
            let saved = await flow.setRingSeconds(seconds)
            localMessage = saved ? nil : flow.message
        }
    }

    // MARK: Bell account

    private var bellAccount: some View {
        VStack(alignment: .leading, spacing: Look.fieldGroupSpacing) {
            Text("Bell account")
                .lookFont(.companyName)
                .foregroundStyle(Look.text)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            if flow.showsBellAccountFields {
                SetupLabeledField("Bell account email", focused: false) {
                    TextField("", text: $bellEmail)
                        .textContentType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.emailAddress)
                        .focused($bellFieldFocused)
                        .accessibilityLabel("Bell account email")
                        .onChange(of: bellEmail) { _, _ in context.pages.touch(flow) }
                }
                SetupLabeledField("Bell account password", focused: false) {
                    SecureField("", text: $bellPassword)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .privacySensitive()
                        .focused($bellFieldFocused)
                        .accessibilityLabel("Bell account password")
                        .onChange(of: bellPassword) { _, _ in context.pages.touch(flow) }
                }
                Button("Find bells") { findBells() }
                    .buttonStyle(SetupPrimaryButtonStyle(theme: context.theme))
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
                    .buttonStyle(SetupPrimaryButtonStyle(theme: context.theme))
            }
            if let problem = flow.bellProblem {
                Text(problem.message).lookFont(.small)
                if let message = flow.bellAccountKeptMessage { Text(message).lookFont(.small) }
            }
            if flow.mode == .connected { FoundBellsList(bells: flow.foundBells) }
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
}
