import SwiftUI
import FrontBellCore

/// The "Check everything" button in Settings and the screen it opens. The screen
/// closes with Settings, also when Settings closes itself after a while.
struct SettingsCheckEverything: View {
    let theme: Theme
    let timeZone: String
    let makeModel: () -> SelfCheckModel?
    let onTouch: () -> Void
    let onOpenChange: (Bool) -> Void
    @State private var model: SelfCheckModel?

    var body: some View {
        Button("Check everything") {
            onTouch()
            model = makeModel()
            onOpenChange(model != nil)
        }
        .buttonStyle(SetupSecondaryButtonStyle(fillsWidth: true))
        .fullScreenCover(item: $model, onDismiss: { onOpenChange(false) }) { shown in
            SelfCheckScreen(
                model: shown,
                theme: theme,
                timeZone: Formatting.timeZone(timeZone),
                onBack: { model = nil }
            )
            .simultaneousGesture(DragGesture(minimumDistance: 0).onEnded { _ in onTouch() })
        }
    }
}

/// The version and build at the foot of Settings.
struct SettingsVersionLine: View {
    var body: some View {
        Text(AppRuntime.appVersion.words)
            .lookFont(.small)
            .foregroundStyle(Look.secondText)
            .accessibilityIdentifier("settingsVersion")
    }
}

/// The facts of the self-check in plain words, with a test ring beside each bell.
struct SelfCheckScreen: View {
    let model: SelfCheckModel
    let theme: Theme
    let timeZone: TimeZone
    let onBack: () -> Void

    var body: some View {
        SetupPage(title: "Check everything") {
            if let result = model.result {
                VStack(alignment: .leading, spacing: Look.listSpacing) {
                    ForEach(SelfCheckWords.lines(result, timeZone: timeZone), id: \.self) { line in
                        SetupMessageText(text: line)
                    }
                }
                ForEach(result.report.bells, id: \.id) { bell in
                    bellRow(bell, in: result)
                }
            }
            if model.isChecking {
                SetupMessageText(text: "Checking…")
            }
        } footer: {
            SetupFooter {
                Button("Back", action: onBack)
                    .buttonStyle(SetupSecondaryButtonStyle())
            } trailing: {
                Button("Check again") { Task { await model.check() } }
                    .buttonStyle(SetupPrimaryButtonStyle(theme: theme))
                    .disabled(model.isChecking)
            }
        }
        .task { await model.check() }
        .onDisappear { model.stopTest() }
    }

    private func bellRow(_ bell: SelfCheckReport.Bell, in result: SelfCheckResult) -> some View {
        VStack(alignment: .leading, spacing: Look.listSpacing) {
            Text(SelfCheckWords.bellTitle(bell, in: result))
                .lookFont(.listName)
                .foregroundStyle(Look.text)
            Text(SelfCheckWords.bellLine(bell))
                .lookFont(.body)
                .foregroundStyle(Look.text)
            Text("Bell id \(bell.id)")
                .lookFont(.small)
                .foregroundStyle(Look.secondText)
            if let words = model.testWords(bell.id) {
                Text(words)
                    .lookFont(.body)
                    .foregroundStyle(Look.text)
            }
            if model.isRinging(bell.id) {
                Button("Cancel") { model.stopTest() }
                    .buttonStyle(SetupSecondaryButtonStyle())
            } else {
                Button("Ring a test") { model.ringTest(bell.id) }
                    .buttonStyle(SetupSecondaryButtonStyle())
                    .disabled(model.isRinging)
                    .accessibilityHint(SelfCheckWords.bellTitle(bell, in: result))
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}
