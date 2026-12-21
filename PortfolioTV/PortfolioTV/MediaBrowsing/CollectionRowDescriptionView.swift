import PortfolioShared
import PortfolioSharedUI
import SwiftUI

/// What a collection's row on Home says of the collection, the row's first item, before its posters
/// (#107), as Home's banner describes an item: its logo, else its name, what it holds and when, and its
/// overview. Nothing in it takes focus, so Left and Right go between the posters and the sidebar as in
/// any row.
struct CollectionRowDescriptionView: View {
    let description: CollectionRowDescription
    let logoURL: URL?

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.spacing) {
            title
            Text(description.summary)
                .font(Metrics.summaryFont)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            if let overview = description.overview {
                Text(overview)
                    .font(Metrics.overviewFont)
                    .foregroundStyle(.secondary)
                    .lineLimit(Metrics.overviewLineLimit)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("browse.collection")
    }

    @ViewBuilder private var title: some View {
        if let logoURL {
            MediaDetailInfoView.LogoView(url: logoURL, fit: Metrics.logoFit)
            .accessibilityElement()
            .accessibilityLabel(description.name)
        } else {
            Text(description.name)
                .font(.title2)
                .bold()
                .lineLimit(2)
        }
    }
}

extension CollectionRowDescriptionView {
    struct Metrics {
        /// As a card's details are, as Home's banner shows them: its logo's size, as much of the screen
        /// as the banner's whatever its shape (`LogoFit`), the name's font, and a smaller, dimmer overview.
        /// The overview's four lines are mine.
        static var logoFit: LogoFit { MediaCardView.Metrics.detailsLogoFit }
        static let spacing: CGFloat = 16
        static var summaryFont: Font { .caption.weight(.medium) }
        static var overviewFont: Font { .caption }
        static let overviewLineLimit = 4
    }
}

#if DEBUG
#Preview {
    CollectionRowDescriptionView(description: CollectionRowDescription(.sampleCollection)!, logoURL: nil)
        .frame(width: 500)
}
#endif
