import SwiftUI
import UIKit

@main
struct OpenFrontBellApp: App {
    @State private var model: AppModel

    init() {
        let configuration: AppConfiguration
        #if DEBUG
        configuration = LaunchOptions.current.configuration
        #else
        configuration = .setupOnly
        #endif
        _model = State(initialValue: AppModel(configuration: configuration))
        // A visitor tablet stays on. Any finger resting on the glass never blocks the screen.
        UIApplication.shared.isIdleTimerDisabled = true
    }

    var body: some Scene {
        WindowGroup {
            RootView(model: model)
        }
    }
}
