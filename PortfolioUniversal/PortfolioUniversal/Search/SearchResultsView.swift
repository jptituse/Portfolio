import PortfolioShared
import PortfolioSharedUI
import SwiftUI

/// What Search found for the filter showing, as the TV lays it out, for touch and pointer: a grid that
/// fills the width (posters, or stills for episodes and music videos on their own; people's circles in
/// People), then Seerr's titles beyond the server in a shelf of their own, "Not in Library", with where
/// asking for each has got to on its poster, then the episodes found, each with its show and number under
/// its still, and in Top Results, the people found. While Seerr is on its way, placeholders hold its
/// shelf's place, or its grid's, so what it finds moves nothing as it comes. A poster opens its page, a
/// title beyond the server's with its Request, and someone opens theirs.
struct SearchResultsView: View {
    let viewModel: SearchViewModel

    @Environment(\.displayScale) private var displayScale

    var body: some View {
        VStack(alignment: .leading, spacing: Metrics.sectionSpacing) {
            grid
            // Right under the grid, its place held while Seerr is on its way.
            if !viewModel.titlesBeyondServer.isEmpty {
                shelf(viewModel.title(of: .beyondServer)) {
                    ForEach(viewModel.titlesBeyondServer) { title in
                        cell(title, fitting: Metrics.posterSize)
                    }
                }
            } else if viewModel.holdsRowForTitlesBeyondServer {
                shelf(viewModel.title(of: .beyondServer)) {
                    ForEach(0..<Metrics.placeholderShelfCount, id: \.self) { _ in
                        placeholder(Metrics.posterSize)
                    }
                }
                .accessibilityHidden(true)
            }
            if !viewModel.episodes.isEmpty {
                shelf(viewModel.title(of: .episodes)) {
                    ForEach(viewModel.episodes) { episode in
                        cell(episode, fitting: Metrics.stillSize)
                    }
                }
            }
            if viewModel.resultsFilter == .topResults, !viewModel.people.isEmpty {
                shelf(viewModel.title(of: .people)) {
                    ForEach(viewModel.people) { person in
                        self.person(person, diameter: Metrics.pictureDiameter)
                    }
                }
            }
        }
        .padding(.vertical, Metrics.verticalPadding)
    }

    // MARK: The grid

    /// The items found, or the people in People's filter; while Seerr is on its way to a grid with nothing
    /// in it yet, placeholders.
    @ViewBuilder private var grid: some View {
        Group {
            if viewModel.resultsFilter == .people {
                PosterGridView(viewModel.people, aspectRatio: 1) { person, size in
                    self.person(person, diameter: size.width)
                }
            } else if !viewModel.items.isEmpty {
                PosterGridView(viewModel.items, aspectRatio: gridAspectRatio) { item, size in
                    cell(item, fitting: size)
                }
            } else if viewModel.holdsGridForRequestService {
                PosterGridView(0..<Metrics.placeholderGridCount, id: \.self, aspectRatio: Metrics.posterAspectRatio) { _, size in
                    placeholder(size)
                }
                .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, Metrics.margin)
    }

    /// The grid's cells' shape: stills for episodes and music videos on their own, posters otherwise.
    private var gridAspectRatio: CGFloat {
        viewModel.gridShape == .still ? Metrics.stillAspectRatio : Metrics.posterAspectRatio
    }

    // MARK: Shelves

    /// A titled shelf below the grid, scrolled by hand, as Home's are.
    private func shelf<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: ShelfView.Metrics.titleSpacing) {
            Text(title)
                .font(.app(.title2))
                .bold()
                .padding(.horizontal, Metrics.margin)
                .accessibilityAddTraits(.isHeader)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: ShelfView.Metrics.spacing) {
                    content()
                }
                .scrollTargetLayout()
                .padding(.horizontal, Metrics.margin)
                .padding(.vertical, ShelfView.Metrics.liftRoom)
            }
            .scrollIndicators(.hidden)
            .scrollTargetBehavior(.viewAligned)
            .scrollClipDisabled()
        }
    }

    // MARK: Cells

    /// An item's poster, as large as fits `size`, so a music video's still among posters keeps the grid
    /// even; an episode's show and number under its still, since the still shows the show's logo.
    private func cell(_ item: MediaItem, fitting size: CGSize) -> some View {
        let card = viewModel.card(for: item)
        return VStack(alignment: .leading, spacing: Metrics.captionSpacing) {
            let height = PosterGridLayout.posterHeight(aspectRatio: card.posterAspectRatio, fitting: size)
            PosterView(card: card, height: height)
                .modifier(RankingDetails(details: viewModel.showsRanking(of: item) ? viewModel.rankingDetails(of: item) : nil, cornerRadius: PosterView.cornerRadius(forHeight: height)))
            if let caption = viewModel.caption(of: item) {
                VStack(alignment: .leading, spacing: Metrics.captionLineSpacing) {
                    Text(item.name)
                        .font(.app(.subheadline))
                    Text(caption)
                        .font(.app(.caption))
                        .foregroundStyle(.secondary)
                }
                .lineLimit(1)
                .accessibilityHidden(true)
            }
        }
        .frame(width: size.width, alignment: .leading)
    }

    /// Someone found, opening their page.
    private func person(_ person: Person, diameter: CGFloat) -> some View {
        SearchPersonView(
            person: person,
            pictureURL: viewModel.pictureURL(of: person, pixelSize: CGSize(width: diameter * displayScale, height: diameter * displayScale)),
            diameter: diameter
        )
    }

    /// A poster's place, waiting for what Seerr finds, as a poster waits for its artwork.
    private func placeholder(_ size: CGSize) -> some View {
        ImagePlaceholderView()
            .environment(\.isLoadingImage, true)
            .frame(width: size.width, height: size.height)
            .clipShape(.rect(cornerRadius: PosterView.cornerRadius(forHeight: size.height), style: .continuous))
    }
}

extension SearchResultsView {
    /// Settings' Developer › Search Ranking: how Search ranked a title beyond the server, as a help tag on
    /// a Mac (mine), and over its poster's bottom on iPhone and iPad, as on the TV.
    struct RankingDetails: ViewModifier {
        let details: String?
        /// Its poster's corners'.
        let cornerRadius: CGFloat

        func body(content: Content) -> some View {
            if let details {
                #if os(macOS)
                content
                    .help(details)
                #else
                content
                    .overlay(alignment: .bottom) {
                        Text(details)
                            .font(.system(size: Metrics.rankingFontSize, weight: .semibold).monospacedDigit())
                            .foregroundStyle(.white)
                            .padding(Metrics.rankingPadding)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(.black.opacity(Metrics.rankingScrimOpacity))
                            .clipShape(.rect(bottomLeadingRadius: cornerRadius, bottomTrailingRadius: cornerRadius, style: .continuous))
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                #endif
            } else {
                content
            }
        }
    }

    struct Metrics {
        static let sectionSpacing: CGFloat = 28
        static let verticalPadding: CGFloat = 12
        /// As a shelf's, so the grid lines up with the shelves under it.
        static let margin = ShelfView.Metrics.margin
        static let posterAspectRatio: CGFloat = 2 / 3
        static let stillAspectRatio: CGFloat = 16 / 9
        /// A shelf's posters, as Home's.
        static var posterSize: CGSize {
            CGSize(width: (PosterStyle.height * posterAspectRatio).rounded(), height: PosterStyle.height)
        }
        /// A shelf's episode stills, as Continue Watching's cards.
        static var stillSize: CGSize {
            let height = PosterStyle.height(for: .inProgress)
            return CGSize(width: (height * stillAspectRatio).rounded(), height: height)
        }
        static var pictureDiameter: CGFloat {
            #if os(macOS)
            110
            #else
            90
            #endif
        }
        static let captionSpacing: CGFloat = 8
        static let captionLineSpacing: CGFloat = 2
        /// How many posters wait for what Seerr finds in their shelf, enough to reach past the window's
        /// edge, and in their own filter's grid, enough for a few rows of it.
        static let placeholderShelfCount = 8
        static let placeholderGridCount = 18
        static let rankingFontSize: CGFloat = 9
        static let rankingPadding: CGFloat = 4
        static let rankingScrimOpacity = 0.75
    }
}
