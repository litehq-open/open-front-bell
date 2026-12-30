import SwiftUI
import FrontBellCore

/// Step 1: the building's name, colour, words and time zone.
struct SetupNameLookView: View {
    static let title = "Name and look"

    let flow: SetupFlow

    private enum Field: Hashable {
        case buildingName
        case welcome
        case notice
    }

    @FocusState private var focused: Field?
    @State private var showsTimeZonePicker = false

    private var colorBinding: Binding<Color> {
        Binding(
            get: { Look.ownerRGB(flow.setup.color).color },
            set: { color in flow.setColor(RGB(color: color).hex) }
        )
    }

    var body: some View {
        SetupPage(
            title: Self.title,
            subtitle: "Step 1 of 3"
        ) {
            VStack(alignment: .leading, spacing: Look.sectionSpacing) {
                SetupLabeledField("Building name (needed)", focused: focused == .buildingName) {
                    TextField("", text: nameBinding)
                        .textInputAutocapitalization(.words)
                        .autocorrectionDisabled()
                        .submitLabel(.next)
                        .onSubmit { focused = .welcome }
                        .focused($focused, equals: .buildingName)
                        .accessibilityLabel("Building name (needed)")
                }

                SetupLabeledField("Color", focused: false) {
                    ColorPicker("", selection: colorBinding, supportsOpacity: false)
                        .labelsHidden()
                        .frame(maxWidth: .infinity, minHeight: Look.setupTargetHeight, alignment: .leading)
                        .accessibilityLabel("Color")
                }

                SetupLabeledField("Welcome words", focused: focused == .welcome) {
                    TextField("", text: welcomeBinding, axis: .vertical)
                        .lineLimit(2...4)
                        .textInputAutocapitalization(.sentences)
                        .submitLabel(.next)
                        .onSubmit { focused = .notice }
                        .focused($focused, equals: .welcome)
                        .accessibilityLabel("Welcome words")
                }

                SetupLabeledField("Small notice", focused: focused == .notice) {
                    TextField("", text: noticeBinding, axis: .vertical)
                        .lineLimit(2...4)
                        .textInputAutocapitalization(.sentences)
                        .submitLabel(.done)
                        .onSubmit { focused = nil }
                        .focused($focused, equals: .notice)
                        .accessibilityLabel("Small notice")
                }

                VStack(alignment: .leading, spacing: Look.detailsFieldSpacing) {
                    Text("Time zone")
                        .lookFont(.body)
                        .foregroundStyle(Look.text)
                        .accessibilityHidden(true)
                    Button {
                        showsTimeZonePicker = true
                    } label: {
                        SetupMenuLabel(title: SetupTimeZone.name(for: flow.setup.timeZone))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Time zone")
                    .accessibilityValue(SetupTimeZone.name(for: flow.setup.timeZone))
                    .accessibilityHint("Change time zone")
                }

                if let message = flow.stepMessage {
                    SetupMessageText(text: message)
                }
                if let problem = flow.saveProblem {
                    SetupMessageText(text: problem)
                }
            }
        } footer: {
            SetupFooter {
                Button("Back") { flow.goBack() }
                    .buttonStyle(SetupSecondaryButtonStyle(fillsWidth: true))
            } trailing: {
                Button("Continue") { Task { await flow.advance() } }
                    .buttonStyle(SetupPrimaryButtonStyle(theme: Theme(hex: flow.setup.color)))
                    .disabled(!flow.canContinue(from: .nameAndLook))
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                if focused != nil {
                    Button(focused == .notice ? "Done" : "Next") {
                        switch focused {
                        case .buildingName: focused = .welcome
                        case .welcome: focused = .notice
                        case .notice, nil: focused = nil
                        }
                    }
                }
            }
        }
        .onAppear {
            if focused == nil { focused = .buildingName }
        }
        .sheet(isPresented: $showsTimeZonePicker) {
            SetupTimeZonePicker(
                selectedIdentifier: flow.setup.timeZone,
                onChoose: { identifier in
                    flow.setTimeZone(identifier)
                    showsTimeZonePicker = false
                },
                onClose: { showsTimeZonePicker = false }
            )
        }
    }

    private var nameBinding: Binding<String> {
        Binding(
            get: { flow.setup.buildingName },
            set: { flow.setBuildingName($0) }
        )
    }

    private var welcomeBinding: Binding<String> {
        Binding(
            get: { flow.setup.welcome ?? "" },
            set: { flow.setWelcome($0) }
        )
    }

    private var noticeBinding: Binding<String> {
        Binding(
            get: { flow.setup.notice ?? "" },
            set: { flow.setNotice($0) }
        )
    }
}
