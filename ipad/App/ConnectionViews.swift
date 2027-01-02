import SwiftUI
import FrontBellCore

/// Settings, behind the PIN: which system and door, and how the connection is doing.
struct ConnectionBlock: View {
    let connection: DoorConnection
    @State private var now = Date()

    var body: some View {
        VStack(alignment: .leading, spacing: Look.fieldGroupSpacing) {
            Text("Connection").lookFont(.companyName).accessibilityAddTraits(.isHeader)
            line("System", connection.systemName)
            line("Door", connection.doorName)
            line("Last contact", ConnectionWords.lastContact(connection.lastContact, now: now))
            line("Bells", ConnectionWords.bells(connection.bells))
            line("Details", ConnectionWords.waitingDetails(connection.waitingDetails))
            Button(connection.isUpdating ? "Updating" : "Update now") {
                Task {
                    await connection.updateNow()
                    now = Date()
                }
            }
            .buttonStyle(SetupSecondaryButtonStyle(fillsWidth: true))
            .disabled(connection.isUpdating)
        }
        .task {
            while !Task.isCancelled {
                await connection.refreshStatus()
                now = Date()
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }

    private func line(_ title: String, _ value: String) -> some View {
        Text("\(title): \(value)")
            .lookFont(.body)
            .foregroundStyle(Look.text)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// The bells a connected iPad just found. The system decides which company has which.
struct FoundBellsList: View {
    let bells: [SetupBell]

    var body: some View {
        if !bells.isEmpty {
            Text("Bells found: " + bells.map(\.name).joined(separator: ", "))
                .lookFont(.body)
                .foregroundStyle(Look.text)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Connected, but the first settings have not come yet.
struct WaitingForSettingsView: View {
    let wait: FirstSettingsWait

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Look.sectionSpacing) {
                Text(FirstSettingsWait.title)
                    .lookFont(.title)
                    .foregroundStyle(Look.text)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                Button("Try again") { Task { await wait.tryAgain() } }
                    .buttonStyle(SetupPrimaryButtonStyle(theme: Theme(hex: OwnSetup.defaultColor)))
                    .disabled(wait.isAsking)
            }
            .padding(Look.screenPadding)
            .frame(maxWidth: Look.setupStartMaxWidth, minHeight: Look.setupStartMinHeight, alignment: .center)
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(maxWidth: .infinity)
        .background(Look.background.ignoresSafeArea())
    }
}

/// Asked once, right after connecting an iPad that never had a PIN.
struct ChooseDoorPINView: View {
    static let title = "Choose a PIN"

    private enum Field: Hashable {
        case pin
        case pinAgain
    }

    /// Returns what is wrong with the PIN, or nil when it is saved.
    let onChoose: @MainActor (String, String) async -> String?
    @FocusState private var focused: Field?
    @State private var first = ""
    @State private var again = ""
    @State private var problem: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Look.sectionSpacing) {
                Text(Self.title).lookFont(.title).foregroundStyle(Look.text).accessibilityAddTraits(.isHeader)
                Text("The PIN opens Settings on this iPad. You need it to add the bells.")
                    .lookFont(.body).foregroundStyle(Look.text)
                SetupLabeledField("PIN", focused: focused == .pin) {
                    SecureField("", text: $first)
                        .textContentType(.oneTimeCode)
                        .keyboardType(.numbersAndPunctuation)
                        .focused($focused, equals: .pin)
                        .submitLabel(.next)
                        .onSubmit { focused = .pinAgain }
                        .privacySensitive()
                        .accessibilityLabel("PIN")
                }
                SetupLabeledField("Type the PIN again", focused: focused == .pinAgain) {
                    SecureField("", text: $again)
                        .textContentType(.oneTimeCode)
                        .keyboardType(.numbersAndPunctuation)
                        .focused($focused, equals: .pinAgain)
                        .submitLabel(.done)
                        .onSubmit { focused = nil }
                        .privacySensitive()
                        .accessibilityLabel("Type the PIN again")
                }
                if let problem { Text(problem).lookFont(.body).foregroundStyle(Look.secondText) }
                Button("Set PIN") {
                    let pin = first, confirmation = again
                    first = ""
                    again = ""
                    focused = nil
                    Task { problem = await onChoose(pin, confirmation) }
                }
                .buttonStyle(SetupPrimaryButtonStyle(theme: Theme(hex: OwnSetup.defaultColor)))
                .disabled(first.isEmpty || again.isEmpty)
            }
            .padding(Look.screenPadding)
            .frame(maxWidth: Look.setupStartMaxWidth, minHeight: Look.setupStartMinHeight, alignment: .center)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollDismissesKeyboard(.interactively)
        .frame(maxWidth: .infinity)
        .background(Look.background.ignoresSafeArea())
    }
}
