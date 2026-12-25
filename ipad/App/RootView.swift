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
                return model.isOpen ? FirstView.title : ClosedView.title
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
        VisitorScaffold(
            buildingName: settings.buildingName,
            time: Formatting.timeString(model.now, timeZone: zone),
            theme: model.theme
        ) {
            switch session.state {
            case .idle:
                if model.isOpen {
                    FirstView(settings: settings, theme: model.theme, onRing: { company in
                        session.ring(company)
                    })
                } else {
                    ClosedView(
                        theme: model.theme,
                        nextOpenText: Formatting.nextOpenText(nextOpen: model.doorHours?.nextOpen, timeZone: zone),
                        companies: Formatting.sortedCompanies(settings.companies)
                    )
                }
            case .ringing(let company):
                RingingView(company: company, theme: model.theme, onCancel: { session.cancel() })
            case .coming(let company):
                ComingView(company: company, theme: model.theme)
            case .noAnswer(let company):
                NoAnswerView(
                    company: company,
                    theme: model.theme,
                    onRingAgain: { session.ringAgain() },
                    onChooseAnother: { session.reset() }
                )
            case .bellProblem:
                BellProblemView(theme: model.theme)
            }
        }
    }
}
