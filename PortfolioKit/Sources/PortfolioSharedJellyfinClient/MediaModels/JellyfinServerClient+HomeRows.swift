import Foundation
import Get
import JellyfinAPI
import PortfolioShared

/// One of Home's rows after Continue Watching as Portfolio's plugin ranks and places them for someone
/// (`GET /Portfolio/Home/Rows`): what it is, which the app titles it by, and its titles, the server's as the
/// server describes them to apps, and Seerr's as Seerr's lists describe them.
public struct ServerHomeRow: Sendable {
    /// Where it comes from, as the app's own rows (`HomeViewModel.RowSource`), which says how it's titled.
    public enum Kind: String, Sendable {
        case tailoredForYou = "TailoredForYou"
        case topMovies = "TopMovies"
        case topShows = "TopShows"
        case recommendation = "Recommendation"
        case latest = "Latest"
        case favorites = "Favorites"
        case genreMovies = "GenreMovies"
        case genreShows = "GenreShows"
        case person = "Person"
        case popularMoviesToRequest = "PopularMoviesToRequest"
        case popularShowsToRequest = "PopularShowsToRequest"
        case popularGenreMoviesToRequest = "PopularGenreMoviesToRequest"
        case collection = "Collection"
    }

    /// Why a recommendation's or a person's movies are in it.
    public enum Reason: String, Sendable {
        case watched = "Watched"
        case liked = "Liked"
        case directedBy = "DirectedBy"
        case starring = "Starring"
    }

    /// A title in it.
    public enum Title: Sendable {
        /// One on the server.
        case item(MediaItem)
        /// One beyond it, as Seerr's lists describe it, in JSON: a movie's `MovieResult`, or a show's
        /// `TvResult`, which the request service's client reads.
        case requestable(json: Data, isShow: Bool)
    }

    /// Its identifier, the very one the app gives the same row (`RelatedMediaGroup.ID`).
    public let id: String
    public let kind: Kind
    /// The name it's titled by: the genre's, the person's, the library's, the movie a recommendation is
    /// like, or the collection's; none where its kind alone titles it.
    public let name: String?
    public let reason: Reason?
    /// A collection's row's collection.
    public let collection: MediaItem?
    public let titles: [Title]

    public init(id: String, kind: Kind, name: String? = nil, reason: Reason? = nil, collection: MediaItem? = nil, titles: [Title]) {
        self.id = id
        self.kind = kind
        self.name = name
        self.reason = reason
        self.collection = collection
        self.titles = titles
    }
}

/// Part of someone's Home rows from Portfolio's plugin, and whether it has more after them.
public struct ServerHomeRows: Sendable {
    public let rows: [ServerHomeRow]
    public let hasMore: Bool
}

extension JellyfinServerClient {
    /// What Portfolio's plugin lists in `/Portfolio/Info` when it ranks and places Home's rows for each
    /// person on the server.
    public static let homeRowsFeature = "HomeRows"

    /// Part of the profile's Home rows after Continue Watching, as Portfolio's plugin ranks and places them
    /// (`GET /Portfolio/Home/Rows`): `limit` of them from `startIndex`, with or without Seerr's titles and
    /// rows (`usesSeerr`), and with adult content among Seerr's titles left out or not. The plugin keeps
    /// them, and makes them again as the library and what the profile watched change.
    ///
    /// A row of a kind this app doesn't know, as a newer plugin may send, is left out, and so is a title
    /// it can't read.
    ///
    /// - Throws: `JellyfinError.serverError` with 404 where the server has no such plugin, or it's off,
    ///   and as any of the server's answers.
    public func homeRows(
        for session: UserSession,
        from startIndex: Int,
        limit: Int,
        usesSeerr: Bool,
        hidesAdultContent: Bool
    ) async throws -> ServerHomeRows {
        let request = Request<HomeRowsAnswer>(
            path: "/Portfolio/Home/Rows",
            query: [
                ("startIndex", String(startIndex)),
                ("limit", String(limit)),
                ("seerr", usesSeerr ? "true" : "false"),
                ("hidesAdultContent", hidesAdultContent ? "true" : "false"),
            ]
        )
        let answer = try await perform(.request) {
            try await makeClient(url: session.server.url, accessToken: session.accessToken).send(request).value
        }
        return ServerHomeRows(rows: (answer.rows ?? []).compactMap(ServerHomeRow.init), hasMore: answer.hasMore ?? false)
    }

    /// `GET /Portfolio/Home/Rows`' answer, in the plugin's names (Jellyfin's, in PascalCase).
    fileprivate struct HomeRowsAnswer: Decodable {
        let rows: [Row]?
        let hasMore: Bool?

        struct Row: Decodable {
            let id: String?
            let kind: String?
            let name: String?
            let reason: String?
            let collection: BaseItemDto?
            let items: [Entry]?

            enum CodingKeys: String, CodingKey {
                case id = "Id"
                case kind = "Kind"
                case name = "Name"
                case reason = "Reason"
                case collection = "Collection"
                case items = "Items"
            }
        }

        /// One of a row's titles: the server's item, or Seerr's description of one beyond it, as JSON in a
        /// string, so it's read exactly as Seerr wrote it.
        struct Entry: Decodable {
            let item: BaseItemDto?
            let seerr: String?
            let seerrKind: String?
            /// Whether the item is a show listed for a season just added to it (`MediaItem.hasNewSeason`).
            let hasNewSeason: Bool?

            enum CodingKeys: String, CodingKey {
                case item = "Item"
                case seerr = "Seerr"
                case seerrKind = "SeerrKind"
                case hasNewSeason = "HasNewSeason"
            }
        }

        enum CodingKeys: String, CodingKey {
            case rows = "Rows"
            case hasMore = "HasMore"
        }
    }
}

extension ServerHomeRow {
    fileprivate init?(_ row: JellyfinServerClient.HomeRowsAnswer.Row) {
        guard let id = row.id, let kind = row.kind.flatMap(Kind.init(rawValue:)) else { return nil }
        let titles: [Title] = (row.items ?? []).compactMap { entry in
            if let item = entry.item { return MediaItem(item, hasNewSeason: entry.hasNewSeason ?? false).map(Title.item) }
            guard let seerr = entry.seerr, let kind = entry.seerrKind else { return nil }
            switch kind {
            case "Movie": return .requestable(json: Data(seerr.utf8), isShow: false)
            case "Show": return .requestable(json: Data(seerr.utf8), isShow: true)
            default: return nil
            }
        }
        self.init(
            id: id,
            kind: kind,
            name: row.name,
            reason: row.reason.flatMap(Reason.init(rawValue:)),
            collection: row.collection.flatMap(MediaItem.init),
            titles: titles
        )
    }
}
