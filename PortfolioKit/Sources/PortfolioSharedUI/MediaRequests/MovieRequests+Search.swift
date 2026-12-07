import Foundation
import PortfolioShared
import PortfolioSharedJellyfinClient
import PortfolioSharedSeerrClient

/// What Search finds through Seerr (`MovieRequestSearch`), for what's typed: movies and shows. Never is a
/// title on the server beyond it (the owner's call: "Don't show available ones if they already got
/// matched by the top results"): one on the server, matched by TMDb ID against the movies, or the shows,
/// the profile can see there, as Home's rows' suggestions are, is the server's item, for Search to show
/// where its own search missed it, and one Seerr has all of on its own media server, where the profile
/// can't see it, is left out, along with what Seerr has blocklisted or marks adult.
extension MovieRequests {
    /// What Seerr finds for `term`, the best matches first, movies and shows mixed as Seerr finds them:
    /// those beyond the server, marked as not on it, each with its genres by TMDb's names for them (a
    /// movie's and a show's apart), which a genre's filter matches by name, and where asking for it has got
    /// to, which `updates` takes on; and those the profile can see on the server it found, as the server
    /// has them. Seerr's genres are asked for alongside the first search that needs them, and kept.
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
        let found = try await signedIn { [accounts, searchGenres, searchShowGenres] seerr in
            try await accounts.client.searchTitles(matching: term, movieGenres: searchGenres, showGenres: searchShowGenres, session: seerr)
        }
        if let genres = found.movieGenres { searchGenres = genres }
        if let genres = found.showGenres { searchShowGenres = genres }
        // A title can be in more than one of the profile's libraries: the first it's listed by.
        let moviesOnServer = Dictionary(try await movieIDs.map { ($1, $0) }, uniquingKeysWith: min)
        let showsOnServer = Dictionary(try await showIDs.map { ($1, $0) }, uniquingKeysWith: min)
        var beyondServer: [MediaItem] = []
        var onServerIDs: [MediaItem.ID] = []
        for (title, isOffered) in found.titles {
            guard let tmdbID = title.tmdbID else { continue }
            if let id = (title.kind == .series ? showsOnServer : moviesOnServer)[tmdbID] {
                onServerIDs.append(id)
            } else if isOffered {
                beyondServer.append(title)
            }
        }
        // Asked for together, in one request, as Home's Top 10's are.
        let alsoOnServer = (try? await client.items(onServerIDs, session: session)) ?? []
        try Task.checkCancellation()
        return MovieRequestSearch.Found(beyondServer: recorded(beyondServer), onServer: alsoOnServer)
    }

    /// Asks the server which movies and shows it has, unless that's known, without waiting for the answer:
    /// so a search soon after, once typing pauses, finds them there. Nothing while Seerr isn't available.
    func prepareSearch() {
        prepareSuggestions()
        prepareServerShows()
    }
}
