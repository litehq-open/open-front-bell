import SwiftUI
import FrontBellCore

/// A set-up screen: a title, scrolling content and a bottom bar that stays above the keyboard.
struct SetupPage<Content: View, Footer: View>: View {
    let title: String
    let subtitle: String?
    let keyboardButton: String?
    let keyboardAction: () -> Void
    @ViewBuilder let content: Content
    @ViewBuilder let footer: Footer

    @State private var windowSize = CGSize.zero

    init(
        title: String,
        subtitle: String? = nil,
        keyboardButton: String? = nil,
        keyboardAction: @escaping () -> Void = {},
        @ViewBuilder content: () -> Content,
        @ViewBuilder footer: () -> Footer
    ) {
        self.title = title
        self.subtitle = subtitle
        self.keyboardButton = keyboardButton
        self.keyboardAction = keyboardAction
        self.content = content()
        self.footer = footer()
    }

    var body: some View {
        GeometryReader { geometry in
            let screenSize = windowSize == .zero ? geometry.size : windowSize
            let wide = screenSize.width > screenSize.height
            let horizontalPadding = wide ? Look.cardsPadding : Look.screenPadding
            ScrollView {
                VStack(alignment: .leading, spacing: Look.sectionSpacing) {
                    VStack(alignment: .leading, spacing: Look.titleToBodySpacing) {
                        Text(title)
                            .lookFont(.title)
                            .foregroundStyle(Look.text)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityAddTraits(.isHeader)
                        if let subtitle {
                            Text(subtitle)
                                .lookFont(.body)
                                .foregroundStyle(Look.secondText)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    content
                }
                .padding(horizontalPadding)
                .frame(maxWidth: Look.stateMaxWidth, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .center)
                .padding(.bottom, Look.sectionSpacing)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 0) {
                    if let keyboardButton {
                        KeyboardNavigationBar(title: keyboardButton, action: keyboardAction)
                    }
                    footer
                        .padding(.horizontal, horizontalPadding)
                        .padding(.vertical, Look.noticeVerticalPadding)
                        .frame(maxWidth: .infinity)
                        .background(Look.background)
                }
            }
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
}

struct KeyboardNavigationBar: View {
    let title: String
    let action: () -> Void

    var body: some View {
        HStack {
            Spacer()
            Button(title, action: action)
                .accessibilityIdentifier(title == "Next" ? "keyboardNext" : "keyboardDone")
        }
        .padding(.horizontal, Look.cardsPadding)
        .padding(.vertical, Look.noticeVerticalPadding)
        .frame(maxWidth: .infinity)
        .background(Look.background)
    }
}

/// A label above a field, hidden from VoiceOver so the field itself says its name once.
struct SetupLabeledField<Content: View>: View {
    let title: String
    let focused: Bool
    @ViewBuilder let content: Content

    init(_ title: String, focused: Bool, @ViewBuilder content: () -> Content) {
        self.title = title
        self.focused = focused
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Look.detailsFieldSpacing) {
            Text(title)
                .lookFont(.body)
                .foregroundStyle(Look.text)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityHidden(true)
            content
                .lookFont(.body)
                .foregroundStyle(Look.text)
                .padding(.horizontal, Look.cardPadding)
                .padding(.vertical, Look.setupFieldVerticalPadding)
                .frame(maxWidth: .infinity, minHeight: Look.setupTargetHeight, alignment: .leading)
                .background(Look.card)
                .clipShape(RoundedRectangle(cornerRadius: Look.corner))
                .overlay(
                    RoundedRectangle(cornerRadius: Look.corner)
                        .strokeBorder(
                            focused ? Look.text : Look.searchBorder,
                            lineWidth: focused ? Look.pressedBorderWidth : Look.borderWidth
                        )
                )
        }
    }
}

/// A row of set-up actions: Back on the left, the way on to the right.
struct SetupFooter<Leading: View, Trailing: View>: View {
    @ViewBuilder let leading: Leading
    @ViewBuilder let trailing: Trailing

    init(@ViewBuilder leading: () -> Leading, @ViewBuilder trailing: () -> Trailing) {
        self.leading = leading()
        self.trailing = trailing()
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Look.buttonSpacing) {
                leading
                trailing
            }
            VStack(spacing: Look.buttonSpacing) {
                trailing
                leading
            }
        }
    }
}

/// The label of a menu that looks like a set-up field.
struct SetupMenuLabel: View {
    let title: String

    var body: some View {
        HStack(spacing: Look.listSpacing) {
            Text(title)
                .lookFont(.button)
                .foregroundStyle(Look.text)
                .lineLimit(2)
                .multilineTextAlignment(.leading)
            Spacer(minLength: Look.listSpacing)
            Image(systemName: "chevron.up.chevron.down")
                .foregroundStyle(Look.secondText)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, Look.buttonHorizontalPadding)
        .padding(.vertical, Look.setupButtonVerticalPadding)
        .frame(maxWidth: .infinity, minHeight: Look.setupTargetHeight, alignment: .leading)
        .background(Look.card)
        .clipShape(RoundedRectangle(cornerRadius: Look.corner))
        .overlay(
            RoundedRectangle(cornerRadius: Look.corner)
                .strokeBorder(Look.searchBorder, lineWidth: Look.borderWidth)
        )
        .contentShape(Rectangle())
    }
}

/// Plain messages under a title or field.
struct SetupMessageText: View {
    let text: String

    var body: some View {
        Text(text)
            .lookFont(.body)
            .foregroundStyle(Look.text)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Time zone words for the set-up screen and its searchable list.
enum SetupTimeZone {
    struct Zone: Identifiable, Sendable {
        let id: String
        let name: String
        let city: String
    }

    static func name(for identifier: String) -> String {
        guard let zone = TimeZone(identifier: identifier) else { return identifier }
        let locale = Locale(identifier: "en_US")
        if let generic = zone.localizedName(for: .generic, locale: locale) { return generic }
        if let standard = zone.localizedName(for: .standard, locale: locale) { return standard }
        return city(for: identifier)
    }

    static func city(for identifier: String) -> String {
        let part = identifier.split(separator: "/").last.map(String.init) ?? identifier
        return part.replacingOccurrences(of: "_", with: " ")
    }

    static let all: [Zone] = TimeZone.knownTimeZoneIdentifiers
        .map { Zone(id: $0, name: name(for: $0), city: city(for: $0)) }
        .sorted {
            let byName = $0.name.localizedCaseInsensitiveCompare($1.name)
            if byName != .orderedSame { return byName == .orderedAscending }
            return $0.city.localizedCaseInsensitiveCompare($1.city) == .orderedAscending
        }

    static func matches(_ zone: Zone, query: String) -> Bool {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return true }
        return zone.name.localizedCaseInsensitiveContains(trimmed)
            || zone.city.localizedCaseInsensitiveContains(trimmed)
            || zone.id.localizedCaseInsensitiveContains(trimmed)
    }
}

/// The searchable list of time zones.
struct SetupTimeZonePicker: View {
    let selectedIdentifier: String
    let onChoose: (String) -> Void
    let onClose: () -> Void

    @State private var query = ""
    @FocusState private var searchFocused: Bool

    private var shown: [SetupTimeZone.Zone] {
        SetupTimeZone.all.filter { SetupTimeZone.matches($0, query: query) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Look.sectionSpacing) {
            HStack {
                Text("Choose a time zone")
                    .lookFont(.companyName)
                    .foregroundStyle(Look.text)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Close", action: onClose)
                    .buttonStyle(SetupSecondaryButtonStyle())
            }
            SetupLabeledField("Search time zones", focused: searchFocused) {
                TextField("", text: $query)
                    .textInputAutocapitalization(.words)
                    .autocorrectionDisabled()
                    .focused($searchFocused)
                    .accessibilityLabel("Search time zones")
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Look.listSpacing) {
                    ForEach(shown) { zone in
                        Button {
                            onChoose(zone.id)
                        } label: {
                            HStack(alignment: .firstTextBaseline) {
                                VStack(alignment: .leading, spacing: Look.cardContentSpacing) {
                                    Text(zone.name)
                                        .lookFont(.listName)
                                        .foregroundStyle(Look.text)
                                    Text(zone.city)
                                        .lookFont(.small)
                                        .foregroundStyle(Look.secondText)
                                }
                                Spacer()
                                if zone.id == selectedIdentifier {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(Look.text)
                                        .accessibilityHidden(true)
                                }
                            }
                            .padding(.horizontal, Look.cardPadding)
                            .padding(.vertical, Look.setupRowVerticalPadding)
                            .frame(maxWidth: .infinity, minHeight: Look.setupTargetHeight, alignment: .leading)
                            .background(Look.card)
                            .clipShape(RoundedRectangle(cornerRadius: Look.corner))
                            .overlay(
                                RoundedRectangle(cornerRadius: Look.corner)
                                    .strokeBorder(Look.cardBorder, lineWidth: Look.borderWidth)
                            )
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(zone.name), \(zone.city)")
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .padding(Look.cardsPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Look.background.ignoresSafeArea())
    }
}
