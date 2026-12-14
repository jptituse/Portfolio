import PortfolioShared
import PortfolioSharedUI
import SwiftUI

/// Home: the item added last featured at the top (`HomeFeatureView`), from the window's top under the
/// toolbar, which then has no title, its art staying in place as the rows slide up over it, blurred;
/// then the rest of what was added last as a shelf of wide cards, then Continue Watching and the rows,
/// as shelves scrolled by hand, with no carousel (#99). Rows load a few ahead of the last one shown, as
/// on the TV. With a pointer, a poster it rests on widens in place in its shelf, as on the TV
/// (`CardExpansionViewModel`), and Home holds its rows while one is.
struct HomeView: View {
    let viewModel: HomeViewModel
    /// Whether something covers Home, such as the player: the featured item's trailer doesn't play
    /// meanwhile, and Home loads again once it's gone.
    var isCovered = false

    @State private var shelves: HomeShelves
    @State private var expansion = CardExpansionViewModel()
    /// Home's size inside the safe area, and the safe area's insets.
    @State private var space = Space()
    @State private var isShowing = false
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.markWatched) private var markWatched

    init(viewModel: HomeViewModel, isCovered: Bool = false) {
        self.viewModel = viewModel
        self.isCovered = isCovered
        _shelves = State(initialValue: HomeShelves(home: viewModel))
    }

    var body: some View {
        let featured = shelves.featuredCard(for: bannerItems)
        let viewSize = CGSize(width: space.size.width, height: space.size.height + space.insets.top)
        ScrollView {
            // The featured item stays out of the lazy stack, so it isn't let go of while the rows slide
            // over its art.
            VStack(alignment: .leading, spacing: 0) {
                if let featured {
                    HomeFeatureView(
                        card: featured,
                        viewSize: viewSize,
                        topInset: space.insets.top,
                        trailingInset: space.insets.trailing,
                        playsTrailer: playsFeaturedTrailer
                    )
                    .id(featured.item.id)
                }
                LazyVStack(alignment: .leading, spacing: Metrics.rowSpacing) {
                    if let banner = shelves.bannerShelf(for: bannerItems, title: viewModel.bannerTitle) {
                        ShelfView(banner)
                    }
                    ForEach(shelves.shelves(for: groups)) { shelf in
                        ShelfView(shelf)
                            .onAppear {
                                Task { await viewModel.focusEntered(row: shelf.id) }
                            }
                    }
                }
                .padding(.top, featured == nil ? Metrics.verticalPadding : Metrics.featureSpacing)
                .padding(.bottom, Metrics.verticalPadding)
                .background(alignment: .top) {
                    if featured != nil {
                        FrostedPageBackground(fadeLength: HomeFeatureView.Metrics.height(forWidth: viewSize.width, viewHeight: viewSize.height))
                    }
                }
            }
            .expandsCards(expansion)
        }
        // The featured item reaches the window's top, under the toolbar.
        .ignoresSafeArea(edges: featured == nil ? [] : .top)
        .clearToolbarOverArt(isEnabled: featured != nil)
        .onGeometryChange(for: Space.self) { Space(size: $0.size, insets: $0.safeAreaInsets) } action: { space = space.updated(to: $0) }
        .onScrollGeometryChange(for: CGFloat.self, of: \.contentOffset.y) { old, new in
            // A card widened is no longer under the pointer once the page scrolls.
            if old != new { expansion.collapseAtOnce() }
        }
        .overlay { status }
        .navigationTitle("Home")
        #if os(iOS)
        .toolbarTitleDisplayMode(.inline)
        #endif
        // The featured item heads Home.
        .toolbar(removing: featured == nil ? nil : .title)
        .refreshable { await viewModel.load() }
        .task { await viewModel.load() }
        .onAppear { isShowing = true }
        .onDisappear {
            isShowing = false
            expansion.collapseAtOnce()
        }
        .onChange(of: scenePhase) { _, phase in
            Task { await viewModel.scenePhaseChanged(to: phase, isShowing: true) }
        }
        .onChange(of: isCovered) { _, isCovered in
            expansion.collapseAtOnce()
            // Back from playing, what was played moves on in Continue Watching and the rows that follow it.
            if !isCovered { Task { await viewModel.load() } }
        }
        .onChange(of: expansion.holdsRows) { _, holds in viewModel.holdsRows = holds }
        // Marked watched from Home, it moves on in Home's rows too, once nothing's expanded over them.
        .environment(\.markWatched, MarkWatchedAction { [markWatched, viewModel] isWatched, item in
            await markWatched(isWatched, item)
            await viewModel.load()
        })
    }

    private var playsFeaturedTrailer: Bool {
        isShowing && !isCovered && scenePhase == .active && expansion.expanded == nil
    }

    @ViewBuilder private var status: some View {
        if bannerItems.isEmpty && groups.isEmpty {
            if let message = viewModel.message {
                ContentUnavailableView {
                    Label(message, systemImage: "exclamationmark.triangle")
                } actions: {
                    if viewModel.canRetry {
                        Button("Try Again") { Task { await viewModel.load() } }
                    }
                }
            } else if viewModel.isLoading {
                ProgressView()
            }
        }
    }

    private var bannerItems: [MediaItem] {
        #if DEBUG
        if Self.showsSampleRow { return [] }
        #endif
        return viewModel.bannerItems
    }

    private var groups: [RelatedMediaGroup] {
        #if DEBUG
        if Self.showsSampleRow { return Self.sampleRows }
        #endif
        return viewModel.groups
    }

    #if DEBUG
    /// Asked for the sample row, Home shows it in place of what it loads, as the TV's does, for posters
    /// to browse: the sample session's server doesn't exist.
    private static let showsSampleRow = ProcessInfo.processInfo.environment["PORTFOLIO_SAMPLE_ROW"] != nil

    /// The sample row, then, if asked for, a sample ranking, drawn as the Top 10s are, and a row of
    /// recommendations mixing sample movies with some beyond the server.
    private static var sampleRows: [RelatedMediaGroup] {
        let environment = ProcessInfo.processInfo.environment
        return [.sample]
            + (environment["PORTFOLIO_SAMPLE_RANKED_ROW"] != nil ? [.sampleRanked] : [])
            + (environment["PORTFOLIO_SAMPLE_REQUESTS"] != nil ? [.sampleWithSuggestions] : [])
    }
    #endif
}

extension HomeView {
    /// Home's size inside the safe area, and how far the safe area reaches in from each edge: the
    /// toolbar at its top, a tab bar at its bottom.
    nonisolated struct Space: Equatable, Sendable {
        var size = CGSize.zero
        var insets = EdgeInsets()

        /// The space `measured`, but with the top and bottom insets it has while Home's whole height, its
        /// safe areas and all, stays the same, so the featured item, sized from them, holds still. On an
        /// iPhone Duo's open screen, upright, opening the sidebar over Home shrank the featured item by
        /// 32 points, its art and everything below it with it, and closing it put them back half a
        /// second after it had gone (the owner's recording): 65% of a 49-point change in the height
        /// Home measured, as from a bar coming and going, though which wasn't found, as the simulator
        /// can't open a Duo. A change in Home's height, such as turning the screen, measures it afresh.
        func updated(to measured: Space) -> Space {
            let height = size.height + insets.top + insets.bottom
            let measuredHeight = measured.size.height + measured.insets.top + measured.insets.bottom
            guard size != .zero, measuredHeight == height else { return measured }
            var held = measured
            held.size.height = size.height
            held.insets.top = insets.top
            held.insets.bottom = insets.bottom
            return held
        }
    }

    struct Metrics {
        static let rowSpacing: CGFloat = 36
        /// From the featured item to the first row, so the row's title and the top of its cards peek in
        /// under it (`HomeFeatureView.Metrics.peek`). Mine.
        static let featureSpacing: CGFloat = 14
        static let verticalPadding: CGFloat = 12
    }
}
