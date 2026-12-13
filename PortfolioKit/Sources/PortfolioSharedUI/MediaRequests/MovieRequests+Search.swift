import Foundation
import PortfolioShared
import PortfolioSharedJellyfinClient
import PortfolioSharedSeerrClient

/// What Search finds through Seerr (`MovieRequestSearch`), for what's typed: movies, shows and collections
/// of movies. Never is a title on the server beyond it (the owner's call: "Don't show available ones if
/// they already got matched by the top results"): one on the server, matched by TMDb ID against the
/// movies, or the shows, the profile can see there, as Home's rows' suggestions are, is the server's
/// item, for Search to show where its own search missed it, and one Seerr has all of on its own media
/// server, where the profile can't see it, is left out, along with what Seerr has blocklisted or marks
/// adult. A collection the profile has every movie of on the server is left out too; the server's own
/// collection of them shows where its search finds it. Adult content among what's beyond the server is
/// left out as Search shows it (`MovieRequestSearch.shown`), not as it's found: Search keeps what it
/// found, so turning Hide Adult Content on or off shows at once (the departure from Moonfin, which
/// doesn't filter its search: here it would be an easy way round the setting).
extension MovieRequests {
    /// What Seerr finds for `term`: those beyond the server, movies, shows and collections mixed, the best
    /// matches first, then the best rated (`SearchRanking`), only those that make Search's cut
    /// (`SearchRanking.makesTheCut(_:for:now:)`, the owner's call: whatever else is found, the rest never
    /// show), each marked as not on the server, and only those with posters (`SeerrClient.searchTitles`),
    /// each with its genres by TMDb's names for them (a movie's and a
    /// show's apart), which a genre's filter matches by name, and where asking for it has got to, which
    /// `updates` takes on; and those the profile can see on the server it found, as the server has them.
    /// Seerr's genres are asked for alongside the first search that needs them, and kept.
    /// Each collection is described as Seerr describes it, together (`collectionsBeyondServer(_:)`): with
    /// its movies' genres, and where asking for its movies has got to, which `updates` keeps, leaving out
    /// one the profile has every movie of on the server. While the profile hides adult content, TMDb is
    /// asked about each title's keywords, and each collection's movies', for when they're shown
    /// (`MovieRequestSearch.shown`), which leaves out what they mark as it does what its words give away.
    /// Seerr's first `SeerrClient.searchPages` pages are read, and while fewer than `searchMinimum` of what
    /// they have beyond the server would show (making the cut, and not known to be adult content while the
    /// profile hides it), as many again, all at once, and so on, up to `searchPageLimit` or Seerr's last
    /// page (#81, the owner's ask: "hold a minimum amount of results to show and keep going through pages
    /// until we get that minimum"): for a short or common term, TMDb fills its first pages with people and
    /// titles few have rated, which the cut leaves out, so the first pages alone left next to nothing.
    /// Nothing while Seerr isn't available. Which movies and shows are on the server is what it last said,
    /// while that's asked again; with nothing known, and the server unable to say, it finds nothing, as it
    /// can't tell what's beyond the server.
    ///
    /// - Throws: a `SeerrError`, a `JellyfinError` if the server can't say which movies or shows it has,
    ///   or `CancellationError` if the task is cancelled.
    func titles(matching term: String) async throws -> MovieRequestSearch.Found {
        guard isAvailable, let session = sessionManager.state.session else { return MovieRequestSearch.Found() }
        async let movieIDs = serverMovieIDs()
        async let showIDs = serverShowIDs()
        var found = try await searchPages(1...SeerrClient.searchPages, for: term)
        // A title can be in more than one of the profile's libraries: the first it's listed by.
        let moviesOnServer = Dictionary(try await movieIDs.map { ($1, $0) }, uniquingKeysWith: min)
        let showsOnServer = Dictionary(try await showIDs.map { ($1, $0) }, uniquingKeysWith: min)
        var beyondServer: [MediaItem] = []
        var onServerIDs: [MediaItem.ID] = []
        var listed: Set<MediaItem.ID> = []
        let now = Date.now
        func sort(_ titles: [(title: MediaItem, isOffered: Bool)]) {
            for (title, isOffered) in titles where listed.insert(title.id).inserted {
                let isOnServer = title.tmdbID.map { (title.kind == .series ? showsOnServer : moviesOnServer)[$0] != nil } ?? false
                SearchRankingDetails.log(title, isOffered: isOffered, onServer: isOnServer, term: term)
                guard let tmdbID = title.tmdbID else { continue }
                if title.kind == .boxSet {
                    if isOffered { beyondServer.append(title) }
                } else if let id = (title.kind == .series ? showsOnServer : moviesOnServer)[tmdbID] {
                    onServerIDs.append(id)
                } else if isOffered, SearchRanking.makesTheCut(title, for: term, now: now) {
                    beyondServer.append(title)
                }
            }
        }
        sort(found.titles)
        var lastAsked = SeerrClient.searchPages
        while beyondServer.count(where: { !hidesWithoutAsking($0) }) < Self.searchMinimum,
              lastAsked < min(found.pageCount, Self.searchPageLimit) {
            let next = (lastAsked + 1)...min(lastAsked + SeerrClient.searchPages, found.pageCount, Self.searchPageLimit)
            found = try await searchPages(next, for: term)
            lastAsked = next.upperBound
            sort(found.titles)
        }
        // The collections are described, and TMDb asked about the rest's keywords, while the titles on the
        // server are asked for together, in one request, as Home's Top 10's are.
        let collectionsFound = beyondServer.filter { $0.kind == .boxSet }
        let titlesFound = beyondServer.filter { $0.kind != .boxSet }
        async let collections = collectionsBeyondServer(collectionsFound)
        async let keywordsChecked: Void = checkKeywords(of: titlesFound)
        let alsoOnServer = (try? await client.items(onServerIDs, session: session)) ?? []
        let described = Dictionary(await collections.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        await keywordsChecked
        try Task.checkCancellation()
        beyondServer = SearchRanking.ranked(beyondServer.compactMap { $0.kind == .boxSet ? described[$0.id] : $0 }, for: term)
        return MovieRequestSearch.Found(beyondServer: recorded(beyondServer), onServer: alsoOnServer)
    }

    /// How many titles beyond the server Search reads on through Seerr's pages for, while fewer would show
    /// (`titles(matching:)`): a page of TMDb's. Mine, and the owner's to change.
    static let searchMinimum = 20

    /// The furthest of Seerr's pages Search reads on to (`titles(matching:)`): 300 titles and people,
    /// in rounds of `SeerrClient.searchPages` asked at once, so a term that finds little that makes the
    /// cut costs at most 15 of Seerr's searches. Mine, and the owner's to change.
    static let searchPageLimit = 15

    /// `pages` of what Seerr finds for `term`, with how many pages it has, keeping Seerr's genres, asked
    /// alongside them while they aren't known.
    private func searchPages(
        _ pages: ClosedRange<Int>,
        for term: String
    ) async throws -> (titles: [(title: MediaItem, isOffered: Bool)], pageCount: Int) {
        let found = try await signedIn { [accounts, searchGenres, searchShowGenres] seerr in
            try await accounts.client.searchTitles(
                matching: term,
                pages: pages,
                movieGenres: searchGenres,
                showGenres: searchShowGenres,
                session: seerr
            )
        }
        if let genres = found.movieGenres { searchGenres = genres }
        if let genres = found.showGenres { searchShowGenres = genres }
        SearchRankingDetails.logPages(pages, titles: found.titles.count, pageCount: found.pageCount, term: term)
        return (found.titles, found.pageCount)
    }

    /// Asks the server which movies and shows it has, unless that's known, without waiting for the answer:
    /// so a search soon after, once typing pauses, finds them there. Nothing while Seerr isn't available.
    func prepareSearch() {
        prepareSuggestions()
        prepareServerShows()
    }
}
