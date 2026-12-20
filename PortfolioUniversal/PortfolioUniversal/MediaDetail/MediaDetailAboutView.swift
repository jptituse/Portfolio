import PortfolioShared
import PortfolioSharedUI
import SwiftUI

/// What an item is about, as tiles of glass (the owner's ask: "the platters and special areas inside the
/// detail view should also get the glass treatment"; they were a faint gray): its title, genres and
/// overview, which opens whole with its tagline in a popover, then its scores, the community's and
/// critics'.
struct MediaDetailAboutView: View {
    let page: MediaDetailViewModel

    @State private var showsOverview = false

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.titleSpacing) {
            SectionTitleView(title: String(localized: "About"))
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: Metrics.spacing) {
                    overview
                    ForEach(page.ratings) { rating in
                        VStack(alignment: .leading, spacing: Metrics.textSpacing) {
                            Text(rating.value)
                                .font(.app(.largeTitle))
                                .bold()
                            Text(rating.label)
                                .font(.app(.subheadline))
                                .foregroundStyle(.secondary)
                        }
                        .padding(Metrics.padding)
                        .frame(width: Metrics.ratingWidth, height: Metrics.height, alignment: .topLeading)
                        .glassEffect(.regular, in: .rect(cornerRadius: Metrics.cornerRadius, style: .continuous))
                        .accessibilityElement(children: .combine)
                    }
                }
                .scrollTargetLayout()
                .padding(.horizontal, ShelfView.Metrics.margin)
                .padding(.vertical, ShelfView.Metrics.liftRoom)
            }
            .scrollIndicators(.hidden)
            .scrollTargetBehavior(.viewAligned)
            .scrollClipDisabled()
        }
    }

    private var overview: some View {
        Button { showsOverview = true } label: {
            VStack(alignment: .leading, spacing: Metrics.textSpacing) {
                Text(page.item.name)
                    .font(.app(.headline))
                if let genres = page.genres {
                    Text(genres)
                        .font(.app(.subheadline))
                        .foregroundStyle(.secondary)
                }
                if let overview = page.overview {
                    Text(overview)
                        .font(.app(.callout))
                        .lineLimit(Metrics.overviewLines)
                        .padding(.top, Metrics.textSpacing)
                }
            }
            .padding(Metrics.padding)
            .frame(width: Metrics.overviewWidth, height: Metrics.height, alignment: .topLeading)
            .glassEffect(.regular.interactive(), in: .rect(cornerRadius: Metrics.cornerRadius, style: .continuous))
            .contentShape(.rect(cornerRadius: Metrics.cornerRadius, style: .continuous))
            .pointerLift(in: .rect(cornerRadius: Metrics.cornerRadius, style: .continuous), scale: Metrics.liftScale)
        }
        .buttonStyle(.plain)
        .disabled(page.overview == nil)
        .popover(isPresented: $showsOverview) {
            MediaDetailPanelView(panel: .overview(of: page))
        }
    }
}

extension MediaDetailAboutView {
    struct Metrics {
        static let titleSpacing: CGFloat = 4
        static let spacing: CGFloat = 12
        static var overviewWidth: CGFloat {
            #if os(macOS)
            460
            #else
            320
            #endif
        }
        static let ratingWidth: CGFloat = 160
        static let height: CGFloat = 168
        static let padding: CGFloat = 16
        static let cornerRadius: CGFloat = 16
        static let textSpacing: CGFloat = 4
        static let overviewLines = 4
        /// A tile wide as this one lifts less than a poster, so it doesn't reach its neighbor.
        static let liftScale: CGFloat = 1.02
    }
}
