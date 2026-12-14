import Observation
import PortfolioShared
import PortfolioSharedJellyfinClient
import SwiftUI

/// The open profile's Home: a banner of what was added most recently, or of the collection or playlist
/// the profile chose in Settings (its Hero), then Continue Watching (what they're partway through, and
/// the next episode of each show they're watching), then movies picked for them from what they've
/// watched (Tailored for You), then, with Seerr, the movies and the shows trending today (the Top 10s,
/// those beyond the server to request), then the server's first recommendations, such as "Because You
/// Watched…", with movies beyond the server that Seerr suggests, which can be requested, then the latest
/// of each library, their favorites, then by turns the genres they watch most, more of the server's
/// recommendations and Seerr's popular movies and shows to request, then their collections. It loads
/// again each time it's shown, and as the app comes back from the background, so it keeps up with the
/// server and with Settings.
///
/// It shows its head, the banner and Continue Watching, once they've loaded, then the rows below as each
/// of their sources loads, in the order `sources(latestOf:)` gives (`HomeViewModel+RowSources.swift`).
/// Rows are only ever added after the ones showing, in that order, so nothing above focus moves, and
/// only enough to keep `rowsAhead` loaded past the row focus is in (`focusEntered(row:)`), so each is
/// there before focus reaches it. The rows of sources that change slowly are kept for
/// `rowRefreshAfter` (`RowSource.isKept`), so loading again shows them as they were rather than asking
/// for them again.
@MainActor
@Observable
public final class HomeViewModel {
    /// The items the banner goes through: the first few added most recently, or the first few of the
    /// collection or playlist chosen.
    // FIXME: Choose these with the recommendations (#30), rather than just the newest.
    public private(set) var bannerItems: [MediaItem] = []
    /// What the banner's items are, for a title over them: "Recently Added", or the name of the
    /// collection or playlist chosen, as they loaded.
    public private(set) var bannerTitle = HomeViewModel.bannerTitle(for: .recentlyAdded)
    /// The rows under the banner: Continue Watching, then Tailored for You, the Top 10s and the server's
    /// recommendations, then the latest of each library, as many as have loaded. Empty until they've
    /// loaded, or if there's nothing to show.
    public private(set) var groups: [RelatedMediaGroup] = []

    /// Whether the first row is a ranking (`RelatedMediaGroup.Style.ranked`), one of today's Top 10s,
    /// whose posters are bigger: as when the profile has nothing in progress and Tailored for You has
    /// too few movies.
    public var firstRowIsRanked: Bool {
        groups.first?.style == .ranked
    }

    /// Whether it's loading with nothing to show yet. Loading again keeps what's showing until the new
    /// rows arrive, so it never blanks Home or shifts it while it does.
    public private(set) var isLoading = false
    /// Why there's nothing to show: nothing has been added yet, or loading failed.
    public private(set) var message: String?
    /// Whether loading failed, so it can be tried again.
    public private(set) var canRetry = false
    /// Where the items' artwork comes from: the profile's server, and TMDb's image server for the movies
    /// and shows beyond it that Seerr suggests.
    public let images: (any MediaImageResolver)?
    /// Where the profile got to in what they've played since the items loaded.
    public let userDataUpdates: UserDataUpdates?

    /// Where asking for the movies beyond the server that Seerr suggests has got to, as Seerr last said:
    /// requesting one from its page turns its posters to "Requested" without loading Home again.
    public var requestUpdates: MediaRequestUpdates? {
        movieRequests?.updates
    }

    @ObservationIgnored private let client: JellyfinServerClient
    @ObservationIgnored private let session: UserSession?
    @ObservationIgnored private let preferences: ProfilePreferences?
    /// Movies beyond the server that Seerr suggests, which the rows of the server's recommendations add
    /// after the server's own.
    @ObservationIgnored private let movieRequests: MovieRequests?
    /// How long Home waits for Seerr's suggestions once it has asked, before it does without them.
    @ObservationIgnored private let suggestionsTimeout: Duration
    /// The load under way: Home loading again, then rows ahead of focus, or only those. It's Home's own,
    /// so the view that asked for it going away doesn't cancel it.
    @ObservationIgnored private var loading: Task<Void, Never>?
    /// Whether what Home shows stays as it is for now, its banner and rows both: while something is open
    /// over it, such as a row, a card or an item's page, while the banner moves or shows its item's
    /// details, and while something plays over it. Rows replaced then would build the browsing view
    /// again around what's open. What loads meanwhile, rows added after the others included, waits
    /// (`loaded`), and shows once Home is free.
    @ObservationIgnored public var holdsRows = false {
        didSet {
            guard !holdsRows, loaded.bannerItems != bannerItems || loaded.groups != groups else { return }
            showLoaded()
        }
    }
    /// The row focus is in, or was in last, while it's in the rows; nil while it's in the banner, at
    /// Home's top. Rows loaded again keep the places of those on screen around it.
    @ObservationIgnored private var focusedRowID: RelatedMediaGroup.ID?
    /// Whether the load under way loads Home again, rather than only rows ahead of focus.
    @ObservationIgnored private var loadUnderWayLoadsAgain = false
    /// What Home has loaded, its banner and rows: what it shows, unless it's held (`holdsRows`).
    @ObservationIgnored private var loaded: (bannerItems: [MediaItem], groups: [RelatedMediaGroup]) = ([], [])
    /// The title of what the banner's items loaded are (`bannerTitle`).
    @ObservationIgnored private var loadedBannerTitle = HomeViewModel.bannerTitle(for: .recentlyAdded)
    /// Where the rows after Continue Watching come from, in order, as Home last loaded its head.
    @ObservationIgnored private var sources: [RowSource] = []
    /// How many of `sources` have loaded, their rows in `loaded`.
    @ObservationIgnored private var loadedSourceCount = 0
    /// The sources loading after those, in order. Each starts at once, and its rows wait for those of the
    /// sources before it.
    @ObservationIgnored private var sourcesLoading: [Task<[RelatedMediaGroup], Never>] = []
    /// Whether Home is loading its head and the sources it had loaded again: loading ahead waits for it.
    @ObservationIgnored private var isLoadingAgain = false
    /// How many rows Home keeps loaded: `rowsAhead` past the furthest row focus has come into, and past
    /// the first before it has, so the first moves down never wait.
    @ObservationIgnored private var wantedRowCount: Int
    /// Continue Watching as it last loaded, which Tailored for You leaves out.
    @ObservationIgnored private var continueWatching: RelatedMediaGroup?
    @ObservationIgnored private var backgroundReturn = BackgroundReturn()
    /// Tailored for You as it was last picked, from the movies the profile had watched then (`history`),
    /// and when, with the genres they watch most, which the genres' rows follow. Picking asks far more of
    /// the server than the rest of Home, so it's picked again only once they've watched something else, or
    /// after `tailoringRefreshAfter`, for what's been added since.
    @ObservationIgnored private var tailoring: (history: [MediaItem], picked: Tailored, pickedAt: ContinuousClock.Instant)?
    @ObservationIgnored private let tailoringRefreshAfter: Duration
    /// How long the rows of sources that change slowly are kept (`RowSource.isKept`).
    @ObservationIgnored private let rowRefreshAfter: Duration
    /// The rows of the sources that change slowly as they last loaded, when, and with which settings
    /// (`RowContext`): loading again shows them as they are for `rowRefreshAfter`, while the settings
    /// they loaded with stand.
    @ObservationIgnored private var keptRows: [RowSource: KeptRows] = [:]
    /// Which load Home is on, counting each time it loads again: what several sources share is asked once
    /// a load (`Shared`), so they agree, and asked again the next.
    @ObservationIgnored private var generation = 0
    /// Tailored for You, and the genres the profile watches movies in most, for this load.
    @ObservationIgnored private var tailoringAsk: Shared<Tailored>?
    /// The server's recommendations, in the order it took them, for this load. Nil if they couldn't be
    /// loaded.
    @ObservationIgnored private var recommendationsAsk: Shared<[Recommendation]?>?
    /// The server's movie genres, by their names as `MovieRequests.genreKey(_:)` matches them, for this
    /// load. Nil if they couldn't be loaded.
    @ObservationIgnored private var movieGenresAsk: Shared<[String: Genre]?>?
    /// The genres the profile watches shows in most, for this load. Nil if they couldn't be found.
    @ObservationIgnored private var showGenresAsk: Shared<[Genre]?>?
    /// The profile's collections, the most recently added first, for this load. Nil if they couldn't be
    /// loaded.
    @ObservationIgnored private var collectionsAsk: Shared<[MediaItem]?>?

    /// - Parameters:
    ///   - movieRequests: Seerr, for the open profile, whose suggestions the rows of the server's
    ///     recommendations add. Without it, they're the server's alone.
    ///   - suggestionsTimeout: how long Home waits for Seerr's suggestions once it has asked.
    ///   - rowRefreshAfter: how long the rows of sources that change slowly are kept.
    init(
        client: JellyfinServerClient,
        session: UserSession?,
        userDataUpdates: UserDataUpdates? = nil,
        preferences: ProfilePreferences? = nil,
        movieRequests: MovieRequests? = nil,
        tailoringRefreshAfter: Duration = .seconds(60 * 60),
        suggestionsTimeout: Duration = HomeViewModel.suggestionsTimeout,
        rowRefreshAfter: Duration = HomeViewModel.rowRefreshAfter
    ) {
        self.client = client
        self.session = session
        self.userDataUpdates = userDataUpdates
        self.preferences = preferences
        self.movieRequests = movieRequests
        self.tailoringRefreshAfter = tailoringRefreshAfter
        self.suggestionsTimeout = suggestionsTimeout
        self.rowRefreshAfter = rowRefreshAfter
        wantedRowCount = Self.rowsAhead + 1
        images = session.map { session in
            let server = JellyfinImageResolver(server: session.server)
            return movieRequests?.images(alongside: server) ?? server
        }
    }

    /// Loads Home from the server, and returns once it has loaded or failed: each time it's shown, and
    /// when someone tries again. It loads its head and the sources it had loaded together, then goes on
    /// loading rows ahead of focus, and returns once those have loaded too. Asking while it loads again
    /// waits for that load; asking while it only loads rows ahead of focus loads again once they have.
    ///
    /// Views ask from `task`, which SwiftUI can cancel and start again when it replaces a view: Home
    /// opening could cancel its own load against a server slow enough to still be answering, and
    /// stay empty. So the load carries on, whatever happens to the caller.
    public func load() async {
        guard session != nil else { return }
        while let loading, !loadUnderWayLoadsAgain {
            await loading.value
        }
        await startLoading(again: true).value
    }

    /// Focus came into the row `id`: Home loads rows until it has `rowsAhead` past it, and returns once
    /// they've loaded, or there are no more.
    public func focusEntered(row id: RelatedMediaGroup.ID) async {
        guard let index = groups.firstIndex(where: { $0.id == id }) else { return }
        focusedRowID = id
        wantedRowCount = max(wantedRowCount, index + Self.rowsAhead + 1)
        loadSourcesAsWanted()
        guard loading != nil || !sourcesLoading.isEmpty else { return }
        await startLoading(again: false).value
    }

    /// Focus came up into the banner, at Home's top: rows loaded again from here on show as they loaded.
    public func focusEnteredBanner() {
        focusedRowID = nil
    }

    /// Something was played: as Home next loads, the rows kept that follow what the profile watches
    /// (`RowSource.followsWatching`) are asked for again, so what was just watched leaves them.
    public func somethingPlayed() {
        keptRows = keptRows.filter { !$0.key.followsWatching }
    }

    /// The app's scene went to `phase`. Back from the background, Home loads again if it's showing, and
    /// returns once it has: it may be hours later, with things watched elsewhere and added since. A
    /// moment's interruption, such as a system alert, which only makes the app inactive, isn't a trip
    /// there. A Home that isn't showing loads as it's next shown.
    public func scenePhaseChanged(to phase: ScenePhase, isShowing: Bool) async {
        guard backgroundReturn.phaseChanged(to: phase), isShowing else { return }
        await load()
    }

    // MARK: Loading

    /// The load under way, else a new one: loading Home `again`, then adding each source's rows as it
    /// loads, in order, until none is loading.
    private func startLoading(again: Bool) -> Task<Void, Never> {
        if let loading { return loading }
        let load = Task {
            if again { await loadAgain() }
            while let next = sourcesLoading.first {
                let rows = await next.value
                sourcesLoading.removeFirst()
                loadedSourceCount += 1
                loaded.groups += Self.rows(rows, besides: loaded.groups)
                showLoaded()
                loadSourcesAsWanted()
            }
            // In the same moment nothing is left loading, so a source started from here on starts a new
            // load.
            loading = nil
            loadingStopped()
        }
        loading = load
        loadUnderWayLoadsAgain = again
        return load
    }

    /// Loads the head and the sources Home had loaded again, together, and shows them at once, so the
    /// page never shrinks or shows part of what it had: rows showing are replaced only if something has
    /// changed. Then it starts loading rows ahead of focus. If the head can't be loaded, what's showing
    /// stays, with why.
    private func loadAgain() async {
        guard let session else { return }
        if bannerItems.isEmpty && groups.isEmpty {
            isLoading = true
            message = nil
            canRetry = false
        }
        isLoadingAgain = true
        generation += 1
        let count = loadedSourceCount
        let head = Task { try await loadHead(session: session) }
        let continueWatching: @Sendable () async -> RelatedMediaGroup? = { try? await head.value.continueWatching }
        // Tailored for You, the Top 10 Movies and the server's first recommendations come first whatever
        // the libraries, so they start alongside the head; the rest once the head says which libraries have a
        // Latest row.
        var loads = Self.leadingSources.prefix(count).map { startLoading($0, session: session, leavingOut: continueWatching) }
        do {
            let head = try await head.value
            let sources = Self.sources(latestOf: head.latestLibraries)
            let loadedAgain = min(count, sources.count)
            loads += sources[loads.count..<loadedAgain].map { startLoading($0, session: session, leavingOut: continueWatching) }
            var groups = [head.continueWatching].compactMap(\.self)
            for load in loads { groups += Self.rows(await load.value, besides: groups) }
            self.sources = sources
            loadedSourceCount = loadedAgain
            self.continueWatching = head.continueWatching
            loaded = (head.bannerItems, groups)
            loadedBannerTitle = Self.bannerTitle(for: head.hero)
            canRetry = false
            isLoadingAgain = false
            showLoaded()
            loadSourcesAsWanted()
        } catch {
            loads.forEach { $0.cancel() }
            isLoadingAgain = false
            // Rows already showing stay, with why they couldn't be brought up to date.
            message = LoadingFailure.message(for: error, server: session.server.name, activity: "loading what's new")
            canRetry = true
        }
    }

    /// Starts loading the next sources while Home has fewer rows loaded, or on their way, than it wants:
    /// each source on its way counts as a row until it has loaded. One with nothing to show doesn't count
    /// once it has, so the next one starts.
    private func loadSourcesAsWanted() {
        guard let session, !isLoadingAgain else { return }
        let continueWatching = continueWatching
        while loaded.groups.count + sourcesLoading.count < wantedRowCount, loadedSourceCount + sourcesLoading.count < sources.count {
            let source = sources[loadedSourceCount + sourcesLoading.count]
            sourcesLoading.append(startLoading(source, session: session) { continueWatching })
        }
    }

    private func startLoading(
        _ source: RowSource,
        session: UserSession,
        leavingOut continueWatching: @escaping @Sendable () async -> RelatedMediaGroup?
    ) -> Task<[RelatedMediaGroup], Never> {
        Task { await rows(from: source, session: session, leavingOut: continueWatching) }
    }

    /// Shows what has loaded, unless Home is held with something showing: then it waits until Home is
    /// free. Each row showing is brought up to date in place, and with focus in the rows, those on
    /// screen keep their places (`rows(_:keepingPlacesOf:through:)`), so the page never moves under
    /// focus: rebuilt whenever a row showing changed, the browsing view went back to Home's top.
    private func showLoaded() {
        guard !holdsRows || (bannerItems.isEmpty && groups.isEmpty) else { return }
        // Unchanged rows stay as they are, so the browsing view keeps its place.
        if loaded.bannerItems != bannerItems { bannerItems = loaded.bannerItems }
        if loadedBannerTitle != bannerTitle { bannerTitle = loadedBannerTitle }
        let onScreen = focusedRowID.flatMap { id in groups.firstIndex { $0.id == id } }.map { $0 + Self.rowsOnScreenBelowFocus }
        let groups = Self.rows(loaded.groups, keepingPlacesOf: self.groups, through: onScreen)
        if groups != self.groups { self.groups = groups }
        if !(bannerItems.isEmpty && groups.isEmpty) {
            isLoading = false
            message = nil
        }
    }

    /// Nothing more is loading: with nothing to show, and nothing gone wrong, nothing has been added to
    /// the server yet.
    private func loadingStopped() {
        isLoading = false
        guard bannerItems.isEmpty && groups.isEmpty, !canRetry else { return }
        message = String(localized: "Nothing has been added to your libraries yet.")
    }

    // MARK: What loads

    /// What Home shows first: the banner's items and Continue Watching, with the libraries that have a
    /// Latest row, which the sources of the rows below follow.
    private struct Head: Sendable {
        let bannerItems: [MediaItem]
        /// What the banner's items were chosen from.
        let hero: ProfilePreferences.Hero
        let continueWatching: RelatedMediaGroup?
        let latestLibraries: [Library]
    }

    private func loadHead(session: UserSession) async throws -> Head {
        async let resume = client.resumeItems(for: session)
        async let nextUp = client.nextUp(for: session)
        async let latestLibraries = latestLibraries(session: session)
        let bannerItems: [MediaItem]
        let hero = preferences?.hero ?? .recentlyAdded
        switch hero {
        case .recentlyAdded:
            // From the libraries with a Latest row, so not those the user leaves out of their latest items.
            let libraries = try await latestLibraries.filter { Self.holdsMoviesOrShows($0.kind) }
            let newest = try await client.recentlyAdded(for: session, inEach: libraries.map(\.id), limit: Self.bannerCount)
            bannerItems = Self.recentlyAddedBanner(from: newest)
        case .collection(let id, _), .playlist(let id, _):
            bannerItems = try await client.items(in: id, for: session, limit: Self.bannerCount)
        }
        let continueWatching = Self.continueWatching(resume: try await resume, nextUp: try await nextUp)
        return Head(bannerItems: bannerItems, hero: hero, continueWatching: continueWatching, latestLibraries: try await latestLibraries)
    }

    /// The title of the banner's items chosen by `hero`.
    static func bannerTitle(for hero: ProfilePreferences.Hero) -> String {
        switch hero {
        case .recentlyAdded: String(localized: "Recently Added")
        case .collection(_, let name), .playlist(_, let name): name
        }
    }

    /// The libraries with a Latest row, in the user's order.
    private func latestLibraries(session: UserSession) async throws -> [Library] {
        async let libraries = client.libraries(for: session)
        // Without the user's settings, every library has a Latest row.
        async let leftOut = (try? await client.librariesLeftOutOfLatest(for: session)) ?? []
        return Self.librariesWithLatestRows(try await libraries, leavingOut: await leftOut)
    }

    /// The rows `source` gives, in order: none if it has nothing to show or can't be loaded. Those of a
    /// source that changes slowly (`RowSource.isKept`) come from `keptRows` while they're fresh.
    private func rows(
        from source: RowSource,
        session: UserSession,
        leavingOut continueWatching: @Sendable () async -> RelatedMediaGroup?
    ) async -> [RelatedMediaGroup] {
        let rows = source.isKept ? await keptOrAsked(source, session: session) : await ask(source, session: session).rows
        return Self.finished(rows, of: source, leavingOut: await continueWatching())
    }

    /// The rows of `source`, one that changes slowly, as kept, if they loaded within `rowRefreshAfter`
    /// with the settings as they are, else as asked for now, which are kept in turn. If they can't be
    /// loaded, those kept with the settings as they are stand, however old.
    private func keptOrAsked(_ source: RowSource, session: UserSession) async -> [RelatedMediaGroup] {
        let context = rowContext
        let kept = keptRows[source].flatMap { $0.context == context ? $0 : nil }
        if let kept, ContinuousClock.now - kept.loadedAt < rowRefreshAfter { return kept.rows }
        let found = await ask(source, session: session)
        guard found.isComplete else { return found.rows.isEmpty ? kept?.rows ?? [] : found.rows }
        keptRows[source] = KeptRows(rows: found.rows, loadedAt: .now, context: context)
        return found.rows
    }

    /// The settings the rows of sources that change slowly depend on: whether Seerr is available to the
    /// profile, whether they hide adult content, and their Hero. Kept rows loaded with others are asked
    /// for again.
    private struct RowContext: Hashable {
        let usesSeerr: Bool
        let hidesAdultContent: Bool
        let hero: ProfilePreferences.Hero
    }

    private var rowContext: RowContext {
        RowContext(
            usesSeerr: movieRequests?.isAvailable ?? false,
            hidesAdultContent: preferences?.hidesAdultContent ?? true,
            hero: preferences?.hero ?? .recentlyAdded
        )
    }

    /// The rows of a source that changes slowly as they loaded, when, and with which settings.
    private struct KeptRows {
        let rows: [RelatedMediaGroup]
        let loadedAt: ContinuousClock.Instant
        let context: RowContext
    }

    /// What several sources share, asked once a load (`generation`).
    private struct Shared<Value: Sendable> {
        let generation: Int
        let task: Task<Value, Never>
    }

    /// What `ask` keeps, asked once this load and shared by whoever asks meanwhile and after: as asked
    /// already this load, else asked now.
    private func shared<Value: Sendable>(
        _ ask: ReferenceWritableKeyPath<HomeViewModel, Shared<Value>?>,
        asking: @escaping @MainActor @Sendable () async -> Value
    ) async -> Value {
        if let shared = self[keyPath: ask], shared.generation == generation { return await shared.task.value }
        let task = Task { await asking() }
        self[keyPath: ask] = Shared(generation: generation, task: task)
        return await task.value
    }

    /// The rows a source loaded, before what's in Continue Watching is left out
    /// (`finished(_:of:leavingOut:)`), and whether they're all it has to give: not if it couldn't be
    /// loaded, or Seerr didn't answer in time. Only rows that are all their source gives are kept.
    private typealias Found = (rows: [RelatedMediaGroup], isComplete: Bool)

    /// Asks for the rows `source` gives.
    private func ask(_ source: RowSource, session: UserSession) async -> Found {
        switch source {
        case .tailoredForYou:
            // Titled as it's made, once what's in Continue Watching is left out (`tailoredForYou(_:leavingOut:)`).
            let items = await tailored(session: session).items
            return ([RelatedMediaGroup(id: Self.tailoredForYouID, title: "", items: items)], true)
        case .topMovies:
            let row = await topRow(Self.topMoviesID, titled: String(localized: "Top 10 Movies Today")) { movieRequests in
                try await movieRequests.topMovies(limit: Self.topMovieCount)
            }
            return ([row].compactMap(\.self), true)
        case .topShows:
            let row = await topRow(Self.topShowsID, titled: String(localized: "Top 10 Shows Today")) { movieRequests in
                try await movieRequests.topShows(limit: Self.topShowCount)
            }
            return ([row].compactMap(\.self), true)
        case .recommendations(let chunk):
            return await recommendationRows(chunk: chunk, session: session)
        case .latest(let library):
            return ([await latestRow(of: library, session: session)].compactMap(\.self), true)
        case .favorites:
            let items = try? await client.favorites(for: session, limit: Self.favoritesCount)
            return ([items.flatMap(Self.favoritesRow)].compactMap(\.self), items != nil)
        case .genreMovies(let rank):
            return await genreMoviesRows(rank: rank, session: session)
        case .genreShows(let rank):
            return await genreShowsRows(rank: rank, session: session)
        case .popularMoviesToRequest:
            return await requestRow { movieRequests in
                let items = try await movieRequests.popularMoviesToRequest(limit: Self.requestRowCount, minimum: Self.minimumRowCount)
                return RelatedMediaGroup(id: Self.popularMoviesToRequestID, title: String(localized: "Popular Movies to Request"), items: items)
            }
        case .popularShowsToRequest:
            return await requestRow { movieRequests in
                let items = try await movieRequests.popularShowsToRequest(limit: Self.requestRowCount, minimum: Self.minimumRowCount)
                return RelatedMediaGroup(id: Self.popularShowsToRequestID, title: String(localized: "Popular Shows to Request"), items: items)
            }
        case .popularGenreMoviesToRequest(let rank):
            return await popularGenreMoviesRows(rank: rank, session: session)
        case .collection(let rank):
            return await collectionRows(rank: rank, session: session)
        }
    }

    /// Recently Added's banner, from the newest items, newest first: the `bannerShare` newest movies
    /// and the `bannerShare` newest shows (the owner's call), and where there are fewer of one, more of
    /// the other, up to `bannerCount` (mine).
    static func recentlyAddedBanner(from newest: [MediaItem]) -> [MediaItem] {
        let titles = newest.filter { $0.kind == .movie || $0.kind == .series }
        var chosen: Set<MediaItem.ID> = []
        for kind in [MediaItem.Kind.movie, .series] {
            chosen.formUnion(titles.lazy.filter { $0.kind == kind }.prefix(bannerShare).map(\.id))
        }
        for title in titles where chosen.count < bannerCount { chosen.insert(title.id) }
        return titles.filter { chosen.contains($0.id) }
    }

    /// Whether a library of `kind` can hold movies or shows, which Recently Added's banner goes through.
    static func holdsMoviesOrShows(_ kind: Library.Kind) -> Bool {
        switch kind {
        case .movies, .tvShows, .mixed: true
        default: false
        }
    }

    /// What the user is partway through, most recently watched first, then the next episode of each
    /// show they're watching that they haven't started. Shows they're partway through an episode of
    /// already aren't listed twice.
    static func continueWatching(resume: [MediaItem], nextUp: [MediaItem]) -> RelatedMediaGroup? {
        let resumedIDs = Set(resume.map(\.id))
        let resumedShows = Set(resume.compactMap { $0.episode?.seriesID })
        let upNext = nextUp.filter { item in
            guard !resumedIDs.contains(item.id) else { return false }
            guard let show = item.episode?.seriesID else { return true }
            return !resumedShows.contains(show)
        }
        let items = resume + upNext
        guard !items.isEmpty else { return nil }
        return RelatedMediaGroup(id: continueWatchingID, title: String(localized: "Continue Watching"), items: items, style: .inProgress)
    }

    /// The libraries with a Latest row, in the user's order: all but those they've left out of their
    /// latest items, and those whose items aren't added as such: collections, playlists and Live TV.
    static func librariesWithLatestRows(_ libraries: [Library], leavingOut leftOut: Set<String>) -> [Library] {
        libraries.filter { !leftOut.contains($0.id) && hasLatestItems($0.kind) }
    }

    /// A library's row of its latest items. None if it has none, or they can't be loaded.
    private func latestRow(of library: Library, session: UserSession) async -> RelatedMediaGroup? {
        let items = (try? await client.recentlyAdded(for: session, in: library.id, limit: Self.latestCount)) ?? []
        guard !items.isEmpty else { return nil }
        return RelatedMediaGroup(id: "latest-\(library.id)", title: String(localized: "Latest \(library.name)"), items: items)
    }

    /// Tailored for You's movies, and the names of the genres the profile watches movies in most, most
    /// first, up to `genreRowCount`, which the genres' rows follow: from the one `Taste`, so the server is
    /// asked once for what they watched.
    private struct Tailored: Sendable {
        var items: [MediaItem] = []
        var genres: [String] = []
    }

    /// Tailored for You, for this load: shared by its row and the genres' rows, which may load long after
    /// it, as focus comes near them.
    private func tailored(session: UserSession) async -> Tailored {
        await shared(\.tailoringAsk) { [weak self] in await self?.tailoredItems(session: session) ?? Tailored() }
    }

    /// The movies that suit the profile best (`Taste`), from the movies they've watched most recently:
    /// as picked last while they haven't watched anything since and it hasn't been
    /// `tailoringRefreshAfter`, else picked again, from the movies they haven't watched that the people
    /// they watch most are in or made, or that are in the genres they watch most. None without anything
    /// watched, and as picked last if they can't be picked again.
    private func tailoredItems(session: UserSession) async -> Tailored {
        guard let history = try? await client.watchedMovies(for: session, limit: Self.tasteHistoryCount) else {
            return tailoring?.picked ?? Tailored()
        }
        if let tailoring, tailoring.history == history, ContinuousClock.now - tailoring.pickedAt < tailoringRefreshAfter {
            return tailoring.picked
        }
        do {
            let picked = history.isEmpty ? Tailored() : try await pickTailoredItems(session: session)
            tailoring = (history, picked, .now)
            return picked
        } catch {
            return tailoring?.picked ?? Tailored()
        }
    }

    private func pickTailoredItems(session: UserSession) async throws -> Tailored {
        let taste = Taste(watched: try await client.watchedMoviesWithDetails(for: session, limit: Self.tasteHistoryCount))
        guard !taste.isEmpty else { return Tailored() }
        let people = taste.leadingPeople(Self.leadingPeopleAsked)
        let genres = taste.leadingGenres(max(Self.leadingGenresAsked, Self.genreRowCount))
        async let featuring = client.unwatchedMovies(for: session, featuring: people, limit: Self.candidatesAsked)
        let tailoringGenres = Array(genres.prefix(Self.leadingGenresAsked))
        async let inGenres = client.unwatchedMovies(for: session, inGenres: tailoringGenres, limit: Self.candidatesAsked)
        return Tailored(items: taste.best(of: try await featuring + inGenres, limit: Self.tailoredCount), genres: genres)
    }

    /// The Tailored for You row (titled "We Think You'll Love These", the owner's call), of `items` but
    /// those in Continue Watching, which the profile may have started since they were picked. None if
    /// that leaves fewer than `minimumRowCount`.
    static func tailoredForYou(_ items: [MediaItem], leavingOut continueWatching: RelatedMediaGroup?) -> RelatedMediaGroup? {
        let started = Set(continueWatching?.items.map(\.id) ?? [])
        let items = items.filter { !started.contains($0.id) }
        guard items.count >= minimumRowCount else { return nil }
        return RelatedMediaGroup(id: tailoredForYouID, title: String(localized: "We Think You'll Love These"), items: items)
    }

    /// One of the Top 10s, of what's trending today as Seerr ranks it, those on the server as the
    /// server's, as `find` asks for them: "Top 10 Movies Today", the first `topMovieCount` movies
    /// (`MovieRequests.topMovies(limit:)`), and "Top 10 Shows Today", the first `topShowCount` shows
    /// (`MovieRequests.topShows(limit:)`), both titles the owner's to rename. What has come within
    /// `suggestionsTimeout` of asking, as with Seerr's suggestions, so a slow Seerr, or one that can't be
    /// reached, leaves it out rather than holding up the rows after it. None while Seerr isn't available
    /// for the profile, or if it can't say. Ranked (`RelatedMediaGroup.Style.ranked`): each a bigger
    /// poster with its place in its top-leading corner.
    private func topRow(
        _ id: RelatedMediaGroup.ID,
        titled title: String,
        find: @escaping @MainActor @Sendable (MovieRequests) async throws -> [MediaItem]
    ) async -> RelatedMediaGroup? {
        guard let movieRequests, movieRequests.isAvailable else { return nil }
        guard let items = await withinTimeout({ try await find(movieRequests) }), !items.isEmpty else { return nil }
        return RelatedMediaGroup(id: id, title: title, items: items, style: .ranked)
    }

    /// One of Seerr's rows to request, as `find` asks for it: none while Seerr isn't available for the
    /// profile, or with fewer than `minimumRowCount`. What has come within `suggestionsTimeout` of asking,
    /// as with the Top 10s: a slow Seerr, or one that can't be reached, leaves it out this time, and it's
    /// asked for again next time (not complete, so not kept).
    private func requestRow(find: @escaping @MainActor @Sendable (MovieRequests) async throws -> RelatedMediaGroup?) async -> Found {
        guard let movieRequests, movieRequests.isAvailable else { return ([], true) }
        guard let found = await withinTimeout({ try await find(movieRequests) }) else { return ([], false) }
        guard let row = found, row.items.count >= Self.minimumRowCount else { return ([], true) }
        return ([row], true)
    }

    /// What `find` finds within `suggestionsTimeout`, which cuts it short: nil if it failed or took longer.
    private func withinTimeout<Value: Sendable>(_ find: @escaping @MainActor @Sendable () async throws -> Value) async -> Value? {
        let (found, finding) = AsyncStream.makeStream(of: Value.self)
        let asking = Task {
            if let value = try? await find() { finding.yield(value) }
            finding.finish()
        }
        let timeout = Task { [suggestionsTimeout] in
            try? await Task.sleep(for: suggestionsTimeout)
            finding.finish()
        }
        defer {
            asking.cancel()
            timeout.cancel()
        }
        var value: Value?
        for await found in found {
            value = found
        }
        return value
    }

    /// The rows of the best-rated movies the profile hasn't watched in the genre that counts `rank`th most
    /// with them (`Taste`, through Tailored for You's), found on the server by the genre's identifier:
    /// none past the genres they watch, or for a genre the server doesn't list for movies.
    private func genreMoviesRows(rank: Int, session: UserSession) async -> Found {
        let names = await tailored(session: session).genres
        guard rank < names.count else { return ([], true) }
        guard let genres = await serverMovieGenres(session: session) else { return ([], false) }
        guard let genre = genres[MovieRequests.genreKey(names[rank])] else { return ([], true) }
        guard let items = try? await client.unwatchedMovies(in: genre, for: session, limit: Self.genreItemsAsked) else { return ([], false) }
        return ([Self.genreMoviesRow(items, in: genre)], true)
    }

    /// The server's movie genres, for this load, by their names as `MovieRequests.genreKey(_:)` matches
    /// them: `Taste` names a genre, and the server finds its movies by its identifier.
    private func serverMovieGenres(session: UserSession) async -> [String: Genre]? {
        await shared(\.movieGenresAsk) { [client] in
            guard let genres = try? await client.genres(in: .kind(.movies), for: session) else { return nil }
            return Dictionary(genres.map { (MovieRequests.genreKey($0.name), $0) }, uniquingKeysWith: { first, _ in first })
        }
    }

    /// The rows of the best-rated shows the profile hasn't watched all of in the genre of shows that
    /// counts `rank`th most with them (`ShowTaste`): none past the genres they watch.
    private func genreShowsRows(rank: Int, session: UserSession) async -> Found {
        guard let genres = await leadingShowGenres(session: session) else { return ([], false) }
        guard rank < genres.count else { return ([], true) }
        guard let items = try? await client.unwatchedShows(in: genres[rank], for: session, limit: Self.genreItemsAsked) else {
            return ([], false)
        }
        return ([Self.genreShowsRow(items, in: genres[rank])], true)
    }

    /// The genres the profile watches shows in most, most first, for this load: from the episodes they've
    /// played most recently, and their shows' own genres (`ShowTaste`).
    private func leadingShowGenres(session: UserSession) async -> [Genre]? {
        await shared(\.showGenresAsk) { [client] in
            guard let episodes = try? await client.watchedEpisodes(for: session, limit: Self.showHistoryCount) else { return nil }
            var shows: [MediaItem.ID] = []
            var listed: Set<MediaItem.ID> = []
            for show in episodes.compactMap(\.episode?.seriesID) where listed.insert(show).inserted {
                shows.append(show)
            }
            guard !shows.isEmpty else { return [] }
            guard let genres = try? await client.genres(of: shows, for: session) else { return nil }
            return ShowTaste(episodes: episodes, genres: genres).leadingGenres(Self.genreRowCount)
        }
    }

    /// The row of the most popular movies to request in the genre that counts `rank`th most with the
    /// profile among those Seerr has (`MovieRequests.movieGenres(named:)`, up to `requestGenreRowCount`),
    /// titled "Popular Science Fiction Movies to Request" (mine, and the owner's to rename).
    private func popularGenreMoviesRows(rank: Int, session: UserSession) async -> Found {
        let names = await tailored(session: session).genres
        guard rank < names.count else { return ([], true) }
        return await requestRow { movieRequests in
            let genres = try await movieRequests.movieGenres(named: names).prefix(Self.requestGenreRowCount)
            guard rank < genres.count else { return nil }
            let genre = genres[genres.startIndex + rank]
            let items = try await movieRequests.popularMoviesToRequest(in: genre, limit: Self.requestRowCount, minimum: Self.minimumRowCount)
            return RelatedMediaGroup(
                id: "\(Self.popularMoviesToRequestID)-\(genre.id)",
                title: String(localized: "Popular \(genre.name) Movies to Request"),
                items: items
            )
        }
    }

    /// The row of the profile's collection added `rank`th most recently, its items in the order they came
    /// out: none past their collections, or for one of fewer than `collectionMinimumCount`.
    private func collectionRows(rank: Int, session: UserSession) async -> Found {
        let collections = await shared(\.collectionsAsk) { [client] in
            try? await client.collections(for: session, limit: Self.collectionRowLimit)
        }
        guard let collections else { return ([], false) }
        guard rank < collections.count else { return ([], true) }
        let collection = collections[rank]
        guard let items = try? await client.itemsInReleaseOrder(ofCollection: collection.id, for: session, limit: Self.collectionItemCount) else {
            return ([], false)
        }
        return ([Self.collectionRow(collection, items: items)].compactMap(\.self), true)
    }

    /// A row for each of the server's recommendations of movies in `chunk` (`recommendationRange(ofChunk:)`,
    /// of all of them in the order the server took them), in the order of kind it lists them in, titled
    /// for why, each going on with Seerr's suggestions for the same reason: movies like the one the
    /// profile watched or likes, or by the person who directed or stars in the server's. Seerr is asked
    /// only for the chunk's own, as its rows load, not as Home starts: the banner and Continue Watching
    /// never wait on it, and the rows after these wait at most `suggestionsTimeout`. None if they can't be
    /// loaded.
    private func recommendationRows(chunk: Int, session: UserSession) async -> Found {
        guard let all = await recommendations(session: session) else { return ([], false) }
        let range = Self.recommendationRange(ofChunk: chunk).clamped(to: 0..<all.count)
        // Stable, so a kind's rows stay in the server's order.
        let recommendations = all[range].enumerated()
            .sorted { (Self.turnKind(of: $0.element.reason), $0.offset) < (Self.turnKind(of: $1.element.reason), $1.offset) }
            .map(\.element)
        let (suggestions, isComplete) = await suggestions(for: recommendations)
        return (recommendations.compactMap { Self.recommendationRow($0, adding: suggestions[$0.id] ?? []) }, isComplete)
    }

    /// The server's recommendations of movies for this load, up to `recommendationCount`, in the order it
    /// took them (`inTurn(_:)`): one request, which every chunk of them shares.
    private func recommendations(session: UserSession) async -> [Recommendation]? {
        await shared(\.recommendationsAsk) { [client, movieRequests] in
            // Seerr's suggestions are matched against what's on the server, asked meanwhile.
            movieRequests?.prepareSuggestions()
            return try? await Self.inTurn(client.movieRecommendations(
                for: session,
                categoryLimit: Self.recommendationCount,
                itemLimit: Self.recommendedMoviesAsked
            ))
        }
    }

    /// Seerr's suggestions for each of `recommendations`, by recommendation, and whether Seerr answered
    /// for all of them in time: those that came within `suggestionsTimeout` of asking, so a slow Seerr, or
    /// one that can't be reached, never holds Home up. Each is asked at once, alongside the rest of Home's
    /// rows, and one that comes too late is cut short. While Seerr isn't available for the profile,
    /// nothing is asked of it.
    private func suggestions(for recommendations: [Recommendation]) async -> (suggestions: [Recommendation.ID: [MediaItem]], isComplete: Bool) {
        guard let movieRequests, movieRequests.isAvailable, !recommendations.isEmpty else { return ([:], true) }
        let (found, finding) = AsyncStream.makeStream(of: (Recommendation.ID, [MediaItem]).self)
        let asking = Task {
            await withTaskGroup(of: Void.self) { group in
                for recommendation in recommendations {
                    group.addTask {
                        finding.yield((recommendation.id, await Self.suggestions(for: recommendation.reason, from: movieRequests)))
                    }
                }
            }
            finding.finish()
        }
        let timeout = Task { [suggestionsTimeout] in
            try? await Task.sleep(for: suggestionsTimeout)
            finding.finish()
        }
        defer {
            asking.cancel()
            timeout.cancel()
        }
        var suggestions: [Recommendation.ID: [MediaItem]] = [:]
        for await (recommendation, items) in found {
            suggestions[recommendation] = items
        }
        return (suggestions, suggestions.count == Set(recommendations.map(\.id)).count)
    }

    /// Seerr's suggestions for a row of movies recommended for `reason`: movies like the one the profile
    /// watched or likes, or those the person directed or stars in. None for a movie the server didn't
    /// name.
    private static func suggestions(for reason: Recommendation.Reason, from movieRequests: MovieRequests) async -> [MediaItem] {
        switch reason {
        case .watched(let movieID, _), .liked(let movieID, _):
            guard let movieID else { return [] }
            return await movieRequests.suggestions(likeMovie: movieID)
        case .directedBy(let name):
            return await movieRequests.suggestions(by: name, as: .director)
        case .starring(let name):
            return await movieRequests.suggestions(by: name, as: .actor)
        }
    }

    /// A recommendation's row of up to `recommendedMovieCount` movies: the server's that the profile
    /// hasn't watched, so not the one a director's row is from (Jellyfin's web client shows them), then
    /// `suggestions` (movies beyond the server, Seerr's) that aren't among its movies. Seerr's keep up to
    /// `suggestedMovieCount` places, and the server's fill the rest; where the server has fewer, more of
    /// Seerr's fill the row. None if that leaves fewer than `minimumRowCount`, Seerr's counted: four of
    /// the server's and two of Seerr's make a row.
    static func recommendationRow(_ recommendation: Recommendation, adding suggestions: [MediaItem] = []) -> RelatedMediaGroup? {
        let onServer = recommendation.items.filter { !$0.userData.isPlayed }
        let beyondServer = Self.suggestions(suggestions, besides: recommendation.items)
        let suggested = min(beyondServer.count, max(suggestedMovieCount, recommendedMovieCount - onServer.count))
        let items = onServer.prefix(recommendedMovieCount - suggested) + beyondServer.prefix(suggested)
        guard items.count >= minimumRowCount else { return nil }
        return RelatedMediaGroup(id: "recommendation-\(recommendation.id)", title: title(for: recommendation.reason), items: Array(items))
    }

    /// Those of `suggestions` that aren't among `items` already, by their identifiers or TMDb IDs: a
    /// movie added to the server since Seerr's suggestions were last matched against it is in both.
    static func suggestions(_ suggestions: [MediaItem], besides items: [MediaItem]) -> [MediaItem] {
        var ids = Set(items.map(\.id))
        var tmdbIDs = Set(items.compactMap(\.tmdbID))
        return suggestions.filter { movie in
            ids.insert(movie.id).inserted && (movie.tmdbID.map { tmdbIDs.insert($0).inserted } ?? true)
        }
    }

    /// A recommendation's row's title: why its movies are recommended, in title case, as Home's other
    /// rows.
    static func title(for reason: Recommendation.Reason) -> String {
        switch reason {
        case .watched(_, let name): String(localized: "Because You Watched \(name)")
        case .liked(_, let name): String(localized: "Because You Liked \(name)")
        case .directedBy(let name): String(localized: "Directed by \(name)")
        case .starring(let name): String(localized: "Starring \(name)")
        }
    }

    static func hasLatestItems(_ kind: Library.Kind) -> Bool {
        switch kind {
        case .collections, .playlists, .liveTV: false
        default: true
        }
    }

    static let continueWatchingID = "continue-watching"
    /// How many items the banner goes through at most: Recently Added's movies and shows, or the first
    /// of the collection or playlist the profile chose. Mine, as twice `bannerShare`.
    static let bannerCount = 12
    /// How many of the newest movies, and of the newest shows, Recently Added's banner goes through,
    /// at least, where there are that many: the owner's call.
    static let bannerShare = 6
    /// How many rows Home keeps loaded past the row focus is in, so the rows below are there before
    /// focus reaches them.
    static let rowsAhead = 3
    /// How many rows below the one focus is in can be on screen, whose places stay as Home loads again
    /// (mine: the row after it shows below it, and one more allows for a short one).
    static let rowsOnScreenBelowFocus = 2

    /// The rows to show once Home has loaded `loaded`, while it shows `showing`, the rows through
    /// `last` on screen. Those keep their places, each brought up to date in place if it loaded again,
    /// else as it was, so nothing on screen moves; the rest follow as they loaded, leaving out those
    /// kept. A row gone from above focus stays until Home loads again with focus at its top. With no
    /// rows on screen to keep (focus in the banner, at the top), they're as loaded.
    static func rows(_ loaded: [RelatedMediaGroup], keepingPlacesOf showing: [RelatedMediaGroup], through last: Int?) -> [RelatedMediaGroup] {
        guard let last, last >= 0, !showing.isEmpty else { return loaded }
        let loadedByID = Dictionary(loaded.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let kept = showing.prefix(last + 1).map { loadedByID[$0.id] ?? $0 }
        let keptIDs = Set(kept.map(\.id))
        return kept + loaded.filter { !keptIDs.contains($0.id) }
    }
    /// How many items each Latest row has.
    static let latestCount = 16
    static let tailoredForYouID = "tailored-for-you"
    static let topMoviesID = "top-movies"
    static let topShowsID = "top-shows"
    /// How many movies the Top 10 Movies has, and how many shows the Top 10 Shows has.
    static let topMovieCount = 10
    static let topShowCount = 10
    /// The fewest movies or shows a row of them shows, Tailored for You, each of the server's
    /// recommendations, each genre's and each of Seerr's rows to request, once those the profile has
    /// watched or started are left out: fewer looks unfinished, so the row goes (the owner's call).
    static let minimumRowCount = 6
    /// How many of the server's recommendations are asked for, in one request, and how many movies each
    /// row of them has, Seerr's included. The first `leadingRecommendationCount` come right after the Top
    /// 10s, and the rest `recommendationChunkSize` at a time among the rows further down.
    static let recommendationCount = 16
    static let recommendedMovieCount = 15
    /// How many movies each of the server's recommendations is asked for: twice what a row has, so it
    /// still fills once the movies the profile has watched are left out.
    static let recommendedMoviesAsked = 30
    /// How many places in a row of the server's recommendations Seerr's suggestions keep, after the
    /// server's movies, which fill the rest of its `recommendedMovieCount`: 6, the owner's call (3 was
    /// too few; 8 crowded the server's own). Where the server has fewer, more of Seerr's fill the row.
    static let suggestedMovieCount = 6
    /// How long Home waits for Seerr's suggestions once it has asked (once it has the server's
    /// recommendations), before it does without them: Seerr asks TMDb in turn, and may be far away.
    static let suggestionsTimeout = Duration.seconds(2)
    /// How many movies Tailored for You has.
    static let tailoredCount = 15
    /// How many of the movies watched most recently Tailored for You weighs.
    static let tasteHistoryCount = 50
    /// How many of the people and genres that count most with the profile Tailored for You looks for
    /// movies with, and how many movies it looks at for each search.
    static let leadingPeopleAsked = 12
    static let leadingGenresAsked = 3
    static let candidatesAsked = 60
}
