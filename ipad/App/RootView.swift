import SwiftUI
import UIKit
import FrontBellCore

struct RootView: View {
    let model: AppModel
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Group {
            if let settings = model.settings, let session = model.session {
                VisitorRoot(model: model, settings: settings, session: session)
            } else {
                SetupView()
            }
        }
        .background(Look.background.ignoresSafeArea())
        .task { model.startClock() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { model.refresh() }
        }
        .onChange(of: currentTitle) { _, title in
            UIAccessibility.post(notification: .announcement, argument: title)
        }
    }

    /// The screen's title. VoiceOver says it when the screen changes.
    private var currentTitle: String {
        if let session = model.session {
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
        }
        return SetupView.title
    }
}

/// Every visitor screen, driven only by `RingSession.State` and `DoorHours`.
struct VisitorRoot: View {
    let model: AppModel
    let settings: DoorSettings
    let session: RingSession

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
                            onRing: { company in
                                model.ring(company)
                            }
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
                            } : nil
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
                case .bellProblem:
                    BellProblemView(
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
    }
}
