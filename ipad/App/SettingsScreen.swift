import SwiftUI
import FrontBellCore

/// Settings: the PIN gate first, then the seven Settings pages in their frame.
@MainActor
struct SettingsScreen: View {
    private enum Field: Hashable {
        case pinText
    }

    let flow: SettingsFlow
    let onDone: () -> Void
    let onDisconnect: () -> Void
    let onConnect: () -> Void
    var connection: DoorConnection? = nil
    let makeSelfCheck: () -> SelfCheckModel?
    /// Called with the save hook while the pages are open, so the runtime saves typed text
    /// before the PIN gate locks, and with nil once Settings closes.
    var setSaveBeforeClose: @MainActor (SettingsSaveBeforeClose?) -> Void = { _ in }

    @AppStorage(SettingsMenuPreference.key) private var menuHidden = false
    @State private var pinText = ""
    @State private var model: SettingsPagesModel
    @State private var menuHost = ChoiceMenuHost()
    @FocusState private var focused: Field?

    init(
        flow: SettingsFlow,
        onDone: @escaping () -> Void,
        onDisconnect: @escaping () -> Void,
        onConnect: @escaping () -> Void,
        connection: DoorConnection? = nil,
        makeSelfCheck: @escaping () -> SelfCheckModel?,
        checkLocalNetwork: @escaping @MainActor () async -> Bool = { await LocalNetworkCheck.isDenied() },
        now: @escaping @MainActor () -> Date = { Date() },
        setSaveBeforeClose: @escaping @MainActor (SettingsSaveBeforeClose?) -> Void = { _ in }
    ) {
        self.flow = flow
        self.onDone = onDone
        self.onDisconnect = onDisconnect
        self.onConnect = onConnect
        self.connection = connection
        self.makeSelfCheck = makeSelfCheck
        self.setSaveBeforeClose = setSaveBeforeClose
        _model = State(initialValue: SettingsPagesModel(networkCheck: checkLocalNetwork, now: now))
    }

    var body: some View {
        Group {
            if flow.gate == .open {
                SettingsPagesFrame(
                    flow: flow,
                    model: model,
                    menuHost: menuHost,
                    onDone: onDone,
                    onDisconnect: onDisconnect,
                    onConnect: onConnect,
                    connection: connection,
                    makeSelfCheck: makeSelfCheck,
                    menuHidden: $menuHidden
                )
                .environment(menuHost)
                .overlay {
                    ChoiceMenuOverlay(host: menuHost)
                }
            } else {
                gate
            }
        }
        .background(Look.background.ignoresSafeArea())
        .task {
            await flow.refreshWait()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                // An idle close locks the gate, so save the page a second before it is due.
                if flow.gate == .open, model.isAboutToBeIdle() {
                    await model.saveBeforeClosing()
                }
                if flow.checkIdle() { onDone(); break }
                await flow.refreshWait()
            }
        }
        .task(id: flow.gate) {
            if flow.gate == .open {
                model.markOpened()
                setSaveBeforeClose { [model] in await model.saveBeforeClosing() }
                await model.checkNetwork()
            } else {
                setSaveBeforeClose(nil)
            }
        }
        .onDisappear { setSaveBeforeClose(nil) }
    }

    private var isWaiting: Bool {
        if case .waiting = flow.gate { true } else { false }
    }

    private var gate: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Look.sectionSpacing) {
                Text("Enter your PIN")
                    .lookFont(.title)
                    .foregroundStyle(Look.text)
                SecureField("", text: $pinText)
                    .textContentType(.oneTimeCode)
                    .keyboardType(.numbersAndPunctuation).privacySensitive()
                    .focused($focused, equals: .pinText)
                    .accessibilityLabel("Enter your 6-number PIN")
                    .onChange(of: pinText) { _, _ in flow.touch() }
                if case .waiting(let seconds) = flow.gate {
                    Text("Try again in \(seconds) seconds.").lookFont(.body)
                } else if let message = flow.message {
                    Text(message).lookFont(.body)
                }
                Button("Continue") { let entered = pinText; pinText = ""; Task { _ = await flow.unlock(entered) } }
                    .buttonStyle(SetupPrimaryButtonStyle(theme: Theme(hex: flow.setup.color)))
                    .disabled(isWaiting)
                Button("Cancel", action: onDone).buttonStyle(SetupSecondaryButtonStyle())
            }
            .padding(Look.blockPadding)
        }
        .scrollBounceBehavior(.basedOnSize)
        .simultaneousGesture(DragGesture(minimumDistance: 0).onEnded { _ in flow.touch() })
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if focused != nil {
                KeyboardNavigationBar(title: "Done") { focused = nil }
            }
        }
    }
}
