import Observation
import PortfolioShared
import PortfolioSharedJellyfinClient
import SwiftUI

/// The open profile's Home: a banner of what was added most recently, or of the collection or playlist
/// the profile chose in Settings (its Hero), then Continue Watching (what they're partway through, and
/// the next episode of each show they're watching), then movies picked for them from what they've
/// watched (Tailored for You), then, with Seerr, the movies and the shows trending today (the Top 10s,
/// those beyond the server to request), then the server's recommendations, such as "Because You
/// Watched…", with movies beyond the server that Seerr suggests, which can be requested, then the latest
/// of each library. It loads again each time it's shown, and as the app comes back from the background,
/// so it keeps up with the server and with Settings.
///
/// It shows its head, the banner and Continue Watching, once they've loaded, then the rows below as each
/// of their sources loads (`RowSource`): Tailored for You, the Top 10 Movies, the Top 10 Shows, the
/// server's recommendations, then each library's latest. Rows are only ever added after the ones
/// showing, in that order, so nothing above focus moves, and only enough to keep `rowsAhead` loaded past
/// the row focus is in (`focusEntered(row:)`), so each is there before focus reaches it.
@MainActor
@Observable
public final class HomeViewModel {
    /// The items the banner goes through: the first few added most recently, or the first few of the
    /// collection or playlist chosen.
    // FIXME: Choose these with the recommendations (#30), rather than just the newest.
    public private(set) var bannerItems: [MediaItem] = []
    /// The rows under the banner: Continue Watching, then Tailored for You, the Top 10s and the server's
    /// recommendations, then the latest of each library, as many as have loaded. Empty until they've
    /// loaded, or if there's nothing to show.
    public private(set) var groups: [RelatedMediaGroup] = []
    /// The rows' identity, which changes only when rows showing are replaced, not as rows are added
    /// after them: the browsing view is built again only then.
    public private(set) var rowsIdentity = 0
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
    /// Whether the load under way loads Home again, rather than only rows ahead of focus.
    @ObservationIgnored private var loadUnderWayLoadsAgain = false
    /// What Home has loaded, its banner and rows: what it shows, unless it's held (`holdsRows`).
    @ObservationIgnored private var loaded: (bannerItems: [MediaItem], groups: [RelatedMediaGroup]) = ([], [])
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
    /// and when. Picking asks far more of the server than the rest of Home, so it's picked again only
    /// once they've watched something else, or after `tailoringRefreshAfter`, for what's been added since.
    @ObservationIgnored private var tailoring: (history: [MediaItem], items: [MediaItem], pickedAt: ContinuousClock.Instant)?
    @ObservationIgnored private let tailoringRefreshAfter: Duration

    /// - Parameters:
    ///   - movieRequests: Seerr, for the open profile, whose suggestions the rows of the server's
    ///     recommendations add. Without it, they're the server's alone.
    ///   - suggestionsTimeout: how long Home waits for Seerr's suggestions once it has asked.
    init(
        client: JellyfinServerClient,
        session: UserSession?,
        userDataUpdates: UserDataUpdates? = nil,
        preferences: ProfilePreferences? = nil,
        movieRequests: MovieRequests? = nil,
        tailoringRefreshAfter: Duration = .seconds(60 * 60),
        suggestionsTimeout: Duration = HomeViewModel.suggestionsTimeout
    ) {
        self.client = client
        self.session = session
        self.userDataUpdates = userDataUpdates
        self.preferences = preferences
        self.movieRequests = movieRequests
        self.tailoringRefreshAfter = tailoringRefreshAfter
        self.suggestionsTimeout = suggestionsTimeout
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
        wantedRowCount = max(wantedRowCount, index + Self.rowsAhead + 1)
        loadSourcesAsWanted()
        guard loading != nil || !sourcesLoading.isEmpty else { return }
        await startLoading(again: false).value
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
                loaded.groups += rows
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
        let count = loadedSourceCount
        let head = Task { try await loadHead(session: session) }
        let continueWatching: @Sendable () async -> RelatedMediaGroup? = { try? await head.value.continueWatching }
        // Tailored for You, the Top 10s and the server's recommendations come first whatever the
        // libraries, so they start alongside the head; each library's latest once the head says which
        // have them.
        var loads = Self.leadingSources.prefix(count).map { startLoading($0, session: session, leavingOut: continueWatching) }
        do {
            let head = try await head.value
            let sources = Self.sources(latestOf: head.latestLibraries)
            let loadedAgain = min(count, sources.count)
            loads += sources[loads.count..<loadedAgain].map { startLoading($0, session: session, leavingOut: continueWatching) }
            var groups = [head.continueWatching].compactMap(\.self)
            for load in loads { groups += await load.value }
            self.sources = sources
            loadedSourceCount = loadedAgain
            self.continueWatching = head.continueWatching
            loaded = (head.bannerItems, groups)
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
    /// free. Rows added after the ones showing join them; anything else replaces them, which builds the
    /// browsing view again.
    private func showLoaded() {
        guard !holdsRows || (bannerItems.isEmpty && groups.isEmpty) else { return }
        // Unchanged rows stay as they are, so the browsing view keeps its place.
        if loaded.bannerItems != bannerItems { bannerItems = loaded.bannerItems }
        if loaded.groups != groups {
            if !loaded.groups.starts(with: groups) { rowsIdentity += 1 }
            groups = loaded.groups
        }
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
        let continueWatching: RelatedMediaGroup?
        let latestLibraries: [Library]
    }

    private func loadHead(session: UserSession) async throws -> Head {
        async let banner = bannerItems(for: preferences?.hero ?? .recentlyAdded, session: session)
        async let resume = client.resumeItems(for: session)
        async let nextUp = client.nextUp(for: session)
        async let libraries = client.libraries(for: session)
        // Without the user's settings, every library has a Latest row.
        async let leftOut = (try? await client.librariesLeftOutOfLatest(for: session)) ?? []
        let continueWatching = Self.continueWatching(resume: try await resume, nextUp: try await nextUp)
        let latestLibraries = Self.librariesWithLatestRows(try await libraries, leavingOut: await leftOut)
        return Head(bannerItems: try await banner, continueWatching: continueWatching, latestLibraries: latestLibraries)
    }

    /// Where some of Home's rows come from, after Continue Watching.
    private enum RowSource: Hashable, Sendable {
        /// Tailored for You: a row, or none.
        case tailoredForYou
        /// The movies trending today, from Seerr: a row, or none.
        case topMovies
        /// The shows trending today, from Seerr: a row, or none.
        case topShows
        /// The server's recommendations: a row for each, from one request.
        case recommendations
        /// A library's latest: a row, or none.
        case latest(Library)
    }

    /// The sources that come first, whatever the libraries.
    private static let leadingSources: [RowSource] = [.tailoredForYou, .topMovies, .topShows, .recommendations]

    /// Where the rows after Continue Watching come from, in order: Tailored for You, the Top 10 Movies,
    /// the Top 10 Shows, the server's recommendations, then the latest of each of `libraries`.
    private static func sources(latestOf libraries: [Library]) -> [RowSource] {
        leadingSources + libraries.map(RowSource.latest)
    }

    /// The rows `source` gives, in order: none if it has nothing to show or can't be loaded.
    private func rows(
        from source: RowSource,
        session: UserSession,
        leavingOut continueWatching: @Sendable () async -> RelatedMediaGroup?
    ) async -> [RelatedMediaGroup] {
        switch source {
        case .tailoredForYou:
            let items = await tailoredItems(session: session)
            return [Self.tailoredForYou(items, leavingOut: await continueWatching())].compactMap(\.self)
        case .topMovies:
            let row = await topRow(Self.topMoviesID, titled: String(localized: "Top 10 Movies Today")) { movieRequests in
                try await movieRequests.topMovies(limit: Self.topMovieCount)
            }
            return [row].compactMap(\.self)
        case .topShows:
            let row = await topRow(Self.topShowsID, titled: String(localized: "Top 10 Shows Today")) { movieRequests in
                try await movieRequests.topShows(limit: Self.topShowCount)
            }
            return [row].compactMap(\.self)
        case .recommendations:
            return await recommendationRows(session: session)
        case .latest(let library):
            return [await latestRow(of: library, session: session)].compactMap(\.self)
        }
    }

    /// The items the banner goes through for the profile's Hero.
    private func bannerItems(for hero: ProfilePreferences.Hero, session: UserSession) async throws -> [MediaItem] {
        switch hero {
        case .recentlyAdded: try await client.recentlyAdded(for: session, limit: Self.bannerCount)
        case .collection(let id, _), .playlist(let id, _): try await client.items(in: id, for: session, limit: Self.bannerCount)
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

    /// The movies that suit the profile best (`Taste`), from the movies they've watched most recently:
    /// as picked last while they haven't watched anything since and it hasn't been
    /// `tailoringRefreshAfter`, else picked again, from the movies they haven't watched that the people
    /// they watch most are in or made, or that are in the genres they watch most. None without anything
    /// watched, and as picked last if they can't be picked again.
    private func tailoredItems(session: UserSession) async -> [MediaItem] {
        guard let history = try? await client.watchedMovies(for: session, limit: Self.tasteHistoryCount) else {
            return tailoring?.items ?? []
        }
        if let tailoring, tailoring.history == history, ContinuousClock.now - tailoring.pickedAt < tailoringRefreshAfter {
            return tailoring.items
        }
        do {
            let items = history.isEmpty ? [] : try await pickTailoredItems(session: session)
            tailoring = (history, items, .now)
            return items
        } catch {
            return tailoring?.items ?? []
        }
    }

    private func pickTailoredItems(session: UserSession) async throws -> [MediaItem] {
        let taste = Taste(watched: try await client.watchedMoviesWithDetails(for: session, limit: Self.tasteHistoryCount))
        guard !taste.isEmpty else { return [] }
        let people = taste.leadingPeople(Self.leadingPeopleAsked)
        let genres = taste.leadingGenres(Self.leadingGenresAsked)
        async let featuring = client.unwatchedMovies(for: session, featuring: people, limit: Self.candidatesAsked)
        async let inGenres = client.unwatchedMovies(for: session, inGenres: genres, limit: Self.candidatesAsked)
        return taste.best(of: try await featuring + inGenres, limit: Self.tailoredCount)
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
    /// for the profile, or if it can't say.
    private func topRow(
        _ id: RelatedMediaGroup.ID,
        titled title: String,
        find: @escaping @MainActor @Sendable (MovieRequests) async throws -> [MediaItem]
    ) async -> RelatedMediaGroup? {
        guard let movieRequests, movieRequests.isAvailable else { return nil }
        let (found, finding) = AsyncStream.makeStream(of: [MediaItem].self)
        let asking = Task {
            if let top = try? await find(movieRequests) { finding.yield(top) }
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
        var items: [MediaItem] = []
        for await top in found {
            items = top
        }
        guard !items.isEmpty else { return nil }
        return RelatedMediaGroup(id: id, title: title, items: items)
    }

    /// A row for each of the server's recommendations of movies, in its order, titled for why, each going
    /// on with Seerr's suggestions for the same reason: movies like the one the profile watched or likes,
    /// or by the person who directed or stars in the server's. None if they can't be loaded. Seerr is
    /// asked as these rows load, not as Home starts: the banner and Continue Watching never wait on it,
    /// and the rows after these wait at most `suggestionsTimeout`.
    private func recommendationRows(session: UserSession) async -> [RelatedMediaGroup] {
        // Seerr's suggestions are matched against what's on the server, asked meanwhile.
        movieRequests?.prepareSuggestions()
        let recommendations = (try? await client.movieRecommendations(
            for: session,
            categoryLimit: Self.recommendationCount,
            itemLimit: Self.recommendedMoviesAsked
        )) ?? []
        let suggestions = await suggestions(for: recommendations)
        return recommendations.compactMap { Self.recommendationRow($0, adding: suggestions[$0.id] ?? []) }
    }

    /// Seerr's suggestions for each of `recommendations`, by recommendation: those that came within
    /// `suggestionsTimeout` of asking, so a slow Seerr, or one that can't be reached, never holds Home
    /// up. Each is asked at once, alongside the rest of Home's rows, and one that comes too late is cut
    /// short. While Seerr isn't available for the profile, nothing is asked of it.
    private func suggestions(for recommendations: [Recommendation]) async -> [Recommendation.ID: [MediaItem]] {
        guard let movieRequests, movieRequests.isAvailable, !recommendations.isEmpty else { return [:] }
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
        return suggestions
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
    /// How many of the newest items the banner goes through.
    static let bannerCount = 8
    /// How many rows Home keeps loaded past the row focus is in, so the rows below are there before
    /// focus reaches them.
    static let rowsAhead = 3
    /// How many items each Latest row has.
    static let latestCount = 16
    static let tailoredForYouID = "tailored-for-you"
    static let topMoviesID = "top-movies"
    static let topShowsID = "top-shows"
    /// How many movies the Top 10 Movies has, and how many shows the Top 10 Shows has.
    static let topMovieCount = 10
    static let topShowCount = 10
    /// The fewest movies a row of them shows, Tailored for You and each of the server's recommendations,
    /// once those the profile has watched or started are left out: fewer looks unfinished, so the row
    /// goes (the owner's call).
    static let minimumRowCount = 6
    /// How many of the server's recommendations have a row, and how many movies each has, Seerr's
    /// included. Every row costs Home work on each frame it scrolls, its first posters drawn from the
    /// start, so there are few. Jellyfin takes two like movies played recently first, then two like
    /// movies the profile likes, so with likes, four rows leave out its rows of a director's and an
    /// actor's movies.
    static let recommendationCount = 4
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
