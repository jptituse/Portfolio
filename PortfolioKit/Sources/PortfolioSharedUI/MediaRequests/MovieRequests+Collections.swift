import Foundation
import PortfolioShared
import PortfolioSharedJellyfinClient
import PortfolioSharedSeerrClient

// Collections of movies beyond the server, such as "The Dark Knight Collection", which Seerr describes
// (`SeerrClient.collection(_:genres:session:)`) and has no request of its own for: as Seerr's own app does
// (`CollectionRequestModal`), asking for one is asking for each of the movies picked, one request apiece.
// A collection is a `MediaItem` of kind `.boxSet`, marked as not on the server, as Jellyfin's own are
// `.boxSet`s on it; where asking for it has got to sums its movies' (`MediaRequest.Status(summing:)`), each
// one the profile can see on the server counting as there.

extension MovieRequests {
    /// The collection as Seerr describes it, for its card and page, and its movies in release order: each
    /// the server's own item where the profile can see it there, matched by TMDb ID against the movies
    /// there as suggestions are, and asked for together, in one request; else Seerr's, with where asking
    /// for it has got to, leaving out adult content while the profile hides it (`withoutAdultContent(_:)`),
    /// as their own lists do. `updates` takes those on, and keeps the collection's movies as they're shown,
    /// so where asking for the collection has got to follows its movies as they're asked for anywhere
    /// (`MediaRequestUpdates.record(collection:movies:)`).
    ///
    /// If the server can't say what it has, every movie is Seerr's.
    ///
    /// - Throws: a `SeerrError`, or `CancellationError` if the task is cancelled.
    func collection(_ collection: MediaItem) async throws -> (item: MediaItem, movies: [MediaItem]) {
        let described = try await describe(collection)
        return (described.item, withoutAdultContent(described.movies))
    }

    /// As `collection(_:)`, with every one of its movies, adult content too: noting whether every one
    /// beyond the server is adult content (`noteAdultContent(ofCollection:movies:)`), by its words or
    /// TMDb's keywords for it, asked first (`checkKeywords(of:)`), for `hides(_:)` to leave the collection
    /// out while the profile hides it, rather than as one they have all of.
    private func describe(_ collection: MediaItem) async throws -> (item: MediaItem, movies: [MediaItem]) {
        #if DEBUG
        if usesSampleRequests { return sampleCollection(collection) }
        #endif
        guard collection.kind == .boxSet, !collection.isOnServer, let tmdbID = collection.tmdbID else {
            throw SeerrError.serverError(statusCode: nil)
        }
        async let serverIDs = try? serverMovieIDs()
        let genres = await movieGenresOnce()
        let found = try await signedIn { [accounts] session in
            try await accounts.client.collection(tmdbID, genres: genres, session: session)
        }
        let movies = await withServerItems(found.movies, onServer: await serverIDs ?? [:])
        await checkKeywords(of: movies)
        noteAdultContent(ofCollection: found.item.id, movies: movies)
        updates.record(collection: found.item.id, movies: withoutAdultContent(movies))
        return (found.item, movies)
    }

    /// Asks Seerr where asking for each of the collection's movies has got to now, which `updates` takes
    /// on, so every card of the collection and its movies follows: for its page to follow its movies'
    /// requests along. It's the collection asked afresh (`collection(_:)`), one request for all of them.
    ///
    /// - Throws: a `SeerrError`, or `CancellationError` if the task is cancelled.
    func refreshCollectionRequestStatus(of collection: MediaItem) async throws {
        _ = try await self.collection(collection)
    }

    /// Of the collections Seerr found, in their order, those the profile doesn't have every movie of on
    /// the server (`isOwned(_:onServer:)`), each as Seerr describes it, with its genres, asked together,
    /// and with its movies, which `updates` keeps, so its posters say where asking for them has got to.
    /// One Seerr can't describe is kept as it was found. None while Seerr isn't available. Whether it has
    /// them all goes by every movie of it, adult content too: one left out as that while the profile hides
    /// it is left out where it's shown (`hides(_:)`), so turning the setting off shows it again.
    func collectionsBeyondServer(_ found: [MediaItem]) async -> [MediaItem] {
        guard isAvailable else { return [] }
        async let serverIDs = try? serverMovieIDs()
        let described = await withTaskGroup(of: (MediaItem.ID, (item: MediaItem, movies: [MediaItem])?).self) { group in
            for collection in found {
                group.addTask {
                    let described = try? await self.describe(collection)
                    return (collection.id, described)
                }
            }
            var described: [MediaItem.ID: (item: MediaItem, movies: [MediaItem])] = [:]
            for await (id, collection) in group {
                described[id] = collection
            }
            return described
        }
        let onServer = Set(await serverIDs.map { Array($0.values) } ?? []).union(await otherServersTMDbIDs(of: .movie))
        return found.compactMap { collection in
            guard let described = described[collection.id] else { return collection }
            return Self.isOwned(described.movies, onServer: onServer) ? nil : described.item
        }
    }

    /// Whether the profile has every one of a collection's `movies` on the server, by their TMDb IDs
    /// against those of the movies they can see there (`onServer`). A collection without movies isn't.
    static func isOwned(_ movies: [MediaItem], onServer: Set<Int>) -> Bool {
        !movies.isEmpty && movies.allSatisfy { movie in movie.isOnServer || movie.tmdbID.map(onServer.contains) == true }
    }

    /// `movies`, each one whose TMDb ID is among `onServer`'s (the movies the profile can see there, by
    /// their identifiers there) as the server's own item, asked for together; the rest as they are. A movie
    /// the profile can see in more than one library is always the same one of them. If the server can't
    /// give them, they stay Seerr's.
    private func withServerItems(_ movies: [MediaItem], onServer: [MediaItem.ID: Int]) async -> [MediaItem] {
        let serverIDs = Dictionary(onServer.map { ($1, $0) }, uniquingKeysWith: min)
        let wanted = movies.compactMap { $0.tmdbID.flatMap { serverIDs[$0] } }
        guard !wanted.isEmpty, let session = sessionManager.state.session,
            let items = try? await client.items(wanted, session: session) else {
            return movies
        }
        let found = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return movies.map { movie in movie.tmdbID.flatMap { serverIDs[$0] }.flatMap { found[$0] } ?? movie }
    }

    /// TMDb's movie genres, as Seerr names them, which name a collection's: as Seerr said before (Search
    /// keeps them too), else asked now. None if Seerr can't say, which is asked again next time.
    private func movieGenresOnce() async -> [Genre] {
        if let searchGenres { return searchGenres }
        guard let found = try? await movieGenres() else { return [] }
        searchGenres = found
        return found
    }

    // MARK: Suggestions

    /// Movies Seerr suggests for someone who likes a collection's `movies`, for its page's Related (the
    /// owner's ask: "we also need suggestions when available in the collection pages"): those like each of
    /// its first `collectionSuggestionSources` movies with a TMDb ID (`suggestions(like:limit:)`, so
    /// beyond the server, out to watch at home and not adult content while the profile hides it), taken in
    /// turn, each once, leaving out the collection's own. None while Seerr isn't available.
    public func suggestions(likeCollectionOf movies: [MediaItem], limit: Int = 20) async -> [MediaItem] {
        guard isAvailable else { return [] }
        let alike = Array(movies.filter { $0.kind == .movie && $0.tmdbID != nil }.prefix(Self.collectionSuggestionSources))
        // Asked together, kept in the collection's order.
        let lists = await withTaskGroup(of: (Int, [MediaItem]).self) { group in
            for (index, movie) in alike.enumerated() {
                group.addTask { (index, await self.suggestions(like: movie, limit: limit)) }
            }
            var lists = Array(repeating: [MediaItem](), count: alike.count)
            for await (index, list) in group { lists[index] = list }
            return lists
        }
        return Self.inTurn(lists, leavingOut: movies, limit: limit)
    }

    /// How many of a collection's movies its suggestions are found from (mine).
    static let collectionSuggestionSources = 3

    /// The first of each of `lists`, then the second of each, and so on, each item once, by TMDb ID where
    /// it has one and else by its own, leaving out `own` the same way, up to `limit`.
    public static func inTurn(_ lists: [[MediaItem]], leavingOut own: [MediaItem], limit: Int) -> [MediaItem] {
        var seen = Set(own.map(identity(of:)))
        var taken: [MediaItem] = []
        let longest = lists.map(\.count).max() ?? 0
        for index in 0..<longest {
            for list in lists where index < list.count && taken.count < limit {
                let item = list[index]
                if seen.insert(identity(of: item)).inserted { taken.append(item) }
            }
        }
        return taken
    }

    /// What tells one title from another across the server and Seerr: its TMDb ID and kind where it has
    /// one, else its own identifier.
    private static func identity(of item: MediaItem) -> String {
        guard let tmdbID = item.tmdbID else { return item.id }
        // TMDb numbers movies, shows and collections apart.
        return switch item.kind {
        case .series: "tv-\(tmdbID)"
        case .boxSet: "collection-\(tmdbID)"
        default: "movie-\(tmdbID)"
        }
    }

    // MARK: Its page

    /// A collection's page, below its full-screen card (`MovieRequestViewModel.page`), from Seerr: the
    /// card takes on the collection as
    /// Seerr describes it, with its movies' genres; About has its overview; "Movies in the Collection" its
    /// movies in release order (`MediaDetailViewModel.collectionItems`), each the server's own where the
    /// profile can see it there, which plays and shows where they got to, else Seerr's, which can be
    /// requested on its own; and the facts, how many there are and the years they came out in. TMDb has
    /// no logos for collections, so it's titled by name. Related is Seerr's suggestions like its first
    /// movies (`suggestions(likeCollectionOf:limit:)`). It asks Seerr as it's made, once for the card and
    /// the movies, so a page built ahead has them as it opens.
    ///
    /// - Parameter userDataUpdates: where the profile got to in what they've played here, for the cards
    ///   of the movies on the server.
    func collectionPage(for card: MediaCardViewModel, userDataUpdates: UserDataUpdates? = nil) -> MediaDetailViewModel {
        let collection = card.item
        let finding = Task { try await self.collection(collection) }
        let serverImages = sessionManager.state.session.map { JellyfinImageResolver(server: $0.server) }
        return MediaDetailViewModel(
            card: card,
            loadDetails: {
                let found = try await finding.value
                card.item = found.item
                return MediaItemDetails()
            },
            loadSimilar: { [weak self] in
                guard let self else { return [] }
                return await suggestions(likeCollectionOf: (try? await finding.value.movies) ?? [])
            },
            loadCollectionItems: { try await finding.value.movies },
            images: serverImages.map { images(alongside: $0) } ?? images,
            userDataUpdates: userDataUpdates,
            requestUpdates: updates,
            describe: { SeerrFailure.message(for: $0, activity: "finding this collection") }
        )
    }

    // MARK: Requesting

    /// What asking for some of a collection's movies came to: those Seerr took, and those it didn't, with
    /// why, for an alert to tell honestly, as a movie's failed request is.
    public struct CollectionRequestOutcome {
        /// The movies Seerr took a request for, or had one for already, in the order asked.
        public let requested: [MediaItem]
        /// The movies it didn't, in the order asked, with why.
        public let failures: [(movie: MediaItem, error: any Error)]

        /// Whether any of them failed, for an alert to say so.
        public var hasFailures: Bool {
            !failures.isEmpty
        }

        /// The alert's title: "Couldn't Request 2 of 5 Movies", or the movie's name for one alone. Nil if
        /// none failed.
        public var failureTitle: String? {
            guard let first = failures.first else { return nil }
            let total = requested.count + failures.count
            if total == 1 { return String(localized: "Couldn't Request \(first.movie.name)") }
            return String(localized: "Couldn't Request \(failures.count) of \(total) Movies")
        }

        /// The alert's message: which movies Seerr didn't take, then why, in Seerr's words, each reason
        /// once. Nil if none failed.
        public var failureMessage: String? {
            guard !failures.isEmpty else { return nil }
            var reasons: [String] = []
            for failure in failures {
                let reason = SeerrFailure.message(for: failure.error, activity: "requesting them")
                if !reasons.contains(reason) { reasons.append(reason) }
            }
            let reason = reasons.joined(separator: " ")
            guard requested.count + failures.count > 1 else { return reason }
            let names = failures.map(\.movie.name).formatted(.list(type: .and))
            let notRequested = failures.count == 1
                ? String(localized: "\(names) wasn't requested.")
                : String(localized: "\(names) weren't requested.")
            return "\(notRequested) \(reason)"
        }
    }

    /// Asks Seerr to add each of `movies`, a collection's, to the server, as the profile, all at once, each
    /// as a movie of its own is asked for (`request(_:options:)`), with the same choices (`options`), as
    /// Seerr's own app asks for a collection: one request per movie. Every card of each one Seerr takes
    /// shows it's asked for (`updates`), and so the collection's posters move along with them. A movie
    /// someone asked for meanwhile counts as requested, and shows where that has got to. Movies on the
    /// server, or not movies, aren't asked for.
    public func request(_ movies: [MediaItem], options: MovieRequestOptions? = nil) async -> CollectionRequestOutcome {
        let asked = movies.filter { !$0.isOnServer && $0.kind == .movie }
        let answers = await withTaskGroup(of: (Int, (any Error)?).self) { group in
            for (index, movie) in asked.enumerated() {
                group.addTask {
                    do {
                        _ = try await self.request(movie, options: options)
                        return (index, nil)
                    } catch SeerrError.alreadyRequested {
                        // Asked for elsewhere meanwhile: shows where that's got to.
                        try? await self.refreshRequestStatus(of: movie)
                        return (index, nil)
                    } catch {
                        return (index, error)
                    }
                }
            }
            var failures: [Int: any Error] = [:]
            for await (index, error) in group {
                failures[index] = error
            }
            return failures
        }
        return CollectionRequestOutcome(
            requested: asked.indices.filter { answers[$0] == nil }.map { asked[$0] },
            failures: asked.indices.compactMap { index in answers[index].map { (asked[index], $0) } }
        )
    }

    /// Of a collection's movies, as `updates` last recorded them (`collection(_:)`), those that can be
    /// asked for now: not on the server, never asked for, or declined, and not left out as adult content
    /// (`withoutAdultContent(_:)`), as the setting is now. Nil until its movies are known.
    func requestableMovies(of collection: MediaItem) -> [MediaItem]? {
        updates.movies(ofCollection: collection.id).map { withoutAdultContent($0) }?.filter { movie in
            guard !movie.isOnServer else { return false }
            let status = updates.status(for: movie) ?? .notRequested
            return status == .notRequested || status == .declined
        }
    }
}

#if DEBUG
extension MovieRequests {
    /// The sample collection as a made-believe Seerr describes it, for UI tests: a sample movie on the
    /// server, then three beyond it, the second asked for (`MediaItem.sampleCollectionMovies`), as
    /// `collection(_:)` gives it, with where asking for each has got to, which `updates` takes on the
    /// first time, so what's been asked for since stays.
    func sampleCollection(_ collection: MediaItem) -> (item: MediaItem, movies: [MediaItem]) {
        if updates.movies(ofCollection: collection.id) == nil {
            updates.record(collection: collection.id, movies: MediaItem.sampleCollectionMovies)
        }
        return (collection, MediaItem.sampleCollectionMovies)
    }

    /// A movie of the sample collection, as a made-believe Seerr describes it: its details name the
    /// collection. Nil for any other.
    func sampleCollectionMovie(_ movie: MediaItem) -> (item: MediaItem, details: MediaItemDetails)? {
        guard MediaItem.sampleCollectionMovies.contains(where: { $0.id == movie.id }) else { return nil }
        return (movie, MediaItemDetails(collection: .sampleCollectionSuggestion))
    }
}
#endif
