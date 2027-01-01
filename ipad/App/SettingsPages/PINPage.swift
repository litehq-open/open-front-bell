import SwiftUI
import FrontBellCore

/// PIN: the 6-number PIN that opens Settings on this iPad.
struct PINPage: View {
    private enum Field: Hashable {
        case newPIN, confirmPIN
    }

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
            keyboardButton: keyboardButton,
            keyboardAction: { focused = focused == .newPIN ? .confirmPIN : nil }
        ) {
            VStack(alignment: .leading, spacing: Look.fieldGroupSpacing) {
                Text("Change PIN")
                    .lookFont(.companyName)
                    .accessibilityAddTraits(.isHeader)
                SecureField("New 6-number PIN", text: $newPIN).keyboardType(.numbersAndPunctuation).textContentType(.oneTimeCode).focused($focused, equals: .newPIN).submitLabel(.next).onSubmit { focused = .confirmPIN }.privacySensitive().onChange(of: newPIN) { _, _ in flow.touch() }
                SecureField("Type the PIN again", text: $confirmPIN).keyboardType(.numbersAndPunctuation).textContentType(.oneTimeCode).focused($focused, equals: .confirmPIN).submitLabel(.done).onSubmit { focused = nil }.privacySensitive().onChange(of: confirmPIN) { _, _ in flow.touch() }
                Button("Change PIN") { focused = nil; let a = newPIN, b = confirmPIN; newPIN = ""; confirmPIN = ""; Task { localMessage = await flow.changePIN(a, confirmation: b) } }
                    .buttonStyle(SetupSecondaryButtonStyle(fillsWidth: true))
                if let message = flow.message ?? localMessage {
                    Text(message).lookFont(.body).foregroundStyle(Look.secondText)
                }
            }
        }
        .onChange(of: focused) { _, value in context.pages.isTyping = value != nil }
        .onDisappear { context.pages.isTyping = false }
    }
}
