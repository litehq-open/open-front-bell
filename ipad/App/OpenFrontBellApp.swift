import SwiftUI
import UIKit

@main
struct OpenFrontBellApp: App {
    @State private var runtime: AppRuntime

    init() {
        let launch: AppLaunch
        #if DEBUG
        let options = LaunchOptions.current
        launch = AppLaunch(
            noAnimations: options.noAnimations,
            samples: options.useSamples ? options.configuration : nil,
            resetSetup: options.setupReset,
            seedOwnSettings: options.seedOwnSettings,
            finderMode: options.finderMode,
            setupCompanyCount: options.setupCompanyCount,
            buildingName: options.buildingName,
            fixedTime: options.startTime,
            heldTime: options.useSamples ? nil : options.heldTime(),
            connectTransport: options.pretendConnect ? PretendConnectTransport(approvalPage: options.pretendApprovalPage) : nil,
            seedConnected: options.pretendConnectedRuntime,
            connectedTransport: options.pretendConnectedRuntime ? PretendConnectedTransport(givesSettings: !options.pretendNoSettings) : nil
        )
        if options.noAnimations {
            UIView.setAnimationsEnabled(false)
        }
        #else
        launch = .standard
        #endif
        _runtime = State(initialValue: AppRuntime(launch: launch))
        // A visitor tablet stays on. Any finger resting on the glass never blocks the screen.
        UIApplication.shared.isIdleTimerDisabled = true
    }

    var body: some Scene {
        WindowGroup {
            RootView(runtime: runtime)
        }
    }
}
