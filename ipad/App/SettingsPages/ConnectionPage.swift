import SwiftUI
import FrontBellCore

/// Connection: whether this iPad works on its own or is connected to a system.
struct ConnectionPage: View {
    let context: SettingsPageContext

    @State private var confirmsDisconnect = false

    private var flow: SettingsFlow { context.flow }

    var body: some View {
        SettingsPageScaffold(
            context: context,
            page: .connection
        ) {
            VStack(alignment: .leading, spacing: Look.sectionSpacing) {
                if let connection = context.connection {
                    ConnectionBlock(connection: connection)
                }
                if flow.mode == .connected {
                    Button("Disconnect from this system") { confirmsDisconnect = true }
                        .buttonStyle(SetupSecondaryButtonStyle(fillsWidth: true))
                } else {
                    Button("Connect it to a system", action: context.onConnect)
                        .buttonStyle(SetupSecondaryButtonStyle(fillsWidth: true))
                }
                if let message = flow.message {
                    Text(message).lookFont(.body).foregroundStyle(Look.secondText)
                }
                SettingsVersionLine()
            }
        }
        .alert("Disconnect from this system?", isPresented: $confirmsDisconnect) {
            Button("Disconnect", role: .destructive) { context.onDisconnect() }
            Button("Cancel", role: .cancel) { confirmsDisconnect = false }
        } message: {
            Text("This iPad will return to its own front door if it has one.")
        }
    }
}
