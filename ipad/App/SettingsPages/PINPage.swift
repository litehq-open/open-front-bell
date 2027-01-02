import SwiftUI
import FrontBellCore

/// PIN: only the new PIN, twice. The PIN rules are the same as in the set-up.
struct PINPage: View {
    private enum Field: Hashable {
        case newPIN, confirmPIN
    }

    static let subtitle = "Only people with this PIN can open the settings."

    let context: SettingsPageContext

    @State private var newPIN = ""
    @State private var confirmPIN = ""
    @State private var localMessage: String?
    @FocusState private var focused: Field?

    private var flow: SettingsFlow { context.flow }

    private var keyboardButton: String? {
        guard focused != nil else { return nil }
        return focused == .newPIN ? "Next" : "Done"
    }

    var body: some View {
        SettingsPageScaffold(
            context: context,
            page: .pin,
            subtitle: Self.subtitle,
            keyboardButton: keyboardButton,
            keyboardAction: { focused = focused == .newPIN ? .confirmPIN : nil }
        ) {
            VStack(alignment: .leading, spacing: Look.fieldGroupSpacing) {
                Text("Change PIN")
                    .lookFont(.companyName)
                    .accessibilityAddTraits(.isHeader)
                SetupLabeledField("New 6-number PIN", focused: focused == .newPIN) {
                    SecureField("", text: $newPIN)
                        .keyboardType(.numbersAndPunctuation)
                        .textContentType(.oneTimeCode)
                        .focused($focused, equals: .newPIN)
                        .submitLabel(.next)
                        .onSubmit { focused = .confirmPIN }
                        .privacySensitive()
                        .accessibilityLabel("New 6-number PIN")
                        .onChange(of: newPIN) { _, _ in context.pages.touch(flow) }
                }
                SetupLabeledField("Type the PIN again", focused: focused == .confirmPIN) {
                    SecureField("", text: $confirmPIN)
                        .keyboardType(.numbersAndPunctuation)
                        .textContentType(.oneTimeCode)
                        .focused($focused, equals: .confirmPIN)
                        .submitLabel(.done)
                        .onSubmit { focused = nil }
                        .privacySensitive()
                        .accessibilityLabel("Type the PIN again")
                        .onChange(of: confirmPIN) { _, _ in context.pages.touch(flow) }
                }
                Button("Change PIN") { focused = nil; let a = newPIN, b = confirmPIN; newPIN = ""; confirmPIN = ""; Task { localMessage = await flow.changePIN(a, confirmation: b) } }
                    .buttonStyle(SetupPrimaryButtonStyle(theme: context.theme))
                if let message = flow.message ?? localMessage {
                    Text(message).lookFont(.body).foregroundStyle(Look.secondText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .onChange(of: focused) { _, value in context.pages.isTyping = value != nil }
        .onDisappear { context.pages.isTyping = false }
    }
}
