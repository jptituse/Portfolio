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
        /// The movies the profile hasn't watched of the director or actor who counts `rank`th most with
        /// them, from 0, as Tailored for You weighs them (`Taste.leadingCredits(_:)`), the server's, then
        /// Seerr's.
        case person(rank: Int)
        /// The profile's `rank`th collection, the most recently added first, from 0, asked for
        /// `collectionBatchSize` at a time.
        case collection(rank: Int)
        /// The `page`th of the rows Portfolio's plugin ranked and placed for the profile, from 0, each
        /// `serverRowsPerAsk` of them (`JellyfinServerClient.homeRows(for:from:limit:usesSeerr:hidesAdultContent:)`):
        /// where the server ranks Home's rows, they're Home's only source after Continue Watching.
        case serverPage(Int)

        /// Whether its rows change slowly enough that they're kept for `rowRefreshAfter` once loaded, and
        /// shown again from there as Home loads again, rather than asked for again: genres, Seerr's rows
        /// to request, collections, and the server's recommendations past the first chunk. The rest are
        /// asked for each time, as what they show changes as the profile watches.
        var isKept: Bool {
            switch self {
            case .genreMovies, .genreShows, .popularMoviesToRequest, .popularShowsToRequest, .popularGenreMoviesToRequest, .person,
                 .collection:
                true
            case .recommendations(let chunk):
                chunk > 0
            case .tailoredForYou, .topMovies, .topShows, .latest, .favorites, .serverPage:
                false
            }
        }

        /// Whether what its rows show follows what the profile watches, so that once something has played
        /// they're asked for again rather than kept: the genres' and people's rows leave out what's
        /// watched, and the server's recommendations follow it.
        var followsWatching: Bool {
            switch self {
            case .genreMovies, .genreShows, .person, .recommendations: true
            default: false
            }
        }

        /// Whether all it gives are special sections (`RelatedMediaGroup.Style.isSpecialSection`), which
        /// need other rows between them.
        var givesOnlySpecialSections: Bool {
            switch self {
            case .topMovies, .topShows, .collection: true
            default: false
            }
        }

        /// How few titles its rows show with at all, so how far one can be cut down to leave out the titles
        /// it shares with the rows just before it, where nothing else can go there
        /// (`nextToPlace(after:from:)`): a recommendation's, a genre's, a person's and a row to request need
        /// `minimumRowCount`, Your Favorites and a Latest row one. None for a Top 10 or a collection's row,
        /// which are whole as they are: a ranking's places, and what's in the collection; nor for the
        /// server's, placed already.
        var fewestToShow: Int? {
            switch self {
            case .topMovies, .topShows, .collection, .serverPage: nil
            case .latest: 1
            case .favorites: HomeViewModel.favoritesMinimumCount
            case .tailoredForYou, .recommendations, .genreMovies, .genreShows, .popularMoviesToRequest, .popularShowsToRequest,
                 .popularGenreMoviesToRequest, .person:
                HomeViewModel.minimumRowCount
            }
        }
    }

    /// The sources that come first, whatever the libraries.
    static let leadingSources: [RowSource] = [.tailoredForYou, .topMovies, .recommendations(chunk: 0)]

    /// Where the rows after Continue Watching come from, where the server doesn't rank them
    /// (`serverSources`), in the order they load, which is the order they show in, but for the rules Home
    /// places them by in groups of `rankingGroupSize` (`placing(_:cutDownTo:after:candidates:endsGroup:)`):
    /// four rows between special sections, and no titles shared with the two rows before. Ranking them by
    /// what suits the profile is the server's (the owner's ask: "No local ranking beyond the basics so most
    /// of the ranking moves to the server"), and without it they keep this fixed order, Seerr's rows to
    /// request in their places among them (the owner's ask: "keep Seerr rows similar to what we had before
    /// our ranking changes"):
    ///
    /// 1. Tailored for You, the Top 10 Movies, the server's first `leadingRecommendationCount`
    ///    recommendations, and the first of the profile's collections;
    /// 2. the latest of each of `libraries`, the Top 10 Shows after the first, so a few rows come
    ///    between the two rankings (the owner's ask), and at least one where the server has no
    ///    recommendations for the profile, then the second collection;
    /// 3. Your Favorites;
    /// 4. by turns, while any are left: a genre's movies, two more of the server's recommendations, a
    ///    genre's shows, a director's or an actor's movies, one of Seerr's rows to request (the popular
    ///    movies, the popular shows, then each genre's popular movies) and the next collection, so no kind
    ///    runs on for long.
    ///
    /// Each kind runs on through every genre, person and collection the profile has, up to its bound
    /// (`genreRowCount`, `personRowCount`, `collectionRowLimit`), and the server's recommendations to
    /// `recommendationCount`, so Home goes on as far as there are rows to show (the owner's ask: "a sort of
    /// infinite home tab where as we scroll down we request more rows and rank them bellow"). A source past
    /// the end of its kind gives nothing, at once.
    ///
    /// The collections, the most recently added first, are among the rest of the rows (the owner's ask:
    /// "intermix the collection rows in home"), after the Top 10 Movies (the owner's earlier "between the
    /// top 10 rows and after not before"); where among the sources is mine.
    ///
    /// A source with nothing to show gives no row, so the next follows on. Four rows come between a Top 10
    /// or a collection's row and the next, and a row never shares titles with the two before it, so with
    /// every source giving its rows and none sharing titles, Home goes: Tailored for You, the Top 10 Movies,
    /// the server's first four recommendations, the first collection, four more rows, the Top 10 Shows, and
    /// so on.
    static func sources(latestOf libraries: [Library]) -> [RowSource] {
        let latest = libraries.map(RowSource.latest)
        return leadingSources + [.collection(rank: 0)] + latest.prefix(1) + [.topShows, .collection(rank: 1)] + latest.dropFirst()
            + [.favorites] + mixedSources
    }

    /// Home's sources after Continue Watching where the server ranks and places its rows: the server's
    /// pages, in order, as far as it has rows (`serverRowsEnd`).
    static let serverSources: [RowSource] = (0..<serverPageLimit).map(RowSource.serverPage)

    /// How many of the profile's collections come before the rows Home takes by turns.
    private static let leadingCollectionCount = 2

    /// The sources Home takes by turns after Your Favorites, one of each kind a turn.
    private static var mixedSources: [RowSource] {
        let kinds: [[RowSource]] = [
            (0..<genreRowCount).map(RowSource.genreMovies),
            (1..<recommendationChunkCount).map(RowSource.recommendations),
            (0..<genreRowCount).map(RowSource.genreShows),
            (0..<personRowCount).map(RowSource.person),
            [.popularMoviesToRequest, .popularShowsToRequest] + (0..<requestGenreRowCount).map(RowSource.popularGenreMoviesToRequest),
            (leadingCollectionCount..<collectionRowLimit).map(RowSource.collection),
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
        return RelatedMediaGroup(id: "collection-\(collection.id)", title: collection.name, items: items, style: .collection(collection))
    }

    // MARK: Placing rows

    /// A row loaded that hasn't been placed among Home's rows yet: one Home may place next.
    struct CandidateRow: Equatable, Sendable {
        let row: RelatedMediaGroup
        /// How few titles it can be cut down to (`RowSource.fewestToShow`); none if it can't be.
        var fewestToShow: Int?
        /// Whether it's a special section carried over from a group it couldn't keep its distance in: it
        /// doesn't count toward the next group's rows.
        var isCarriedOver = false
    }

    /// Home's rows once `rows`, as their sources loaded them, join the `candidates` for the places after
    /// those `placed` already. Rows are placed in groups (the owner's ask: "All these should be fetched and
    /// re-ranked in groups of 20 home rows"): once `rankingGroupSize` rows have gathered that haven't been
    /// placed, or the group ends sooner (`endsGroup`, as every source has loaded), the whole group goes
    /// after those placed, in order. Each place goes to the first row of the group to have loaded, but
    /// never to
    /// - a special section (`RelatedMediaGroup.Style.isSpecialSection`: a Top 10 or a collection's row)
    ///   while fewer than `specialSectionSpacing` other rows have come since the special section placed
    ///   last, so four rows come between any two (the owner's ask: "Can we try 4 rows of separation
    ///   between special sections?");
    /// - a row with a title one of the `collisionReach` rows before it has, an episode counting as its
    ///   show, so the same title doesn't show in rows near each other (the owner's asks: "if movie A
    ///   appears in row 4 then we should avoid placing rows that display it in spot number 2,3,5, and 6",
    ///   and "for rows that repeat titles we should apply that to all rows"), Continue Watching and the
    ///   Top 10s included,
    /// - a collection's row where it would keep a Top 10 still to place from its place by
    ///   `topTenLatestPlace`,
    ///
    /// the group's first row reading the rows before it, so both hold across groups. A Top 10 that reaches
    /// its latest place goes there, whatever it shares with the rows before it (`topTenLatestPlace`), or as
    /// soon after as it can keep its distance, where it loaded too late. Where every row
    /// that may go next shares titles with those before it, the first of them that still has as many as it
    /// shows with (`fewestToShow`, from its source) once those titles are left out goes, without them (the
    /// owner's ask: "removing the duplicated movies if we have no choice but to have rows that share
    /// movies next to each other"). A row that can't be cut down so, as a Top 10 or a collection's row
    /// can't, goes once nothing else can, at the end of its group (the owner's ask: "Put it at the very
    /// end"), repeats and all: those sharing fewest titles with the rows before them first. A special
    /// section that can't keep its distance waits for the next group, and with no more to come, doesn't
    /// show.
    ///
    /// These are the rules the server's plugin places its ranked rows by, where it ranks them by what suits
    /// the profile and Home keeps to the order they load in.
    ///
    /// Rows are only ever added after those placed, so nothing above them moves. Placed is still data
    /// alone: the browsing view is handed rows only as focus comes near (the owner's ask: "We should still
    /// lazily load the UI").
    static func placing(
        _ rows: [RelatedMediaGroup],
        cutDownTo fewestToShow: Int? = nil,
        after placed: [RelatedMediaGroup],
        candidates: [CandidateRow],
        endsGroup: Bool = false
    ) -> (placed: [RelatedMediaGroup], candidates: [CandidateRow]) {
        let candidates = candidates + rows.map { CandidateRow(row: $0, fewestToShow: fewestToShow) }
        guard endsGroup || candidates.count(where: { !$0.isCarriedOver }) >= rankingGroupSize else { return (placed, candidates) }
        var placed = placed
        var group = candidates
        while let next = nextToPlace(after: placed, from: group) {
            group.remove(at: next.index)
            placed.append(next.row)
        }
        return (placed, group.map { candidate in
            var carried = candidate
            carried.isCarriedOver = true
            return carried
        })
    }

    /// Which of `candidates` takes the place after `placed`, if one can, and the row it places: of those
    /// that may (a special section only once far enough from the last), the first to have loaded sharing
    /// no title with the `collisionReach` rows before it; else the first still showing as many as it can
    /// with once the titles it shares are left out, without them (`withoutTitles(of:in:)`); else the first
    /// of those sharing fewest, as it is. None while only special sections too close to the last are left.
    static func nextToPlace(after placed: [RelatedMediaGroup], from candidates: [CandidateRow]) -> (index: Int, row: RelatedMediaGroup)? {
        let isSpaced = rowsSinceSpecialSection(in: placed) >= specialSectionSpacing
        // The place being filled, Continue Watching the first where it shows.
        let place = placed.count + 1
        let topTens = candidates.indices.filter { candidates[$0].row.style == .ranked }
        let latestPlace = latestPlaceForTopTen(of: topTens.count)
        if isSpaced, place >= latestPlace, let due = topTens.first {
            return (due, candidates[due].row)
        }
        let ready = candidates.indices.filter { index in
            let style = candidates[index].row.style
            guard style.isSpecialSection else { return true }
            // A collection's row waits where the next special section it allows would come after the Top
            // 10's place.
            return isSpaced && (style == .ranked || place + specialSectionSpacing < latestPlace)
        }
        let nearby = placed.suffix(collisionReach).map(titles(of:))
        let shared = Dictionary(uniqueKeysWithValues: ready.map { index in
            let titles = titles(of: candidates[index].row)
            return (index, nearby.reduce(0) { $0 + $1.intersection(titles).count })
        })
        if let clear = ready.first(where: { shared[$0] == 0 }) {
            return (clear, candidates[clear].row)
        }
        let nearbyTitles = nearby.reduce(into: Set<MediaItem.ID>()) { $0.formUnion($1) }
        for index in ready {
            if let row = withoutTitles(of: nearbyTitles, in: candidates[index]) { return (index, row) }
        }
        // `min` keeps the first of those that compare equal, the first to have loaded.
        let fewest = ready.min { shared[$0, default: 0] < shared[$1, default: 0] }
        return fewest.map { ($0, candidates[$0].row) }
    }

    /// The place the next Top 10 takes at the latest, with `topTens` of them still to place:
    /// `topTenLatestPlace` for the last, and `specialSectionSpacing` and one more sooner for each still to
    /// come after it; as good as none with none.
    static func latestPlaceForTopTen(of topTens: Int) -> Int {
        topTens == 0 ? .max : topTenLatestPlace - (topTens - 1) * (specialSectionSpacing + 1)
    }

    /// `candidate`'s row without the items whose titles are among `titles`, if it can be cut down so and
    /// still has as many as it shows with (`CandidateRow.fewestToShow`): never a special section's, whose
    /// titles are what it is.
    static func withoutTitles(of titles: Set<MediaItem.ID>, in candidate: CandidateRow) -> RelatedMediaGroup? {
        guard let fewest = candidate.fewestToShow, !candidate.row.style.isSpecialSection else { return nil }
        let row = candidate.row
        let items = row.items.filter { !titles.contains(title(of: $0)) }
        guard items.count >= fewest else { return nil }
        return RelatedMediaGroup(id: row.id, title: row.title, items: items, style: row.style)
    }

    /// The titles `row` shows, an episode as its show.
    static func titles(of row: RelatedMediaGroup) -> Set<MediaItem.ID> {
        Set(row.items.map(title(of:)))
    }

    /// The title `item` is, an episode its show.
    static func title(of item: MediaItem) -> MediaItem.ID {
        item.episode?.seriesID ?? item.id
    }

    /// How many of `rows` come after the last special section among them; as good as any number with none.
    static func rowsSinceSpecialSection(in rows: [RelatedMediaGroup]) -> Int {
        guard let last = rows.lastIndex(where: \.style.isSpecialSection) else { return .max }
        return rows.count - 1 - last
    }

    /// How many other rows come between two special sections, at least (the owner's ask: "Can we try 4
    /// rows of separation between special sections?", after "No special sections should be within two rows
    /// of each other").
    static let specialSectionSpacing = 4
    /// How many rows before a row it shares no titles with (the owner's ask).
    static let collisionReach = 2
    /// The place on Home a Top 10 takes at the latest, Continue Watching counting as the first where it
    /// shows (the owner's ask: "a top 10s normally is within the top 5-7 sections and at most in the top
    /// 15"), where its source loaded with the rows placed before it. With both Top 10s still to place, the
    /// first goes `specialSectionSpacing` and one more rows sooner, so the second can still keep its
    /// distance.
    static let topTenLatestPlace = 15
    /// How many rows Home places together, a group at a time: the owner's ("groups of 20 home rows").
    static let rankingGroupSize = 20
    /// How few rows placed but not showing yet are left before Home gathers the next group, so it's
    /// placed before focus gets there (mine, and the owner's to change).
    static let groupLead = 10
    /// How many of the server's rows Home asks for at once, and how many pages it asks for at most: past
    /// those, a thousand rows down, Home ends (both mine).
    static let serverRowsPerAsk = 10
    static let serverPageLimit = 100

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
    /// How many of the genres the profile watches movies in most have a row, at most, and the same for
    /// shows: every genre they watch, up to this many (mine; every genre is the owner's call).
    static let genreRowCount = 40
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
    /// movies in most have one of their own, at most: every one Seerr has, as for the server's genres.
    static let requestRowCount = 15
    static let requestGenreRowCount = genreRowCount
    /// How many of the directors and actors who count most with the profile have a row of their movies,
    /// at most (mine, and the owner's to change).
    static let personRowCount = 20
    /// How many favorites Your Favorites has (mine, and the owner's to change), and the fewest it shows:
    /// one favorite is worth a row.
    static let favoritesCount = 24
    nonisolated static let favoritesMinimumCount = 1
    /// How many of the profile's collections, the most recently added first, have a row, at most: every
    /// one, up to this many (mine; every collection is the owner's call); how many are asked for and
    /// ranked together (the owner's call, as "ranked 20 at a time as they're reached"); how many items
    /// each has (mine, and the owner's to change); and the fewest it shows: a collection of two is
    /// hardly one.
    static let collectionRowLimit = 500
    static let collectionBatchSize = 20
    static let collectionItemCount = 30
    static let collectionMinimumCount = 3
    /// How long the rows of sources that change slowly (`RowSource.isKept`) are shown again as Home loads
    /// again, rather than asked for again (mine, and the owner's to change).
    static let rowRefreshAfter = Duration.seconds(10 * 60)
}
