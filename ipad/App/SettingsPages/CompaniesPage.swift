import SwiftUI
import FrontBellCore

/// The rules of the Companies page's form, kept apart from the view so they can be tested
/// without a screen.
enum CompaniesPageLogic {
    /// The words in the company form, trimmed the way they are saved.
    struct Words: Equatable, Sendable {
        let name: String
        let whereToFind: String
        let phone: String
    }

    static let empty = Words(name: "", whereToFind: "", phone: "")

    static func words(name: String, whereToFind: String, phone: String) -> Words {
        Words(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines),
            whereToFind: whereToFind.trimmingCharacters(in: .whitespacesAndNewlines),
            phone: phone.trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }

    /// True when the form holds something to save: a new company with any words typed, or a
    /// saved company whose words differ from what is saved.
    static func hasChanges(words: Words, comparedTo saved: Company?) -> Bool {
        guard let saved else { return words != empty }
        return words.name != saved.name
            || words.whereToFind != (saved.whereToFind ?? "")
            || words.phone != (saved.phone ?? "")
    }
}

/// Companies: the companies in the building, their location and business number.
///
/// One company is changed at a time: "Edit" opens its fields in its own row, and "Add a
/// company" opens an empty form at the end of the list. Every change is saved at once,
/// and typed text is saved on Done, on leaving the field, on choosing another row and on
/// leaving the page.
struct CompaniesPage: View {
    private enum Field: Hashable {
        case name, whereToFind, phone
    }

    /// What one save is made of: the company it belongs to and the words in the form.
    private struct Values {
        let id: String
        let isDraft: Bool
        let name: String
        let whereToFind: String
        let phone: String
    }

    let context: SettingsPageContext

    @State private var localMessage: String?
    /// The company whose row is open for changing. Nil while a new company is being added.
    @State private var editingID: String?
    /// True while the empty form at the end of the list is open.
    @State private var adding = false
    /// The id of the new company, made when its form opens so every save knows it.
    @State private var draftID: String?
    @State private var editName = ""
    @State private var editWhere = ""
    @State private var editPhone = ""
    @State private var companyToRemove: Company?
    /// Bumped whenever the open form changes, so a save that finishes later cannot close
    /// or write a message over a different form.
    @State private var session = 0
    /// True when Done has already asked for the text to be saved.
    @State private var skipFocusSave = false
    /// The save the open form is waiting on, so Settings can wait for it before it closes.
    @State private var pendingSave: Task<Void, Never>?
    @FocusState private var focused: Field?

    private var flow: SettingsFlow { context.flow }

    private var isEditing: Bool { adding || editingID != nil }

    private var nextField: Field? {
        switch focused {
        case .name: return .whereToFind
        case .whereToFind: return .phone
        case .phone, nil: return nil
        }
    }

    private var keyboardButton: String? {
        guard focused != nil else { return nil }
        return nextField == nil ? "Done" : "Next"
    }

    /// The company the open form belongs to, once it is in the saved setup.
    private var savedCompany: Company? {
        let id = adding ? draftID : editingID
        guard let id else { return nil }
        return flow.setup.companies.first { $0.id == id }
    }

    /// The companies shown in the list. A new company joins the list once its form closes.
    private var listedCompanies: [Company] {
        guard adding, let draftID else { return flow.setup.companies }
        return flow.setup.companies.filter { $0.id != draftID }
    }

    var body: some View {
        SettingsPageScaffold(
            context: context,
            page: .companies,
            subtitle: "Choose Edit to change a company.",
            keyboardButton: keyboardButton,
            keyboardAction: { focused = nextField }
        ) {
            VStack(alignment: .leading, spacing: Look.sectionSpacing) {
                if flow.mode.isReadOnly(.companies) {
                    Text("Companies come from the connected system. Change them there.")
                        .lookFont(.body)
                        .foregroundStyle(Look.secondText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if !listedCompanies.isEmpty {
                    list
                }
                if adding {
                    card {
                        editor
                    }
                }
                Button("Add a company") { startAdding() }
                    .buttonStyle(SetupSecondaryButtonStyle(fillsWidth: true))
                    .accessibilityIdentifier("addCompany")
                if let message = flow.message ?? localMessage {
                    Text(message)
                        .lookFont(.body)
                        .foregroundStyle(Look.secondText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .disabled(flow.mode.isReadOnly(.companies))
        }
        .onChange(of: focused) { old, value in
            context.pages.isTyping = value != nil
            guard old != nil, old != value else { return }
            if skipFocusSave {
                skipFocusSave = false
            } else if isEditing {
                saveOpenEditor(closeOnSuccess: false)
            }
        }
        .onChange(of: context.pages.selectedPage) { _, page in
            if page != .companies { leavePage() }
        }
        .onDisappear {
            context.pages.isTyping = false
            leavePage()
        }
        .task {
            context.pages.setSaveHook(for: .companies) { await saveBeforeClosing() }
        }
        .alert(companyToRemove.map { "Remove \($0.name)?" } ?? "Remove company?", isPresented: Binding(get: { companyToRemove != nil }, set: { if !$0 { companyToRemove = nil } })) {
            Button("Remove", role: .destructive) {
                guard let company = companyToRemove else { return }
                companyToRemove = nil
                if editingID == company.id || (adding && draftID == company.id) {
                    closeEditor()
                }
                Task { localMessage = await flow.edit(SetupEditing.removeCompany(id: company.id, from: flow.setup)) }
            }
            Button("Cancel", role: .cancel) { companyToRemove = nil }
        }
    }

    // MARK: The list

    private var list: some View {
        VStack(spacing: 0) {
            ForEach(Array(listedCompanies.enumerated()), id: \.element.id) { pair in
                if pair.offset > 0 {
                    Rectangle()
                        .fill(Look.cardBorder)
                        .frame(height: Look.borderWidth)
                }
                row(pair.element)
                    .padding(Look.cardPadding)
            }
        }
        .background(Look.card)
        .clipShape(RoundedRectangle(cornerRadius: Look.corner))
        .overlay(
            RoundedRectangle(cornerRadius: Look.corner)
                .strokeBorder(Look.cardBorder, lineWidth: Look.borderWidth)
        )
    }

    @ViewBuilder
    private func row(_ company: Company) -> some View {
        if editingID == company.id {
            editor
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: Look.listSpacing) {
                    companyInfo(company)
                    Spacer(minLength: Look.listSpacing)
                    editButton(company)
                }
                VStack(alignment: .leading, spacing: Look.listSpacing) {
                    companyInfo(company)
                    editButton(company)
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
            Text(company.whereToFind ?? "No location set")
                .lookFont(.small)
                .foregroundStyle(Look.secondText)
                .fixedSize(horizontal: false, vertical: true)
            if let phone = company.phoneToShow {
                Text(phone)
                    .lookFont(.small)
                    .foregroundStyle(Look.secondText)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func editButton(_ company: Company) -> some View {
        Button("Edit") { openEditor(company) }
            .buttonStyle(SetupSecondaryButtonStyle())
            .accessibilityLabel("Edit \(company.name)")
            .accessibilityIdentifier("editCompany-\(company.id)")
    }

    private func card<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .padding(Look.cardPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Look.card)
            .clipShape(RoundedRectangle(cornerRadius: Look.corner))
            .overlay(
                RoundedRectangle(cornerRadius: Look.corner)
                    .strokeBorder(Look.cardBorder, lineWidth: Look.borderWidth)
            )
    }

    // MARK: One company's fields

    private var editor: some View {
        VStack(alignment: .leading, spacing: Look.fieldGroupSpacing) {
            field("Company name", text: $editName, focus: .name)
            field("Where to find them", text: $editWhere, focus: .whereToFind)
            VStack(alignment: .leading) {
                Text("Company phone").lookFont(.body)
                TextField("", text: $editPhone)
                    .textInputAutocapitalization(.words)
                    .keyboardType(.numbersAndPunctuation)
                    .textContentType(.telephoneNumber)
                    .focused($focused, equals: .phone)
                    .submitLabel(nextField == nil ? .done : .next)
                    .onSubmit { focused = nextField }
                    .accessibilityLabel("Company phone")
                    .onChange(of: editPhone) { _, _ in context.pages.touch(flow) }
            }
            Text("Visitors see it when nobody answers. Use the business number, not a person's.")
                .lookFont(.small)
                .foregroundStyle(Look.secondText)
                .fixedSize(horizontal: false, vertical: true)
            SetupFooter {
                Button("Remove") { removeTapped() }
                    .buttonStyle(SetupSecondaryButtonStyle(fillsWidth: true))
                    .accessibilityIdentifier("removeCompany")
            } trailing: {
                Button("Done") { doneTapped() }
                    .buttonStyle(SetupPrimaryButtonStyle(theme: context.theme))
                    .accessibilityIdentifier("companyDone")
            }
        }
    }

    private func field(_ label: String, text: Binding<String>, focus: Field) -> some View {
        VStack(alignment: .leading) {
            Text(label).lookFont(.body)
            TextField("", text: text)
                .textInputAutocapitalization(.words)
                .focused($focused, equals: focus)
                .submitLabel(nextField == nil ? .done : .next)
                .onSubmit { focused = nextField }
                .accessibilityLabel(label)
                .onChange(of: text.wrappedValue) { _, _ in context.pages.touch(flow) }
        }
    }

    // MARK: Opening, saving and closing the form

    private func openEditor(_ company: Company) {
        let show: @MainActor () -> Void = {
            session += 1
            skipFocusSave = false
            localMessage = nil
            adding = false
            draftID = nil
            editingID = company.id
            editName = company.name
            editWhere = company.whereToFind ?? ""
            editPhone = company.phone ?? ""
        }
        if isEditing {
            saveOpenEditor(closeOnSuccess: true, then: show)
        } else {
            show()
        }
    }

    private func startAdding() {
        let show: @MainActor () -> Void = {
            session += 1
            skipFocusSave = false
            localMessage = nil
            editingID = nil
            adding = true
            draftID = UUID().uuidString.lowercased()
            editName = ""
            editWhere = ""
            editPhone = ""
        }
        if isEditing {
            saveOpenEditor(closeOnSuccess: true, then: show)
        } else {
            show()
        }
    }

    private func doneTapped() {
        if focused != nil {
            skipFocusSave = true
            focused = nil
        }
        saveOpenEditor(closeOnSuccess: true)
    }

    private func removeTapped() {
        if let saved = savedCompany {
            companyToRemove = saved
        } else {
            closeEditor()
        }
    }

    private func leavePage() {
        guard isEditing else { return }
        saveOpenEditor(closeOnSuccess: true)
    }

    private func closeEditor() {
        session += 1
        skipFocusSave = false
        focused = nil
        adding = false
        draftID = nil
        editingID = nil
        editName = ""
        editWhere = ""
        editPhone = ""
    }

    private func currentValues() -> Values? {
        let id: String?
        if adding {
            id = draftID
        } else {
            id = editingID
        }
        guard let id else { return nil }
        return Values(id: id, isDraft: adding, name: editName, whereToFind: editWhere, phone: editPhone)
    }

    private func currentWords() -> CompaniesPageLogic.Words {
        CompaniesPageLogic.words(name: editName, whereToFind: editWhere, phone: editPhone)
    }

    /// True when the open form holds something that is not saved yet.
    private func hasUnsavedChanges() -> Bool {
        CompaniesPageLogic.hasChanges(words: currentWords(), comparedTo: savedCompany)
    }

    /// A new company is added the first time it is saved and changed after that. The
    /// check happens when the edit is this one's turn, so two quick saves never add it twice.
    private func draftResult(for values: Values) -> SetupEditResult {
        if flow.setup.companies.contains(where: { $0.id == values.id }) {
            return SetupEditing.editCompany(id: values.id, name: values.name, whereToFind: values.whereToFind, phone: values.phone, in: flow.setup)
        }
        return SetupEditing.addCompany(id: values.id, name: values.name, whereToFind: values.whereToFind, phone: values.phone, to: flow.setup)
    }

    /// Saves what the open form holds, if anything changed. When the save works the form
    /// closes, and `next` runs if it was given. When it does not the form stays open with
    /// the reason, so nothing typed is lost.
    private func saveOpenEditor(closeOnSuccess: Bool, then next: (@MainActor () -> Void)? = nil) {
        pendingSave = Task {
            await saveOpenEditorNow(closeOnSuccess: closeOnSuccess, then: next)
        }
    }

    /// Saves what the open form holds and waits until it is saved or refused. Runs before
    /// Settings closes, while the PIN gate is still open, with the same rules as leaving.
    private func saveBeforeClosing() async {
        await pendingSave?.value
        await saveOpenEditorNow(closeOnSuccess: true)
    }

    private func saveOpenEditorNow(closeOnSuccess: Bool, then next: (@MainActor () -> Void)? = nil) async {
        guard let values = currentValues() else {
            next?()
            return
        }
        if !hasUnsavedChanges() {
            if closeOnSuccess { closeEditor() }
            next?()
            return
        }
        let token = session
        let result: String?
        if values.isDraft {
            result = await flow.edit(draftResult(for: values))
        } else {
            result = await flow.edit(SetupEditing.editCompany(id: values.id, name: values.name, whereToFind: values.whereToFind, phone: values.phone, in: flow.setup))
        }
        guard session == token else { return }
        localMessage = result
        guard result == nil else { return }
        if closeOnSuccess { closeEditor() }
        next?()
    }
}
