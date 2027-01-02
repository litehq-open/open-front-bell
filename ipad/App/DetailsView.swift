import SwiftUI
import FrontBellCore

/// The words the Details area uses. Kept together so screens and tests read the same.
enum DetailsWords {
    static let ringingHeading = "Tell them who's here."
    static let ringingWords = "If you'd like to, while you wait. The bell is already ringing."
    static let otherHeading = "Leave your details."

    static func otherWords(company: Company) -> String {
        "So \(company.name) can get back to you."
    }

    static let sent = "Thanks, your details are sent."
    static let waiting = "Thanks. We'll send your details as soon as the connection is back."
    static let couldNotSave = "We couldn't save your details. Please tell someone when the door opens."

    static let send = "Send"
    static let privacy = "Privacy"
    static let close = "Close"
    static let back = "Back"

    static func afterHoursTitle(company: Company) -> String {
        "Leave your details for \(company.name)"
    }

    static func fieldTitle(_ field: DetailsForm.Field) -> String {
        switch field {
        case .name: return "Name"
        case .phone: return "Phone"
        case .email: return "Email"
        case .message: return "Message"
        }
    }

    /// What VoiceOver says for a field: its label, and "needed" when it is needed.
    static func accessibilityLabel(_ field: DetailsForm.Field, needed: Bool) -> String {
        let title = fieldTitle(field)
        return needed ? "\(title), needed" : title
    }
}

/// Ringing, No answer or Bell problem while the Details area is showing.
@MainActor
enum DetailsRingState {
    case ringing(Company)
    case noAnswer(Company)
    case bellProblem(Company)

    init?(_ state: RingSession.State) {
        switch state {
        case .ringing(let company): self = .ringing(company)
        case .noAnswer(let company): self = .noAnswer(company)
        case .bellProblem(let company): self = .bellProblem(company)
        case .idle, .coming: return nil
        }
    }

    var company: Company {
        switch self {
        case .ringing(let company), .noAnswer(let company), .bellProblem(let company):
            return company
        }
    }

    var symbol: String {
        switch self {
        case .ringing: return RingOutcome.ringingSymbol
        case .noAnswer: return RingOutcome.noAnswerSymbol
        case .bellProblem: return RingOutcome.bellProblemSymbol
        }
    }

    var pulses: Bool {
        if case .ringing = self { return true }
        return false
    }

    var title: String {
        switch self {
        case .ringing(let company): return RingingView.title(company: company)
        case .noAnswer: return NoAnswerView.title
        case .bellProblem: return BellProblemView.title
        }
    }

    var message: String {
        switch self {
        case .ringing: return RingingView.message
        case .noAnswer(let company): return RingOutcome.noAnswerMessage(company: company)
        case .bellProblem(let company): return RingOutcome.bellProblemMessage(company: company)
        }
    }

    /// The number to call instead. Not while the bell is still ringing.
    var phone: String? {
        if case .ringing = self { return nil }
        return company.phoneToShow
    }

    var detailsHeading: String {
        if case .ringing = self { return DetailsWords.ringingHeading }
        return DetailsWords.otherHeading
    }

    var detailsWords: String {
        if case .ringing = self { return DetailsWords.ringingWords }
        return DetailsWords.otherWords(company: company)
    }
}

/// Bell and words with the Details form. Upright they are on top and the form below;
/// on its side the bell is left and the form right. The keyboard never flips it.
struct DetailsStateScreen: View {
    let state: DetailsRingState
    let buildingName: String
    let theme: Theme
    let form: DetailsForm
    let onCancel: () -> Void
    let onRingAgain: () -> Void
    let onChooseAnother: () -> Void

    @State private var windowSize = CGSize.zero
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geometry in
            // The keyboard shortens the screen, not its shape.
            let screenSize = windowSize == .zero ? geometry.size : windowSize
            let wide = screenSize.width > screenSize.height
            let keyboardShown = geometry.size.height < screenSize.height - Look.detailsKeyboardMinHeight
            let compact = keyboardShown
            Group {
                if wide {
                    HStack(spacing: 0) {
                        ownerPanel(compact: compact)
                            .frame(width: Look.panelWidth)
                        formPanel
                    }
                } else {
                    VStack(spacing: 0) {
                        ownerBlock(compact: compact)
                        formPanel
                    }
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .background(
            GeometryReader { full in
                Color.clear.preference(key: WindowSizeKey.self, value: full.size)
            }
            .ignoresSafeArea(.keyboard)
        )
        .onPreferenceChange(WindowSizeKey.self) { size in
            if size.width > 0, size.height > 0, size != windowSize {
                windowSize = size
            }
        }
        .background(Look.background.ignoresSafeArea())
    }

    private var formPanel: some View {
        DetailsFormPanel(
            form: form,
            theme: theme,
            heading: state.detailsHeading,
            words: state.detailsWords,
            privacyText: nil,
            opensKeyboard: state.pulses == false
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func ownerPanel(compact: Bool) -> some View {
        ScrollView {
            ownerContent(compact: compact, wide: true, showsActions: !compact)
                .padding(compact ? Look.detailsCompactPadding : Look.panelPadding)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            // With the keyboard up on its side, Cancel stays at the foot of the panel
            // above the keyboard however tall the keyboard and its suggestion bar are.
            if compact {
                actionButtons(alignment: .leading)
                    .padding(Look.detailsCompactPadding)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(theme.owner)
            }
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(theme.owner.ignoresSafeArea())
    }

    private func ownerBlock(compact: Bool) -> some View {
        ownerContent(compact: compact, wide: false)
            .padding(compact ? Look.detailsCompactPadding : Look.screenPadding)
            .frame(maxWidth: .infinity)
            .background(theme.owner.ignoresSafeArea(edges: .top))
    }

    private func ownerContent(
        compact: Bool,
        wide: Bool,
        showsActions: Bool = true
    ) -> some View {
        let textAlignment: TextAlignment = wide ? .leading : .center
        let frameAlignment: Alignment = wide ? .leading : .center
        let spacing = compact ? Look.detailsCompactSpacing : Look.sectionSpacing
        return VStack(alignment: wide ? .leading : .center, spacing: spacing) {
            Text(buildingName)
                .lookFont(.headerName)
                .foregroundStyle(theme.onOwner)
                .frame(maxWidth: .infinity, alignment: .leading)
            PulsingSymbol(
                symbol: state.symbol,
                color: theme.onOwner,
                pulses: PulsingSymbol.moves(ringing: state.pulses, reduceMotion: reduceMotion),
                outerSize: compact ? Look.detailsCompactSymbolOuterSize : Look.detailsSymbolOuterSize,
                innerSize: compact ? Look.detailsCompactSymbolInnerSize : Look.detailsSymbolInnerSize,
                glyphSize: compact ? Look.detailsCompactSymbolGlyphSize : Look.detailsSymbolGlyphSize
            )
            .frame(maxWidth: .infinity, alignment: frameAlignment)
            VStack(alignment: wide ? .leading : .center, spacing: Look.titleToBodySpacing) {
                Text(state.title)
                    .lookFont(.stateTitle)
                    .foregroundStyle(theme.onOwner)
                    .multilineTextAlignment(textAlignment)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Text(state.message)
                    .lookFont(.stateBody)
                    .foregroundStyle(theme.onOwner)
                    .multilineTextAlignment(textAlignment)
                    .fixedSize(horizontal: false, vertical: true)
                if let phone = state.phone {
                    CompanyPhoneText(phone: phone, color: theme.onOwner, role: compact ? .companyName : .title)
                        .multilineTextAlignment(textAlignment)
                }
            }
            .frame(maxWidth: .infinity, alignment: frameAlignment)
            if showsActions {
                actionButtons(alignment: wide ? .leading : .center)
                    .frame(maxWidth: .infinity, alignment: frameAlignment)
            }
        }
    }

    private var actions: [StateAction] {
        switch state {
        case .ringing:
            return [StateAction(title: "Cancel", filled: false, action: onCancel)]
        case .noAnswer, .bellProblem:
            return RingOutcome.actions(onRingAgain: onRingAgain, onChooseAnother: onChooseAnother)
        }
    }

    private func actionButtons(alignment: HorizontalAlignment) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Look.buttonSpacing) { buttons }
            VStack(alignment: alignment, spacing: Look.buttonSpacing) { buttons }
        }
    }

    @ViewBuilder
    private var buttons: some View {
        ForEach(Array(actions.enumerated()), id: \.offset) { item in
            let action = item.element
            if action.filled {
                Button(action.title, action: action.action)
                    .buttonStyle(OnOwnerFilledButtonStyle())
            } else {
                Button(action.title, action: action.action)
                    .buttonStyle(OnOwnerOutlineButtonStyle(theme: theme))
            }
        }
    }
}

/// The Details form: labels above the fields, the right keyboard for each field,
/// and the sent, waiting and could-not-save words in place of the fields.
struct DetailsFormPanel: View {
    @Bindable var form: DetailsForm
    let theme: Theme
    let heading: String?
    let words: String?
    let privacyText: String?
    var opensKeyboard: Bool = false
    /// Name and Phone beside each other and less space between rows, so the whole
    /// after-hours form fits a screen on its side.
    var paired: Bool = false

    @State private var showsPrivacy = false
    @State private var viewportHeight: CGFloat = 0
    @State private var focusedFieldHeight: CGFloat = 0
    @FocusState private var focusedField: DetailsForm.Field?

    /// Scrolls the form back to the top when the keyboard closes on its side.
    private static let topAnchor = "detailsFormTop"

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: rowSpacing) {
                    panelContent
                }
                .padding(.horizontal, Look.cardsPadding)
                .padding(.vertical, paired ? Look.sectionSpacing : Look.cardsPadding)
                .frame(maxWidth: paired ? Look.contentMaxWidth : Look.detailsFormMaxWidth, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .center)
                .id(Self.topAnchor)
            }
            .background(
                GeometryReader { geometry in
                    Color.clear.preference(key: FormViewportHeightKey.self, value: geometry.size.height)
                }
            )
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if let focusedField {
                    KeyboardNavigationBar(
                        title: isLastFocusedField ? "Done" : "Next",
                        action: advanceFocus
                    )
                }
            }
            .scrollBounceBehavior(.basedOnSize)
            .onPreferenceChange(FormViewportHeightKey.self) { height in
                if height > 0, height != viewportHeight {
                    viewportHeight = height
                }
            }
            .onPreferenceChange(FocusedFieldHeightKey.self) { height in
                if height != focusedFieldHeight {
                    focusedFieldHeight = height
                }
            }
            .onChange(of: focusedField) { _, field in
                form.setFocus(field)
                if field != nil {
                    scrollToFocused(proxy)
                } else if paired {
                    // On its side the form fits the window once the keyboard is
                    // away, so showing it from the top shows the whole one view.
                    proxy.scrollTo(Self.topAnchor, anchor: .top)
                }
            }
            .onChange(of: viewportHeight) { _, _ in
                // The keyboard can show, grow for its suggestion bar or shrink after the
                // field already has the cursor, so scroll again once the form has its room.
                scrollToFocused(proxy)
            }
            .onChange(of: focusedFieldHeight) { _, _ in
                // The message field grows to more lines as the visitor types.
                scrollToFocused(proxy)
            }
            .onAppear {
                if opensKeyboard, focusedField == nil {
                    focusedField = form.shownFields.first
                }
            }
            .onChange(of: opensKeyboard) { _, open in
                if open, focusedField == nil {
                    focusedField = form.shownFields.first
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Look.background)
        .onDisappear {
            if focusedField != nil {
                focusedField = nil
            }
        }
        .sheet(isPresented: $showsPrivacy) {
            PrivacySheet(text: privacyText ?? "", theme: theme)
        }
    }

    /// Keeps the field being typed in, with its label row, in the middle of the room
    /// left above the keyboard and its Next or Done bar.
    private func scrollToFocused(_ proxy: ScrollViewProxy) {
        guard let field = focusedField else { return }
        proxy.scrollTo(field, anchor: .center)
    }

    @ViewBuilder
    private var panelContent: some View {
        switch form.phase {
        case .sent:
            statusText(DetailsWords.sent)
        case .waiting:
            statusText(DetailsWords.waiting)
        case .couldNotSave:
            statusText(DetailsWords.couldNotSave)
        case .editing:
            if let heading, !heading.isEmpty {
                VStack(alignment: .leading, spacing: Look.titleToBodySpacing) {
                    Text(heading)
                        .lookFont(.companyName)
                        .foregroundStyle(Look.text)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    if let words, !words.isEmpty {
                        Text(words)
                            .lookFont(.body)
                            .foregroundStyle(Look.text)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            fields
            if paired {
                HStack(spacing: Look.buttonSpacing) { formButtons }
            } else {
                formButtons
            }
        }
    }

    private var rowSpacing: CGFloat { paired ? Look.gridSpacing : Look.sectionSpacing }

    @ViewBuilder
    private var formButtons: some View {
        sendButton
        if let privacyText, !privacyText.isEmpty {
            privacyButton
        }
    }

    private func statusText(_ text: String) -> some View {
        Text(text)
            .lookFont(.stateBody)
            .foregroundStyle(Look.text)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }

    private var fields: some View {
        VStack(alignment: .leading, spacing: rowSpacing) {
            ForEach(DetailsFieldRow.rows(for: form.shownFields, paired: paired)) { row in
                HStack(alignment: .top, spacing: Look.gridSpacing) {
                    ForEach(row.fields) { field in
                        VStack(alignment: .leading, spacing: Look.detailsFieldSpacing) {
                            Text(DetailsWords.fieldTitle(field))
                                .lookFont(.body)
                                .foregroundStyle(Look.text)
                                .accessibilityHidden(true)
                            fieldInput(field)
                        }
                        .id(field)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func fieldInput(_ field: DetailsForm.Field) -> some View {
        switch field {
        case .name:
            inputChrome(
                field,
                TextField("", text: binding(for: field))
                    .textContentType(.name)
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
                    .submitLabel(isLast(field) ? .done : .next)
                    .onSubmit(advanceFocus)
            )
            .keyboardType(.default)
        case .phone:
            inputChrome(
                field,
                TextField("", text: binding(for: field))
                    .textContentType(.telephoneNumber)
                    .submitLabel(isLast(field) ? .done : .next)
                    .onSubmit(advanceFocus)
            )
            .keyboardType(.numbersAndPunctuation)
        case .email:
            inputChrome(
                field,
                TextField("", text: binding(for: field))
                    .textContentType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .submitLabel(isLast(field) ? .done : .next)
                    .onSubmit(advanceFocus)
            )
            .keyboardType(.emailAddress)
        case .message:
            inputChrome(
                field,
                TextField("", text: binding(for: field), axis: .vertical)
                    .lineLimit(3...5)
                    .textInputAutocapitalization(.sentences)
                    .submitLabel(isLast(field) ? .done : .next)
                    .onSubmit(advanceFocus),
                multiline: true
            )
        }
    }

    private func inputChrome<Content: View>(
        _ field: DetailsForm.Field,
        _ content: Content,
        multiline: Bool = false
    ) -> some View {
        content
            .lookFont(.body)
            .foregroundStyle(Look.text)
            .padding(.horizontal, Look.cardPadding)
            .padding(.vertical, Look.detailsFieldVerticalPadding)
            .frame(
                maxWidth: .infinity,
                minHeight: multiline ? Look.detailsMessageMinHeight : Look.targetHeight,
                alignment: multiline ? .topLeading : .leading
            )
            .background(Look.card)
            .clipShape(RoundedRectangle(cornerRadius: Look.corner))
            .overlay(
                RoundedRectangle(cornerRadius: Look.corner)
                    .strokeBorder(
                        focusedField == field ? Look.text : Look.searchBorder,
                        lineWidth: focusedField == field ? Look.pressedBorderWidth : Look.borderWidth
                    )
            )
            .focused($focusedField, equals: field)
            .accessibilityLabel(
                DetailsWords.accessibilityLabel(field, needed: form.isNeeded(field))
            )
            .background(
                GeometryReader { geometry in
                    Color.clear.preference(
                        key: FocusedFieldHeightKey.self,
                        value: focusedField == field ? geometry.size.height : 0
                    )
                }
            )
    }

    private func binding(for field: DetailsForm.Field) -> Binding<String> {
        switch field {
        case .name: return $form.name
        case .phone: return $form.phone
        case .email: return $form.email
        case .message: return $form.message
        }
    }

    private var isLastFocusedField: Bool {
        guard let focusedField else { return true }
        return isLast(focusedField)
    }

    private func isLast(_ field: DetailsForm.Field) -> Bool {
        form.shownFields.last == field
    }

    private func advanceFocus() {
        focusedField = form.nextField(after: focusedField)
    }

    private var sendButton: some View {
        Button(DetailsWords.send) {
            focusedField = nil
            Task { await form.send() }
        }
        .buttonStyle(PrimaryButtonStyle(theme: theme))
        .disabled(!form.canSend)
        .opacity(form.canSend ? 1 : Look.detailsDisabledOpacity)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var privacyButton: some View {
        Button(DetailsWords.privacy) {
            focusedField = nil
            showsPrivacy = true
        }
        .buttonStyle(SecondaryButtonStyle())
    }
}

/// The privacy text in a sheet, opened from the link in the after-hours form.
struct PrivacySheet: View {
    let text: String
    let theme: Theme

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Look.sectionSpacing) {
                Text(DetailsWords.privacy)
                    .lookFont(.companyName)
                    .foregroundStyle(Look.text)
                    .accessibilityAddTraits(.isHeader)
                Text(text)
                    .lookFont(.body)
                    .foregroundStyle(Look.text)
                    .fixedSize(horizontal: false, vertical: true)
                Button(DetailsWords.close) {
                    dismiss()
                }
                .buttonStyle(PrimaryButtonStyle(theme: theme))
            }
            .padding(Look.blockPadding)
            .frame(maxWidth: Look.stateMaxWidth, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .background(Look.background.ignoresSafeArea())
    }
}

/// After hours: leave details for one company. The cards on Closed open this screen.
/// On its side everything is in one view while the keyboard is away.
struct AfterHoursDetailsView: View {
    let company: Company
    let form: DetailsForm
    let buildingName: String
    let theme: Theme
    let privacyText: String?
    let onBack: () -> Void

    @State private var windowSize = CGSize.zero
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    static func title(company: Company) -> String {
        DetailsWords.afterHoursTitle(company: company)
    }

    var body: some View {
        GeometryReader { geometry in
            // The keyboard shortens the screen, not its shape.
            let screenSize = windowSize == .zero ? geometry.size : windowSize
            let paired = screenSize.width > screenSize.height && !dynamicTypeSize.isAccessibilitySize
            VStack(alignment: .leading, spacing: 0) {
                header(paired: paired)
                DetailsFormPanel(
                    form: form,
                    theme: theme,
                    heading: nil,
                    words: nil,
                    privacyText: privacyText,
                    opensKeyboard: true,
                    paired: paired
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .background(
            GeometryReader { full in
                Color.clear.preference(key: WindowSizeKey.self, value: full.size)
            }
            .ignoresSafeArea(.keyboard)
        )
        .onPreferenceChange(WindowSizeKey.self) { size in
            if size.width > 0, size.height > 0, size != windowSize {
                windowSize = size
            }
        }
        .background(Look.background.ignoresSafeArea())
    }

    private func header(paired: Bool) -> some View {
        VStack(alignment: .leading, spacing: Look.titleToBodySpacing) {
            HStack(alignment: .center, spacing: Look.headerSpacing) {
                Text(buildingName)
                    .lookFont(.headerName)
                    .foregroundStyle(Look.text)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button(DetailsWords.back) {
                    onBack()
                }
                .buttonStyle(SecondaryButtonStyle())
            }
            Text(AfterHoursDetailsView.title(company: company))
                .lookFont(.title)
                .foregroundStyle(Look.text)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
        }
        .padding(.horizontal, Look.cardsPadding)
        .padding(.top, paired ? Look.sectionSpacing : Look.cardsPadding)
        .frame(maxWidth: paired ? Look.contentMaxWidth : Look.detailsFormMaxWidth, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .center)
    }
}

/// The form's own height, which shrinks when the keyboard with its suggestion bar
/// shows or grows, and changes when the ringing layout makes the bell block compact.
private struct FormViewportHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        let next = nextValue()
        if next > 0 { value = next }
    }
}

/// The height of the field holding the cursor, so the form scrolls again when the
/// message field grows to more lines.
private struct FocusedFieldHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        let next = nextValue()
        if next > 0 { value = next }
    }
}
