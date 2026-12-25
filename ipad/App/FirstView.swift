import SwiftUI
import FrontBellCore

/// First screen: choose the company you are visiting.
struct FirstView: View {
    static let title = "Who are you visiting?"
    static let explanation = "Tap the company. We ring the bell in their office and someone comes to open the door."

    let settings: DoorSettings
    let theme: Theme
    let onRing: (Company) -> Void

    @State private var query = ""
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var companies: [Company] {
        Formatting.sortedCompanies(settings.companies)
    }

    private var shown: [Company] {
        companies.filter { Formatting.matches($0, query: query) }
    }

    var body: some View {
        GeometryReader { geometry in
            let columns = Look.columnCount(
                width: geometry.size.width,
                height: geometry.size.height,
                accessibility: dynamicTypeSize.isAccessibilitySize
            )
            ScrollView {
                VStack(alignment: .leading, spacing: Look.zero) {
                    ScreenTitle(text: FirstView.title)
                    if let notice = settings.notice, !notice.isEmpty {
                        NoticeView(text: notice)
                            .padding(.top, Look.titleToBodySpacing)
                    }
                    Text(FirstView.explanation)
                        .lookFont(.body)
                        .foregroundStyle(Look.text)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, Look.titleToBodySpacing)
                    if Look.showsSearch(companyCount: companies.count) {
                        SearchField(text: $query)
                            .padding(.top, Look.sectionSpacing)
                    }
                    CompanyGrid(companies: shown, enabled: true, theme: theme, columns: columns, onRing: onRing)
                        .padding(.top, Look.sectionSpacing)
                }
                .padding(Look.screenPadding)
                .frame(maxWidth: Look.contentMaxWidth, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
        }
    }
}

/// Search above the cards. Only shown when there are more than 24 companies.
struct SearchField: View {
    @Binding var text: String

    var body: some View {
        TextField("Search companies", text: $text)
            .lookFont(.body)
            .foregroundStyle(Look.text)
            .textFieldStyle(.plain)
            .padding(.horizontal, Look.cardPadding)
            .frame(maxWidth: .infinity, minHeight: Look.searchHeight, alignment: .leading)
            .background(Look.card)
            .clipShape(RoundedRectangle(cornerRadius: Look.corner))
            .overlay(
                RoundedRectangle(cornerRadius: Look.corner)
                    .strokeBorder(Look.cardBorder, lineWidth: Look.borderWidth)
            )
            .accessibilityLabel("Search companies")
    }
}

/// The company cards in a grid: 2 columns upright, 3 on its side, 1 for large text.
struct CompanyGrid: View {
    let companies: [Company]
    let enabled: Bool
    let theme: Theme
    let columns: Int
    let onRing: (Company) -> Void

    var body: some View {
        LazyVGrid(
            columns: Array(
                repeating: GridItem(.flexible(minimum: Look.zero), spacing: Look.gridSpacing, alignment: .top),
                count: columns
            ),
            alignment: .leading,
            spacing: Look.gridSpacing
        ) {
            ForEach(companies) { company in
                CompanyCard(company: company, enabled: enabled, theme: theme, onRing: onRing)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            }
        }
    }
}

/// One company. The whole card is one button.
struct CompanyCard: View {
    let company: Company
    let enabled: Bool
    let theme: Theme
    let onRing: (Company) -> Void

    var body: some View {
        Button {
            onRing(company)
        } label: {
            VStack(alignment: .leading, spacing: Look.cardContentSpacing) {
                Text(company.name)
                    .lookFont(.companyName)
                    .foregroundStyle(enabled ? Look.text : Look.secondText)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let whereToFind = company.whereToFind, !whereToFind.isEmpty {
                    Text(whereToFind)
                        .lookFont(.body)
                        .foregroundStyle(Look.secondText)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                Text("Ring")
                    .lookFont(.cardAction)
                    .foregroundStyle(enabled ? theme.onOwner : Look.secondText)
                    .padding(.horizontal, Look.badgeHorizontalPadding)
                    .padding(.vertical, Look.badgeVerticalPadding)
                    .background(enabled ? theme.owner : Look.cardBorder)
                    .clipShape(RoundedRectangle(cornerRadius: Look.corner))
                    .padding(.top, Look.cardContentSpacing)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(CardButtonStyle(theme: theme, enabled: enabled))
        .disabled(!enabled)
        .accessibilityLabel(Formatting.cardLabel(company))
    }
}
