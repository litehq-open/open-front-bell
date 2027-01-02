import SwiftUI
import FrontBellCore

/// Building: a preview of the top of the first screen, the building's name, colour, welcome
/// words, notice and time zone.
struct BuildingPage: View {
    private enum Field: Hashable {
        case buildingName, welcome, notice
    }

    /// The limits of the same words in the guide's settings message.
    static let subtitle = "This is what visitors see first."
    static let readOnlyNote = "Name and look come from the system. Change them there."
    static let maxNameLength = 80
    static let maxWelcomeLength = 80
    static let maxNoticeLength = 200

    /// Every time zone in the one shared choice menu, with its city on the second line.
    static let timeZoneChoices: [ChoiceMenuChoice] = SetupTimeZone.all.map {
        ChoiceMenuChoice(id: $0.id, title: $0.name, detail: $0.city)
    }

    let context: SettingsPageContext

    @State private var name = ""
    @State private var welcome = ""
    @State private var notice = ""
    @State private var localMessage: String?
    /// The save the typed words are waiting on, so Settings can wait for it before it closes.
    @State private var pendingSave: Task<Void, Never>?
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

    private var timeZoneSelection: Binding<String?> {
        Binding(
            get: { flow.setup.timeZone },
            set: { identifier in
                guard let identifier, identifier != flow.setup.timeZone else { return }
                saveTypedText()
                Task {
                    let saved = await flow.edit { $0.timeZone = identifier }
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

    private var typedTextIsValid: Bool {
        (1...Self.maxNameLength).contains(name.count)
            && welcome.count <= Self.maxWelcomeLength
            && notice.count <= Self.maxNoticeLength
    }

    private var hasTypedChanges: Bool {
        name != flow.setup.buildingName
            || (welcome.isEmpty ? nil : welcome) != flow.setup.welcome
            || (notice.isEmpty ? nil : notice) != flow.setup.notice
    }

    var body: some View {
        SettingsPageScaffold(
            context: context,
            page: .building,
            subtitle: Self.subtitle,
            keyboardButton: keyboardButton,
            keyboardAction: { focused = nextField }
        ) {
            VStack(alignment: .leading, spacing: Look.sectionSpacing) {
                if flow.mode.isReadOnly(.look) {
                    Text(Self.readOnlyNote)
                        .lookFont(.body)
                        .foregroundStyle(Look.secondText)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("readOnlyNote")
                }
                preview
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
                        Text("Time zone")
                            .lookFont(.body)
                            .foregroundStyle(Look.text)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityHidden(true)
                        ChoiceMenu(
                            title: "Time zone",
                            choices: Self.timeZoneChoices,
                            selection: timeZoneSelection,
                            ownerHex: flow.setup.color,
                            identifier: "timeZone"
                        )
                    }
                    Button("Save name and look") {
                        focused = nil
                        saveTypedText(force: true)
                    }
                    .buttonStyle(SetupSecondaryButtonStyle(fillsWidth: true))
                    if let message = flow.message ?? localMessage {
                        Text(message).lookFont(.body).foregroundStyle(Look.secondText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .disabled(flow.mode.isReadOnly(.look))
            }
        }
        .onChange(of: focused) { old, value in
            context.pages.isTyping = value != nil
            if old != nil, value != old { saveTypedText(force: true) }
        }
        .onChange(of: context.pages.selectedPage) { old, value in
            if old == .building, value != .building { saveTypedText(force: true) }
        }
        .onDisappear {
            context.pages.isTyping = false
            saveTypedText(force: true)
        }
        .task {
            name = flow.setup.buildingName
            welcome = flow.setup.welcome ?? ""
            notice = flow.setup.notice ?? ""
            context.pages.setSaveHook(for: .building) { await saveBeforeClosing() }
        }
    }

    /// The top of the first screen as visitors see it: the owner colour, the logo square and
    /// the building's name. One element for VoiceOver, so the typed name is not read twice and
    /// is not a page text of its own.
    private var preview: some View {
        let theme = context.theme
        return HStack(alignment: .center, spacing: Look.headerSpacing) {
            LogoView(logoURL: nil, buildingName: name, letterColor: theme.onCard)
            Text(name)
                .lookFont(.headerName)
                .foregroundStyle(theme.onOwner)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Look.cardPadding)
        .padding(.vertical, Look.cardPadding)
        .frame(maxWidth: .infinity, minHeight: Look.targetHeight, alignment: .leading)
        .background(theme.owner)
        .clipShape(RoundedRectangle(cornerRadius: Look.corner))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Preview of the first screen: \(name)")
        .accessibilityIdentifier("buildingPreview")
    }

    /// Saves the typed words. Every change is saved at once, so typed words are saved as they
    /// are typed, on Done, on leaving the field and on leaving the page.
    private func saveTypedText(force: Bool = false) {
        pendingSave = Task {
            await saveTypedTextNow(force: force)
        }
    }

    /// Saves the typed words and waits until they are saved or refused. Runs before Settings
    /// closes, while the PIN gate is still open, with the same rules as leaving the page.
    private func saveBeforeClosing() async {
        await pendingSave?.value
        await saveTypedTextNow(force: true)
    }

    private func saveTypedTextNow(force: Bool = false) async {
        guard flow.mode.canEdit(.look) else { return }
        guard hasTypedChanges else { return }
        guard force || typedTextIsValid else { return }
        let buildingName = name
        let welcomeWords = welcome.isEmpty ? nil : welcome
        let noticeWords = notice.isEmpty ? nil : notice
        let saved = await flow.edit {
            $0.buildingName = buildingName
            $0.welcome = welcomeWords
            $0.notice = noticeWords
        }
        localMessage = saved ? nil : flow.message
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
                .onChange(of: text.wrappedValue) { _, _ in
                    context.pages.touch(flow)
                    saveTypedText()
                }
        }
    }
}
