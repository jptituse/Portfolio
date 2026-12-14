import PortfolioShared
import PortfolioSharedUI
import SwiftUI

/// A row of posters under its title, scrolled sideways by a swipe, a trackpad or a scroll wheel, each
/// stopping on a poster's edge.
struct ShelfView: View {
    let title: String
    let cards: [MediaCardViewModel]
    var style = RelatedMediaGroup.Style.posters

    init(title: String, cards: [MediaCardViewModel], style: RelatedMediaGroup.Style = .posters) {
        self.title = title
        self.cards = cards
        self.style = style
    }

    init(_ shelf: ShelfViewModel) {
        self.init(title: shelf.group.title, cards: shelf.cards, style: shelf.group.style)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.titleSpacing) {
            Text(title)
                .font(.title2)
                .bold()
                .padding(.horizontal, Metrics.margin)
                .accessibilityAddTraits(.isHeader)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: spacing) {
                    ForEach(cards, id: \.item.id) { card in
                        PosterView(card: card, height: PosterStyle.height(for: style), isWide: style == .inProgress)
                    }
                }
                .scrollTargetLayout()
                .padding(.horizontal, Metrics.margin)
                .padding(.vertical, Metrics.liftRoom)
            }
            .scrollIndicators(.hidden)
            .scrollTargetBehavior(.viewAligned)
            .scrollClipDisabled()
        }
    }

    private var spacing: CGFloat {
        style == .ranked ? Metrics.spacing * Metrics.rankedSpacingScale : Metrics.spacing
    }
}

extension ShelfView {
    struct Metrics {
        static let titleSpacing: CGFloat = 4
        static let spacing: CGFloat = 16
        static let rankedSpacingScale: CGFloat = 2
        static let margin: CGFloat = 20
        /// Room above and below the posters for one to lift under the pointer.
        static let liftRoom: CGFloat = 12
    }
}
