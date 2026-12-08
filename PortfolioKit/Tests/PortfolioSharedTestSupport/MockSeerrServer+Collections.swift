import Foundation
import Synchronization

/// TMDb's collections of movies, as Seerr's server answers for them (`server/routes/collection.ts`,
/// `server/models/Collection.ts`, `server/models/Movie.ts`, `server/models/Search.ts`): a collection's
/// details, with its movies sorted by release date, each with Seerr's record of it as in any list; the
/// collection a movie's details say it's part of; and the collections a search finds.
extension MockSeerrServer {
    /// A collection of movies as TMDb has it.
    public struct Collection: Sendable {
        /// Its TMDb ID, numbered apart from movies'.
        public var id: Int
        public var name: String
        public var overview: String?
        public var posterPath: String?
        public var backdropPath: String?
        /// Its movies, by their TMDb IDs: the server's `movies`.
        public var movieIDs: [Int]

        public init(id: Int, name: String, movieIDs: [Int], posterPath: String? = Movie.poster, backdropPath: String? = nil) {
            self.id = id
            self.name = name
            self.movieIDs = movieIDs
            self.posterPath = posterPath
            self.backdropPath = backdropPath
        }
    }

    /// TMDb's collections, as Seerr finds them: none unless a test says.
    public var collections: [Collection] {
        get { collectionStore.withLock { $0 } }
        set { collectionStore.withLock { $0 = newValue } }
    }

    /// `GET /collection/{id}`: `Collection`, its movies (`parts`) sorted by release date as lodash's
    /// `sortBy` sorts them, those without one first, each a `MovieResult` with Seerr's record of it, without
    /// its requests. Seerr fails one TMDb doesn't have with a 500.
    func collectionDetails(_ id: String) -> Response {
        guard let collection = collections.first(where: { String($0.id) == id }) else {
            return Response(status: 500, json: ["message": "Unable to retrieve collection."])
        }
        let parts = collection.movieIDs.compactMap { id in movies.first { $0.id == id } }
            .sorted { ($0.releaseDate ?? "") < ($1.releaseDate ?? "") }
            .map(resultJSON)
        var json: [String: Any] = [
            "id": collection.id,
            "name": collection.name,
            "posterPath": collection.posterPath ?? NSNull(),
            "backdropPath": collection.backdropPath ?? NSNull(),
            "parts": parts,
        ]
        json["overview"] = collection.overview
        return Response(status: 200, json: json)
    }

    /// A movie's `collection` in its details, as TMDb's `belongs_to_collection` gives it: the first
    /// collection it's in, without its movies; nil for one in none.
    func collectionJSON(of movie: Movie) -> [String: Any]? {
        collections.first { $0.movieIDs.contains(movie.id) }.map { collection in
            [
                "id": collection.id,
                "name": collection.name,
                "posterPath": collection.posterPath ?? NSNull(),
                "backdropPath": collection.backdropPath ?? NSNull(),
            ]
        }
    }

    /// The collections whose names contain `query`, ignoring case and accents, as a search lists them:
    /// `CollectionResult`, which names one by its `title`, each as popular as its most popular movie, for
    /// the search to mix them in.
    func collectionResults(matching query: String) -> [(popularity: Double, json: [String: Any])] {
        let movies = self.movies
        return collections.filter { $0.name.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil }.map { collection in
            let popularity = movies.filter { collection.movieIDs.contains($0.id) }.map(\.popularity).max() ?? 0
            let json: [String: Any] = [
                "id": collection.id,
                "mediaType": "collection",
                "title": collection.name,
                "originalTitle": collection.name,
                "adult": false,
                "overview": collection.overview ?? "",
                "originalLanguage": "en",
                "posterPath": collection.posterPath ?? NSNull(),
                "backdropPath": collection.backdropPath ?? NSNull(),
            ]
            return (popularity, json)
        }
    }
}
