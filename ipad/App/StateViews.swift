import SwiftUI
import FrontBellCore

/// One action at the bottom of Ringing, No answer or Bell problem.
struct StateAction {
    let title: String
    let filled: Bool
    let action: () -> Void
}

/// Ringing, No answer and Bell problem: the owner colour fills the screen.
struct OwnerStateScreen: View {
    let buildingName: String
    let theme: Theme
    let symbol: String
    let title: String
    let message: String
    var phone: String? = nil
    let pulses: Bool
    let actions: [StateAction]

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(spacing: 0) {
                    Text(buildingName)
                        .lookFont(.headerName)
                        .foregroundStyle(theme.onOwner)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Spacer(minLength: Look.sectionSpacing)
                    VStack(spacing: Look.sectionSpacing) {
                        PulsingSymbol(
                            symbol: symbol,
                            color: theme.onOwner,
                            pulses: PulsingSymbol.moves(ringing: pulses, reduceMotion: reduceMotion)
                        )
                        VStack(spacing: Look.titleToBodySpacing) {
                            Text(title)
                                .lookFont(.stateTitle)
                                .foregroundStyle(theme.onOwner)
                                .accessibilityAddTraits(.isHeader)
                            Text(message)
                                .lookFont(.stateBody)
                                .foregroundStyle(theme.onOwner)
                            if let phone {
                                CompanyPhoneText(phone: phone, color: theme.onOwner)
                            }
                        }
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: Look.stateMaxWidth)
                    }
                    .frame(maxWidth: .infinity)
                    Spacer(minLength: Look.sectionSpacing)
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: Look.buttonSpacing) { actionButtons }
                        VStack(spacing: Look.buttonSpacing) { actionButtons }
                    }
                    .frame(maxWidth: .infinity, alignment: .center)
                }
                .padding(Look.screenPadding)
                .frame(minHeight: geometry.size.height, alignment: .top)
            }
        }
        .background(theme.owner.ignoresSafeArea())
    }

    @ViewBuilder
    private var actionButtons: some View {
        ForEach(Array(actions.enumerated()), id: \.offset) { item in
            let action = item.element
            if action.filled {
                Button(action.title, action: action.action)
                    .buttonStyle(OnOwnerFilledButtonStyle())
            } else {
                Button(action.title, action: action.action)
                    .buttonStyle(OnOwnerOutlineButtonStyle(theme: theme))
            }
        }
    }
}

/// The large symbol inside two darker circles. While a bell rings the circles move slowly,
/// unless Reduce Motion is on. Otherwise they stand still.
struct PulsingSymbol: View {
    let symbol: String
    let color: Color
    let pulses: Bool
    var outerSize: CGFloat = Look.outerCircleSize
    var innerSize: CGFloat = Look.innerCircleSize
    var glyphSize: CGFloat = Look.symbolSize

    @State private var pulsing = false

    static func moves(ringing: Bool, reduceMotion: Bool) -> Bool {
        ringing && !reduceMotion
    }

    private var movement: Animation? {
        pulses ? .easeInOut(duration: 2).repeatForever(autoreverses: true) : nil
    }

    var body: some View {
        ZStack {
            Circle()
                .fill(Look.blackRGB.color.opacity(0.16))
                .frame(width: outerSize, height: outerSize)
                .scaleEffect(pulses && pulsing ? 1.1 : 1)
                .animation(movement, value: pulsing)
            Circle()
                .fill(Look.blackRGB.color.opacity(0.30))
                .frame(width: innerSize, height: innerSize)
                .scaleEffect(pulses && pulsing ? 1.16 : 1)
                .animation(movement, value: pulsing)
            Image(systemName: symbol)
                .font(.system(size: glyphSize, weight: .regular))
                .foregroundStyle(color)
        }
        .frame(width: outerSize, height: outerSize)
        .onAppear {
            pulsing = pulses
        }
        .onChange(of: pulses) { _, newValue in
            pulsing = newValue
        }
        .accessibilityHidden(true)
    }
}

/// Ringing: the bell is ringing in the office.
struct RingingView: View {
    let company: Company
    let buildingName: String
    let theme: Theme
    let onCancel: () -> Void

    static let message = "Please wait here. Someone will open the door."

    static func title(company: Company) -> String {
        "Ringing \(company.name)."
    }

    var body: some View {
        OwnerStateScreen(
            buildingName: buildingName,
            theme: theme,
            symbol: RingOutcome.ringingSymbol,
            title: RingingView.title(company: company),
            message: RingingView.message,
            pulses: true,
            actions: [StateAction(title: "Cancel", filled: false, action: onCancel)]
        )
    }
}

/// Coming: the company answered the bell. Only ever shown from `RingSession.State.coming`.
struct ComingView: View {
    let company: Company
    let buildingName: String
    let theme: Theme
    let onDone: () -> Void

    static let title = "Someone is on the way."
    static let clears = "This screen clears automatically."

    static func message(company: Company) -> String {
        "\(company.name) saw your bell. Please wait by the door."
    }

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(spacing: 0) {
                    Text(buildingName)
                        .lookFont(.headerName)
                        .foregroundStyle(Look.text)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Spacer(minLength: Look.sectionSpacing)
                    VStack(spacing: Look.sectionSpacing) {
                        ZStack {
                            Circle()
                                .fill(Look.defaultOwnerRGB.color)
                                .frame(width: Look.checkCircleSize, height: Look.checkCircleSize)
                            Image(systemName: "checkmark")
                                .font(.system(size: 40, weight: .bold))
                                .foregroundStyle(Look.white)
                        }
                        .accessibilityHidden(true)
                        VStack(spacing: Look.titleToBodySpacing) {
                            Text(ComingView.title)
                                .lookFont(.stateTitle)
                                .foregroundStyle(Look.text)
                                .accessibilityAddTraits(.isHeader)
                            Text(ComingView.message(company: company))
                                .lookFont(.stateBody)
                                .foregroundStyle(Look.text)
                        }
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: Look.stateMaxWidth)
                        Button("Done", action: onDone)
                            .buttonStyle(PrimaryButtonStyle(theme: theme))
                        Text(ComingView.clears)
                            .lookFont(.small)
                            .foregroundStyle(Look.secondText)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    Spacer(minLength: Look.sectionSpacing)
                }
                .padding(Look.screenPadding)
                .frame(minHeight: geometry.size.height, alignment: .top)
            }
        }
        .background(Look.background.ignoresSafeArea())
    }
}

/// No answer: the bell rang or the wait ran out without an answer.
struct NoAnswerView: View {
    let company: Company
    let buildingName: String
    let theme: Theme
    let onRingAgain: () -> Void
    let onChooseAnother: () -> Void

    static let title = "No answer yet."

    var body: some View {
        OwnerStateScreen(
            buildingName: buildingName,
            theme: theme,
            symbol: RingOutcome.noAnswerSymbol,
            title: NoAnswerView.title,
            message: RingOutcome.noAnswerMessage(company: company),
            phone: company.phoneToShow,
            pulses: false,
            actions: RingOutcome.actions(onRingAgain: onRingAgain, onChooseAnother: onChooseAnother)
        )
    }
}

/// Bell problem: the bell failed and no system received the ring. Never pretends it rang.
struct BellProblemView: View {
    let company: Company
    let buildingName: String
    let theme: Theme
    let onRingAgain: () -> Void
    let onChooseAnother: () -> Void

    static let title = "We couldn't ring the bell."

    var body: some View {
        OwnerStateScreen(
            buildingName: buildingName,
            theme: theme,
            symbol: RingOutcome.bellProblemSymbol,
            title: BellProblemView.title,
            message: RingOutcome.bellProblemMessage(company: company),
            phone: company.phoneToShow,
            pulses: false,
            actions: RingOutcome.actions(onRingAgain: onRingAgain, onChooseAnother: onChooseAnother)
        )
    }
}

/// Closed: the door's hours say no ringing right now. On its own the companies are flat rows.
/// When details are on, `onOpen` makes them cards that open the after-hours Details screen.
struct ClosedView: View {
    let settings: DoorSettings
    let theme: Theme
    let time: String
    let nextOpenText: String
    var onOpen: ((Company) -> Void)? = nil
    var onOpenSettings: (() -> Void)? = nil

    static let title = "We're closed right now."

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        GeometryReader { geometry in
            let wide = geometry.size.width > geometry.size.height
            let scrolls = dynamicTypeSize > .large
            let layout = DirectoryLayout(
                settings: settings,
                wide: wide,
                accessibility: dynamicTypeSize.isAccessibilitySize
            )
            let header = VisitorHeader(
                buildingName: settings.buildingName,
                logoURL: settings.logoURL,
                time: time,
                theme: theme,
                title: ClosedView.title,
                words: nextOpenText,
                hoursLine: nil,
                wide: wide && !scrolls,
                closed: true,
                onOpenSettings: onOpenSettings
            )
            if scrolls {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        header
                        closedContent(layout: layout, scrolls: true)
                            .padding(.horizontal, Look.cardsPadding)
                            .padding(.top, Look.sectionSpacing)
                            .padding(.bottom, Look.cardsPadding)
                    }
                }
            } else if wide {
                HStack(alignment: .top, spacing: 0) {
                    header
                    GeometryReader { _ in
                        closedContent(layout: layout, scrolls: false)
                            .padding(Look.cardsPadding)
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    header
                    GeometryReader { _ in
                        closedContent(layout: layout, scrolls: false)
                            .padding(.horizontal, Look.cardsPadding)
                            .padding(.top, Look.sectionSpacing)
                            .padding(.bottom, Look.cardsPadding)
                    }
                }
            }
        }
        .background(Look.background.ignoresSafeArea())
    }

    @ViewBuilder
    private func closedContent(layout: DirectoryLayout, scrolls: Bool) -> some View {
        VStack(alignment: .leading, spacing: Look.gridSpacing) {
            if let notice = settings.notice, !notice.isEmpty {
                NoticeView(text: notice)
            }
            if let onOpen {
                messageCards(layout: layout, scrolls: scrolls, onOpen: onOpen)
            } else if scrolls {
                flatRows(layout)
            } else {
                ScrollView { flatRows(layout) }
                    .scrollBounceBehavior(.basedOnSize)
            }
        }
    }

    private func flatRows(_ layout: DirectoryLayout) -> some View {
        ClosedCompanyList(companies: layout.companies, columns: layout.columns, nameSize: layout.nameSize)
    }

    @ViewBuilder
    private func messageCards(
        layout: DirectoryLayout,
        scrolls: Bool,
        onOpen: @escaping (Company) -> Void
    ) -> some View {
        if layout.kind == .fullList {
            if scrolls {
                messageRows(layout.companies, onOpen: onOpen)
            } else {
                ScrollView { messageRows(layout.companies, onOpen: onOpen) }
            }
        } else if scrolls {
            CompanyGrid(
                companies: layout.companies,
                theme: theme,
                columns: layout.columns,
                nameSize: layout.nameSize,
                rowHeight: nil,
                action: .leaveMessage,
                onTap: onOpen
            )
        } else {
            GeometryReader { geometry in
                CompanyGrid(
                    companies: layout.companies,
                    theme: theme,
                    columns: layout.columns,
                    nameSize: layout.nameSize,
                    rowHeight: closedRowHeight(
                        available: geometry.size.height,
                        count: layout.companies.count,
                        columns: layout.columns
                    ),
                    action: .leaveMessage,
                    onTap: onOpen
                )
            }
        }
    }

    private func messageRows(_ companies: [Company], onOpen: @escaping (Company) -> Void) -> some View {
        LazyVStack(alignment: .leading, spacing: Look.listSpacing) {
            ForEach(companies) { company in
                CompanyRow(company: company, theme: theme, action: .leaveMessage, onTap: onOpen)
            }
        }
    }

    private func closedRowHeight(available: CGFloat, count: Int, columns: Int) -> CGFloat {
        let columnCount = max(1, columns)
        let rows = max(1, Int(ceil(Double(max(1, count)) / Double(columnCount))))
        let spacing = CGFloat(rows - 1) * Look.gridSpacing
        let fit = (available - spacing) / CGFloat(rows)
        let maximum = Look.cardMaxHeight(companyCount: settings.companies.count)
        return min(maximum, max(Look.targetHeight, floor(fit)))
    }
}
