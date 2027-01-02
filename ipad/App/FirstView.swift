import SwiftUI
import FrontBellCore

/// First screen and Find a company: choose the company you are visiting.
struct FirstView: View {
    static let title = "Who are you visiting?"
    static let explanation = "Tap the company. We ring the bell in their office and someone comes to open the door."
    static let findTitle = "Find a company"
    static let findExplanation = "Type part of the name, or scroll the list."
    static let mostVisitedHeading = "Most visited"
    static let footer = "Ringing a bell needs no details from you."
    static let nothingFoundTitle = "Nothing found."
    static let nothingFoundWords = "Check the spelling, or clear the box to see every company."

    let settings: DoorSettings
    let theme: Theme
    let time: String
    let hoursLine: String?
    let clock: any TimeSource
    /// False when details are on: the sentence would then not be true.
    let showsFooter: Bool
    let onRing: (Company) -> Void
    var onOpenSettings: (() -> Void)? = nil
    var onSearching: ((Bool) -> Void)? = nil

    @State private var mode: Mode = .first
    @State private var query = ""
    @State private var shouldFocusSearch = false
    @State private var touchCount = 0
    @State private var windowSize = CGSize.zero
    @FocusState private var searchFocused: Bool
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private enum Mode {
        case first
        case find
    }

    private var filtered: [Company] {
        CompanySearch.filter(DirectoryLayout.sortedByName(settings.companies), query: query)
    }

    var body: some View {
        GeometryReader { geometry in
            // The keyboard shortens the space the screen has, not the shape of the
            // screen. Keep upright/sideways stable while the visitor types.
            let screenSize = windowSize == .zero ? geometry.size : windowSize
            let wide = screenSize.width > screenSize.height
            let scrolls = dynamicTypeSize > .large
            let layout = DirectoryLayout(
                settings: settings,
                wide: wide,
                accessibility: dynamicTypeSize.isAccessibilitySize
            )
            screen(layout: layout, wide: wide && !scrolls, scrolls: scrolls)
                .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .background(
            GeometryReader { full in
                Color.clear.preference(key: WindowSizeKey.self, value: full.size)
            }
            .ignoresSafeArea(.keyboard)
        )
        .onPreferenceChange(WindowSizeKey.self) { size in
            if size.width > 0, size.height > 0, size != windowSize {
                windowSize = size
            }
        }
        .background(Look.background.ignoresSafeArea())
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onEnded { _ in touchCount += 1 }
        )
        .task(id: idleResetKey) { await idleReset() }
        .onChange(of: query) { _, newValue in
            if mode == .first && !newValue.isEmpty {
                searchFocused = true
                mode = .find
            }
        }
        .onChange(of: mode) { _, newMode in
            if newMode == .first {
                searchFocused = false
            }
        }
        .onChange(of: mode == .find || !query.isEmpty) { _, searching in onSearching?(searching) }
        .onDisappear { onSearching?(false) }
    }

    /// The header and the content, in the same structure for First and Find so the
    /// search field keeps its identity and the keyboard stays open while typing.
    @ViewBuilder
    private func screen(layout: DirectoryLayout, wide: Bool, scrolls: Bool) -> some View {
        if scrolls {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header(wide: wide)
                    content(layout: layout, scrolls: true)
                        .padding(.horizontal, Look.cardsPadding)
                        .padding(.top, Look.sectionSpacing)
                        .padding(.bottom, Look.cardsPadding)
                }
            }
        } else if wide {
            HStack(alignment: .top, spacing: 0) {
                header(wide: wide)
                GeometryReader { _ in
                    content(layout: layout, scrolls: false)
                        .padding(Look.cardsPadding)
                }
            }
        } else {
            VStack(alignment: .leading, spacing: 0) {
                header(wide: wide)
                GeometryReader { _ in
                    content(layout: layout, scrolls: false)
                        .padding(.horizontal, Look.cardsPadding)
                        .padding(.top, Look.sectionSpacing)
                        .padding(.bottom, Look.cardsPadding)
                }
            }
        }
    }

    private func header(wide: Bool) -> VisitorHeader {
        let isFind = mode == .find
        let title: String
        let words: String
        let back: (() -> Void)?
        if isFind {
            title = FirstView.findTitle
            words = FirstView.findExplanation
            back = backToFirst
        } else {
            title = FirstView.title
            words = FirstView.explanation
            back = nil
        }
        return VisitorHeader(
            buildingName: settings.buildingName,
            logoURL: settings.logoURL,
            time: time,
            theme: theme,
            title: title,
            words: words,
            hoursLine: hoursLine,
            wide: wide,
            closed: false,
            onBack: back,
            onOpenSettings: onOpenSettings
        )
    }

    /// One content stack for First and Find, so the search field keeps its identity
    /// and the keyboard stays open while the visitor types.
    @ViewBuilder
    private func content(layout: DirectoryLayout, scrolls: Bool) -> some View {
        let showsSearch = mode == .find || layout.showsSearch
        VStack(alignment: .leading, spacing: Look.gridSpacing) {
            noticeView
            if showsSearch {
                SearchField(text: $query, focus: $searchFocused)
                    .onAppear {
                        if shouldFocusSearch {
                            searchFocused = true
                            shouldFocusSearch = false
                        }
                    }
            }
            if mode == .find {
                findResults(scrolls: scrolls)
            } else if layout.kind == .fullList {
                fullListResults(layout: layout, scrolls: scrolls)
            } else {
                firstResults(layout: layout, scrolls: scrolls)
            }
        }
    }

    @ViewBuilder
    private func firstResults(layout: DirectoryLayout, scrolls: Bool) -> some View {
        if layout.kind == .mostVisited {
            Text(FirstView.mostVisitedHeading)
                .lookFont(.headerName)
                .foregroundStyle(Look.text)
                .accessibilityAddTraits(.isHeader)
        }
        if scrolls {
            CompanyGrid(
                companies: layout.companies,
                theme: theme,
                columns: layout.columns,
                nameSize: layout.nameSize,
                rowHeight: nil,
                action: .ring,
                onTap: ring
            )
        } else {
            GeometryReader { geometry in
                CompanyGrid(
                    companies: layout.companies,
                    theme: theme,
                    columns: layout.columns,
                    nameSize: layout.nameSize,
                    rowHeight: gridRowHeight(
                        available: geometry.size.height,
                        count: layout.companies.count,
                        columns: layout.columns
                    ),
                    action: .ring,
                    onTap: ring
                )
            }
        }
        if layout.kind == .mostVisited {
            Button("See all \(layout.total) companies") {
                openFind(focus: false)
            }
            .buttonStyle(SecondaryButtonStyle(fillsWidth: true))
        }
        footer
    }

    @ViewBuilder
    private func fullListResults(layout: DirectoryLayout, scrolls: Bool) -> some View {
        if scrolls {
            rows(layout.companies)
            footer
        } else {
            ScrollView {
                rows(layout.companies)
            }
            footer
        }
    }

    @ViewBuilder
    private func findResults(scrolls: Bool) -> some View {
        if filtered.isEmpty && !CompanySearch.normalized(query).isEmpty {
            if scrolls {
                nothingFound
            } else {
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    nothingFound
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        } else if scrolls {
            rows(filtered)
            footer
        } else {
            ScrollView {
                rows(filtered)
            }
            footer
        }
    }

    private var nothingFound: some View {
        VStack(spacing: Look.titleToBodySpacing) {
            Text(FirstView.nothingFoundTitle)
                .lookFont(.companyName)
                .foregroundStyle(Look.text)
                .multilineTextAlignment(.center)
            Text(FirstView.nothingFoundWords)
                .lookFont(.body)
                .foregroundStyle(Look.secondText)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .center)
        .padding(.top, Look.sectionSpacing)
    }

    // MARK: Pieces

    @ViewBuilder
    private var noticeView: some View {
        if let notice = settings.notice, !notice.isEmpty {
            NoticeView(text: notice)
        }
    }

    @ViewBuilder
    private var footer: some View {
        if showsFooter {
            Text(FirstView.footer)
                .lookFont(.small)
                .foregroundStyle(Look.secondText)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func rows(_ companies: [Company]) -> some View {
        LazyVStack(alignment: .leading, spacing: Look.listSpacing) {
            ForEach(companies) { company in
                CompanyRow(
                    company: company,
                    theme: theme,
                    action: .ring,
                    onTap: ring
                )
            }
        }
    }

    private func gridRowHeight(available: CGFloat, count: Int, columns: Int) -> CGFloat {
        let columnCount = max(1, columns)
        let rows = max(1, Int(ceil(Double(max(1, count)) / Double(columnCount))))
        let spacing = CGFloat(rows - 1) * Look.gridSpacing
        let fit = (available - spacing) / CGFloat(rows)
        let maximum = Look.cardMaxHeight(companyCount: settings.companies.count)
        return min(maximum, max(Look.targetHeight, floor(fit)))
    }

    // MARK: Actions

    private func ring(_ company: Company) {
        query = ""
        shouldFocusSearch = false
        searchFocused = false
        mode = .first
        onRing(company)
    }

    private func openFind(focus: Bool) {
        shouldFocusSearch = focus
        query = ""
        mode = .find
    }

    private func backToFirst() {
        query = ""
        shouldFocusSearch = false
        searchFocused = false
        mode = .first
    }

    private var idleResetKey: String {
        "\(mode == .find ? "find" : "first")|\(query)|\(touchCount)"
    }

    @MainActor
    private func idleReset() async {
        do {
            try await clock.sleep(for: .seconds(60))
        } catch {
            return
        }
        guard !Task.isCancelled else { return }
        if !query.isEmpty || mode == .find {
            query = ""
            shouldFocusSearch = false
            searchFocused = false
            mode = .first
        }
    }
}

/// The size of the screen with the keyboard left out of it.
struct WindowSizeKey: PreferenceKey {
    static let defaultValue = CGSize.zero

    static func reduce(value: inout CGSize, nextValue: () -> CGSize) {
        let next = nextValue()
        if next.width > 0, next.height > 0 {
            value = next
        }
    }
}

/// Search above the cards and at the top of Find a company.
struct SearchField: View {
    @Binding var text: String
    let focus: FocusState<Bool>.Binding

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(Look.secondText)
                .accessibilityHidden(true)
            ZStack(alignment: .leading) {
                if text.isEmpty {
                    Text("Find a company")
                        .lookFont(.body)
                        .foregroundStyle(Look.secondText)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
                TextField("", text: $text)
                    .lookFont(.body)
                    .foregroundStyle(Look.text)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textFieldStyle(.plain)
                    .focused(focus)
                    .submitLabel(.search)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .accessibilityLabel("Find a company")
            }
        }
        .padding(.horizontal, Look.cardPadding)
        .frame(maxWidth: .infinity, minHeight: Look.searchHeight, alignment: .leading)
        .background(Look.card)
        .clipShape(RoundedRectangle(cornerRadius: Look.corner))
        .overlay(
            RoundedRectangle(cornerRadius: Look.corner)
                .strokeBorder(Look.searchBorder, lineWidth: Look.borderWidth)
        )
    }
}

/// The company cards in a grid. Columns and name size come from `DirectoryLayout`.
struct CompanyGrid: View {
    let companies: [Company]
    let theme: Theme
    let columns: Int
    let nameSize: CGFloat
    let rowHeight: CGFloat?
    let action: CardAction
    let onTap: (Company) -> Void

    var body: some View {
        LazyVGrid(
            columns: Array(
                repeating: GridItem(.flexible(minimum: Look.zero), spacing: Look.gridSpacing, alignment: .top),
                count: max(1, columns)
            ),
            alignment: .leading,
            spacing: Look.gridSpacing
        ) {
            ForEach(companies) { company in
                CompanyCard(
                    company: company,
                    theme: theme,
                    nameSize: nameSize,
                    height: rowHeight,
                    action: action,
                    onTap: onTap
                )
            }
        }
    }
}

/// One company. The whole card is one button.
struct CompanyCard: View {
    let company: Company
    let theme: Theme
    let nameSize: CGFloat
    let height: CGFloat?
    let action: CardAction
    let onTap: (Company) -> Void

    var body: some View {
        Button {
            onTap(company)
        } label: {
            VStack(alignment: .leading, spacing: 0) {
                Text(company.name)
                    .lookFont(.companyName(size: nameSize))
                    .foregroundStyle(Look.text)
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Spacer(minLength: Look.cardContentSpacing)
                switch action {
                case .ring:
                    placeBesideAction
                case .leaveMessage:
                    // These words are longer: on a narrow card they go below the place.
                    ViewThatFits(in: .horizontal) {
                        placeBesideAction
                        VStack(alignment: .leading, spacing: Look.cardContentSpacing) {
                            place
                            CardActionLabel(action: action, theme: theme)
                                .frame(maxWidth: .infinity, alignment: .trailing)
                        }
                    }
                }
            }
        }
        .buttonStyle(CardButtonStyle(height: height))
        .accessibilityLabel(action.label(for: company))
    }

    private var placeBesideAction: some View {
        HStack(alignment: .bottom, spacing: 12) {
            place
            Spacer(minLength: 0)
            CardActionLabel(action: action, theme: theme)
        }
    }

    @ViewBuilder
    private var place: some View {
        if let whereToFind = company.whereToFind, !whereToFind.isEmpty {
            Text(whereToFind)
                .lookFont(.small)
                .foregroundStyle(Look.secondText)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
    }
}

/// One company in the full list or Find a company. The whole row is one button.
struct CompanyRow: View {
    let company: Company
    let theme: Theme
    let action: CardAction
    let onTap: (Company) -> Void

    var body: some View {
        Button {
            onTap(company)
        } label: {
            HStack(alignment: .center, spacing: 16) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(company.name)
                        .lookFont(.listName)
                        .foregroundStyle(Look.text)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    if let whereToFind = company.whereToFind, !whereToFind.isEmpty {
                        Text(whereToFind)
                            .lookFont(.small)
                            .foregroundStyle(Look.secondText)
                            .multilineTextAlignment(.leading)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                CardActionLabel(action: action, theme: theme)
            }
        }
        .buttonStyle(ListRowButtonStyle())
        .accessibilityLabel(action.label(for: company))
    }
}
