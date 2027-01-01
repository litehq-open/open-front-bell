import SwiftUI
import FrontBellCore

/// Companies: the companies in the building, their location and business number.
struct CompaniesPage: View {
    private enum Field: Hashable {
        case addCompanyName, addCompanyWhere, addCompanyPhone
        case renameCompanyName, renameCompanyWhere, renameCompanyPhone
    }

    let context: SettingsPageContext

    @State private var localMessage: String?
    @State private var addCompanyName = ""
    @State private var addCompanyWhere = ""
    @State private var addCompanyPhone = ""
    @State private var renameCompanyName = ""
    @State private var renameCompanyWhere = ""
    @State private var renameCompanyPhone = ""
    @State private var renameID: String?
    @State private var companyToRemove: Company?
    @FocusState private var focused: Field?

    private var flow: SettingsFlow { context.flow }

    private var nextField: Field? {
        switch focused {
        case .addCompanyName: return .addCompanyWhere
        case .addCompanyWhere: return .addCompanyPhone
        case .renameCompanyName: return .renameCompanyWhere
        case .renameCompanyWhere: return .renameCompanyPhone
        case .addCompanyPhone, .renameCompanyPhone, nil: return nil
        }
    }

    private var keyboardButton: String? {
        guard focused != nil else { return nil }
        return nextField == nil ? "Done" : "Next"
    }

    var body: some View {
        SettingsPageScaffold(
            context: context,
            page: .companies,
            keyboardButton: keyboardButton,
            keyboardAction: { focused = nextField }
        ) {
            VStack(alignment: .leading, spacing: Look.fieldGroupSpacing) {
                Text("Companies and bells")
                    .lookFont(.companyName)
                    .accessibilityAddTraits(.isHeader)
                Group {
                    ForEach(flow.setup.companies) { company in
                        VStack(alignment: .leading, spacing: Look.listSpacing) {
                            Text(company.name).lookFont(.body)
                            Text(company.whereToFind ?? "No location set").lookFont(.small)
                            if let phone = company.phoneToShow { Text(phone).lookFont(.small) }
                            HStack {
                                Button("Rename") {
                                    renameCompanyName = company.name
                                    renameCompanyWhere = company.whereToFind ?? ""
                                    renameCompanyPhone = company.phone ?? ""
                                    renameID = company.id
                                }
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
                }
                .disabled(flow.mode.isReadOnly(.companies))
                if let message = flow.message ?? localMessage {
                    Text(message).lookFont(.body).foregroundStyle(Look.secondText)
                }
            }
        }
        .onChange(of: focused) { _, value in context.pages.isTyping = value != nil }
        .onDisappear { context.pages.isTyping = false }
        .alert(companyToRemove.map { "Remove \($0.name)?" } ?? "Remove company?", isPresented: Binding(get: { companyToRemove != nil }, set: { if !$0 { companyToRemove = nil } })) {
            Button("Remove", role: .destructive) {
                guard let company = companyToRemove else { return }
                companyToRemove = nil
                Task { localMessage = await flow.edit(SetupEditing.removeCompany(id: company.id, from: flow.setup)) }
            }
            Button("Cancel", role: .cancel) { companyToRemove = nil }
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
                .onChange(of: text.wrappedValue) { _, _ in flow.touch() }
        }
    }
}
