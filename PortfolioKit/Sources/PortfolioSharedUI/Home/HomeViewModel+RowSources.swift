import Foundation
import PortfolioShared

/// Where Home's rows after Continue Watching come from, in order (`RowSource`), and the rules each row
/// is made by once its source has loaded: which items it leaves out, and how few it shows.
extension HomeViewModel {
    /// Where some of Home's rows come from, after Continue Watching. Each gives a row, or none, but for
    /// a chunk of the server's recommendations, which gives a row for each of them.
    enum RowSource: Hashable, Sendable {
        /// Tailored for You.
        case tailoredForYou
        /// The movies trending today, from Seerr.
        case topMovies
        /// The shows trending today, from Seerr.
        case topShows
        /// A chunk of the server's recommendations, from one request every chunk shares: the first
        /// `leadingRecommendationCount` (chunk 0), then `recommendationChunkSize` at a time
        /// (`recommendationRange(ofChunk:)`).
        case recommendations(chunk: Int)
        /// A library's latest.
        case latest(Library)
        /// The movies and shows the profile marked as favorites.
        case favorites
        /// The best-rated movies the profile hasn't watched in the genre that counts `rank`th most with
        /// them, from 0, as Tailored for You weighs them (`Taste`).
        case genreMovies(rank: Int)
        /// The best-rated shows the profile hasn't watched all of in the genre of shows that counts
        /// `rank`th most with them (`ShowTaste`).
        case genreShows(rank: Int)
        /// The most popular movies beyond the server, from Seerr, to request.
        case popularMoviesToRequest
        /// The most popular shows beyond the server, from Seerr, to request.
        case popularShowsToRequest
        /// The most popular movies beyond the server in the genre that counts `rank`th most with the
        /// profile among those Seerr has, from Seerr, to request.
        case popularGenreMoviesToRequest(rank: Int)
        /// The `rank`th of the profile's collections added most recently, from 0.
        case collection(rank: Int)

        /// Whether its rows change slowly enough that they're kept for `rowRefreshAfter` once loaded, and
        /// shown again from there as Home loads again, rather than asked for again: genres, Seerr's rows
        /// to request, collections, and the server's recommendations past the first chunk. The rest are
        /// asked for each time, as what they show changes as the profile watches.
        var isKept: Bool {
            switch self {
            case .genreMovies, .genreShows, .popularMoviesToRequest, .popularShowsToRequest, .popularGenreMoviesToRequest, .collection:
                true
            case .recommendations(let chunk):
                chunk > 0
            case .tailoredForYou, .topMovies, .topShows, .latest, .favorites:
                false
            }
        }

        /// Whether what its rows show follows what the profile watches, so that once something has played
        /// they're asked for again rather than kept: the genres' rows leave out what's watched, and the
        /// server's recommendations follow it.
        var followsWatching: Bool {
            switch self {
            case .genreMovies, .genreShows, .recommendations: true
            default: false
            }
        }
    }

    /// The sources that come first, whatever the libraries.
    static let leadingSources: [RowSource] = [.tailoredForYou, .topMovies, .recommendations(chunk: 0)]

    /// Where the rows after Continue Watching come from, in order:
    ///
    /// 1. Tailored for You, the Top 10 Movies, and the server's first `leadingRecommendationCount`
    ///    recommendations;
    /// 2. the latest of each of `libraries`, the Top 10 Shows after the first, so a few rows come
    ///    between the two rankings (the owner's ask), and at least one where the server has no
    ///    recommendations for the profile;
    /// 3. Your Favorites;
    /// 4. by turns, while any are left: a genre's movies, two more of the server's recommendations, a
    ///    genre's shows, and one of Seerr's rows to request (the popular movies, the popular shows, then
    ///    each genre's popular movies), so no kind runs on for long;
    /// 5. each of the profile's collections, the most recently added first.
    ///
    /// A source with nothing to show gives no row, so the next follows on.
    static func sources(latestOf libraries: [Library]) -> [RowSource] {
        let latest = libraries.map(RowSource.latest)
        return leadingSources + latest.prefix(1) + [.topShows] + latest.dropFirst() + [.favorites] + mixedSources
            + (0..<collectionRowLimit).map(RowSource.collection)
    }

    /// The sources Home takes by turns after Your Favorites, one of each kind a turn.
    private static var mixedSources: [RowSource] {
        let kinds: [[RowSource]] = [
            (0..<genreRowCount).map(RowSource.genreMovies),
            (1..<recommendationChunkCount).map(RowSource.recommendations),
            (0..<genreRowCount).map(RowSource.genreShows),
            [.popularMoviesToRequest, .popularShowsToRequest] + (0..<requestGenreRowCount).map(RowSource.popularGenreMoviesToRequest),
        ]
        let turns = kinds.map(\.count).max() ?? 0
        return (0..<turns).flatMap { turn in kinds.compactMap { turn < $0.count ? $0[turn] : nil } }
    }

    /// How many chunks the server's recommendations come in: the first `leadingRecommendationCount`, then
    /// `recommendationChunkSize` at a time, up to `recommendationCount`.
    static var recommendationChunkCount: Int {
        1 + (recommendationCount - leadingRecommendationCount + recommendationChunkSize - 1) / recommendationChunkSize
    }

    /// Which of the server's recommendations, in the order it took them (`inTurn(_:)`), a chunk has.
    static func recommendationRange(ofChunk chunk: Int) -> Range<Int> {
        guard chunk > 0 else { return 0..<leadingRecommendationCount }
        let start = leadingRecommendationCount + (chunk - 1) * recommendationChunkSize
        return start..<min(recommendationCount, start + recommendationChunkSize)
    }

    /// The server's recommendations in the order it took them. Jellyfin takes them in turn (two like
    /// movies played recently, two like movies the profile likes, a director's, an actor's), then lists
    /// them by kind, so asked for many at once, its first few would all be of the first kind: taken in
    /// turn again, the first `leadingRecommendationCount` are the very ones it gives when asked for only
    /// that many, and the rest mix their kinds as they go.
    static func inTurn(_ recommendations: [Recommendation]) -> [Recommendation] {
        var byKind: [[Recommendation]] = Array(repeating: [], count: 4)
        for recommendation in recommendations {
            byKind[turnKind(of: recommendation.reason)].append(recommendation)
        }
        var taken = Array(repeating: 0, count: byKind.count)
        var ordered: [Recommendation] = []
        while ordered.count < recommendations.count {
            for kind in [0, 0, 1, 1, 2, 3] where taken[kind] < byKind[kind].count {
                ordered.append(byKind[kind][taken[kind]])
                taken[kind] += 1
            }
        }
        return ordered
    }

    /// Where a recommendation's kind comes in Jellyfin's turn, and the order of kind it lists them in.
    static func turnKind(of reason: Recommendation.Reason) -> Int {
        switch reason {
        case .watched: 0
        case .liked: 1
        case .directedBy: 2
        case .starring: 3
        }
    }

    // MARK: Making each row

    /// `rows`, as their source loaded them, made into the rows Home shows: Tailored for You and the
    /// genres' rows leave out what's in `continueWatching` and go if that leaves too few; the rest are as
    /// they loaded.
    static func finished(
        _ rows: [RelatedMediaGroup],
        of source: RowSource,
        leavingOut continueWatching: RelatedMediaGroup?
    ) -> [RelatedMediaGroup] {
        switch source {
        case .tailoredForYou:
            return rows.compactMap { tailoredForYou($0.items, leavingOut: continueWatching) }
        case .genreMovies:
            let started = Set(continueWatching?.items.map(\.id) ?? [])
            return rows.compactMap { genreRow($0, leavingOut: started) }
        case .genreShows:
            // Continue Watching lists the episodes of the shows the profile is watching.
            let watching = Set((continueWatching?.items ?? []).flatMap { [$0.id, $0.episode?.seriesID].compactMap(\.self) })
            return rows.compactMap { genreRow($0, leavingOut: watching) }
        default:
            return rows
        }
    }

    /// A genre's row of up to `genreRowItemCount` of `row`'s items, leaving out those in `leftOut` and any
    /// the profile has watched all of. None if that leaves fewer than `minimumRowCount`.
    static func genreRow(_ row: RelatedMediaGroup, leavingOut leftOut: Set<MediaItem.ID>) -> RelatedMediaGroup? {
        let items = row.items.filter { !leftOut.contains($0.id) && !$0.userData.isPlayed }.prefix(genreRowItemCount)
        guard items.count >= minimumRowCount else { return nil }
        return RelatedMediaGroup(id: row.id, title: row.title, items: Array(items))
    }

    /// A row of the best-rated of a genre's movies the profile hasn't watched, titled "Science Fiction
    /// Movies" (mine, and the owner's to rename), before what's in Continue Watching is left out
    /// (`finished(_:of:leavingOut:)`).
    static func genreMoviesRow(_ items: [MediaItem], in genre: Genre) -> RelatedMediaGroup {
        RelatedMediaGroup(id: "genre-movies-\(genre.id)", title: String(localized: "\(genre.name) Movies"), items: items)
    }

    /// A row of the best-rated of a genre's shows the profile hasn't watched all of, titled "Drama Shows"
    /// (mine, and the owner's to rename), before those in Continue Watching are left out.
    static func genreShowsRow(_ items: [MediaItem], in genre: Genre) -> RelatedMediaGroup {
        RelatedMediaGroup(id: "genre-shows-\(genre.id)", title: String(localized: "\(genre.name) Shows"), items: items)
    }

    /// The row of the movies and shows the profile marked as favorites, titled "Your Favorites" (mine, and
    /// the owner's to rename). None if they have fewer than `favoritesMinimumCount`.
    static func favoritesRow(_ items: [MediaItem]) -> RelatedMediaGroup? {
        guard items.count >= favoritesMinimumCount else { return nil }
        return RelatedMediaGroup(id: favoritesID, title: String(localized: "Your Favorites"), items: items)
    }

    /// A collection's row, titled by its name, of `items` in the order they came out. None if it has fewer
    /// than `collectionMinimumCount`.
    static func collectionRow(_ collection: MediaItem, items: [MediaItem]) -> RelatedMediaGroup? {
        guard items.count >= collectionMinimumCount else { return nil }
        return RelatedMediaGroup(id: "collection-\(collection.id)", title: collection.name, items: items)
    }

    /// Those of `rows` that aren't among `shown` already, by identifier: a row kept from an earlier load,
    /// such as one of the server's recommendations or a genre's, can be one a newer source has given
    /// since, and the browsing view tells rows apart by identifier.
    static func rows(_ rows: [RelatedMediaGroup], besides shown: [RelatedMediaGroup]) -> [RelatedMediaGroup] {
        var ids = Set(shown.map(\.id))
        return rows.filter { ids.insert($0.id).inserted }
    }

    static let favoritesID = "favorites"
    static let popularMoviesToRequestID = "popular-movies-to-request"
    static let popularShowsToRequestID = "popular-shows-to-request"
    /// How many of the server's recommendations come first, right after the Top 10s, and how many each
    /// later chunk of them has, all from one request: Jellyfin takes two like movies played recently first,
    /// then two like movies the profile likes, so the first four are those.
    static let leadingRecommendationCount = 4
    static let recommendationChunkSize = 2
    /// How many of the genres the profile watches movies in most have a row, and the same for shows.
    static let genreRowCount = 6
    /// How many items each genre's row has, as many as a row of recommendations, and how many it asks
    /// for: twice that, so it still fills once what's in Continue Watching is left out (mine, and the
    /// owner's to change).
    static let genreRowItemCount = 15
    static let genreItemsAsked = 30
    /// How many of the episodes the profile played most recently say which genres of shows they watch
    /// (mine, and the owner's to change): an episode is far shorter than a movie, so it takes far more of
    /// them than `tasteHistoryCount` movies to say as much.
    static let showHistoryCount = 200
    /// How many movies or shows each of Seerr's rows to request has, as many as a row of
    /// recommendations (mine, and the owner's to change), and how many of the genres the profile watches
    /// movies in most have one of their own.
    static let requestRowCount = 15
    static let requestGenreRowCount = 4
    /// How many favorites Your Favorites has (mine, and the owner's to change), and the fewest it shows:
    /// one favorite is worth a row.
    static let favoritesCount = 24
    static let favoritesMinimumCount = 1
    /// How many of the profile's collections, the most recently added first, have a row, and how many
    /// items each has (mine, and the owner's to change), and the fewest it shows: a collection of two is
    /// hardly one.
    static let collectionRowLimit = 20
    static let collectionItemCount = 30
    static let collectionMinimumCount = 3
    /// How long the rows of sources that change slowly (`RowSource.isKept`) are shown again as Home loads
    /// again, rather than asked for again (mine, and the owner's to change).
    static let rowRefreshAfter = Duration.seconds(10 * 60)
}
