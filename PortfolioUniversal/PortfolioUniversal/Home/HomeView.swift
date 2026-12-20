import PortfolioShared
import PortfolioSharedUI
import SwiftUI

/// Home: what was added last featured at the top in turn (`HomeBannerView`), from the window's top under
/// the toolbar, which then has no title, its art staying in place as the rows slide up over it, blurred;
/// then Continue Watching and the rows, as shelves scrolled by hand (#99). Rows load a few ahead of the last one shown, as
/// on the TV. With a pointer, a poster it rests on widens in place in its shelf, as on the TV
/// (`CardExpansionViewModel`), and Home holds its rows while one is.
struct HomeView: View {
    let viewModel: HomeViewModel
    /// Whether something covers Home, such as the player: the featured item's trailer doesn't play
    /// meanwhile, and Home loads again once it's gone.
    var isCovered = false

    @State private var shelves: HomeShelves
    @State private var feature = HomeFeatureViewModel()
    /// Whether the banner is on screen, half of it at the least.
    @State private var bannerIsOnScreen = true
    @State private var expansion = CardExpansionViewModel()
    /// Home's size inside the safe area, and the safe area's insets.
    @State private var space = PageSpace()
    @State private var isShowing = false
    /// The row at Home's top, which stays there as the window changes size.
    @State private var scrollAnchor = ScrollAnchorKeeper()
    /// The collections' backdrops asked for ahead.
    @State private var preloadedBackdrops = PreloadedImages()
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.displayScale) private var displayScale
    @Environment(\.markWatched) private var markWatched

    init(viewModel: HomeViewModel, isCovered: Bool = false) {
        self.viewModel = viewModel
        self.isCovered = isCovered
        _shelves = State(initialValue: HomeShelves(home: viewModel))
    }

    var body: some View {
        let featured = feature.current
        // Across the window, under the safe areas at its sides too, as its art is, so the featured item
        // keeps its size and layout as the sidebar opens or closes over it.
        let viewSize = CGSize(width: space.size.width + space.insets.leading + space.insets.trailing, height: space.size.height + space.insets.top)
        let windowSize = self.windowSize
        ScrollView {
            // The featured item stays out of the lazy stack, so it isn't let go of while the rows slide
            // over its art.
            VStack(alignment: .leading, spacing: 0) {
                if featured != nil {
                    HomeBannerView(
                        feature: feature,
                        title: viewModel.bannerTitle,
                        viewSize: viewSize,
                        leadingInset: space.insets.leading,
                        height: space.backdropHeight,
                        topInset: space.insets.top,
                        playsTrailer: playsFeaturedTrailer
                    ) { bannerIsOnScreen = $0 }
                    // Its logo covers as much of the window as an item page's does.
                    .environment(\.pageSpace, space.size == .zero ? nil : space)
                }
                LazyVStack(alignment: .leading, spacing: Metrics.rowSpacing) {
                    ForEach(shelves.shelves(for: groups)) { shelf in
                        ShelfView(shelf, windowSize: windowSize)
                            .scrollAnchor(shelf.id, in: scrollAnchor)
                            .onAppear {
                                // Its backdrop, held ahead, is held by its section now.
                                if let collection = shelf.group.collection { preloadedBackdrops.letGo(of: collection.id) }
                                Task { await viewModel.focusEntered(row: shelf.id) }
                            }
                    }
                }
                .padding(.top, featured == nil ? Metrics.verticalPadding : Metrics.featureSpacing)
                .padding(.bottom, Metrics.verticalPadding)
                .background(alignment: .top) {
                    if featured != nil {
                        FrostedPageBackground(fadeLength: space.backdropHeight)
                    }
                }
            }
            .scrollAnchorContent(scrollAnchor)
            .expandsCards(expansion)
        }
        .keepsScrollAnchor(scrollAnchor)
        // The featured item reaches the window's top, under the toolbar.
        .ignoresSafeArea(edges: featured == nil ? [] : .top)
        .clearToolbarOverArt(isEnabled: featured != nil)
        .onGeometryChange(for: PageSpace.self) { PageSpace(size: $0.size, insets: $0.safeAreaInsets) } action: { space = space.updated(to: $0) }
        // Scrolling, a card widened stays while it's under the pointer, and once Home stops, the poster under
        // the pointer widens (`CardExpansionViewModel`): where the pointer is on the window, which stays
        // put as Home scrolls under it.
        .onScrollPhaseChange { _, phase in
            expansion.scrollPhaseChanged(of: Metrics.pageScroll, to: phase)
        }
        .onContinuousHover(coordinateSpace: .global) { phase in
            switch phase {
            case .active(let location): expansion.pointerMoved(to: location)
            case .ended: expansion.pointerMoved(to: nil)
            }
        }
        .overlay { status }
        .navigationTitle("Home")
        #if os(iOS)
        .toolbarTitleDisplayMode(.inline)
        #endif
        // The featured item heads Home; on a Mac, nothing does.
        #if os(macOS)
        .toolbar(removing: .title)
        #else
        .toolbar(removing: featured == nil ? nil : .title)
        #endif
        .refreshable { await viewModel.load() }
        .pageTask { await viewModel.load() }
        .onPageAppear { isShowing = true }
        .onPageDisappear {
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
        .onChange(of: bannerItems, initial: true) { _, items in feature.setCards(shelves.bannerCards(for: items)) }
        // The banner moves on by itself only while it could play its trailer, on screen.
        .onChange(of: playsFeaturedTrailer && bannerIsOnScreen, initial: true) { _, advances in feature.setAdvances(advances) }
        // Its next and last items' art loads once the showing one's size is known.
        .onChange(of: feature.current?.landscapeArtworkSize) { feature.warmNeighbors() }
        .onChange(of: BackdropPreload(rows: groups.map(\.id), collections: viewModel.collections.map(\.id), windowSize: windowSize, scale: displayScale), initial: true) {
            preloadCollectionBackdrops()
        }
        // Marked watched from Home, it moves on in Home's rows too, once nothing's expanded over them.
        .environment(\.markWatched, MarkWatchedAction { [markWatched, viewModel] isWatched, item in
            await markWatched(isWatched, item)
            await viewModel.load()
        })
    }

    /// The window's size under its safe areas, as a collection's row's backdrop covers it.
    private var windowSize: CGSize {
        CGSize(width: space.size.width + space.insets.leading + space.insets.trailing, height: space.wholeHeight)
    }

    /// Loads collections' backdrops ahead, unseen and at the very size their rows ask for them, and keeps
    /// each in memory until its row comes into view (the owner's asks: "Scrolling is now choppy when
    /// loading the collection backdrops, we should pre-load them", then "we should be preloading the
    /// backdrops more proactively"): every collection's row Home has loaded, wanted before any poster
    /// (`.high`), since Home loads rows only a few ahead of those shown, and as soon as Home knows its
    /// collections, the next `Metrics.collectionsAhead` whose rows it hasn't loaded yet (mine). Asked for
    /// only as its row loaded, at the lowest priority, a window-sized image could still be on its way
    /// as the row scrolled in.
    private func preloadCollectionBackdrops() {
        let loaded = groups.compactMap(CollectionRowDescription.init)
        let loadedIDs = Set(loaded.map(\.collection.id))
        let ahead = viewModel.collections
            .filter { !loadedIDs.contains($0.id) }
            .prefix(Metrics.collectionsAhead)
            .map { CollectionRowDescription(collection: $0, items: []) }
        let wanted = loaded.map { ($0, ImagePriority.high) } + ahead.map { ($0, ImagePriority.normal) }
        var urls: Set<URL> = []
        for (collection, priority) in wanted {
            guard let url = ShelfView.backdropURL(of: collection, images: viewModel.images, windowSize: windowSize, scale: displayScale) else { continue }
            urls.insert(url)
            preloadedBackdrops.load(url, for: collection.collection.id, priority: priority)
        }
        // At another size, such as once the device has turned, those asked for before aren't wanted.
        preloadedBackdrops.keep(only: urls)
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

    /// The sample row, then, if asked for, a sample ranking, drawn as the Top 10s are, a sample
    /// collection's row, and a row of recommendations mixing sample movies with some beyond the server.
    private static var sampleRows: [RelatedMediaGroup] {
        let environment = ProcessInfo.processInfo.environment
        return [.sample]
            + (environment["PORTFOLIO_SAMPLE_RANKED_ROW"] != nil ? [.sampleRanked] : [])
            + (environment["PORTFOLIO_SAMPLE_COLLECTION_ROW"] != nil ? [.sampleCollection] : [])
            + (environment["PORTFOLIO_SAMPLE_REQUESTS"] != nil ? [.sampleWithSuggestions] : [])
    }
    #endif
}

extension HomeView {
    /// What the collections' backdrops loaded ahead depend on.
    private struct BackdropPreload: Equatable {
        let rows: [RelatedMediaGroup.ID]
        let collections: [MediaItem.ID]
        let windowSize: CGSize
        let scale: CGFloat
    }

    /// Collections' backdrops asked for ahead, each kept in memory until its row comes into view
    /// (`letGo(of:)`), kept apart from what Home draws, so asking draws nothing again.
    @MainActor
    final class PreloadedImages {
        private var asked: [URL: MediaItem.ID] = [:]
        private var leases: [URL: ImageLease] = [:]
        /// The collections whose rows have come into view, whose sections hold their backdrops.
        private var shown: Set<MediaItem.ID> = []

        /// Asks for `url`, `collection`'s backdrop, once, and keeps it once it's come, until its row
        /// comes into view.
        func load(_ url: URL, for collection: MediaItem.ID, priority: ImagePriority) {
            guard asked[url] == nil, !shown.contains(collection) else { return }
            asked[url] = collection
            Task { [weak self] in
                guard let image = try? await ImagePipeline.shared.image(for: url, priority: priority) else {
                    self?.asked[url] = nil
                    return
                }
                guard let self, asked[url] != nil, !shown.contains(collection), leases[url] == nil else { return }
                leases[url] = ImagePipeline.shared.lease(image, for: url)
            }
        }

        /// Lets go of `collection`'s backdrop, which its row's section holds once it shows.
        func letGo(of collection: MediaItem.ID) {
            shown.insert(collection)
            leases = leases.filter { asked[$0.key] != collection }
        }

        /// Forgets every backdrop but those at `urls`.
        func keep(only urls: Set<URL>) {
            asked = asked.filter { urls.contains($0.key) }
            leases = leases.filter { urls.contains($0.key) }
        }
    }

    struct Metrics {
        static let rowSpacing: CGFloat = 36
        /// Home's own scroll, among the shelves', as the card expansion tells them apart.
        static let pageScroll: AnyHashable = "home"
        /// From the featured item to the first row, so the row's title and the top of its cards peek in
        /// under it (`HomeFeatureView.Metrics.peek`). Mine.
        static let featureSpacing: CGFloat = 14
        static let verticalPadding: CGFloat = 12
        /// How many of the collections Home goes on to past its rows' have their backdrops loaded ahead
        /// (mine).
        static let collectionsAhead = 2
    }
}
