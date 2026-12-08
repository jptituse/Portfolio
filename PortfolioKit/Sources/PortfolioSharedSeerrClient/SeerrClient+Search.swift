import Foundation
import PortfolioShared

extension SeerrClient {
    /// How many pages of what a search finds are asked for at once: as many as Seerr's own web app shows
    /// before it's scrolled (`initialSize` in `useDiscover.ts`), each of TMDb's 20.
    public static let searchPages = 3

    /// The movies, shows and collections of movies whose titles match `term`, the best matches first,
    /// mixed as Seerr finds them (`GET /search`, TMDb's multi search, without adult titles): `pages` of
    /// them, its first `searchPages` unless told, asked all at once, joined in order, each title once,
    /// and how many pages Seerr has (`pageCount`, no more than TMDb gives). Seerr lists them as TMDb does,
    /// so a page can repeat a title an earlier one had.
    ///
    /// Each is as a poster shows it, marked as not on the server, with its genres named from TMDb's
    /// (`movieGenres` for a movie, as `movieGenres(session:)` lists them, `showGenres` for a show, as
    /// `showGenres(session:)` does: TMDb numbers them apart), so they can be filtered by name, and with
    /// whether it's one to offer someone to ask for: a movie not on Seerr's own media server, not
    /// blocklisted, and not adult; a show not all on it (one with some seasons there is, for the rest),
    /// and not blocklisted; a collection not adult; and each with a poster. Each is kept whatever Seerr has
    /// of it, so one on the server can be found there, poster or not. A collection comes as a search lists it (`CollectionResult`), with
    /// neither its movies nor genres, so nothing of where asking for them has got to: describing it is
    /// `collection(_:genres:session:)`'s. What TMDb finds besides, people, is left out, so there can be
    /// fewer than the pages hold, or none. Seerr reads a few forms of `term` as asking for something else, such as
    /// "tmdb:603" for the title with that TMDb ID, which it answers the same on every page.
    ///
    /// Without either kind of genres, Seerr's are asked for alongside the pages and given back, to be kept
    /// for the next search; nil if Seerr couldn't say.
    ///
    /// The term goes as Seerr's own web app sends it (`encodeURIExtraParams` in `useDiscover.ts`): with
    /// all but letters, digits and `-_.~'` percent-encoded, so a "+" isn't read as a space.
    ///
    /// - Throws: `SeerrError.signedOut`, `.unreachable` or `.serverError`, if any page can't be had;
    ///   `CancellationError` if the task is cancelled.
    public func searchTitles(
        matching term: String,
        pages: ClosedRange<Int> = 1...SeerrClient.searchPages,
        movieGenres knownMovies: [Genre]? = nil,
        showGenres knownShows: [Genre]? = nil,
        session: SeerrSession
    ) async throws -> (titles: [(title: MediaItem, isOffered: Bool)], pageCount: Int, movieGenres: [Genre]?, showGenres: [Genre]?) {
        async let askedMovies = knownMovies == nil ? (try? await movieGenres(session: session)) : nil
        async let askedShows = knownShows == nil ? (try? await showGenres(session: session)) : nil
        let answered = try await searchPages(pages, for: term, session: session)
        // Without a count, none past those asked.
        let pageCount = min(answered.compactMap(\.totalPages).max() ?? pages.upperBound, Self.lastPage)
        let movieGenres: [Genre]?
        if let knownMovies { movieGenres = knownMovies } else { movieGenres = await askedMovies }
        let showGenres: [Genre]?
        if let knownShows { showGenres = knownShows } else { showGenres = await askedShows }
        let movieNames = Self.genreNames(movieGenres)
        let showNames = Self.genreNames(showGenres)
        var listed: Set<MediaItem.ID> = []
        let titles = answered.flatMap(\.results)
            .map { found -> (title: MediaItem, isOffered: Bool) in
                switch found {
                case .movie(let movie): (MediaItem(movie, genreNames: movieNames), movie.isOffered)
                case .show(let show): (MediaItem(show, genreNames: showNames), show.isOffered)
                case .collection(let collection): (MediaItem(collection), collection.isOffered)
                }
            }
            .filter { listed.insert($0.title.id).inserted }
        return (titles, pageCount, knownMovies == nil ? movieGenres : nil, knownShows == nil ? showGenres : nil)
    }

    /// `pages` of what Seerr finds for `term`, asked all at once, in order.
    private func searchPages(_ pages: ClosedRange<Int>, for term: String, session: SeerrSession) async throws -> [SeerrAPI.TitlePage] {
        // As they came, read once they're all here.
        let answers = try await withThrowingTaskGroup(of: (page: Int, answer: (data: Data, status: Int)).self) { group in
            for page in pages {
                group.addTask { (page, try await answer(to: searchRequest(for: term, page: page, on: session), session: session)) }
            }
            return try await group.reduce(into: [Int: (data: Data, status: Int)]()) { $0[$1.page] = $1.answer }
        }
        return try pages.compactMap { page in
            try answers[page].map { try Self.decoded(SeerrAPI.TitlePage.self, from: $0) }
        }
    }

    /// TMDb's names for its genres, by its IDs for them.
    private static func genreNames(_ genres: [Genre]?) -> [Int: String] {
        (genres ?? []).reduce(into: [Int: String]()) { names, genre in
            if let id = Int(genre.id) { names[id] = genre.name }
        }
    }

    /// `GET /search` for `term`'s `page`, its query encoded as Seerr's web app encodes it.
    private func searchRequest(for term: String, page: Int, on session: SeerrSession) -> URLRequest {
        var request = request("search", on: session.server.url)
        if let url = request.url, var components = URLComponents(url: url, resolvingAgainstBaseURL: false) {
            components.percentEncodedQueryItems = [
                URLQueryItem(name: "query", value: term.addingPercentEncoding(withAllowedCharacters: Self.queryValueCharacters)),
                URLQueryItem(name: "page", value: String(page)),
            ]
            request.url = components.url
        }
        return request
    }

    /// What's left as it is in a value of a search's query, as `encodeURIComponent` leaves it, but for
    /// "!*()", which Seerr's web app encodes too.
    private static let queryValueCharacters = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_.~'")
}

extension SeerrAPI {
    /// A page of what a search found (`GET /search`): its movies, shows and collections, in order, and how
    /// many pages there are. People, which a search finds too, are left out.
    struct TitlePage: Decodable {
        let results: [Title]
        let totalPages: Int?

        /// A movie, a show or a collection of movies.
        enum Title {
            case movie(MovieResult)
            case show(ShowResult)
            case collection(CollectionResult)
        }

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            results = try container.decode([Listed].self, forKey: .results).compactMap(\.title)
            totalPages = try? container.decodeIfPresent(Int.self, forKey: .totalPages)
        }

        private enum CodingKeys: String, CodingKey {
            case results, totalPages
        }

        /// One of a page's results, if it's a movie, a show or a collection that reads as one.
        private struct Listed: Decodable {
            let title: Title?

            init(from decoder: any Decoder) throws {
                let mediaType = try? decoder.container(keyedBy: CodingKeys.self).decodeIfPresent(String.self, forKey: .mediaType)
                title = switch mediaType {
                case "movie": (try? MovieResult(from: decoder)).map(Title.movie)
                case "tv": (try? ShowResult(from: decoder)).map(Title.show)
                case "collection": (try? CollectionResult(from: decoder)).map(Title.collection)
                default: nil
                }
            }

            private enum CodingKeys: String, CodingKey {
                case mediaType
            }
        }
    }
}
