import SwiftUI
import FrontBellCore

/// The set-up screens. Each one is driven by `SetupFlow`, which saves every edit at once.
struct SetupView: View {
    static let title = "Let's set up your front door"
    static let readyTitle = "Your front door is ready"
    static let guidedAccessLines = [
        "To keep visitors in this app, turn on Guided Access in Settings > Accessibility.",
        "Then triple-click the top button when the front door opens."
    ]

    let flow: SetupFlow
    let onOpenFrontDoor: () -> Void
    let onConnect: () -> Void

    static func title(for screen: SetupFlow.Screen) -> String {
        switch screen {
        case .start: return title
        case .connectNotice: return title
        case .step(.nameAndLook): return SetupNameLookView.title
        case .step(.companiesAndBells): return SetupBellsCompaniesView.title
        case .step(.hoursAndPIN): return SetupHoursPINView.title
        case .ready: return readyTitle
        }
    }

    var body: some View {
        switch flow.screen {
        case .start:
            SetupStartView(
                onUseItOnItsOwn: { flow.useOnItsOwn() },
                onConnect: onConnect
            )
        case .connectNotice:
            SetupStartView(onUseItOnItsOwn: { flow.useOnItsOwn() }, onConnect: onConnect)
        case .step(.nameAndLook):
            SetupNameLookView(flow: flow)
        case .step(.companiesAndBells):
            SetupBellsCompaniesView(flow: flow)
        case .step(.hoursAndPIN):
            SetupHoursPINView(flow: flow)
        case .ready:
            SetupReadyView(flow: flow, onOpenFrontDoor: onOpenFrontDoor)
        }
    }
}

/// Start: the two ways to use the app.
struct SetupStartView: View {
    let onUseItOnItsOwn: () -> Void
    let onConnect: () -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: Look.sectionSpacing) {
                Text(SetupView.title)
                    .lookFont(.title)
                    .foregroundStyle(Look.text)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                VStack(spacing: Look.buttonSpacing) {
                    Button("Use it on its own", action: onUseItOnItsOwn)
                        .buttonStyle(SetupPrimaryButtonStyle(theme: Theme(hex: OwnSetup.defaultColor)))
                    Button("Connect it to a system", action: onConnect)
                        .buttonStyle(SetupSecondaryButtonStyle(fillsWidth: true))
                }
                .frame(maxWidth: Look.setupStartMaxWidth)
            }
            .padding(Look.screenPadding)
            .frame(maxWidth: .infinity, minHeight: Look.setupStartMinHeight, alignment: .center)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Look.background.ignoresSafeArea())
    }
}

struct ConnectSystemView: View {
    let code: String?
    let approveURL: URL?
    let message: String?
    let note: String?
    let connecting: Bool
    let onConnect: (String) -> Void
    let onCancel: () -> Void
    @State private var address = ""
    @Environment(\.openURL) private var openURL

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Look.sectionSpacing) {
                Text("Connect it to a system").lookFont(.title).foregroundStyle(Look.text)
                if let note { Text(note).lookFont(.body).foregroundStyle(Look.text) }
                TextField("System address", text: $address)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.URL)
                    .autocorrectionDisabled()
                    .submitLabel(.done)
                    .onSubmit { onConnect(address) }
                    .accessibilityLabel("System address")
                if let code {
                    Text(code).font(.system(size: 56, weight: .bold, design: .default))
                        .accessibilityLabel("Code \(code)")
                    Text("Enter this code in your system to approve this iPad.").lookFont(.body)
                    if let approveURL {
                        Button("Open approval page") { openURL(approveURL) }
                            .buttonStyle(SetupSecondaryButtonStyle(fillsWidth: true))
                    }
                }
                if let message { Text(message).lookFont(.body).foregroundStyle(Look.secondText) }
                HStack {
                    Button("Connect") { onConnect(address) }
                        .buttonStyle(SetupPrimaryButtonStyle(theme: Theme(hex: OwnSetup.defaultColor)))
                        .disabled(connecting)
                    Button("Cancel", action: onCancel).buttonStyle(SetupSecondaryButtonStyle())
                }
            }
            .padding(Look.screenPadding)
            .frame(maxWidth: Look.setupStartMaxWidth, minHeight: Look.setupStartMinHeight, alignment: .center)
        }
        .scrollBounceBehavior(.basedOnSize)
        .background(Look.background.ignoresSafeArea())
    }
}

/// The last screen: a short Guided Access reminder and the way into the visitor screens.
struct SetupReadyView: View {
    let flow: SetupFlow
    let onOpenFrontDoor: () -> Void

    var body: some View {
        SetupPage(title: SetupView.readyTitle) {
            VStack(alignment: .leading, spacing: Look.titleToBodySpacing) {
                ForEach(SetupView.guidedAccessLines, id: \.self) { line in
                    Text(line)
                        .lookFont(.body)
                        .foregroundStyle(Look.text)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if let problem = flow.saveProblem {
                SetupMessageText(text: problem)
            }
        } footer: {
            Button("Open the front door", action: onOpenFrontDoor)
                .buttonStyle(SetupPrimaryButtonStyle(theme: Theme(hex: flow.setup.color)))
        }
    }
}
