import SwiftUI
import FrontBellCore

/// The first page: is everything working? Each row says in words whether it is good or
/// needs a look, and its button goes to the page that fixes it. Below are Check everything
/// and Ring a test.
struct OverviewPage: View {
    let context: SettingsPageContext
    @State private var selfCheckOpen = false

    private var status: SettingsPageStatus { context.status }

    var body: some View {
        SettingsPageScaffold(
            context: context,
            page: .overview,
            subtitle: "Is everything working?"
        ) {
            VStack(alignment: .leading, spacing: Look.sectionSpacing) {
                VStack(alignment: .leading, spacing: Look.listSpacing) {
                    row(
                        title: "Bells",
                        status: bellsLine,
                        buttonTitle: status.bellsNeedAttention ? "Choose a bell" : "Bells",
                        buttonIdentifier: "overview-bells-action",
                        page: .bells
                    )
                    row(
                        title: "Network",
                        status: networkLine,
                        buttonTitle: "Bells",
                        buttonIdentifier: "overview-network-action",
                        page: .bells
                    )
                    row(
                        title: "Opening hours",
                        status: hoursLine,
                        buttonTitle: "Opening hours",
                        buttonIdentifier: "overview-openingHours-action",
                        page: .openingHours
                    )
                    row(
                        title: "PIN",
                        status: pinLine,
                        buttonTitle: "PIN",
                        buttonIdentifier: "overview-pin-action",
                        page: .pin
                    )
                }
                VStack(alignment: .leading, spacing: Look.buttonSpacing) {
                    SettingsCheckEverything(
                        theme: context.theme,
                        timeZone: context.flow.setup.timeZone,
                        makeModel: context.makeSelfCheck,
                        onTouch: { context.pages.touch(context.flow) },
                        onOpenChange: { selfCheckOpen = $0 }
                    )
                    // While the self-check is open its own Ring a test buttons are the only ones
                    // VoiceOver and the tests can reach.
                    Group {
                        Button("Ring a test") { ringTest() }
                            .buttonStyle(SetupSecondaryButtonStyle(fillsWidth: true))
                            .disabled(testBellID == nil || context.flow.testingBellID != nil)
                            .accessibilityIdentifier("overview-ring-test")
                        if testBellID == nil {
                            Text("Choose a bell first.")
                                .lookFont(.small)
                                .foregroundStyle(Look.secondText)
                        } else if let outcome = context.flow.lastTestOutcome {
                            Text(outcome == .rang ? "It rang." : "The bell did not ring.")
                                .lookFont(.small)
                                .foregroundStyle(Look.secondText)
                        }
                    }
                    .accessibilityHidden(selfCheckOpen)
                }
            }
        }
        .task { await context.pages.checkNetwork() }
    }

    private var bellsLine: String {
        let count = status.companiesWithoutBell
        if count == 0 { return "Good: every company has a bell" }
        if count == 1 { return "Look at this: 1 company has no bell" }
        return "Look at this: \(count) companies have no bell"
    }

    private var networkLine: String {
        guard let denied = status.networkDenied else { return "Checking the local network…" }
        return denied ? "Look at this: local network access is off" : "Good: the bells answer"
    }

    private var hoursLine: String {
        if status.hoursNeedAttention { return "Look at this: no open days" }
        return "Good: \(status.openingHoursState)"
    }

    private var pinLine: String {
        status.pinSet ? "Good: PIN is set" : "Look at this: PIN is not set"
    }

    /// The first company with a bell, for the test ring.
    private var testBellID: String? {
        context.flow.setup.companies.first {
            !($0.bellID ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }?.bellID
    }

    private func ringTest() {
        guard let id = testBellID else { return }
        Task { await context.flow.testBell(id) }
    }

    private func row(
        title: String,
        status: String,
        buttonTitle: String,
        buttonIdentifier: String,
        page: SettingsPageID
    ) -> some View {
        let needsAttention = status.hasPrefix("Look at this")
        return VStack(alignment: .leading, spacing: Look.cardContentSpacing) {
            Text(title)
                .lookFont(.listName)
                .foregroundStyle(Look.text)
            Text(status)
                .lookFont(needsAttention ? .smallBold : .small)
                .foregroundStyle(needsAttention ? Look.text : Look.secondText)
                .fixedSize(horizontal: false, vertical: true)
            Button(buttonTitle) { context.goTo(page) }
                .buttonStyle(SetupSecondaryButtonStyle())
                .accessibilityIdentifier(buttonIdentifier)
        }
        .padding(Look.cardPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Look.card)
        .clipShape(RoundedRectangle(cornerRadius: Look.corner))
        .overlay(
            RoundedRectangle(cornerRadius: Look.corner)
                .strokeBorder(Look.cardBorder, lineWidth: Look.borderWidth)
        )
    }
}
