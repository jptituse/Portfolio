import Foundation
import PortfolioShared
import PortfolioSharedJellyfinClient
import PortfolioSharedSeerrClient

/// Discover's lists of movies beyond the server (`DiscoverSource`), each leaving out what's on it, matched
/// by TMDb ID against the movies the profile can see there as Home's rows' suggestions are, along with
/// what Seerr has on its own server, has blocklisted, or marks adult, and what isn't out to watch at home
/// (`released(_:limit:now:)`). `updates` takes on where asking for each movie listed has got to, as Home's
/// suggestions do.
extension MovieRequests {
    /// Seerr's movie genres, by name.
    ///
    /// - Throws: a `SeerrError`, or `CancellationError` if the task is cancelled.
    func movieGenres() async throws -> [Genre] {
        try await signedIn { [accounts] session in try await accounts.client.movieGenres(session: session) }
    }

    /// Movies Seerr suggests for someone who watched the movies the profile watched most recently, the
    /// last `recommendationSourceCount` of them, as Home's rows ask for one (`suggestions(likeMovie:)`):
    /// the first suggestion for each, the most recently watched first, then the second for each, and so on,
    /// each once, those out to watch at home. None if they haven't watched a movie the server has a TMDb ID for.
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
        let offered = lists.map { Self.leavingOut(Set(onServer.values), from: $0, limit: .max) }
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

    /// The first `limit` movies trending today, as Seerr ranks them (TMDb's day), for Home's Top 10: each
    /// one the profile can see on the server as the server's item, which plays and shows where they got
    /// to, found by TMDb ID among the movies there as suggestions are, and asked for together, in one
    /// request; else, while Seerr would offer it and it's out to watch at home (`released(_:limit:now:)`),
    /// as its suggestion, to request. Anything else, such as one only in theaters, one Seerr has
    /// blocklisted, marks adult, or has on its own media server where the profile can't see it, is passed
    /// over for the next. It asks for pages of the list one after another, up to `pagesAhead` past the
    /// first, until it has `limit`, and about movies out lately only as many at a time as could still make
    /// it up.
    ///
    /// - Throws: a `SeerrError`, a `JellyfinError` if the server can't say what it has, or
    ///   `CancellationError` if the task is cancelled.
    public func topMovies(limit: Int) async throws -> [MediaItem] {
        guard isAvailable, let session = sessionManager.state.session else { throw SeerrError.notConnected }
        async let serverIDs = serverMovieIDs()
        var page = 1
        var listed = try await listPage(page) { client, page, session in
            try await client.rankedTrendingMovies(page: page, session: session)
        }
        // A movie can be in more than one of the profile's libraries: the first it's listed by.
        let onServer = Dictionary(try await serverIDs.map { ($1, $0) }, uniquingKeysWith: min)
        var picks: [TopMovie] = []
        var listedIDs: Set<Int> = []
        while true {
            var unpicked = listed.movies[...]
            while picks.count < limit, !unpicked.isEmpty {
                // As many as would make up `limit` if every one of Seerr's is out at home.
                var round: [TopMovie] = []
                while picks.count + round.count < limit, case let (movie, isOffered)? = unpicked.popFirst() {
                    guard let tmdbID = movie.tmdbID, listedIDs.insert(tmdbID).inserted else { continue }
                    if let serverID = onServer[tmdbID] {
                        round.append(.onServer(serverID))
                    } else if isOffered {
                        round.append(.beyondServer(movie))
                    }
                }
                let released = Set(await released(round.compactMap(\.suggestion)).map(\.id))
                picks += round.filter { pick in pick.suggestion.map { released.contains($0.id) } ?? true }
            }
            guard picks.count < limit, page < listed.pageCount, page <= Self.pagesAhead else { break }
            page += 1
            listed = try await listPage(page) { client, page, session in
                try await client.rankedTrendingMovies(page: page, session: session)
            }
        }
        let serverItems = try await client.items(picks.compactMap(\.serverID), session: session)
        let found = Dictionary(serverItems.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        updates.record(picks.compactMap(\.suggestion))
        return picks.compactMap { pick in
            switch pick {
            case .onServer(let id): found[id]
            case .beyondServer(let movie): movie
            }
        }
    }

    /// One of the top movies: the server's, by its identifier, or Seerr's.
    private enum TopMovie {
        case onServer(MediaItem.ID)
        case beyondServer(MediaItem)

        var serverID: MediaItem.ID? {
            if case .onServer(let id) = self { id } else { nil }
        }

        var suggestion: MediaItem? {
            if case .beyondServer(let movie) = self { movie } else { nil }
        }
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
    /// what's on the server and what isn't out to watch at home (`released(_:limit:now:)`, which asks
    /// about each movie on the page out lately).
    ///
    /// It asks for the pages `limit` covers, one after another, then, while none of them has anything left,
    /// up to `pagesAhead` more: so a list that's mostly there, or mostly still in theaters, still shows
    /// something, without asking for all of it. The next part starts past the last page asked for
    /// (`MediaItemPage.nextIndex`), and the list has as many as its pages hold, up to the last that Seerr
    /// gives.
    ///
    /// - Throws: a `SeerrError`, a `JellyfinError` if the server can't say what it has, or
    ///   `CancellationError` if the task is cancelled.
    private func movies(
        from startIndex: Int,
        limit: Int,
        listing: @escaping @Sendable (SeerrClient, Int, SeerrSession) async throws -> (movies: [MediaItem], pageCount: Int)
    ) async throws -> MediaItemPage {
        let perPage = SeerrClient.moviesPerPage
        let covered = max(1, (limit + perPage - 1) / perPage)
        async let serverIDs = serverMovieIDs()
        var page = startIndex / perPage + 1
        var listed = try await listPage(page, listing)
        let onServer = Set(try await serverIDs.values)
        var movies = await released(Self.leavingOut(onServer, from: listed.movies, limit: .max))
        var asked = 1
        while page < listed.pageCount, asked < covered || (movies.isEmpty && asked < covered + Self.pagesAhead) {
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
