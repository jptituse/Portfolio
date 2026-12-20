import PortfolioSharedUI
import SwiftUI

/// A show beyond the server's seasons, where its episodes would be, as on the TV: each a tile saying how
/// many episodes it has, when it first aired, and where asking for it has got to, with its posters'
/// indicator while that's on its way, or a checkmark once it's there. Request asks for them.
struct MediaDetailRequestSeasonsView: View {
    let seasons: [MediaDetailViewModel.RequestSeason]

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.titleSpacing) {
            SectionTitleView(title: String(localized: "Seasons"))
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: Metrics.spacing) {
                    ForEach(seasons) { season in
                        tile(for: season)
                    }
                }
                .scrollTargetLayout()
                .padding(.horizontal, ShelfView.Metrics.margin)
            }
            .scrollIndicators(.hidden)
            .scrollTargetBehavior(.viewAligned)
            .scrollClipDisabled()
        }
    }

    private func tile(for season: MediaDetailViewModel.RequestSeason) -> some View {
        VStack(alignment: .leading, spacing: Metrics.textSpacing) {
            Text(season.name)
                .font(.app(.headline))
            Text(season.detail)
                .font(.app(.subheadline))
                .foregroundStyle(.secondary)
            Spacer(minLength: 0)
            HStack(spacing: Metrics.statusSpacing) {
                if let indicator = season.indicator {
                    MediaRequestIndicatorView(indicator)
                        .frame(width: Metrics.indicatorSize, height: Metrics.indicatorSize)
                } else if season.isThere {
                    MediaRequestIndicatorView.symbol("checkmark.circle")
                        .frame(width: Metrics.indicatorSize, height: Metrics.indicatorSize)
                }
                Text(season.statusName)
                    .font(.app(.subheadline))
            }
        }
        .padding(Metrics.padding)
        .frame(width: Metrics.tileSize.width, height: Metrics.tileSize.height, alignment: .topLeading)
        // Glass, as the About tiles are (the owner's ask: "the platters and special areas inside the detail
        // view should also get the glass treatment").
        .glassEffect(.regular, in: .rect(cornerRadius: Metrics.cornerRadius, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

extension MediaDetailRequestSeasonsView {
    struct Metrics {
        static let titleSpacing: CGFloat = 8
        static let spacing: CGFloat = 12
        static let tileSize = CGSize(width: 200, height: 116)
        static let padding: CGFloat = 14
        static let cornerRadius: CGFloat = 14
        static let textSpacing: CGFloat = 2
        static let statusSpacing: CGFloat = 6
        static let indicatorSize: CGFloat = 18
    }
}
