import Foundation
import PortfolioShared

// Collections of movies, as TMDb keeps them, such as "The Dark Knight Collection". Checked against Seerr's
// spec (`seerr-api.yml`: `/collection/{collectionId}`, `Collection`, `MovieDetails.collection`) and server
// (`server/routes/collection.ts`, `server/models/Collection.ts`, `server/models/Movie.ts`,
// `server/models/Search.ts`) at v3.5.2, and how its own app shows and requests one
// (`src/components/CollectionDetails`, `src/components/RequestModal/CollectionRequestModal.tsx`): Seerr
// has no request for a collection, so its app asks for each movie picked, one `POST /request` apiece.

extension SeerrClient {
    /// The collection `tmdbID` as Seerr describes it (`GET /collection/{id}`): the collection, as a
    /// poster shows it, marked as not on the server, and its movies, each as a poster shows it, marked as
    /// not on the server, with where asking for it has got to (`MediaItem.requestStatus`), in release
    /// order, those without a release date last. Seerr sorts them by release date and carries its record
    /// of each without its requests, as in any list of movies (`Media.getRelatedMedia`). Blocklisted and
    /// adult movies are left out, as Seerr's app leaves out blocklisted ones for most people.
    ///
    /// The collection's genres are its movies', each once, in the order they first come, named from
    /// `genres` (TMDb's movie genres, as `movieGenres(session:)` lists them), as Seerr's page names them.
    /// Where asking for it has got to is its movies' (`MediaRequest.Status(summing:)`), as Seerr knows
    /// them: it doesn't know which are on the media server someone watches.
    ///
    /// - Throws: `SeerrError.signedOut`, `.unreachable` or `.serverError`, which is 500 for one TMDb
    ///   doesn't have; `CancellationError` if the task is cancelled.
    public func collection(_ tmdbID: Int, genres: [Genre] = [], session: SeerrSession) async throws -> (item: MediaItem, movies: [MediaItem]) {
        let collection = try await value(SeerrAPI.Collection.self, of: request("collection/\(tmdbID)", on: session.server.url), session: session)
        let names = genres.reduce(into: [Int: String]()) { names, genre in
            if let id = Int(genre.id) { names[id] = genre.name }
        }
        let parts = (collection.parts ?? []).filter { $0.adult != true && $0.mediaInfo?.status != SeerrAPI.MediaInfo.blocklisted }
        let movies = parts.map { MediaItem($0, genreNames: names) }
            .enumerated()
            .sorted { first, second in
                switch (first.element.premiereDate, second.element.premiereDate) {
                case let (first?, second?) where first != second: first < second
                case (nil, _?): false
                case (_?, nil): true
                default: first.offset < second.offset
                }
            }
            .map(\.element)
        var genreNames: [String] = []
        for genre in parts.flatMap({ $0.genreIds ?? [] }).compactMap({ names[$0] }) where !genreNames.contains(genre) {
            genreNames.append(genre)
        }
        let item = MediaItem(collection, genres: genreNames, status: MediaRequest.Status(summing: movies.map { $0.requestStatus ?? .notRequested }))
        return (item, movies)
    }
}

extension SeerrAPI {
    /// `Collection`, of `GET /collection/{collectionId}`: TMDb's collection (`TmdbCollection`), with each
    /// of its movies as a `MovieResult` carrying Seerr's record of it (`mapCollection`).
    struct Collection: Decodable {
        let id: Int
        let name: String
        let overview: String?
        let posterPath: String?
        let backdropPath: String?
        /// Its movies, sorted by release date (lodash's `sortBy`, so those without one first).
        let parts: [MovieResult]?
    }

    /// A movie's `collection` in `MovieDetails` (TMDb's `belongs_to_collection`): the collection it's
    /// part of, without its movies.
    struct CollectionSummary: Decodable {
        let id: Int
        let name: String
        let posterPath: String?
        let backdropPath: String?
    }

    /// `CollectionResult`, as a search lists a collection (`mapCollectionResult`): TMDb names it by its
    /// `title` there, not its `name`, and lists none of its movies, so nothing of where asking for them has
    /// got to.
    struct CollectionResult: Decodable {
        let id: Int
        /// "collection".
        let mediaType: String?
        let title: String
        /// In its own language.
        let originalTitle: String?
        let overview: String?
        let posterPath: String?
        let backdropPath: String?
        let adult: Bool?

        /// Whether it's one to offer someone to ask for: it isn't adult, and it has a poster, as a movie
        /// needs (`MovieResult.isOffered`).
        var isOffered: Bool {
            adult != true && nonEmpty(posterPath) != nil
        }
    }
}

extension MediaItem {
    /// The identifier a collection from Seerr has here: its TMDb ID, kept apart from any server's
    /// identifiers and from movies', which TMDb numbers apart.
    static func seerrCollectionID(tmdbID: Int) -> String {
        "seerr-collection-\(tmdbID)"
    }

    /// A collection as Seerr describes it, as a poster shows it, with its movies' `genres`, and where
    /// asking for them has got to (`status`).
    init(_ collection: SeerrAPI.Collection, genres: [String], status: MediaRequest.Status) {
        self.init(
            id: Self.seerrCollectionID(tmdbID: collection.id),
            name: collection.name,
            kind: .boxSet,
            overview: nonEmpty(collection.overview),
            genres: genres,
            images: tmdbImages(poster: collection.posterPath, backdrop: collection.backdropPath),
            primaryImageAspectRatio: tmdbPosterAspectRatio,
            tmdbID: collection.id,
            isOnServer: false,
            requestStatus: status
        )
    }

    /// The collection a movie's details say it's part of, as a poster shows it. Where asking for its movies
    /// has got to isn't known until it's asked for (`SeerrClient.collection(_:genres:session:)`).
    init(_ collection: SeerrAPI.CollectionSummary) {
        self.init(
            id: Self.seerrCollectionID(tmdbID: collection.id),
            name: collection.name,
            kind: .boxSet,
            images: tmdbImages(poster: collection.posterPath, backdrop: collection.backdropPath),
            primaryImageAspectRatio: tmdbPosterAspectRatio,
            tmdbID: collection.id,
            isOnServer: false
        )
    }

    /// A collection a search found, as a poster shows it. Where asking for its movies has got to isn't
    /// known until it's asked for (`SeerrClient.collection(_:genres:session:)`).
    init(_ collection: SeerrAPI.CollectionResult) {
        self.init(
            id: Self.seerrCollectionID(tmdbID: collection.id),
            name: collection.title,
            originalTitle: original(collection.originalTitle, of: collection.title),
            kind: .boxSet,
            overview: nonEmpty(collection.overview),
            images: tmdbImages(poster: collection.posterPath, backdrop: collection.backdropPath),
            primaryImageAspectRatio: tmdbPosterAspectRatio,
            tmdbID: collection.id,
            isOnServer: false
        )
    }
}
