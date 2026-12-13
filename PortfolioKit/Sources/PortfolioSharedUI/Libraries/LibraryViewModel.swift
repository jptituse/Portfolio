import CoreGraphics
import Foundation
import Observation
import PortfolioShared
import PortfolioSharedJellyfinClient
import SwiftUI

/// One library view: its sidebar items (Recently Added, all its items, and its genres) and a grid of
/// the chosen sidebar item's items, which loads a page at a time as someone scrolls down. Discover is
/// laid out as one, with Seerr's lists of movies beyond the server in place of a library's
/// (`LibrarySource`).
///
/// The grid follows focus on the sidebar items, once focus has rested on one for a moment
/// (`settleDelay`), so passing over sidebar items doesn't swap the grid back and forth. To make
/// switching quick, every sidebar item's first page (a small one) loads as soon as the genres are
/// known, and the first posters of the focused sidebar item and the ones beside it load as soon as
/// focus reaches it. Each sidebar item's items are kept, so going back to one shows it at once, and
/// loads its first page again if it's been a while (`refreshAfter`). The grid showing stays until the
/// next one has loaded. The library loads again each time it's shown, and as the app comes back from
/// the background.
///
/// A poster getting focus has its card load its landscape art, unseen, so it's there to cross-fade
/// into as the card grows to full screen.
@MainActor
@Observable
public final class LibraryViewModel {
    /// The genres there are sidebar items for, by name.
    public private(set) var genres: [Genre] = []
    /// The sidebar item whose grid is showing.
    public private(set) var shownSidebarItem: LibrarySidebarItem
    /// The sidebar item chosen last: the one showing, or the one about to once it has loaded.
    public private(set) var chosenSidebarItem: LibrarySidebarItem
    /// Why the grid couldn't be loaded.
    public private(set) var failure: String?
    /// Where the items' artwork comes from: the profile's server, or TMDb's for Seerr's movies.
    public let images: (any MediaImageResolver)?

    /// Each sidebar item's items loaded so far, and how many it has in all.
    private var loaded: [LibrarySidebarItem: LoadedItems] = [:]

    @ObservationIgnored private let source: any LibrarySource
    @ObservationIgnored private let userDataUpdates: UserDataUpdates?
    @ObservationIgnored private let requestUpdates: MediaRequestUpdates?
    @ObservationIgnored private let pipeline: ImagePipeline
    @ObservationIgnored private let settleDelay: Duration
    @ObservationIgnored private let firstPageSize: Int
    @ObservationIgnored private let pageSize: Int
    @ObservationIgnored private let refreshAfter: Duration
    /// When each sidebar item's first page last loaded.
    @ObservationIgnored private var loadedAt: [LibrarySidebarItem: ContinuousClock.Instant] = [:]
    /// The focused sidebar item and the ones beside it, whose first posters load ahead.
    @ObservationIgnored private var nearbySidebarItems: Set<LibrarySidebarItem> = []
    /// Each sidebar item's first page while it loads, numbered so a load that's been replaced doesn't
    /// clear its replacement when it ends.
    @ObservationIgnored private var firstPageLoads: [LibrarySidebarItem: (number: Int, task: Task<Void, Never>)] = [:]
    @ObservationIgnored private var nextPageLoad: (number: Int, task: Task<Void, Never>)?
    @ObservationIgnored private var loadNumber = 0
    @ObservationIgnored private var genresLoad: Task<Void, Never>?
    @ObservationIgnored private var settling: Task<Void, Never>?
    @ObservationIgnored private var cards: [MediaItem.ID: MediaCardViewModel] = [:]
    /// The sizes artwork is fetched at, in pixels: a poster in the grid, the screen, and a logo.
    @ObservationIgnored private var artworkSizes: (poster: CGSize, screen: CGSize, logo: CGSize)?
    /// Whether the grid stays as it is for now: while a card has grown out of it, which shrinks back onto
    /// its poster, and while something plays over it. A first page loaded again meanwhile waits
    /// (`heldFirstPages`), and shows once the grid is free.
    @ObservationIgnored public var holdsItems = false {
        didSet {
            guard !holdsItems else { return }
            let held = heldFirstPages
            heldFirstPages = [:]
            for (sidebarItem, firstPage) in held { take(firstPage, for: sidebarItem) }
        }
    }
    @ObservationIgnored private var heldFirstPages: [LibrarySidebarItem: LoadedItems] = [:]
    @ObservationIgnored private var backgroundReturn = BackgroundReturn()
    /// What decided which items the source listed as they loaded (`LibrarySource.listingRule`).
    @ObservationIgnored private var listingRule: AnyHashable?
    /// The sidebar items whose next first page replaces what they have, rather than bringing it up to
    /// date, since the source lists by another rule now.
    @ObservationIgnored private var startingOver: Set<LibrarySidebarItem> = []

    private struct LoadedItems: Equatable {
        var items: [MediaItem]
        var totalCount: Int
        /// Where the next page starts: past the items, and past any the source left out of them.
        var nextIndex: Int

        init(_ page: MediaItemPage) {
            items = page.items
            totalCount = page.totalCount
            nextIndex = page.nextIndex
        }

        /// Whether the sidebar item has more to load.
        var hasMore: Bool { nextIndex < totalCount }
    }

    /// One of the profile's libraries on their server, or every library of a kind together (`scope`).
    convenience init(
        scope: LibraryScope,
        client: JellyfinServerClient,
        session: UserSession?,
        userDataUpdates: UserDataUpdates? = nil,
        pipeline: ImagePipeline = .shared,
        settleDelay: Duration = .milliseconds(100),
        firstPageSize: Int = 24,
        pageSize: Int = 60,
        refreshAfter: Duration = .seconds(10)
    ) {
        self.init(
            source: ServerLibrarySource(scope: scope, client: client, session: session),
            userDataUpdates: userDataUpdates,
            pipeline: pipeline,
            settleDelay: settleDelay,
            firstPageSize: firstPageSize,
            pageSize: pageSize,
            refreshAfter: refreshAfter
        )
    }

    /// What `source` lists, starting on its first sidebar item.
    ///
    /// - Parameter requestUpdates: where asking for movies beyond the server has got to since they
    ///   loaded, for Discover's posters: a request made from a movie's card turns its poster to
    ///   "Requested" in place.
    init(
        source: any LibrarySource,
        userDataUpdates: UserDataUpdates? = nil,
        requestUpdates: MediaRequestUpdates? = nil,
        pipeline: ImagePipeline = .shared,
        settleDelay: Duration = .milliseconds(100),
        firstPageSize: Int = 24,
        pageSize: Int = 60,
        refreshAfter: Duration = .seconds(10)
    ) {
        self.source = source
        self.userDataUpdates = userDataUpdates
        self.requestUpdates = requestUpdates
        self.pipeline = pipeline
        self.settleDelay = settleDelay
        self.firstPageSize = firstPageSize
        self.pageSize = pageSize
        self.refreshAfter = refreshAfter
        images = source.images
        listingRule = source.listingRule
        let first = source.mainSidebarItems.first ?? .all
        shownSidebarItem = first
        chosenSidebarItem = first
    }

    // MARK: What it shows

    public var title: String { source.title }

    /// The sidebar items before the genres.
    public var mainSidebarItems: [LibrarySidebarItem] { source.mainSidebarItems }

    /// Every sidebar item, in order.
    private var allSidebarItems: [LibrarySidebarItem] { mainSidebarItems + genres.map(LibrarySidebarItem.genre) }

    public func title(of sidebarItem: LibrarySidebarItem) -> String {
        sidebarItem.title(in: source.kind)
    }

    /// The items of the sidebar item showing, as far as they've loaded, those the source shows now.
    public var items: [MediaItem] {
        source.shown(loaded[shownSidebarItem]?.items ?? [])
    }

    /// Whether the grid is waiting for its first items, with nothing to show yet.
    public var isLoading: Bool {
        loaded[shownSidebarItem] == nil && failure == nil
    }

    /// Why the grid is empty, if it is.
    public var message: String? {
        if let failure { return failure }
        guard loaded[shownSidebarItem] != nil, items.isEmpty else { return nil }
        return String(localized: "Nothing here yet.")
    }

    /// The shape of the grid's posters, width over height, which suits the library's kind.
    public var posterAspectRatio: Double { source.kind.posterAspectRatio }

    // MARK: Loading

    /// Loads the genres and the chosen sidebar item's first page, then the first page of every other
    /// sidebar item not loaded yet, and returns once they've loaded or failed: each time the library is
    /// shown, so it keeps up with the server. What's showing stays meanwhile, and the chosen sidebar
    /// item shows as soon as it has loaded. Once the source lists by another rule
    /// (`LibrarySource.listingRule`), every sidebar item starts over from its first page as it next loads.
    public func load() async {
        if source.listingRule != listingRule {
            listingRule = source.listingRule
            startingOver = Set(loaded.keys)
            loadedAt = [:]
        }
        async let genres: Void = loadGenres()
        let chosen = loadFirstPage(of: chosenSidebarItem)
        await genres
        let others = allSidebarItems.filter { loaded[$0] == nil }.map { loadFirstPage(of: $0) }
        await chosen.value
        for other in others { await other.value }
    }

    /// The app's scene went to `phase`. Back from the background, the library loads again if it's
    /// showing, and returns once it has: it may be hours later, with things watched elsewhere and added
    /// since. A moment's interruption, such as a system alert, which only makes the app inactive, isn't a
    /// trip there. A library that isn't showing loads as it's next shown.
    public func scenePhaseChanged(to phase: ScenePhase, isShowing: Bool) async {
        guard backgroundReturn.phaseChanged(to: phase), isShowing else { return }
        await load()
    }

    /// Focus moved to a sidebar item, or off the sidebar items (nil). The grid follows once focus rests
    /// there.
    public func sidebarItemFocused(_ sidebarItem: LibrarySidebarItem?) {
        // Moving into the grid leaves the chosen sidebar item as it is.
        guard let sidebarItem else { return }
        settling?.cancel()
        // The sidebar item and the ones beside it, where focus may go next: their first posters load
        // now, or once their first page has.
        let sidebarItems = allSidebarItems
        let index = sidebarItems.firstIndex(of: sidebarItem) ?? 0
        nearbySidebarItems = Set(sidebarItems[max(0, index - 1)...min(sidebarItems.count - 1, index + 1)] + [sidebarItem])
        for other in nearbySidebarItems {
            if let items = loaded[other]?.items {
                warmPosters(of: items)
            } else {
                _ = loadFirstPage(of: other)
            }
        }
        settling = Task { [settleDelay] in
            try? await Task.sleep(for: settleDelay)
            guard !Task.isCancelled else { return }
            choose(sidebarItem)
        }
    }

    /// A sidebar item was selected: it's chosen at once, without waiting for focus to rest.
    public func sidebarItemSelected(_ sidebarItem: LibrarySidebarItem) {
        settling?.cancel()
        choose(sidebarItem)
    }

    /// An item came on screen in the grid. Nearing the end of what's loaded, the next page loads.
    public func itemAppeared(_ item: MediaItem) {
        let sidebarItem = shownSidebarItem
        guard nextPageLoad == nil,
            let current = loaded[sidebarItem], current.hasMore,
            let index = current.items.firstIndex(where: { $0.id == item.id }),
            index >= current.items.count - Self.prefetchDistance else {
            return
        }
        let start = current.nextIndex
        loadNumber += 1
        let number = loadNumber
        let task = Task {
            defer { if nextPageLoad?.number == number { nextPageLoad = nil } }
            guard let page = try? await source.items(sidebarItem, startIndex: start, limit: pageSize),
                // Unless the sidebar item has started over meanwhile.
                var updated = loaded[sidebarItem], updated.nextIndex == start else {
                return
            }
            let known = Set(updated.items.map(\.id))
            updated.items += page.items.filter { !known.contains($0.id) }
            updated.nextIndex = page.nextIndex
            // A server that runs out early has no more to give, nor has Seerr once it has left out a few
            // pages' worth on end.
            updated.totalCount = page.items.isEmpty ? updated.nextIndex : page.totalCount
            loaded[sidebarItem] = updated
        }
        nextPageLoad = (number, task)
    }

    private func choose(_ sidebarItem: LibrarySidebarItem) {
        guard sidebarItem != chosenSidebarItem else { return }
        chosenSidebarItem = sidebarItem
        nextPageLoad?.task.cancel()
        nextPageLoad = nil
        if loaded[sidebarItem] != nil {
            show(sidebarItem)
            // Loads its first page again to catch anything new, unless it has just loaded.
            if let loadedAt = loadedAt[sidebarItem], ContinuousClock.now - loadedAt < refreshAfter { return }
        }
        _ = loadFirstPage(of: sidebarItem)
    }

    private func show(_ sidebarItem: LibrarySidebarItem) {
        shownSidebarItem = sidebarItem
        failure = nil
    }

    private func loadFirstPage(of sidebarItem: LibrarySidebarItem) -> Task<Void, Never> {
        if let load = firstPageLoads[sidebarItem], !load.task.isCancelled { return load.task }
        loadNumber += 1
        let number = loadNumber
        let task = Task {
            await performFirstPageLoad(of: sidebarItem)
            if firstPageLoads[sidebarItem]?.number == number { firstPageLoads[sidebarItem] = nil }
        }
        firstPageLoads[sidebarItem] = (number, task)
        return task
    }

    private func performFirstPageLoad(of sidebarItem: LibrarySidebarItem) async {
        do {
            let page = try await source.items(sidebarItem, startIndex: 0, limit: firstPageSize)
            loadedAt[sidebarItem] = .now
            if sidebarItem == chosenSidebarItem || nearbySidebarItems.contains(sidebarItem) {
                warmPosters(of: page.items)
            }
            let fresh = LoadedItems(page)
            if holdsItems, loaded[sidebarItem] != nil {
                heldFirstPages[sidebarItem] = fresh
            } else {
                heldFirstPages[sidebarItem] = nil
                take(fresh, for: sidebarItem)
            }
            if sidebarItem == chosenSidebarItem { show(sidebarItem) }
        } catch is CancellationError {
            // Focus moved on, or the library stopped showing.
        } catch {
            // A sidebar item already loaded keeps what it has.
            guard sidebarItem == chosenSidebarItem, loaded[sidebarItem] == nil else { return }
            shownSidebarItem = sidebarItem
            failure = source.failureMessage(for: error)
        }
    }

    /// Takes a sidebar item's first page, loaded again. The same items as before, perhaps changed, such as
    /// where the user got to, are brought up to date in place: whatever else has loaded stays, and so
    /// does the grid's place. Anything new, or fewer items than have loaded, starts the sidebar item over
    /// from that page, as does the source listing by another rule. Cards made already show the items as
    /// they are now.
    private func take(_ firstPage: LoadedItems, for sidebarItem: LibrarySidebarItem) {
        if startingOver.remove(sidebarItem) == nil,
            var updated = loaded[sidebarItem], !firstPage.items.isEmpty, firstPage.totalCount >= updated.nextIndex,
            updated.items.prefix(firstPage.items.count).map(\.id) == firstPage.items.map(\.id) {
            // Without later pages, the next starts where this one says.
            if updated.items.count == firstPage.items.count { updated.nextIndex = firstPage.nextIndex }
            updated.items.replaceSubrange(0..<firstPage.items.count, with: firstPage.items)
            updated.totalCount = firstPage.totalCount
            if updated != loaded[sidebarItem] { loaded[sidebarItem] = updated }
        } else if loaded[sidebarItem] != firstPage {
            loaded[sidebarItem] = firstPage
        }
        for item in firstPage.items {
            if let card = cards[item.id], card.item != item { card.item = item }
        }
    }

    private func loadGenres() async {
        if let genresLoad { return await genresLoad.value }
        let load = Task {
            if let genres = try? await source.genres(), genres != self.genres {
                self.genres = genres
            }
            genresLoad = nil
        }
        genresLoad = load
        await load.value
    }

    // MARK: Ahead of time

    /// Loads a sidebar item's first posters into memory, so they show at once when the sidebar item
    /// does.
    private func warmPosters(of items: [MediaItem]) {
        for item in items.prefix(Self.postersWarmed) {
            warm(card(for: item).posterArtworkURL)
        }
    }

    /// A poster in the grid got focus: its card loads its landscape art and draws it, unseen, under its
    /// poster, so it's there to cross-fade into as the card grows to full screen. Adding it while the
    /// card moves would draw blank frames. Only the focused card's is kept, so one screen-sized image is
    /// in memory.
    public func posterFocused(_ item: MediaItem) {
        let focused = card(for: item)
        for card in cards.values where card.isWarm && card !== focused {
            card.isWarm = false
        }
        if !focused.isWarm { focused.isWarm = true }
    }

    private func warm(_ url: URL?) {
        guard let url, pipeline.cachedImage(for: url) == nil else { return }
        Task { [pipeline] in _ = try? await pipeline.image(for: url, priority: .low) }
    }

    // MARK: Cards

    /// Sets the sizes artwork is fetched at: a poster as the grid draws it, the screen (where a detail
    /// card's artwork goes) and a logo, in points, at `scale`.
    public func setArtworkSizes(poster: CGSize, screen: CGSize, logo: CGSize, scale: CGFloat) {
        artworkSizes = (
            RemoteImageViewModel.requestSize(for: poster, scale: scale),
            RemoteImageViewModel.requestSize(for: screen, scale: scale),
            RemoteImageViewModel.requestSize(for: logo, scale: scale)
        )
        cards.values.forEach(setArtworkSizes)
    }

    /// The card of the poster `id` in the grid, if it's been drawn: found as focus moves, without going
    /// through what the grid shows, which for Discover leaves out adult content all over again.
    public func drawnCard(withID id: MediaItem.ID) -> MediaCardViewModel? {
        cards[id]
    }

    /// An item's poster in the grid.
    public func card(for item: MediaItem) -> MediaCardViewModel {
        if let card = cards[item.id] { return card }
        let card = MediaCardViewModel(item: item, images: images, userDataUpdates: userDataUpdates, requestUpdates: requestUpdates)
        setArtworkSizes(of: card)
        cards[item.id] = card
        return card
    }

    private func setArtworkSizes(of card: MediaCardViewModel) {
        guard let artworkSizes else { return }
        card.posterArtworkSize = artworkSizes.poster
        card.landscapeArtworkSize = artworkSizes.screen
        card.logoArtworkSize = artworkSizes.logo
    }

    /// How close to the end of what's loaded an item comes on screen before the next page loads.
    static let prefetchDistance = 20
    /// How many of a sidebar item's posters load ahead of it showing: about two screens' worth.
    static let postersWarmed = 16
}
