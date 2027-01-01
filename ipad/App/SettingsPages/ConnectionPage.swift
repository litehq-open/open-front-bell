import SwiftUI
import FrontBellCore

/// The words of the Connection page, kept apart from the screen so they can be tested
/// without one. They never name a connected system.
enum ConnectionPageWords {
    static let subtitle = "Whether this iPad works on its own or with a connected system."
    static let onItsOwnTitle = "Works on its own"
    static let onItsOwnLine = "Everything is kept on this iPad."
    static let connectedTitle = "Connected"
    /// Where to change the pages the system decides: companies, bells, hours and building.
    static let connectedLine = "Companies, bells, hours and building come from the system. Change them there."
    static let appVersion = "App version"
    static let connect = "Connect it to a system"
    static let disconnect = "Disconnect from this system"
    static let disconnectQuestion = "Disconnect from this system?"
    static let disconnectMessage = "This iPad will return to its own front door if it has one."

    static func title(connected: Bool) -> String {
        connected ? connectedTitle : onItsOwnTitle
    }

    static func line(connected: Bool) -> String {
        connected ? connectedLine : onItsOwnLine
    }
}

/// Connection: whether this iPad works on its own or is connected to a system, the way to
/// connect or disconnect, and the app version.
struct ConnectionPage: View {
    let context: SettingsPageContext

    @State private var confirmsDisconnect = false

    private var flow: SettingsFlow { context.flow }
    private var connected: Bool { flow.mode == .connected }

    var body: some View {
        SettingsPageScaffold(
            context: context,
            page: .connection,
            subtitle: ConnectionPageWords.subtitle
        ) {
            VStack(alignment: .leading, spacing: Look.sectionSpacing) {
                statusCard
                if let connection = context.connection {
                    ConnectionBlock(connection: connection)
                }
                if connected {
                    Button(ConnectionPageWords.disconnect) { confirmsDisconnect = true }
                        .buttonStyle(SetupSecondaryButtonStyle(fillsWidth: true))
                } else {
                    Button(ConnectionPageWords.connect, action: context.onConnect)
                        .buttonStyle(SetupSecondaryButtonStyle(fillsWidth: true))
                }
                if let message = flow.message {
                    Text(message).lookFont(.body).foregroundStyle(Look.secondText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .alert(ConnectionPageWords.disconnectQuestion, isPresented: $confirmsDisconnect) {
            Button("Disconnect", role: .destructive) { context.onDisconnect() }
            Button("Cancel", role: .cancel) { confirmsDisconnect = false }
        } message: {
            Text(ConnectionPageWords.disconnectMessage)
        }
    }

    /// On its own or connected in one card, with the app version under it.
    private var statusCard: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: Look.cardContentSpacing) {
                Text(ConnectionPageWords.title(connected: connected))
                    .lookFont(.companyName)
                    .foregroundStyle(Look.text)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("connectionState")
                Text(ConnectionPageWords.line(connected: connected))
                    .lookFont(.body)
                    .foregroundStyle(Look.secondText)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("connectionStateLine")
            }
            .padding(.horizontal, Look.cardPadding)
            .padding(.vertical, Look.cardPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            Rectangle()
                .fill(Look.cardBorder)
                .frame(height: Look.borderWidth)
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: Look.listSpacing) {
                    versionLabel
                    Spacer(minLength: Look.listSpacing)
                    SettingsVersionLine()
                }
                VStack(alignment: .leading, spacing: Look.cardContentSpacing) {
                    versionLabel
                    SettingsVersionLine()
                }
            }
            .padding(.horizontal, Look.cardPadding)
            .padding(.vertical, Look.setupRowVerticalPadding)
            .frame(maxWidth: .infinity, minHeight: Look.setupTargetHeight, alignment: .leading)
        }
        .background(Look.card)
        .clipShape(RoundedRectangle(cornerRadius: Look.corner))
        .overlay(
            RoundedRectangle(cornerRadius: Look.corner)
                .strokeBorder(Look.cardBorder, lineWidth: Look.borderWidth)
        )
    }

    private var versionLabel: some View {
        Text(ConnectionPageWords.appVersion)
            .lookFont(.body)
            .foregroundStyle(Look.text)
            .fixedSize(horizontal: false, vertical: true)
    }
}
