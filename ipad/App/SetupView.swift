import SwiftUI

/// The plain start screen. Set-up comes in a later ticket, so there are no buttons yet.
struct SetupView: View {
    static let title = "Let's set up your front door"

    var body: some View {
        VStack {
            Spacer()
            Text(SetupView.title)
                .lookFont(.title)
                .foregroundStyle(Look.text)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Spacer()
        }
        .padding(Look.screenPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Look.background.ignoresSafeArea())
    }
}
