import SwiftUI
import FrontBellCore

/// Building: the building's name, colour, welcome words, notice and time zone.
struct BuildingPage: View {
    private enum Field: Hashable {
        case buildingName, welcome, notice
    }

    let context: SettingsPageContext

    @State private var name = ""
    @State private var welcome = ""
    @State private var notice = ""
    @State private var showsTimeZonePicker = false
    @State private var localMessage: String?
    @FocusState private var focused: Field?

    private var flow: SettingsFlow { context.flow }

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

    private var nextField: Field? {
        switch focused {
        case .buildingName: return .welcome
        case .welcome: return .notice
        case .notice, nil: return nil
        }
    }

    private var keyboardButton: String? {
        guard focused != nil else { return nil }
        return nextField == nil ? "Done" : "Next"
    }

    var body: some View {
        SettingsPageScaffold(
            context: context,
            page: .building,
            keyboardButton: keyboardButton,
            keyboardAction: { focused = nextField }
        ) {
            VStack(alignment: .leading, spacing: Look.fieldGroupSpacing) {
                Text("Name and look")
                    .lookFont(.companyName)
                    .accessibilityAddTraits(.isHeader)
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
                }
                .buttonStyle(SetupSecondaryButtonStyle(fillsWidth: true))
                if let message = flow.message ?? localMessage {
                    Text(message).lookFont(.body).foregroundStyle(Look.secondText)
                }
            }
            .disabled(flow.mode.isReadOnly(.look))
        }
        .onChange(of: focused) { _, value in context.pages.isTyping = value != nil }
        .onDisappear { context.pages.isTyping = false }
        .task {
            name = flow.setup.buildingName
            welcome = flow.setup.welcome ?? ""
            notice = flow.setup.notice ?? ""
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
