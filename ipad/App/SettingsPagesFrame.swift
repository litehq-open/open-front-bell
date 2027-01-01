import SwiftUI
import UIKit
import Observation
import FrontBellCore

/// Where the side menu's Hide menu / Show menu choice is kept between launches.
enum SettingsMenuPreference {
    static let key = "settingsMenuHidden"
}

/// The seven pages of Settings, in the order they appear in the menu and on the page button.
enum SettingsPageID: String, CaseIterable, Identifiable, Sendable {
    case overview
    case companies
    case bells
    case openingHours
    case building
    case pin
    case connection

    var id: String { rawValue }

    var name: String {
        switch self {
        case .overview: return "Overview"
        case .companies: return "Companies"
        case .bells: return "Bells"
        case .openingHours: return "Opening hours"
        case .building: return "Building"
        case .pin: return "PIN"
        case .connection: return "Connection"
        }
    }

    var index: Int { Self.allCases.firstIndex(of: self) ?? 0 }
    var number: Int { index + 1 }

    var previous: SettingsPageID? {
        let position = index
        return position > 0 ? Self.allCases[position - 1] : nil
    }

    var next: SettingsPageID? {
        let position = index
        return position + 1 < Self.allCases.count ? Self.allCases[position + 1] : nil
    }
}

/// What the app already knows about each page, in plain words for the menu, the page list
/// and the Overview. Kept apart from the views so the words can be tested without a screen.
struct SettingsPageStatus: Equatable, Sendable {
    let companyCount: Int
    let companiesWithoutBell: Int
    let openDays: Int
    let pinSet: Bool
    /// Nil while the local network check has not answered yet.
    let networkDenied: Bool?
    let connected: Bool
    let buildingName: String

    init(
        companyCount: Int,
        companiesWithoutBell: Int,
        openDays: Int,
        pinSet: Bool,
        networkDenied: Bool?,
        connected: Bool,
        buildingName: String
    ) {
        self.companyCount = companyCount
        self.companiesWithoutBell = companiesWithoutBell
        self.openDays = openDays
        self.pinSet = pinSet
        self.networkDenied = networkDenied
        self.connected = connected
        self.buildingName = buildingName
    }

    @MainActor
    init(flow: SettingsFlow, networkDenied: Bool?) {
        let companies = flow.setup.companies
        self.init(
            companyCount: companies.count,
            companiesWithoutBell: companies.filter {
                ($0.bellID ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }.count,
            openDays: Set(flow.setup.hours.map(\.day)).count,
            pinSet: flow.gate == .open,
            networkDenied: networkDenied,
            connected: flow.mode == .connected,
            buildingName: flow.setup.buildingName
        )
    }

    var bellsNeedAttention: Bool { companiesWithoutBell > 0 }
    var networkNeedsAttention: Bool { networkDenied == true }
    var hoursNeedAttention: Bool { openDays == 0 }
    var pinNeedsAttention: Bool { !pinSet }

    var attentionCount: Int {
        var count = 0
        if bellsNeedAttention { count += 1 }
        if networkNeedsAttention { count += 1 }
        if hoursNeedAttention { count += 1 }
        if pinNeedsAttention { count += 1 }
        return count
    }

    var overviewState: String {
        switch attentionCount {
        case 0: return "Everything works"
        case 1: return "Look at 1 thing"
        default: return "Look at \(attentionCount) things"
        }
    }

    var companiesState: String {
        "\(companyCount) \(companyCount == 1 ? "company" : "companies")"
    }

    var bellsState: String {
        if companiesWithoutBell > 0 {
            return "\(companiesWithoutBell) without a bell"
        }
        let bells = max(0, companyCount - companiesWithoutBell)
        return "\(bells) \(bells == 1 ? "bell" : "bells")"
    }

    var openingHoursState: String {
        if openDays == 0 { return "No open days" }
        return "\(openDays) \(openDays == 1 ? "day" : "days") a week"
    }

    var pinState: String { pinSet ? "Set" : "Not set" }

    var connectionState: String { connected ? "Connected" : "Works on its own" }

    func state(for page: SettingsPageID) -> String {
        switch page {
        case .overview: return overviewState
        case .companies: return companiesState
        case .bells: return bellsState
        case .openingHours: return openingHoursState
        case .building: return buildingName
        case .pin: return pinState
        case .connection: return connectionState
        }
    }

    /// Whether a page's state line says "look at this" in words, not only in colour.
    func needsAttention(_ page: SettingsPageID) -> Bool {
        switch page {
        case .overview: return attentionCount > 0
        case .bells: return bellsNeedAttention
        case .openingHours: return hoursNeedAttention
        case .pin: return pinNeedsAttention
        case .companies, .building, .connection: return false
        }
    }
}

/// Which page is showing, whether a field is being typed in, and what the local network
/// check said. The pages and the frame share this one small model.
@MainActor @Observable
final class SettingsPagesModel {
    var selectedPage: SettingsPageID = .overview
    /// True while a text field on any page has the keyboard focus. Swipe waits for it.
    var isTyping = false
    /// Nil until the local network check answers.
    var networkDenied: Bool?

    @ObservationIgnored private let networkCheck: @MainActor () async -> Bool
    @ObservationIgnored private var isChecking = false

    init(networkCheck: @escaping @MainActor () async -> Bool = { await LocalNetworkCheck.isDenied() }) {
        self.networkCheck = networkCheck
    }

    func checkNetwork() async {
        guard networkDenied == nil, !isChecking else { return }
        isChecking = true
        networkDenied = await networkCheck()
        isChecking = false
    }
}

/// What every page gets from the frame. Pages read the flow and the shared page model,
/// ask to move to another page, and build the self-check or connection actions through here.
@MainActor
struct SettingsPageContext {
    let flow: SettingsFlow
    let pages: SettingsPagesModel
    /// True when there is no side menu (upright, or the menu is hidden): the page ends with
    /// Before and Next.
    let showsEndNavigation: Bool
    let goTo: (SettingsPageID) -> Void
    let makeSelfCheck: () -> SelfCheckModel?
    let onConnect: () -> Void
    let onDisconnect: () -> Void
    let connection: DoorConnection?

    var theme: Theme { Theme(hex: flow.setup.color) }
    var status: SettingsPageStatus { SettingsPageStatus(flow: flow, networkDenied: pages.networkDenied) }
}

/// One Settings page: the scrolling topic with its title, its content and, when there is no
/// side menu, the Before and Next buttons at the end.
struct SettingsPageScaffold<Content: View>: View {
    let context: SettingsPageContext
    let page: SettingsPageID
    let subtitle: String?
    let keyboardButton: String?
    let keyboardAction: () -> Void
    @ViewBuilder let content: Content

    init(
        context: SettingsPageContext,
        page: SettingsPageID,
        subtitle: String? = nil,
        keyboardButton: String? = nil,
        keyboardAction: @escaping () -> Void = {},
        @ViewBuilder content: () -> Content
    ) {
        self.context = context
        self.page = page
        self.subtitle = subtitle
        self.keyboardButton = keyboardButton
        self.keyboardAction = keyboardAction
        self.content = content()
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Look.sectionSpacing) {
                VStack(alignment: .leading, spacing: Look.titleToBodySpacing) {
                    Text(page.name)
                        .lookFont(.title)
                        .foregroundStyle(Look.text)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("pageTitle")
                    if let subtitle {
                        Text(subtitle)
                            .lookFont(.body)
                            .foregroundStyle(Look.secondText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                content
                if context.showsEndNavigation {
                    SettingsPageEndNavigation(page: page, goTo: context.goTo)
                }
            }
            .padding(.horizontal, Look.blockPadding)
            .padding(.vertical, Look.screenPadding)
            .frame(maxWidth: Look.stateMaxWidth, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let keyboardButton {
                KeyboardNavigationBar(title: keyboardButton, action: keyboardAction)
            }
        }
        .simultaneousGesture(TapGesture().onEnded { context.flow.touch() })
    }
}

/// "Before: <page>" and "Next: <page>" at the end of a page when there is no side menu.
struct SettingsPageEndNavigation: View {
    let page: SettingsPageID
    let goTo: (SettingsPageID) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Look.buttonSpacing) {
            Rectangle()
                .fill(Look.cardBorder)
                .frame(height: Look.borderWidth)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Look.buttonSpacing) {
                    beforeButton
                    Spacer(minLength: 0)
                    nextButton
                }
                VStack(alignment: .leading, spacing: Look.buttonSpacing) {
                    nextButton
                    beforeButton
                }
            }
        }
        .padding(.top, Look.sectionSpacing)
    }

    @ViewBuilder
    private var beforeButton: some View {
        if let previous = page.previous {
            Button("Before: \(previous.name)") { goTo(previous) }
                .buttonStyle(SetupSecondaryButtonStyle())
                .accessibilityIdentifier("beforePage")
        }
    }

    @ViewBuilder
    private var nextButton: some View {
        if let next = page.next {
            Button("Next: \(next.name)") { goTo(next) }
                .buttonStyle(SetupSecondaryButtonStyle())
                .accessibilityIdentifier("nextPageEnd")
        }
    }
}

/// The Settings frame: top bar, side menu on its side, the page button and arrows, the seven
/// pages kept alive side by side, Before and Next when there is no side menu, and swipes.
struct SettingsPagesFrame: View {
    let flow: SettingsFlow
    let model: SettingsPagesModel
    let menuHost: ChoiceMenuHost
    let onDone: () -> Void
    let onDisconnect: () -> Void
    let onConnect: () -> Void
    let connection: DoorConnection?
    let makeSelfCheck: () -> SelfCheckModel?
    @Binding var menuHidden: Bool

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    // TEMPORARY swipe debug, remove before the frame is final.
    @State private var panNote = "P0"
    @State private var swipeNote = "S0"
    @State private var topNote = "T0"

    var body: some View {
        GeometryReader { geometry in
            let wide = geometry.size.width > geometry.size.height
            let uprightForm = !wide || dynamicTypeSize.isAccessibilitySize
            let showSideMenu = !uprightForm && !menuHidden
            let status = SettingsPageStatus(flow: flow, networkDenied: model.networkDenied)
            let context = SettingsPageContext(
                flow: flow,
                pages: model,
                showsEndNavigation: !showSideMenu,
                goTo: { page in select(page) },
                makeSelfCheck: makeSelfCheck,
                onConnect: onConnect,
                onDisconnect: onDisconnect,
                connection: connection
            )
            VStack(spacing: 0) {
                topBar(uprightForm: uprightForm, showSideMenu: showSideMenu)
                HStack(spacing: 0) {
                    if showSideMenu {
                        sideMenu(status: status)
                    }
                    ZStack(alignment: .topLeading) {
                        ForEach(SettingsPageID.allCases) { page in
                            pageView(page, context: context)
                                .opacity(page == model.selectedPage ? 1 : 0)
                                .allowsHitTesting(page == model.selectedPage)
                                .accessibilityHidden(page != model.selectedPage)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(
                        PageSwipeCatcher(
                            onTouch: { flow.touch() },
                            onSwipe: { start, translation in
                                handleSwipe(start: start, translation: translation)
                            },
                            onDebug: { note in
                                DispatchQueue.main.async { panNote = note }
                            }
                        )
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    )
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            // TEMPORARY swipe debug, remove before the frame is final.
            .overlay(alignment: .bottomLeading) {
                Text("G\(Int(geometry.size.width))x\(Int(geometry.size.height)) | \(topNote) | \(panNote) | \(swipeNote)")
                    .font(.system(size: 8))
                    .allowsHitTesting(false)
                    .accessibilityIdentifier("swipeDebug")
            }
        }
    }

    // MARK: Top bar

    private func topBar(uprightForm: Bool, showSideMenu: Bool) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Look.headerSpacing) {
                topBarLeft(uprightForm: uprightForm, showSideMenu: showSideMenu)
                Spacer(minLength: Look.headerSpacing)
                doneButton
            }
            VStack(alignment: .leading, spacing: Look.headerSpacing) {
                topBarLeft(uprightForm: uprightForm, showSideMenu: showSideMenu)
                doneButton
            }
        }
        .padding(.horizontal, Look.screenPadding)
        .padding(.vertical, Look.headerPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Look.card)
        // TEMPORARY swipe debug, remove before the frame is final.
        .background(
            GeometryReader { proxy in
                Color.clear
                    .onAppear {
                        DispatchQueue.main.async { topNote = "T\(Int(proxy.size.width))x\(Int(proxy.size.height))" }
                    }
                    .onChange(of: proxy.size) { _, size in
                        DispatchQueue.main.async { topNote = "T\(Int(size.width))x\(Int(size.height))" }
                    }
            }
        )
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Look.cardBorder)
                .frame(height: Look.borderWidth)
        }
        .simultaneousGesture(DragGesture(minimumDistance: 0).onEnded { _ in flow.touch() })
    }

    @ViewBuilder
    private func topBarLeft(uprightForm: Bool, showSideMenu: Bool) -> some View {
        if uprightForm {
            pageControl
        } else if showSideMenu {
            HStack(spacing: Look.headerSpacing) {
                Button("Hide menu") { menuHidden = true }
                    .buttonStyle(SetupSecondaryButtonStyle())
                    .accessibilityIdentifier("hideMenu")
                Text("Settings")
                    .lookFont(.listName)
                    .foregroundStyle(Look.text)
            }
        } else {
            HStack(spacing: Look.headerSpacing) {
                Button("Show menu") { menuHidden = false }
                    .buttonStyle(SetupSecondaryButtonStyle())
                    .accessibilityIdentifier("showMenu")
                pageControl
            }
        }
    }

    private var doneButton: some View {
        Button("Back to the front door", action: onDone)
            .buttonStyle(SetupPrimaryButtonStyle(theme: Theme(hex: flow.setup.color)))
            .fixedSize(horizontal: true, vertical: false)
            .accessibilityIdentifier("backToFrontDoor")
    }

    /// The one control between the arrows: "<Page name>, <n> of 7". Tapping it opens the
    /// same list of pages as the side menu.
    private var pageControl: some View {
        let current = model.selectedPage
        return HStack(spacing: 0) {
            arrowButton(direction: -1)
            Rectangle()
                .fill(Look.searchBorder)
                .frame(width: Look.borderWidth)
            ChoiceMenu(
                title: "Page",
                choices: pageChoices,
                selection: Binding(
                    get: { current.rawValue },
                    set: { value in
                        if let value, let page = SettingsPageID(rawValue: value) { select(page) }
                    }
                ),
                displayValue: "\(current.name), \(current.number) of \(SettingsPageID.allCases.count)",
                ownerHex: flow.setup.color,
                identifier: "pageButton",
                fillsWidth: false,
                showsFieldBorder: false
            )
            Rectangle()
                .fill(Look.searchBorder)
                .frame(width: Look.borderWidth)
            arrowButton(direction: 1)
        }
        .background(Look.card)
        .clipShape(RoundedRectangle(cornerRadius: Look.corner))
        .overlay(
            RoundedRectangle(cornerRadius: Look.corner)
                .strokeBorder(Look.searchBorder, lineWidth: Look.borderWidth)
        )
    }

    private var pageChoices: [ChoiceMenuChoice] {
        let status = SettingsPageStatus(flow: flow, networkDenied: model.networkDenied)
        return SettingsPageID.allCases.map { page in
            ChoiceMenuChoice(id: page.rawValue, title: page.name, detail: status.state(for: page))
        }
    }

    @ViewBuilder
    private func arrowButton(direction: Int) -> some View {
        let target = direction < 0 ? model.selectedPage.previous : model.selectedPage.next
        let label = target.map { "Go to \($0.name)" }
            ?? (direction < 0 ? "No page before this" : "No page after this")
        Button {
            if let target { select(target) }
        } label: {
            Image(systemName: direction < 0 ? "chevron.left" : "chevron.right")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(target == nil ? Look.searchBorder : Look.text)
                .frame(width: Look.settingsArrowWidth)
                .frame(minHeight: Look.choiceMenuFieldHeight)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(target == nil)
        .accessibilityLabel(label)
        .accessibilityIdentifier(direction < 0 ? "previousPage" : "nextPage")
    }

    // MARK: Side menu

    private func sideMenu(status: SettingsPageStatus) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(SettingsPageID.allCases) { page in
                    sideMenuRow(page, status: status)
                }
            }
            .padding(.vertical, Look.listSpacing)
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(width: Look.settingsMenuWidth)
        .background(Look.card)
        .overlay(alignment: .trailing) {
            Rectangle()
                .fill(Look.cardBorder)
                .frame(width: Look.borderWidth)
        }
    }

    private func sideMenuRow(_ page: SettingsPageID, status: SettingsPageStatus) -> some View {
        let isChosen = page == model.selectedPage
        let needsAttention = status.needsAttention(page)
        let theme = Theme(hex: flow.setup.color)
        let titleColor = isChosen ? theme.onOwner : Look.text
        let stateColor = isChosen ? theme.onOwner : (needsAttention ? Look.text : Look.secondText)
        return Button {
            select(page)
        } label: {
            VStack(alignment: .leading, spacing: Look.cardContentSpacing) {
                Text(page.name)
                    .lookFont(.listName)
                    .foregroundStyle(titleColor)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Text(status.state(for: page))
                    .lookFont(needsAttention ? .smallBold : .small)
                    .foregroundStyle(stateColor)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, Look.settingsMenuRowHorizontalPadding)
            .padding(.vertical, Look.settingsMenuRowVerticalPadding)
            .frame(maxWidth: .infinity, minHeight: Look.settingsMenuRowMinHeight, alignment: .leading)
            .background(isChosen ? theme.owner : Color.clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(page.name)
        .accessibilityValue(status.state(for: page))
        .accessibilityAddTraits(isChosen ? .isSelected : [])
        .accessibilityIdentifier("menu-\(page.rawValue)")
    }

    // MARK: Pages and moving between them

    @ViewBuilder
    private func pageView(_ page: SettingsPageID, context: SettingsPageContext) -> some View {
        switch page {
        case .overview: OverviewPage(context: context)
        case .companies: CompaniesPage(context: context)
        case .bells: BellsPage(context: context)
        case .openingHours: OpeningHoursPage(context: context)
        case .building: BuildingPage(context: context)
        case .pin: PINPage(context: context)
        case .connection: ConnectionPage(context: context)
        }
    }

    private func select(_ page: SettingsPageID) {
        guard page != model.selectedPage else {
            menuHost.close()
            return
        }
        model.selectedPage = page
        model.isTyping = false
        menuHost.close()
        dismissKeyboard()
        flow.touch()
    }

    private func dismissKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    // MARK: Swipe

    private func handleSwipe(start: CGPoint, translation: CGSize) {
        // TEMPORARY swipe debug, remove before the frame is final.
        let debugBounds = SwipeGuard.windowBounds
        swipeNote = "S t\(model.isTyping ? 1 : 0) sw\(SwipeGuard.startsOnSwitch(at: start) ? 1 : 0) b\(Int(debugBounds?.width ?? -1))x\(Int(debugBounds?.height ?? -1)) x\(Int(start.x)) y\(Int(start.y)) dx\(Int(translation.width)) dy\(Int(translation.height))"
        guard !model.isTyping else { return }
        guard !SwipeGuard.startsOnSwitch(at: start) else { return }
        guard let bounds = SwipeGuard.windowBounds else { return }
        let margin = Look.swipeEdgeMargin
        guard start.x > margin, start.x < bounds.width - margin,
              start.y > margin, start.y < bounds.height - margin else { return }
        let dx = translation.width
        let dy = translation.height
        guard abs(dx) >= Look.swipeMinDistance, abs(dx) > 2 * abs(dy) else { return }
        if dx < 0 {
            if let next = model.selectedPage.next { select(next) }
        } else {
            if let previous = model.selectedPage.previous { select(previous) }
        }
    }
}

/// Watches drags over the page area for swipe left and right. It uses a UIKit pan
/// recognizer on the window so it sees the drag beside the page's scroll view, fields
/// and buttons; touches outside the page area or over a presented screen are ignored.
struct PageSwipeCatcher: UIViewRepresentable {
    let onTouch: @MainActor () -> Void
    let onSwipe: @MainActor (CGPoint, CGSize) -> Void
    // TEMPORARY swipe debug, remove before the frame is final.
    let onDebug: @MainActor (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onTouch: onTouch, onSwipe: onSwipe, onDebug: onDebug)
    }

    func makeUIView(context: Context) -> SwipeCatcherView {
        let view = SwipeCatcherView()
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = false
        context.coordinator.view = view
        view.onWindowChange = { [weak coordinator = context.coordinator] window in
            coordinator?.attach(to: window)
        }
        return view
    }

    func updateUIView(_ uiView: SwipeCatcherView, context: Context) {
        context.coordinator.onTouch = onTouch
        context.coordinator.onSwipe = onSwipe
        context.coordinator.onDebug = onDebug
        context.coordinator.attach(to: uiView.window)
    }

    static func dismantleUIView(_ uiView: SwipeCatcherView, coordinator: Coordinator) {
        coordinator.detach()
    }

    final class SwipeCatcherView: UIView {
        var onWindowChange: (@MainActor (UIWindow?) -> Void)?

        override func sizeThatFits(_ size: CGSize) -> CGSize {
            size
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            onWindowChange?(window)
        }
    }

    /// A pan that lets the scroll view, fields and buttons keep their own gestures.
    final class SwipePanRecognizer: UIPanGestureRecognizer {
        override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }
        override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        weak var view: UIView?
        weak var window: UIWindow?
        private var recognizer: SwipePanRecognizer?
        var onTouch: @MainActor () -> Void
        var onSwipe: @MainActor (CGPoint, CGSize) -> Void
        var onDebug: @MainActor (String) -> Void

        init(
            onTouch: @escaping @MainActor () -> Void,
            onSwipe: @escaping @MainActor (CGPoint, CGSize) -> Void,
            onDebug: @escaping @MainActor (String) -> Void
        ) {
            self.onTouch = onTouch
            self.onSwipe = onSwipe
            self.onDebug = onDebug
            super.init()
        }

        func attach(to newWindow: UIWindow?) {
            guard newWindow !== window else { return }
            detach()
            guard let newWindow else { return }
            let pan = SwipePanRecognizer(target: self, action: #selector(handlePan(_:)))
            pan.delegate = self
            pan.cancelsTouchesInView = false
            pan.delaysTouchesBegan = false
            pan.delaysTouchesEnded = false
            pan.maximumNumberOfTouches = 1
            newWindow.addGestureRecognizer(pan)
            recognizer = pan
            window = newWindow
            onDebug("A v\(Int(view?.bounds.width ?? -1))x\(Int(view?.bounds.height ?? -1)) w\(Int(newWindow.bounds.width))x\(Int(newWindow.bounds.height))")
        }

        func detach() {
            if let recognizer { window?.removeGestureRecognizer(recognizer) }
            recognizer = nil
            window = nil
        }

        @objc private func handlePan(_ recognizer: UIPanGestureRecognizer) {
            if recognizer.state == .began {
                onTouch()
                return
            }
            guard recognizer.state == .ended || recognizer.state == .cancelled || recognizer.state == .failed else { return }
            guard let window, let view, view.window != nil else {
                onDebug("E s\(recognizer.state.rawValue) nowin")
                return
            }
            let moved = recognizer.translation(in: window)
            let end = recognizer.location(in: window)
            let start = CGPoint(x: end.x - moved.x, y: end.y - moved.y)
            let inPage = view.bounds.contains(view.convert(start, from: window))
            let hit = window.hitTest(start, with: nil)
            let topOk = hit != nil && Self.topChild(of: hit, in: window) === Self.topChild(of: view, in: window)
            let vf = view.convert(view.bounds, to: window)
            onDebug("E s\(recognizer.state.rawValue) m\(Int(moved.x)),\(Int(moved.y)) st\(Int(start.x)),\(Int(start.y)) in\(inPage ? 1 : 0) top\(topOk ? 1 : 0) v\(Int(view.bounds.width))x\(Int(view.bounds.height)) vf\(Int(vf.origin.x)),\(Int(vf.origin.y)),\(Int(vf.width)),\(Int(vf.height))")
            guard recognizer.state == .ended else { return }
            guard inPage else { return }
            guard topOk else { return }
            onSwipe(start, CGSize(width: moved.x, height: moved.y))
        }

        private static func topChild(of view: UIView?, in window: UIWindow) -> UIView? {
            var current = view
            while let parent = current?.superview {
                if parent === window { return current }
                current = parent
            }
            return nil
        }

        nonisolated func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            true
        }
    }
}

/// The small UIKit checks behind the swipe rule: never start on a switch, and leave the
/// screen edges to iPadOS.
@MainActor
enum SwipeGuard {
    private static var keyWindow: UIWindow? {
        let windows = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
        return windows.first(where: \.isKeyWindow) ?? windows.first
    }

    static var windowBounds: CGRect? { keyWindow?.bounds }

    static func startsOnSwitch(at point: CGPoint) -> Bool {
        guard let window = keyWindow else { return false }
        var view = window.hitTest(point, with: nil)
        while let current = view {
            if current is UISwitch { return true }
            view = current.superview
        }
        return false
    }
}
