import PortfolioShared
import PortfolioSharedJellyfinClient

/// Discover: movies beyond the profile's server to find and request, from Seerr (`MovieRequests`), laid
/// out as a library. Its sidebar items are Recommended for You, Trending and Popular, then, under
/// "Genres", Seerr's movie genres, each its most popular movies. None of them lists what's on the server,
/// or what isn't out to watch at home, on digital or disc, so there's no list of what's coming out (the
/// owner's call), nor adult content while the profile hides it: left out as each page loads, so a list
/// still fills, and as what's loaded shows, so turning it on hides it at once, while turning it off starts
/// each list over as Discover next shows.
struct DiscoverSource: LibrarySource {
    let requests: MovieRequests
    /// The profile's server, for what's said if it can't say what it has.
    let serverName: String

    var title: String { String(localized: "Discover") }
    var kind: Library.Kind { .movies }
    var mainSidebarItems: [LibrarySidebarItem] { DiscoverList.allCases.map(LibrarySidebarItem.discover) }
    var images: (any MediaImageResolver)? { requests.images }

    func genres() async throws -> [Genre] {
        try await requests.movieGenres()
    }

    func items(_ sidebarItem: LibrarySidebarItem, startIndex: Int, limit: Int) async throws -> MediaItemPage {
        switch sidebarItem {
        case .discover(.recommended):
            // Made all at once, so it comes whole.
            guard startIndex == 0 else { return MediaItemPage(items: [], startIndex: startIndex, totalCount: startIndex) }
            let movies = try await requests.recommendedMovies()
            return MediaItemPage(items: movies, startIndex: 0, totalCount: movies.count)
        case .discover(.trending):
            return try await requests.trendingMovies(from: startIndex, limit: limit)
        case .discover(.popular):
            return try await requests.popularMovies(from: startIndex, limit: limit)
        case .genre(let genre):
            return try await requests.popularMovies(in: genre, from: startIndex, limit: limit)
        case .recentlyAdded, .all:
            // A library's, not Discover's.
            return MediaItemPage(items: [], startIndex: startIndex, totalCount: 0)
        }
    }

    func shown(_ items: [MediaItem]) -> [MediaItem] {
        requests.withoutAdultContent(items)
    }

    var listingRule: AnyHashable? {
        requests.hidesAdultContent
    }

    func failureMessage(for error: any Error) -> String {
        if error is JellyfinError {
            return LoadingFailure.message(for: error, server: serverName, activity: "saying what it has")
        }
        return SeerrFailure.message(for: error, activity: "listing its movies")
    }
}
