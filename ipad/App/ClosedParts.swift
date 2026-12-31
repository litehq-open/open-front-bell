import SwiftUI
import FrontBellCore

/// The "Closed" mark on the closed block. Words and a symbol, so it never depends on colour.
struct ClosedMark: View {
    static let text = "Closed"

    var body: some View {
        HStack(spacing: Look.cardContentSpacing) {
            Image(systemName: "minus.circle.fill")
                .font(.system(size: Look.smallestSize, weight: .semibold))
                .accessibilityHidden(true)
            Text(ClosedMark.text)
                .lookFont(.smallBold)
        }
        .foregroundStyle(Look.white)
        .padding(.horizontal, Look.badgeHorizontalPadding)
        .padding(.vertical, Look.badgeVerticalPadding)
        .background(Look.text)
        .clipShape(RoundedRectangle(cornerRadius: Look.corner))
    }
}

/// The companies while closed on an iPad used on its own: flat rows that are not buttons,
/// because there is nothing to tap.
struct ClosedCompanyList: View {
    let companies: [Company]
    let columns: Int
    let nameSize: CGFloat

    var body: some View {
        LazyVGrid(
            columns: Array(
                repeating: GridItem(.flexible(minimum: Look.zero), spacing: Look.gridSpacing, alignment: .topLeading),
                count: max(1, columns)
            ),
            alignment: .leading,
            spacing: Look.gridSpacing
        ) {
            ForEach(companies) { company in
                VStack(alignment: .leading, spacing: Look.cardContentSpacing) {
                    Text(company.name)
                        .lookFont(.companyName(size: nameSize))
                        .foregroundStyle(Look.text)
                    if let whereToFind = company.whereToFind, !whereToFind.isEmpty {
                        Text(whereToFind)
                            .lookFont(.small)
                            .foregroundStyle(Look.secondText)
                    }
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: Look.targetHeight, alignment: .leading)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Formatting.cardLabel(company, ringing: false))
                .accessibilityAddTraits(.isStaticText)
            }
        }
    }
}
