import SwiftUI
import UIKit
import FrontBellCore

struct RootView: View {
    let runtime: AppRuntime
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            switch runtime.stage {
            case .loading:
                Look.background.ignoresSafeArea()
            case .setup:
                if let flow = runtime.setupFlow {
                    SetupView(flow: flow) {
                        Task { await runtime.openFrontDoor(from: flow) }
                    } onConnect: {
                        runtime.openConnect()
                    }
                }
            case .connecting:
                ConnectSystemView(
                    code: runtime.connectCode,
                    approveURL: runtime.connectApproveURL,
                    message: runtime.connectMessage,
                    note: runtime.connectNote,
                    connecting: runtime.isConnecting,
                    onConnect: { runtime.connect(address: $0) },
                    onCancel: { runtime.cancelConnect() }
                )
            case .choosingPIN:
                ChooseDoorPINView { first, confirmation in
                    await runtime.choosePIN(first, confirmation: confirmation)
                }
            case .waitingForSettings:
                if let wait = runtime.firstSettingsWait { WaitingForSettingsView(wait: wait) }
            case .visitor:
                if let settingsFlow = runtime.settingsFlow {
                    SettingsScreen(
                        flow: settingsFlow,
                        onDone: { Task { await runtime.closeSettings() } },
                        onDisconnect: { Task { await runtime.disconnect() } },
                        onConnect: { runtime.openConnect(fromSettings: true) },
                        connection: runtime.connection,
                        makeSelfCheck: { runtime.makeSelfCheckModel() },
                        checkLocalNetwork: { await runtime.settingsLocalNetworkDenied() },
                        now: { runtime.settingsNow() },
                        setSaveBeforeClose: { hook in runtime.setSettingsSaveBeforeClose(hook) }
                    )
                } else if let model = runtime.visitorModel,
                   let settings = model.settings,
                   let session = model.session {
                    VisitorRoot(model: model, settings: settings, session: session) {
                        Task { await runtime.openSettings() }
                    }
                }
            }
        }
        .transaction { $0.disablesAnimations = runtime.noAnimations }
        .background(Look.background.ignoresSafeArea())
        .task { await runtime.start() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { runtime.sceneBecameActive() }
            else if runtime.settingsFlow != nil { Task { await runtime.closeSettings() } }
        }
        .onChange(of: currentTitle) { _, title in
            UIAccessibility.post(notification: .announcement, argument: title)
        }
    }

    /// The screen's title. VoiceOver says it when the screen changes.
    private var currentTitle: String {
        switch runtime.stage {
        case .setup:
            guard let flow = runtime.setupFlow else { return "" }
            return SetupView.title(for: flow.screen)
        case .connecting:
            return "Connect it to a system"
        case .choosingPIN:
            return ChooseDoorPINView.title
        case .waitingForSettings:
            return FirstSettingsWait.title
        case .visitor:
            guard let model = runtime.visitorModel, let session = model.session else { return "" }
            switch session.state {
            case .idle:
                if model.isOpen { return FirstView.title }
                if let company = model.afterHoursCompany {
                    return AfterHoursDetailsView.title(company: company)
                }
                return ClosedView.title
            case .ringing(let company):
                return RingingView.title(company: company)
            case .coming:
                return ComingView.title
            case .noAnswer:
                return NoAnswerView.title
            case .bellProblem:
                return BellProblemView.title
            }
        case .loading:
            return ""
        }
    }
}

/// Every visitor screen, driven only by `RingSession.State` and `DoorHours`.
struct VisitorRoot: View {
    let model: AppModel
    let settings: DoorSettings
    let session: RingSession
    var onOpenSettings: (() -> Void)? = nil

    private var zone: TimeZone { model.timeZone }

    var body: some View {
        Group {
            if let form = model.ringDetailsForm, let ringState = DetailsRingState(session.state) {
                DetailsStateScreen(
                    state: ringState,
                    buildingName: settings.buildingName,
                    theme: model.theme,
                    form: form,
                    onCancel: { model.cancelRing() },
                    onRingAgain: { model.ringAgain() },
                    onChooseAnother: { model.chooseAnother() }
                )
            } else {
                switch session.state {
                case .idle:
                    if model.isOpen {
                        FirstView(
                            settings: settings,
                            theme: model.theme,
                            time: Formatting.timeString(model.now, timeZone: zone),
                            hoursLine: model.bellHoursLine,
                            clock: model.time,
                            showsFooter: !model.showsDetails,
                            onRing: { company in
                                model.ring(company)
                            },
                            onOpenSettings: onOpenSettings,
                            onSearching: { model.isSearching = $0 }
                        )
                    } else if let company = model.afterHoursCompany, let form = model.afterHoursForm {
                        AfterHoursDetailsView(
                            company: company,
                            form: form,
                            buildingName: settings.buildingName,
                            theme: model.theme,
                            privacyText: settings.privacyText,
                            onBack: { model.closeAfterHours() }
                        )
                    } else {
                        ClosedView(
                            settings: settings,
                            theme: model.theme,
                            time: Formatting.timeString(model.now, timeZone: zone),
                            nextOpenText: Formatting.nextOpenText(
                                nextOpen: model.doorHours?.nextOpen,
                                timeZone: zone
                            ),
                            onOpen: model.showsDetails ? { company in
                                model.openAfterHours(company)
                            } : nil,
                            onOpenSettings: onOpenSettings
                        )
                    }
                case .ringing(let company):
                    RingingView(
                        company: company,
                        buildingName: settings.buildingName,
                        theme: model.theme,
                        onCancel: { model.cancelRing() }
                    )
                case .coming(let company):
                    ComingView(
                        company: company,
                        buildingName: settings.buildingName,
                        theme: model.theme,
                        onDone: { model.comingDone() }
                    )
                case .noAnswer(let company):
                    NoAnswerView(
                        company: company,
                        buildingName: settings.buildingName,
                        theme: model.theme,
                        onRingAgain: { model.ringAgain() },
                        onChooseAnother: { model.chooseAnother() }
                    )
                case .bellProblem(let company):
                    BellProblemView(
                        company: company,
                        buildingName: settings.buildingName,
                        theme: model.theme,
                        onRingAgain: { model.ringAgain() },
                        onChooseAnother: { model.chooseAnother() }
                    )
                }
            }
        }
        .onChange(of: session.state) { _, _ in
            model.sessionStateDidChange()
        }
        .background(Look.background.ignoresSafeArea())
        .statusBarHidden(true)
    }
}
