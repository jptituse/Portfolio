import Foundation
import PortfolioShared
import PortfolioSharedJellyfinClient
import PortfolioSharedSeerrClient

/// Discover's lists of movies beyond the server (`DiscoverSource`), each leaving out what's on it, matched
/// by TMDb ID against the movies the profile can see there as Home's rows' suggestions are, along with
/// what Seerr has on its own server, has blocklisted, or marks adult, adult content while the profile
/// hides it (`withoutAdultContent(_:)`), and what isn't out to watch at home (`released(_:limit:now:)`).
/// `updates` takes on where asking for each movie listed has got to, as Home's suggestions do. Home's Top
/// 10s, of the movies and the shows trending today, and its rows of popular movies and shows to request,
/// are here too.
extension MovieRequests {
    /// Seerr's movie genres, by name.
    ///
    /// - Throws: a `SeerrError`, or `CancellationError` if the task is cancelled.
    func movieGenres() async throws -> [Genre] {
        try await signedIn { [accounts] session in try await accounts.client.movieGenres(session: session) }
    }

    /// TMDb's genres' names, by their IDs, as Seerr names them: its movie genres for `.movie`, else its TV
    /// genres, which name the genres of Home's titles from Seerr, as the server's titles have theirs. As
    /// Search keeps them (`searchGenres`, `searchShowGenres`), else asked now, once
    /// for whoever asks meanwhile; none if Seerr can't say, which is asked again next time.
    ///
    /// Waiting stops at a cancel, as when Home cuts a slow Seerr short, and once nobody waits, the ask is
    /// let go of: kept going, an ask from while Seerr was slow held up the lists asked once it was quick
    /// again, which then took longer than Home waits.
    func genreNames(of kind: MediaItem.Kind) async -> [Int: String] {
        let isMovies = kind == .movie
        if let known = isMovies ? searchGenres : searchShowGenres { return Self.names(of: known) }
        let key: MediaItem.Kind = isMovies ? .movie : .series
        let ask = genreAsks[key]?.task ?? Task { [accounts] in
            try await signedIn { session in
                isMovies ? try await accounts.client.movieGenres(session: session) : try await accounts.client.showGenres(session: session)
            }
        }
        genreAsks[key] = (ask, (genreAsks[key]?.waiting ?? 0) + 1)
        let found = try? await ask.valueUnlessCancelled
        if let asked = genreAsks[key], asked.task == ask {
            if found != nil || asked.waiting <= 1 {
                if found == nil { ask.cancel() }
                genreAsks[key] = nil
            } else {
                genreAsks[key] = (ask, asked.waiting - 1)
            }
        }
        guard let found else { return [:] }
        if isMovies { searchGenres = found } else { searchShowGenres = found }
        return Self.names(of: found)
    }

    /// `genres`' names by their TMDb IDs.
    static func names(of genres: [Genre]) -> [Int: String] {
        Dictionary(genres.compactMap { genre in Int(genre.id).map { ($0, genre.name) } }, uniquingKeysWith: { first, _ in first })
    }

    /// Movies Seerr suggests for someone who watched the movies the profile watched most recently, the
    /// last `recommendationSourceCount` of them, as Home's rows ask for one (`suggestions(likeMovie:)`):
    /// the first suggestion for each, the most recently watched first, then the second for each, and so on,
    /// each once, those out to watch at home, leaving out adult content while the profile hides it. None if
    /// they haven't watched a movie the server has a TMDb ID for.
    ///
    /// - Throws: a `JellyfinError` if the server can't say what they watched or what it has, else a
    ///   `SeerrError` if Seerr couldn't suggest anything for any of them; `CancellationError` if the task is
    ///   cancelled.
    func recommendedMovies() async throws -> [MediaItem] {
        guard let session = sessionManager.state.session else { throw JellyfinError.unauthorized }
        async let watched = client.watchedMovies(for: session, limit: Self.recommendationSourceCount)
        let onServer = try await serverMovieIDs()
        let tmdbIDs = try await watched.compactMap { onServer[$0.id] }
        guard !tmdbIDs.isEmpty else { return [] }
        let suggested = await withTaskGroup(of: (rank: Int, found: Result<[MediaItem], any Error>).self) { group in
            for (rank, tmdbID) in tmdbIDs.enumerated() {
                group.addTask { [self] in
                    do {
                        return (rank, .success(try await signedIn { [accounts] session in
                            try await accounts.client.suggestedMovies(like: tmdbID, session: session)
                        }))
                    } catch {
                        return (rank, .failure(error))
                    }
                }
            }
            var found: [(rank: Int, found: Result<[MediaItem], any Error>)] = []
            for await suggestions in group {
                found.append(suggestions)
            }
            return found.sorted { $0.rank < $1.rank }.map(\.found)
        }
        let lists = suggested.compactMap { try? $0.get() }
        if lists.isEmpty, case .failure(let error) = suggested.first { throw error }
        let owned = Set(onServer.values).union(await otherServersTMDbIDs(of: .movie))
        let offered = lists.map { Self.leavingOut(owned, from: $0, limit: .max).filter { !hidesWithoutAsking($0) } }
        var listed: Set<Int> = []
        var movies: [MediaItem] = []
        for rank in 0..<(offered.map(\.count).max() ?? 0) {
            for list in offered where rank < list.count {
                if let tmdbID = list[rank].tmdbID, listed.insert(tmdbID).inserted { movies.append(list[rank]) }
            }
        }
        return recorded(await released(movies))
    }

    /// Part of the movies trending today, as `movies(from:limit:listing:)` finds them.
    func trendingMovies(from startIndex: Int, limit: Int) async throws -> MediaItemPage {
        try await movies(from: startIndex, limit: limit) { client, page, session in
            try await client.trendingMovies(page: page, session: session)
        }
    }

    /// The first `limit` movies trending today, as Seerr ranks them (TMDb's day), for Home's Top 10
    /// Movies: each one the profile can see on the server as the server's item, which plays and shows
    /// where they got to, found by TMDb ID among the movies there as suggestions are, and asked for
    /// together, in one request; else, while Seerr would offer it and it's out to watch at home
    /// (`released(_:limit:now:)`), as its suggestion, to request. Anything else, such as one only in
    /// theaters, one Seerr has blocklisted, marks adult, or has on its own media server where the profile
    /// can't see it, or adult content while the profile hides it (`withoutAdultContent(_:)`), is passed
    /// over for the next. It asks for pages of the list one after another, up to `pagesAhead` past the
    /// first, until it has `limit`, and about the movies out lately on each together, as `top(_:limit:)`
    /// does.
    ///
    /// - Throws: a `SeerrError`, a `JellyfinError` if the server can't say what it has, or
    ///   `CancellationError` if the task is cancelled.
    public func topMovies(limit: Int) async throws -> [MediaItem] {
        try await top(.movies, limit: limit)
    }

    /// The first `limit` shows trending today, as Seerr ranks them (TMDb's day), for Home's Top 10 Shows,
    /// as `topMovies(limit:)` has the movies: each one the profile can see on the server as the server's
    /// show, found by TMDb ID among the shows there (which TMDb numbers apart from movies), and asked for
    /// together; else, while Seerr would offer it (it hasn't all of it on its own media server, and
    /// hasn't blocklisted it), it has started airing (`aired(_:now:)`) and it isn't adult content the
    /// profile hides (`withoutAdultContent(_:)`), as its suggestion, to request. Anything else is passed
    /// over for the next, up to `pagesAhead` pages past the first.
    ///
    /// - Throws: a `SeerrError`, a `JellyfinError` if the server can't say what it has, or
    ///   `CancellationError` if the task is cancelled.
    public func topShows(limit: Int) async throws -> [MediaItem] {
        try await top(.shows, limit: limit)
    }

    /// The first `limit` titles of `list`, as Seerr ranks them: those the profile can see on the server
    /// as the server's, asked for together in one request, and those beyond it that Seerr would offer
    /// and that are kept for `list` (`kept(_:for:)`), as Seerr's, in rank order. Anything else is passed
    /// over for the next, reading on a page at a time, up to `pagesAhead` past the first, until it has
    /// `limit`.
    ///
    /// Home waits for it only `suggestionsTimeout`, and each lookup is a round trip to Seerr, and from
    /// there to TMDb, so it looks up as much as it can at once. It asks `kept(_:for:)` about the titles
    /// of a page in rank order up to where those that need nothing asked (`isKeptWithoutAsking(_:for:)`)
    /// would make up `limit`, all together, so a page takes one round of lookups; if a page can't make
    /// up `limit` without them, it asks for the next page meanwhile. Asked in rounds of as many as could
    /// still make up `limit`, as many trending movies are only in theaters, a slow Seerr took longer
    /// than Home waits, and the Top 10 Movies went missing.
    private func top(_ list: TopList, limit: Int) async throws -> [MediaItem] {
        guard isAvailable, let session = sessionManager.state.session else { throw SeerrError.notConnected }
        // TMDb numbers movies and shows apart, so each is matched among its own kind on the server.
        async let serverIDs = list == .shows ? serverShowIDs() : serverMovieIDs()
        let listing = list.listing(genreNames: await genreNames(of: list == .shows ? .series : .movie))
        var page = 1
        var listed = try await listPage(page, listing)
        // A title can be in more than one of the profile's libraries: the first it's listed by.
        let onServer = Dictionary(try await serverIDs.map { ($1, $0) }, uniquingKeysWith: min)
        var picks: [TopPick] = []
        var listedIDs: Set<Int> = []
        var nextPage: Task<TopList.Page, any Error>?
        defer { nextPage?.cancel() }
        while true {
            let hasNextPage = page < listed.pageCount && page <= Self.pagesAhead
            var unpicked = listed.titles[...]
            while picks.count < limit, !unpicked.isEmpty {
                // In rank order, up to where those kept without asking anything would make up `limit`.
                var round: [TopPick] = []
                var settled = picks.count
                while settled < limit, case let (title, isOffered)? = unpicked.popFirst() {
                    guard let tmdbID = title.tmdbID, listedIDs.insert(tmdbID).inserted else { continue }
                    if let serverID = onServer[tmdbID] {
                        round.append(.onServer(serverID))
                        settled += 1
                    } else if isOffered {
                        round.append(.beyondServer(title))
                        if isKeptWithoutAsking(title, for: list) { settled += 1 }
                    }
                }
                if settled < limit, unpicked.isEmpty, hasNextPage, nextPage == nil {
                    // This page makes up `limit` only if enough of its lookups are kept.
                    nextPage = Task { [page, listing] in try await self.listPage(page + 1, listing) }
                }
                let keptIDs = Set(await kept(round.compactMap(\.suggestion), for: list).map(\.id))
                picks += round.filter { pick in pick.suggestion.map { keptIDs.contains($0.id) } ?? true }
            }
            guard picks.count < limit, hasNextPage else { break }
            page += 1
            if let asked = nextPage {
                nextPage = nil
                listed = try await asked.value
            } else {
                listed = try await listPage(page, listing)
            }
        }
        // A round's lookups can keep more than `limit` needs.
        picks = Array(picks.prefix(limit))
        let serverItems = try await client.items(picks.compactMap(\.serverID), session: session)
        let found = Dictionary(serverItems.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        updates.record(picks.compactMap(\.suggestion))
        return picks.compactMap { pick in
            switch pick {
            case .onServer(let id): found[id]
            case .beyondServer(let title): title
            }
        }
    }

    /// Of `suggestions`, Seerr's titles of `list` beyond the server that it would offer, those to offer
    /// the profile: movies out to watch at home, shows that have started airing, leaving out adult content
    /// while the profile hides it, what's known of it before anything is asked about the rest
    /// (`hidesWithoutAsking(_:)`). It asks about every movie out lately, and TMDb about each one's
    /// keywords, together.
    private func kept(_ suggestions: [MediaItem], for list: TopList) async -> [MediaItem] {
        let shown = suggestions.filter { !hidesWithoutAsking($0) }
        return switch list {
        case .movies: await released(shown)
        case .shows: await withoutAdultContentAsking(about: aired(shown))
        }
    }

    /// Whether `kept(_:for:)` keeps `title`, one of Seerr's titles of `list` beyond the server that it
    /// would offer, without asking anything about it but TMDb's keywords for it, which leave out few: one
    /// that isn't adult content the profile hides as far as is known (`hides(_:)`, so not one whose
    /// keywords TMDb couldn't say, though they're asked again), and a movie out long enough ago to be out
    /// at home (`releaseCheck(premiering:now:)`), or a show that has started airing.
    private func isKeptWithoutAsking(_ title: MediaItem, for list: TopList, now: Date = .now) -> Bool {
        guard !hides(title) else { return false }
        return switch list {
        case .movies: Self.releaseCheck(premiering: title.premiereDate, now: now) == .out
        case .shows: !aired([title], now: now).isEmpty
        }
    }

    /// One of Home's Top 10s: the movies trending today, or the shows.
    private enum TopList {
        case movies
        case shows

        /// A page of what's trending today of its kind, in Seerr's rank order, each with whether Seerr
        /// would offer it, and how many pages there are.
        typealias Page = (titles: [(title: MediaItem, isOffered: Bool)], pageCount: Int)

        /// Asks for a page of what's trending today of its kind (`Page`).
        func listing(genreNames: [Int: String]) -> @Sendable (SeerrClient, Int, SeerrSession) async throws -> Page {
            switch self {
            case .movies: { client, page, session in try await client.rankedTrendingMovies(page: page, genreNames: genreNames, session: session) }
            case .shows: { client, page, session in try await client.rankedTrendingShows(page: page, genreNames: genreNames, session: session) }
            }
        }
    }

    /// One of a Top 10's titles: the server's, by its identifier, or Seerr's.
    private enum TopPick {
        case onServer(MediaItem.ID)
        case beyondServer(MediaItem)

        var serverID: MediaItem.ID? {
            if case .onServer(let id) = self { id } else { nil }
        }

        var suggestion: MediaItem? {
            if case .beyondServer(let title) = self { title } else { nil }
        }
    }

    // MARK: Home's rows to request

    /// The most popular movies, only `genre`'s if given, as Discover's Popular lists them
    /// (`popularMovies(in:from:limit:)`), for Home's rows of movies to request: leaving out what's on the
    /// server, adult content while the profile hides it, and what isn't out to watch at home: up to
    /// `limit`, from the first of Seerr's pages, reading on, up to `pagesAhead` past it, only while it has
    /// fewer than `minimum`, as each page asks Seerr about the movies on it out lately and Home waits only
    /// `suggestionsTimeout`.
    ///
    /// - Throws: a `SeerrError`, a `JellyfinError` if the server can't say what it has, or
    ///   `CancellationError` if the task is cancelled.
    public func popularMoviesToRequest(in genre: Genre? = nil, limit: Int, minimum: Int) async throws -> [MediaItem] {
        guard isAvailable else { throw SeerrError.notConnected }
        let genreNames = await genreNames(of: .movie)
        let found = try await movies(from: 0, limit: limit, filling: minimum) { client, page, session in
            try await client.popularMovies(in: genre, page: page, genreNames: genreNames, session: session)
        }
        return Array(found.items.prefix(limit))
    }

    /// The most popular shows (`SeerrClient.popularShows(page:session:)`), for Home's row of shows to
    /// request, as the Top 10 Shows keeps them (`topShows(limit:)`): those Seerr would offer, that have
    /// started airing (`aired(_:now:)`), leaving out those the profile can see on the server, matched by
    /// TMDb ID among its shows, and adult content while the profile hides it: up to `limit`, from the first
    /// of Seerr's pages, reading on, up to `pagesAhead` past it, only while it has fewer than `minimum`.
    ///
    /// - Throws: a `SeerrError`, a `JellyfinError` if the server can't say what it has, or
    ///   `CancellationError` if the task is cancelled.
    public func popularShowsToRequest(limit: Int, minimum: Int, now: Date = .now) async throws -> [MediaItem] {
        guard isAvailable else { throw SeerrError.notConnected }
        let genreNames = await genreNames(of: .series)
        let listing: @Sendable (SeerrClient, Int, SeerrSession) async throws -> (shows: [MediaItem], pageCount: Int) = { client, page, session in
            try await client.popularShows(page: page, genreNames: genreNames, session: session)
        }
        async let serverIDs = serverShowIDs()
        var page = 1
        var listed = try await listPage(page, listing)
        let onServer = Set(try await serverIDs.values).union(await otherServersTMDbIDs(of: .series))
        var listedIDs: Set<MediaItem.ID> = []
        var shows: [MediaItem] = []
        while true {
            // A list can shift between one page and the next, as what's popular does.
            let fresh = Self.leavingOut(onServer, from: listed.shows, limit: .max).filter { show in
                listedIDs.insert(show.id).inserted && !hidesWithoutAsking(show)
            }
            shows += await withoutAdultContentAsking(about: aired(fresh, now: now))
            guard shows.count < minimum, page < listed.pageCount, page <= Self.pagesAhead else { break }
            page += 1
            listed = try await listPage(page, listing)
        }
        return recorded(Array(shows.prefix(limit)))
    }

    /// Seerr's movie genres named as `names` are, ignoring case, accents and width, in the order of
    /// `names`, each once, leaving out a name Seerr has no genre for: for Home's rows of a genre's popular
    /// movies to request, from the genres the profile watches most on the server, which names them as
    /// TMDb does where its metadata comes from TMDb. Seerr's genres are asked once and kept, as Search
    /// keeps them (`searchGenres`).
    ///
    /// - Throws: a `SeerrError`, or `CancellationError` if the task is cancelled.
    public func movieGenres(named names: [String]) async throws -> [Genre] {
        let genres: [Genre]
        if let searchGenres {
            genres = searchGenres
        } else {
            genres = try await movieGenres()
            searchGenres = genres
        }
        let byName = Dictionary(genres.map { (Self.genreKey($0.name), $0) }, uniquingKeysWith: { first, _ in first })
        var found: Set<Genre.ID> = []
        return names.compactMap { byName[Self.genreKey($0)] }.filter { found.insert($0.id).inserted }
    }

    /// A genre's name as `movieGenres(named:)` matches it: whatever its case, accents and width.
    nonisolated static func genreKey(_ name: String) -> String {
        name.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }

    /// Part of the most popular movies, only `genre`'s if given, as `movies(from:limit:listing:)` finds
    /// them.
    func popularMovies(in genre: Genre? = nil, from startIndex: Int, limit: Int) async throws -> MediaItemPage {
        try await movies(from: startIndex, limit: limit) { client, page, session in
            try await client.popularMovies(in: genre, page: page, session: session)
        }
    }

    /// Part of one of Seerr's lists of movies, which it gives a page at a time (`listing`), from
    /// `startIndex` in the whole list as Seerr lists it, `SeerrClient.moviesPerPage` to a page, leaving out
    /// what's on the server, adult content while the profile hides it (`withoutAdultContent(_:)`), and
    /// what isn't out to watch at home (`released(_:limit:now:)`, which asks about each movie on the page
    /// out lately).
    ///
    /// It asks for the pages `limit` covers, one after another, then, while they have fewer than `minimum`
    /// left (Discover's lists: none), up to `pagesAhead` more: so a list that's mostly there, mostly still
    /// in theaters, or mostly left out as adult content, still shows something, without asking for all of
    /// it. The next part starts past
    /// the last page asked for (`MediaItemPage.nextIndex`), and the list has as many as its pages hold, up
    /// to the last that Seerr gives.
    ///
    /// - Throws: a `SeerrError`, a `JellyfinError` if the server can't say what it has, or
    ///   `CancellationError` if the task is cancelled.
    private func movies(
        from startIndex: Int,
        limit: Int,
        filling minimum: Int = 1,
        listing: @escaping @Sendable (SeerrClient, Int, SeerrSession) async throws -> (movies: [MediaItem], pageCount: Int)
    ) async throws -> MediaItemPage {
        let perPage = SeerrClient.moviesPerPage
        let covered = max(1, (limit + perPage - 1) / perPage)
        async let serverIDs = serverMovieIDs()
        var page = startIndex / perPage + 1
        var listed = try await listPage(page, listing)
        let onServer = Set(try await serverIDs.values).union(await otherServersTMDbIDs(of: .movie))
        var movies = await released(Self.leavingOut(onServer, from: listed.movies, limit: .max))
        var asked = 1
        while page < listed.pageCount, asked < covered || (movies.count < minimum && asked < covered + Self.pagesAhead) {
            page += 1
            asked += 1
            listed = try await listPage(page, listing)
            // A list can shift between one page and the next, as what's popular does.
            let known = Set(movies.map(\.id))
            movies += await released(Self.leavingOut(onServer, from: listed.movies, limit: .max).filter { !known.contains($0.id) })
        }
        return MediaItemPage(items: recorded(movies), startIndex: startIndex, totalCount: listed.pageCount * perPage, nextIndex: page * perPage)
    }

    /// A page of one of Seerr's lists, as `listing` asks for it, through the profile's sign-in.
    private func listPage<Listed: Sendable>(
        _ page: Int,
        _ listing: @escaping @Sendable (SeerrClient, Int, SeerrSession) async throws -> Listed
    ) async throws -> Listed {
        try await signedIn { [accounts] session in try await listing(accounts.client, page, session) }
    }

    /// How many of the movies the profile watched most recently Recommended for You suggests movies like.
    static let recommendationSourceCount = 5
    /// How many pages more a list is asked for while those asked for have nothing that isn't on the
    /// server.
    static let pagesAhead = 4
}
