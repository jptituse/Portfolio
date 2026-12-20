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
/// Rows are only ever added after the ones showing, in that order, but for a Top 10 or a collection's
/// row too soon after another, which waits for two rows after it, so nothing above focus moves, and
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
    /// The profile's collections whose rows Home goes on to, in the order their rows come, as far as Home
    /// has asked for them this load: a view loads ahead what their rows show before they've loaded, such
    /// as their backdrops. Empty until then, and if they couldn't be loaded.
    public private(set) var collections: [MediaItem] = []

    /// Whether the first row's posters are bigger (`RelatedMediaGroup.Style.hasLargePosters`): a
    /// ranking's, one of today's Top 10s, as when the profile has nothing in progress and Tailored for You
    /// has too few movies, or a collection's, where it has nothing else.
    public var firstRowIsRanked: Bool {
        groups.first?.style.hasLargePosters == true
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
    /// The open profile's sessions on its other servers (#29), whose banner's items, Continue Watching and
    /// Latest rows join the lead server's; the rows past those are the lead's alone, for now.
    @ObservationIgnored private let otherSessions: [UserSession]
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
    /// How many of `sources` have loaded, their rows in `ordered`, or among the candidates.
    @ObservationIgnored private var loadedSourceCount = 0
    /// Every row Home has placed, in order, Continue Watching first, a group at a time
    /// (`placing(_:cutDownTo:after:candidates:endsGroup:)`), or the server's as they come. Home shows the
    /// first `wantedRowCount`; the rest are data alone, handed to the browsing view only as focus comes
    /// near.
    @ObservationIgnored private var ordered: [RelatedMediaGroup] = []
    /// The rows loaded that haven't been placed yet, in the order they loaded: the group gathering, and the
    /// special sections carried over from the groups before it.
    @ObservationIgnored private var candidates: [CandidateRow] = []
    /// The sources loading after those, in order. Each starts at once, and its rows wait for those of the
    /// sources before it.
    @ObservationIgnored private var sourcesLoading: [Task<[RelatedMediaGroup], Never>] = []
    /// Whether Home is loading its head and the sources it had loaded again: loading ahead waits for it.
    @ObservationIgnored private var isLoadingAgain = false
    /// How many rows Home shows: `rowsAhead` past the furthest row focus has come into, and past the
    /// first before it has, so the first moves down never wait. It places the next group of rows once
    /// fewer than `groupLead` it has placed are left past them.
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
    /// The server's first `leadingRecommendationCount` recommendations, and all of them, up to
    /// `recommendationCount`, in the order it took them, for this load. Nil if they couldn't be loaded.
    @ObservationIgnored private var leadingRecommendationsAsk: Shared<[Recommendation]?>?
    @ObservationIgnored private var recommendationsAsk: Shared<[Recommendation]?>?
    /// The server's movie genres, by their names as `MovieRequests.genreKey(_:)` matches them, for this
    /// load. Nil if they couldn't be loaded.
    @ObservationIgnored private var movieGenresAsk: Shared<[String: Genre]?>?
    /// The genres the profile watches shows in, for this load. Nil if they couldn't be found.
    @ObservationIgnored private var showGenresAsk: Shared<[Genre]?>?
    /// Each batch of the profile's collections' rows, by batch, as last asked for, which is for this load
    /// if it's of this `generation`. Nil if the collections couldn't be loaded.
    @ObservationIgnored private var collectionsAsks: [Int: Shared<CollectionBatch?>] = [:]
    /// Whether the profile's server ranks and places Home's rows (`JellyfinServerClient.homeRowsFeature`),
    /// as it last said, and when it was asked: asked again after `serverRowsCheckLifetime`.
    @ObservationIgnored private var serverRowsOffer: (asked: ContinuousClock.Instant, finding: Task<Bool, Never>)?
    /// Whether this load's rows after Continue Watching are the server's (`serverSources`).
    @ObservationIgnored private var showsServerRows = false
    /// The first of the server's pages past its last, once it has said it has no more, for this load.
    @ObservationIgnored private var serverRowsEnd: Int?

    /// - Parameters:
    ///   - movieRequests: Seerr, for the open profile, whose suggestions the rows of the server's
    ///     recommendations add. Without it, they're the server's alone.
    ///   - suggestionsTimeout: how long Home waits for Seerr's suggestions once it has asked.
    ///   - rowRefreshAfter: how long the rows of sources that change slowly are kept.
    init(
        client: JellyfinServerClient,
        session: UserSession?,
        otherSessions: [UserSession] = [],
        userDataUpdates: UserDataUpdates? = nil,
        preferences: ProfilePreferences? = nil,
        movieRequests: MovieRequests? = nil,
        tailoringRefreshAfter: Duration = .seconds(60 * 60),
        suggestionsTimeout: Duration = HomeViewModel.suggestionsTimeout,
        rowRefreshAfter: Duration = HomeViewModel.rowRefreshAfter
    ) {
        self.client = client
        self.session = session
        self.otherSessions = otherSessions
        self.userDataUpdates = userDataUpdates
        self.preferences = preferences
        self.movieRequests = movieRequests
        self.tailoringRefreshAfter = tailoringRefreshAfter
        self.suggestionsTimeout = suggestionsTimeout
        self.rowRefreshAfter = rowRefreshAfter
        wantedRowCount = Self.rowsAhead + 1
        images = session.map { session in
            let server = JellyfinImageResolver(servers: [session.server] + otherSessions.map(\.server)) ?? JellyfinImageResolver(server: session.server)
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

    /// Focus came into the row `id`: Home shows rows until it has `rowsAhead` past it, from those it has
    /// placed, and loads more, and returns once they've loaded, or there are no more.
    public func focusEntered(row id: RelatedMediaGroup.ID) async {
        guard let index = groups.firstIndex(where: { $0.id == id }) else { return }
        focusedRowID = id
        wantedRowCount = max(wantedRowCount, index + Self.rowsAhead + 1)
        if !isLoadingAgain {
            loaded.groups = Array(ordered.prefix(wantedRowCount))
            showLoaded()
        }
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
                place(rows, of: sources[loadedSourceCount - 1])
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
        serverRowsEnd = nil
        let head = Task { try await loadHead(session: session) }
        // As many pages, or sources, as Home had loaded: a load that switched between the two starts over.
        let wasShowingServerRows = showsServerRows
        let showsServerRows = await ranksRowsOnServer(session: session)
        let hadLoaded = showsServerRows == wasShowingServerRows ? loadedSourceCount : 0
        // The server's first page loads alongside the head even the first time, as it has every row.
        let count = showsServerRows ? max(hadLoaded, 1) : hadLoaded
        let continueWatching: @Sendable () async -> RelatedMediaGroup? = { try? await head.value.continueWatching }
        // Tailored for You, the Top 10 Movies and the server's first recommendations come first whatever
        // the libraries, so they start alongside the head; the rest once the head says which libraries have a
        // Latest row. The server's first page starts alongside the head too, and the rest once it has come:
        // asked for first, the server makes the profile's rows again if they've changed, and the pages after
        // it are of those.
        var loads = showsServerRows
            ? Self.serverSources.prefix(1).map { startLoading($0, session: session, leavingOut: continueWatching) }
            : Self.leadingSources.prefix(count).map { startLoading($0, session: session, leavingOut: continueWatching) }
        do {
            let head = try await head.value
            let sources = showsServerRows ? Self.serverSources : Self.sources(latestOf: head.latestLibraries)
            if showsServerRows, let first = loads.first { _ = await first.value }
            let loadedAgain = min(count, sources.count, serverRowsEnd ?? .max)
            loads += sources[min(loads.count, loadedAgain)..<loadedAgain].map { startLoading($0, session: session, leavingOut: continueWatching) }
            var ordered = [head.continueWatching].compactMap(\.self)
            var candidates: [CandidateRow] = []
            for (index, load) in loads.enumerated() {
                let rows = await load.value
                if showsServerRows {
                    ordered += Self.rows(rows, besides: ordered)
                    continue
                }
                (ordered, candidates) = Self.placing(
                    Self.rows(rows, besides: ordered + candidates.map(\.row)),
                    cutDownTo: sources[index].fewestToShow,
                    after: ordered,
                    candidates: candidates,
                    endsGroup: index == loads.count - 1 && loadedAgain == sources.count
                )
            }
            // The group gathering ends with the sources Home had loaded if it would show fewer rows than it
            // wants otherwise, so the page never shrinks.
            if ordered.count < wantedRowCount, candidates.contains(where: { !$0.isCarriedOver }) {
                (ordered, candidates) = Self.placing([], after: ordered, candidates: candidates, endsGroup: true)
            }
            self.showsServerRows = showsServerRows
            if showsServerRows { collections = ordered.compactMap(\.collection) }
            self.sources = sources
            loadedSourceCount = loadedAgain
            self.ordered = ordered
            self.candidates = candidates
            self.continueWatching = head.continueWatching
            loaded = (head.bannerItems, Array(ordered.prefix(wantedRowCount)))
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

    /// Adds `rows`, which `source` just loaded, to the group gathering, and once it's whole, places it after
    /// the rows Home has placed (`placing(_:cutDownTo:after:candidates:endsGroup:)`): it ends with the last
    /// source, or once nothing the sources left give could show (`restCanShowNothing`). The server's rows,
    /// placed already, go straight after those before them. Home shows as many as it wants.
    private func place(_ rows: [RelatedMediaGroup], of source: RowSource) {
        if case .serverPage = source {
            let added = Self.rows(rows, besides: ordered)
            ordered += added
            collections += added.compactMap(\.collection)
        } else {
            let endsGroup = sourcesLoading.isEmpty && (loadedSourceCount == sources.count || restCanShowNothing)
            (ordered, candidates) = Self.placing(
                Self.rows(rows, besides: ordered + candidates.map(\.row)),
                cutDownTo: source.fewestToShow,
                after: ordered,
                candidates: candidates,
                endsGroup: endsGroup
            )
        }
        loaded.groups = Array(ordered.prefix(wantedRowCount))
    }

    /// Gathers the next group of rows once fewer than `groupLead` of those Home has placed are left past
    /// those it shows: starts loading the next sources while fewer than `rankingGroupSize` rows that
    /// haven't been placed have loaded, or are on their way. Each source on its way counts as a row until
    /// it has loaded; one with nothing to show doesn't count once it has, so the next one starts. Special
    /// sections carried over from the group before don't count, and once nothing the sources left give
    /// could show (`restCanShowNothing`), nothing more is asked for.
    private func loadSourcesAsWanted() {
        guard let session, !isLoadingAgain else { return }
        guard !showsServerRows else { return loadServerPagesAsWanted(session: session) }
        guard max(0, ordered.count - wantedRowCount) < Self.groupLead else { return }
        let continueWatching = continueWatching
        let gathered = candidates.count { !$0.isCarriedOver }
        while loadedSourceCount + sourcesLoading.count < sources.count, gathered + sourcesLoading.count < Self.rankingGroupSize,
              !restCanShowNothing {
            let source = sources[loadedSourceCount + sourcesLoading.count]
            sourcesLoading.append(startLoading(source, session: session) { continueWatching })
        }
    }

    /// Asks for the server's next pages while fewer than `rowsAhead` rows past those Home shows have loaded,
    /// or are on their way, each page on its way counting as `serverRowsPerAsk`, until the server has no more.
    private func loadServerPagesAsWanted(session: UserSession) {
        let end = min(sources.count, serverRowsEnd ?? .max)
        while loadedSourceCount + sourcesLoading.count < end,
              ordered.count + sourcesLoading.count * Self.serverRowsPerAsk < wantedRowCount + Self.rowsAhead {
            let source = sources[loadedSourceCount + sourcesLoading.count]
            sourcesLoading.append(startLoading(source, session: session) { nil })
        }
    }

    /// Whether nothing the sources not started yet give could show: they give only special sections
    /// (`RowSource.givesOnlySpecialSections`), and one is waiting already for other rows to come between
    /// it and the last, which they can't give. So Home doesn't ask for the collections past those its
    /// other rows leave room for.
    private var restCanShowNothing: Bool {
        candidates.contains(where: \.isCarriedOver)
            && sources[(loadedSourceCount + sourcesLoading.count)...].allSatisfy(\.givesOnlySpecialSections)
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

    /// What one server gives Home's head.
    private struct HeadParts: Sendable {
        let resume: [MediaItem]
        let nextUp: [MediaItem]
        let latestLibraries: [Library]
        /// What the banner's items are chosen from, with when each was added, for Recently Added.
        let newest: [(item: MediaItem, added: Date?)]
    }

    /// Home's head from the lead server, with the profile's other servers' (#29): every server's newest,
    /// in the order they were added, Continue Watching from every server, and each server's Latest rows
    /// after the lead's. A title on two servers shows once, as the copy the profile is furthest along in
    /// (`TitleMerge`). A server that can't answer adds nothing, and the head fails only if none can.
    private func loadHead(session: UserSession) async throws -> Head {
        let hero = preferences?.hero ?? .recentlyAdded
        guard !otherSessions.isEmpty else {
            let parts = try await headParts(on: session, hero: hero, isLead: true)
            return Head(
                bannerItems: Self.bannerItems(from: parts.newest.map(\.item), hero: hero),
                hero: hero,
                continueWatching: Self.continueWatching(resume: parts.resume, nextUp: parts.nextUp),
                latestLibraries: parts.latestLibraries
            )
        }
        let sessions = [session] + otherSessions
        let answers = await withTaskGroup(of: (Int, Result<HeadParts, any Error>).self) { group in
            for (index, server) in sessions.enumerated() {
                group.addTask {
                    do {
                        return (index, .success(try await self.headParts(on: server, hero: hero, isLead: index == 0)))
                    } catch {
                        return (index, .failure(error))
                    }
                }
            }
            var answers = [Result<HeadParts, any Error>?](repeating: nil, count: sessions.count)
            for await (index, answer) in group { answers[index] = answer }
            return answers.compactMap(\.self)
        }
        let parts = answers.compactMap { try? $0.get() }
        if parts.isEmpty, case .failure(let error)? = answers.first { throw error }
        // Newest first, a stable sort: the lead's first among equals.
        let newest = parts.flatMap(\.newest).sorted { ($0.added ?? .distantPast) > ($1.added ?? .distantPast) }.map(\.item)
        let resume = TitleMerge.merged(parts.flatMap(\.resume).sorted { ($0.userData.lastPlayed ?? .distantPast) > ($1.userData.lastPlayed ?? .distantPast) })
        // Not the next episode of a show partway through on another server.
        let resumedShows = Set(resume.compactMap { $0.episode?.seriesName?.lowercased() })
        let nextUp = Self.nextUpInTurn(parts.map(\.nextUp)).filter { !resumedShows.contains($0.episode?.seriesName?.lowercased() ?? "") }
        return Head(
            bannerItems: Self.bannerItems(from: TitleMerge.merged(newest), hero: hero),
            hero: hero,
            continueWatching: Self.continueWatching(resume: resume, nextUp: nextUp),
            latestLibraries: parts.flatMap(\.latestLibraries)
        )
    }

    /// What `session`'s server gives Home's head. A collection or playlist as Hero is the lead's, as
    /// Settings lists the lead server's, so the other servers give the banner nothing then.
    private func headParts(on session: UserSession, hero: ProfilePreferences.Hero, isLead: Bool) async throws -> HeadParts {
        async let resume = client.resumeItems(for: session)
        async let nextUp = client.nextUp(for: session)
        async let latestLibraries = latestLibraries(session: session)
        let newest: [(item: MediaItem, added: Date?)]
        switch hero {
        case .recentlyAdded:
            // From the libraries with a Latest row, so not those the user leaves out of their latest items.
            let libraries = try await latestLibraries.filter { Self.holdsMoviesOrShows($0.kind) }
            newest = try await client.datedRecentlyAdded(for: session, inEach: libraries.map(\.id), limit: Self.bannerCount)
        case .collection(let id, _), .playlist(let id, _):
            newest = isLead ? try await client.items(in: id, for: session, limit: Self.bannerCount).map { ($0, nil) } : []
        }
        return HeadParts(resume: try await resume, nextUp: try await nextUp, latestLibraries: try await latestLibraries, newest: newest)
    }

    /// The banner's items, from what `hero` chose them from.
    private static func bannerItems(from newest: [MediaItem], hero: ProfilePreferences.Hero) -> [MediaItem] {
        switch hero {
        case .recentlyAdded: recentlyAddedBanner(from: newest)
        case .collection, .playlist: newest
        }
    }

    /// Each server's next episodes in turn, the lead's first, each show once by its name: a show's ID is
    /// its server's own.
    static func nextUpInTurn(_ lists: [[MediaItem]]) -> [MediaItem] {
        var shows: Set<String> = []
        var taken: [MediaItem] = []
        for index in 0..<(lists.map(\.count).max() ?? 0) {
            for list in lists where index < list.count {
                let episode = list[index]
                guard let name = episode.episode?.seriesName?.lowercased() else {
                    taken.append(episode)
                    continue
                }
                if shows.insert(name).inserted { taken.append(episode) }
            }
        }
        return taken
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
        case .person(let rank):
            return await personRows(rank: rank, session: session)
        case .collection(let rank):
            return await collectionRows(rank: rank, session: session)
        case .serverPage(let page):
            return await serverRows(page: page, session: session)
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

    /// A library's row of its latest items, from its server. None if it has none, or they can't be loaded.
    /// One on another of the profile's servers than the lead's says which (mine), as two servers can each
    /// have their own Movies.
    private func latestRow(of library: Library, session: UserSession) async -> RelatedMediaGroup? {
        let other = otherSession(for: library)
        let items = (try? await client.recentlyAdded(for: other ?? session, in: library.id, limit: Self.latestCount)) ?? []
        guard !items.isEmpty else { return nil }
        guard let other else {
            return RelatedMediaGroup(id: "latest-\(library.id)", title: String(localized: "Latest \(library.name)"), items: items)
        }
        return RelatedMediaGroup(
            id: "latest-\(other.server.id)-\(library.id)",
            title: String(localized: "Latest \(library.name) on \(other.server.name)"),
            items: items
        )
    }

    /// The session of the other server `library` is on, if it's on one of the profile's other servers.
    private func otherSession(for library: Library) -> UserSession? {
        guard let serverID = library.serverID, !(session?.server.hasID(serverID) ?? false) else { return nil }
        return otherSessions.first { $0.server.hasID(serverID) }
    }

    /// Tailored for You's movies, the names of the genres the profile watches movies in most, most first,
    /// up to `genreRowCount`, which the genres' rows follow, and the directors and actors who count most
    /// with them, up to `personRowCount`, which the people's rows follow: from the one `Taste`, so the
    /// server is asked once for what they watched.
    private struct Tailored: Sendable {
        var items: [MediaItem] = []
        var genres: [String] = []
        var people: [Credit] = []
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
        return Tailored(
            items: taste.best(of: try await featuring + inGenres, limit: Self.tailoredCount),
            genres: genres,
            people: taste.leadingCredits(Self.personRowCount)
        )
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
        guard let movieRequests = await availableMovieRequests() else { return nil }
        guard let items = await withinTimeout({ try await find(movieRequests) }), !items.isEmpty else { return nil }
        return RelatedMediaGroup(id: id, title: title, items: items, style: .ranked)
    }

    /// One of Seerr's rows to request, as `find` asks for it: none while Seerr isn't available for the
    /// profile, or with fewer than `minimumRowCount`. What has come within `suggestionsTimeout` of asking,
    /// as with the Top 10s: a slow Seerr, or one that can't be reached, leaves it out this time, and it's
    /// asked for again next time (not complete, so not kept).
    private func requestRow(find: @escaping @MainActor @Sendable (MovieRequests) async throws -> RelatedMediaGroup?) async -> Found {
        guard let movieRequests = await availableMovieRequests() else { return ([], true) }
        guard let found = await withinTimeout({ try await find(movieRequests) }) else { return ([], false) }
        guard let row = found, row.items.count >= Self.minimumRowCount else { return ([], true) }
        return ([row], true)
    }

    /// Asks Seerr of the profile while it's available for them, else nil: once the profile's server has
    /// said whether it reaches Seerr for them through Portfolio's plugin, which the first rows that ask
    /// wait for, at most `suggestionsTimeout`, as the profile first loads Home
    /// (`MovieRequests.findSeerrThroughServer(waitingAtMost:)`). The banner and Continue Watching never
    /// wait for it.
    private func availableMovieRequests() async -> MovieRequests? {
        guard let movieRequests else { return nil }
        await movieRequests.findSeerrThroughServer(waitingAtMost: suggestionsTimeout)
        return movieRequests.isAvailable ? movieRequests : nil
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

    /// The genres the profile watches shows in most, most first, for this load (`showGenres(session:)`).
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

    /// The row of the movies the profile hasn't watched of the director or actor who counts `rank`th most
    /// with them (`Taste.leadingCredits(_:)`, through Tailored for You's), the best rated first, titled
    /// and made as the server's recommendation of someone's movies is ("Directed by Denis Villeneuve",
    /// "Starring Amy Adams"; `recommendationRow(_:adding:)`): the server's, then Seerr's, at least
    /// `minimumRowCount`. None past the people they watch, nor for someone the server recommends movies
    /// of this load, whose row it already is: it has the same identifier, so Home would show one of the
    /// two, and nothing is asked for it twice.
    private func personRows(rank: Int, session: UserSession) async -> Found {
        let people = await tailored(session: session).people
        guard rank < people.count else { return ([], true) }
        let person = people[rank]
        let reason: Recommendation.Reason = person.kind == .director ? .directedBy(name: person.name) : .starring(name: person.name)
        guard await !recommendsMovies(for: reason, session: session) else { return ([], true) }
        guard let items = try? await client.unwatchedMovies(crediting: person.personID, as: person.kind, for: session, limit: Self.recommendedMoviesAsked) else {
            return ([], false)
        }
        let recommendation = Recommendation(reason: reason, items: items)
        let (suggestions, isComplete) = await suggestions(for: [recommendation])
        return ([Self.recommendationRow(recommendation, adding: suggestions[recommendation.id] ?? [])].compactMap(\.self), isComplete)
    }

    /// Whether the server recommends movies for `reason` this load, among its first recommendations, all
    /// of them if they've been asked for, or the rows of them kept.
    private func recommendsMovies(for reason: Recommendation.Reason, session: UserSession) async -> Bool {
        let id = Recommendation(reason: reason, items: []).id
        if await recommendations(leading: true, session: session)?.contains(where: { $0.id == id }) == true { return true }
        if let all = recommendationsAsk, all.generation == generation, await all.task.value?.contains(where: { $0.id == id }) == true {
            return true
        }
        let row = Self.recommendationRowID(id)
        return keptRows.contains { source, kept in
            if case .recommendations = source { kept.rows.contains { $0.id == row } } else { false }
        }
    }

    /// The row of the profile's `rank`th collection (`RowSource.collection(rank:)`,
    /// `collectionBatch(_:session:)`), its items in the order they came out: none past their collections.
    private func collectionRows(rank: Int, session: UserSession) async -> Found {
        guard let batch = await collectionBatch(rank / Self.collectionBatchSize, session: session) else { return ([], false) }
        let index = rank % Self.collectionBatchSize
        guard index < batch.rows.count else { return ([], batch.isComplete) }
        return ([batch.rows[index]], batch.isComplete)
    }

    /// A batch of the profile's collections' rows, the most recently added first (`collectionBatch(_:session:)`).
    private struct CollectionBatch: Sendable {
        var rows: [RelatedMediaGroup] = []
        /// Whether every collection's items loaded.
        var isComplete = true
        /// Whether the batch had all `collectionBatchSize` it asked for, so there may be more after it.
        var isFull = false
        /// The collections whose rows Home goes on to, of this batch and those before it, in order.
        var collections: [MediaItem] = []
    }

    /// The `batch`th batch of the profile's collections' rows, for this load: the `collectionBatchSize`
    /// added most recently after those of the batches before it, each with its items in the order they
    /// came out, all asked together, those with fewer than `collectionMinimumCount` left out. A row is
    /// handed to the browsing view only once Home places it. None past a batch that wasn't full, without
    /// asking. Not complete if some collection's items couldn't be loaded; nil if the collections couldn't
    /// be.
    private func collectionBatch(_ batch: Int, session: UserSession) async -> CollectionBatch? {
        if let ask = collectionsAsks[batch], ask.generation == generation { return await ask.task.value }
        let task = Task { [weak self] in await self?.findCollectionBatch(batch, session: session) }
        collectionsAsks[batch] = Shared(generation: generation, task: task)
        return await task.value
    }

    private func findCollectionBatch(_ batch: Int, session: UserSession) async -> CollectionBatch? {
        var before: [MediaItem] = []
        if batch > 0 {
            // The batch before as last asked for: its rows may be kept from an earlier load.
            let previous = if let ask = collectionsAsks[batch - 1] { await ask.task.value } else {
                await collectionBatch(batch - 1, session: session)
            }
            guard let previous else { return nil }
            guard previous.isFull else { return CollectionBatch(collections: previous.collections) }
            before = previous.collections
        }
        let size = Self.collectionBatchSize
        guard let collections = try? await client.collections(for: session, from: batch * size, limit: size) else { return nil }
        let itemCount = Self.collectionItemCount
        let items = await withTaskGroup(of: (Int, [MediaItem]?).self) { [client] group in
            for (index, collection) in collections.enumerated() {
                group.addTask {
                    (index, try? await client.itemsInReleaseOrder(ofCollection: collection.id, for: session, limit: itemCount))
                }
            }
            var found = [[MediaItem]?](repeating: nil, count: collections.count)
            for await (index, items) in group { found[index] = items }
            return found
        }
        let rows = zip(collections, items).compactMap { collection, items in items.flatMap { Self.collectionRow(collection, items: $0) } }
        let shown = before + rows.compactMap(\.collection)
        if shown.map(\.id) != self.collections.map(\.id) { self.collections = shown }
        return CollectionBatch(rows: rows, isComplete: !items.contains { $0 == nil }, isFull: collections.count == size, collections: shown)
    }

    // MARK: The server's rows

    /// Whether the profile's server ranks and places Home's rows for them, so they're Home's rows after
    /// Continue Watching (`serverSources`): Portfolio's plugin says it does (`/Portfolio/Info`, asked at most
    /// every `serverRowsCheckLifetime`, what it last said standing while it can't be reached), and the
    /// profile doesn't use a Seerr they signed in to here (`MovieRequests.usesSeerrOfTheirOwn`), which may
    /// be another than the server's: they keep Home's own rows, so its titles stay in them (mine). With a
    /// Seerr of their own, it first waits for the server to say whether it reaches Seerr for them, as
    /// that wins, at most `suggestionsTimeout`.
    private func ranksRowsOnServer(session: UserSession) async -> Bool {
        // A profile with accounts on several servers keeps Home's own rows, so each server's Latest rows
        // are among them (mine).
        guard otherSessions.isEmpty else { return false }
        if let movieRequests, movieRequests.hasSeerrOfTheirOwn {
            await movieRequests.findSeerrThroughServer(waitingAtMost: suggestionsTimeout)
        }
        guard movieRequests?.usesSeerrOfTheirOwn != true else { return false }
        return await serverRanksRows(session: session)
    }

    private func serverRanksRows(session: UserSession) async -> Bool {
        let now = ContinuousClock.now
        if let offer = serverRowsOffer, now - offer.asked < Self.serverRowsCheckLifetime { return await offer.finding.value }
        let previous = serverRowsOffer?.finding
        let finding = Task { [client, weak self] in
            do {
                return try await client.portfolioFeatures(session: session).contains(JellyfinServerClient.homeRowsFeature)
            } catch {
                // Asked again next time.
                if self?.serverRowsOffer?.asked == now { self?.serverRowsOffer = nil }
                return await previous?.value ?? false
            }
        }
        serverRowsOffer = (now, finding)
        return await finding.value
    }

    /// The `page`th of the server's rows for the profile, as `serverRowsPerAsk` of them
    /// (`JellyfinServerClient.homeRows(for:from:limit:usesSeerr:hidesAdultContent:)`), with Seerr's rows and
    /// titles while it's available to them, and adult content among them hidden as they choose. Once the
    /// server says it has no more, Home asks for no more pages this load. Whether Seerr is available is
    /// known before the first page is asked for (`availableMovieRequests()`), as the profile first loads
    /// Home at most `suggestionsTimeout` later; the banner and Continue Watching never wait for it. None if
    /// the server can't be reached.
    private func serverRows(page: Int, session: UserSession) async -> Found {
        let generation = generation
        let usesSeerr = await availableMovieRequests() != nil
        guard let answer = try? await client.homeRows(
            for: session,
            from: page * Self.serverRowsPerAsk,
            limit: Self.serverRowsPerAsk,
            usesSeerr: usesSeerr,
            hidesAdultContent: preferences?.hidesAdultContent ?? true
        ) else { return ([], false) }
        if !answer.hasMore, generation == self.generation { serverRowsEnd = min(serverRowsEnd ?? .max, page + 1) }
        return (answer.rows.compactMap { group(from: $0, withSeerr: usesSeerr) }, true)
    }

    /// One of the server's rows as Home shows it: titled as Home titles its own row of the same kind, with
    /// Seerr's titles read as Seerr's lists asked here are (`MovieRequests.listedTitles(_:)`), and only
    /// `withSeerr`. None if it has no titles left.
    private func group(from row: ServerHomeRow, withSeerr: Bool) -> RelatedMediaGroup? {
        let requestable = row.titles.compactMap { title -> (json: Data, isShow: Bool)? in
            if case .requestable(let json, let isShow) = title { (json, isShow) } else { nil }
        }
        let listed = withSeerr ? movieRequests?.listedTitles(requestable) ?? [] : []
        var next = 0
        // Each of Seerr's in its place among the server's.
        let items: [MediaItem] = row.titles.compactMap { title in
            switch title {
            case .item(let item):
                return item
            case .requestable:
                defer { next += 1 }
                return next < listed.count ? listed[next] : nil
            }
        }
        guard !items.isEmpty, let title = Self.title(of: row) else { return nil }
        let style: RelatedMediaGroup.Style = switch row.kind {
        case .topMovies, .topShows: .ranked
        case .collection: row.collection.map(RelatedMediaGroup.Style.collection) ?? .posters
        default: .posters
        }
        return RelatedMediaGroup(id: row.id, title: title, items: items, style: style)
    }

    /// The title of one of the server's rows, as Home titles its own of the same kind; none for a kind
    /// that needs a name it didn't send.
    static func title(of row: ServerHomeRow) -> String? {
        switch row.kind {
        case .tailoredForYou: String(localized: "We Think You'll Love These")
        case .topMovies: String(localized: "Top 10 Movies Today")
        case .topShows: String(localized: "Top 10 Shows Today")
        case .recommendation, .person:
            row.name.flatMap { name in
                row.reason.map { reason in
                    switch reason {
                    case .watched: title(for: .watched(movieID: nil, name: name))
                    case .liked: title(for: .liked(movieID: nil, name: name))
                    case .directedBy: title(for: .directedBy(name: name))
                    case .starring: title(for: .starring(name: name))
                    }
                }
            }
        case .latest: row.name.map { String(localized: "Latest \($0)") }
        case .favorites: String(localized: "Your Favorites")
        case .genreMovies: row.name.map { String(localized: "\($0) Movies") }
        case .genreShows: row.name.map { String(localized: "\($0) Shows") }
        case .popularMoviesToRequest: String(localized: "Popular Movies to Request")
        case .popularShowsToRequest: String(localized: "Popular Shows to Request")
        case .popularGenreMoviesToRequest: row.name.map { String(localized: "Popular \($0) Movies to Request") }
        case .collection: row.collection?.name ?? row.name
        }
    }

    /// A row for each of the server's recommendations of movies in `chunk` (`recommendationRange(ofChunk:)`,
    /// of all of them in the order the server took them), in the order of kind it lists them in, titled
    /// for why, each going on with Seerr's suggestions for the same reason: movies like the one the
    /// profile watched or likes, or by the person who directed or stars in the server's. Seerr is asked
    /// only for the chunk's own, as its rows load, not as Home starts: the banner and Continue Watching
    /// never wait on it, and the rows after these wait at most `suggestionsTimeout`. None if they can't be
    /// loaded.
    private func recommendationRows(chunk: Int, session: UserSession) async -> Found {
        guard let all = await recommendations(leading: chunk == 0, session: session) else { return ([], false) }
        let range = Self.recommendationRange(ofChunk: chunk).clamped(to: 0..<all.count)
        // Stable, so a kind's rows stay in the server's order.
        let recommendations = all[range].enumerated()
            .sorted { (Self.turnKind(of: $0.element.reason), $0.offset) < (Self.turnKind(of: $1.element.reason), $1.offset) }
            .map(\.element)
        let (suggestions, isComplete) = await suggestions(for: recommendations)
        return (recommendations.compactMap { Self.recommendationRow($0, adding: suggestions[$0.id] ?? []) }, isComplete)
    }

    /// The server's recommendations of movies for this load, in the order it took them (`inTurn(_:)`): the
    /// first `leadingRecommendationCount`, for the first chunk, which loads each time Home does, else all
    /// of them, up to `recommendationCount`, for the chunks after it, which are kept
    /// (`RowSource.isKept`), so the server, which finds each one's movies, is seldom asked for so many.
    /// Each is one request, which the chunks it's for share; taken in turn, the first of all of them are
    /// the leading ones.
    private func recommendations(leading: Bool, session: UserSession) async -> [Recommendation]? {
        let count = leading ? Self.leadingRecommendationCount : Self.recommendationCount
        return await shared(leading ? \.leadingRecommendationsAsk : \.recommendationsAsk) { [client, movieRequests] in
            // Seerr's suggestions are matched against what's on the server, asked meanwhile.
            movieRequests?.prepareSuggestions()
            return try? await Self.inTurn(client.movieRecommendations(
                for: session,
                categoryLimit: count,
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
        guard !recommendations.isEmpty, let movieRequests = await availableMovieRequests() else { return ([:], true) }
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
        return RelatedMediaGroup(id: recommendationRowID(recommendation.id), title: title(for: recommendation.reason), items: Array(items))
    }

    /// The identifier of the row of a recommendation's movies.
    static func recommendationRowID(_ id: Recommendation.ID) -> RelatedMediaGroup.ID {
        "recommendation-\(id)"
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
    /// How long Home goes by what the server last said of whether it ranks Home's rows, before asking
    /// again (mine).
    static let serverRowsCheckLifetime = Duration.seconds(10 * 60)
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
    nonisolated static let minimumRowCount = 6
    /// How many of the server's recommendations are asked for, at most (mine; more of them is the owner's
    /// call), and how many movies each row of them has, Seerr's included. The first
    /// `leadingRecommendationCount` come right after the Top 10s, and the rest `recommendationChunkSize`
    /// at a time among the rows further down.
    static let recommendationCount = 40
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
