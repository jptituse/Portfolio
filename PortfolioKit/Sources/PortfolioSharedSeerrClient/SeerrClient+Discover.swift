import Foundation
import PortfolioShared

extension SeerrClient {
    /// How many movies Seerr lists to a page of each of its lists of movies to discover: TMDb's 20, all
    /// but the last page.
    public static let moviesPerPage = 20
    /// The furthest page TMDb gives of a list. It turns away any further, and Seerr fails with it, though
    /// it may say a list has more.
    static let lastPage = 500

    /// A page of the movies trending today (`GET /discover/trending`, with `mediaType=movie`, which
    /// Seerr has taken since 3.2; TMDb's `/trending/movie/day`), and how many pages there are.
    ///
    /// Each is as a poster shows it, marked as not on the server, leaving out what Seerr has on its own
    /// media server, has blocklisted, and adult ones, so a page can have fewer than `moviesPerPage`. An
    /// older Seerr lists shows and people among them, which are left out too.
    ///
    /// - Parameter page: which page, from 1.
    /// - Throws: `SeerrError.signedOut`, `.unreachable` or `.serverError`; `CancellationError` if the
    ///   task is cancelled.
    public func trendingMovies(page: Int, session: SeerrSession) async throws -> (movies: [MediaItem], pageCount: Int) {
        try await moviePage("discover/trending", query: Self.trendingQuery, page: page, session: session)
    }

    /// A page of the movies trending today, in Seerr's rank order, as `trendingMovies(page:session:)`
    /// lists them, but each of them, whatever Seerr has of it, with whether it's one to offer someone to
    /// ask for: not on Seerr's own media server, not blocklisted, and not adult. For Home's Top 10 Movies,
    /// where one on the server is the server's.
    ///
    /// - Parameter genreNames: TMDb's movie genres' names, by ID (`movieGenres(session:)`), which name each
    ///   movie's, as Home ranks its rows by their genres; none named without.
    /// - Throws: as `trendingMovies(page:session:)`.
    public func rankedTrendingMovies(page: Int, genreNames: [Int: String] = [:], session: SeerrSession) async throws -> (titles: [(title: MediaItem, isOffered: Bool)], pageCount: Int) {
        let listed = try await listedPage("discover/trending", query: Self.trendingQuery, page: page, session: session)
        return (listed.results.map { (MediaItem($0, genreNames: genreNames), $0.isOffered) }, listed.pageCount)
    }

    /// A page of the shows trending today, in Seerr's rank order (`GET /discover/trending`, with
    /// `mediaType=tv`, which Seerr has taken since 3.2; TMDb's `/trending/tv/day`), and how many pages
    /// there are: each of them as a poster shows it, marked as not on the server, whatever Seerr has of
    /// it, with whether it's one to offer someone to ask for (`SeerrAPI.ShowResult.isOffered`: Seerr
    /// hasn't all of it on its own media server, and hasn't blocklisted it; one with some of its seasons
    /// there is, for the rest). For Home's Top 10 Shows, where one on the server is the server's. An
    /// older Seerr lists movies and people among them, which are left out, so a page can have fewer
    /// than `moviesPerPage`.
    ///
    /// - Parameter genreNames: TMDb's TV genres' names, by ID (`showGenres(session:)`), as for
    ///   `rankedTrendingMovies(page:genreNames:session:)`.
    /// - Throws: as `trendingMovies(page:session:)`.
    public func rankedTrendingShows(page: Int, genreNames: [Int: String] = [:], session: SeerrSession) async throws -> (titles: [(title: MediaItem, isOffered: Bool)], pageCount: Int) {
        let query = [URLQueryItem(name: "page", value: String(page)), URLQueryItem(name: "mediaType", value: "tv")]
        let listed = try await value(SeerrAPI.ShowPage.self, of: request("discover/trending", on: session.server.url, query: query), session: session)
        return (listed.results.map { (MediaItem($0, genreNames: genreNames), $0.isOffered) }, min(listed.totalPages ?? page, Self.lastPage))
    }

    /// Only movies, which Seerr has taken since 3.2.
    private static let trendingQuery = [URLQueryItem(name: "mediaType", value: "movie")]

    /// A page of the most popular movies, only `genre`'s if given (`GET /discover/movies`, with
    /// `sortBy=popularity.desc`, its default, and `genre`, TMDb's ID for it), and how many pages there
    /// are, as `trendingMovies(page:session:)`. Seerr leaves out movies in languages other than the one
    /// set for discovering in it, if one is.
    ///
    /// - Throws: as `trendingMovies(page:session:)`.
    ///
    /// - Parameter genreNames: TMDb's movie genres' names, by ID, as for
    ///   `rankedTrendingMovies(page:genreNames:session:)`.
    public func popularMovies(in genre: Genre? = nil, page: Int, genreNames: [Int: String] = [:], session: SeerrSession) async throws -> (movies: [MediaItem], pageCount: Int) {
        var query = [URLQueryItem(name: "sortBy", value: "popularity.desc")]
        if let genre { query.append(URLQueryItem(name: "genre", value: genre.id)) }
        return try await moviePage("discover/movies", query: query, page: page, genreNames: genreNames, session: session)
    }

    /// A page of the most popular shows (`GET /discover/tv`, with `sortBy=popularity.desc`, its default;
    /// TMDb's `/discover/tv`), and how many pages there are: each as a poster shows it, marked as not on
    /// the server, leaving out those Seerr wouldn't offer (`SeerrAPI.ShowResult.isOffered`: those it has
    /// all of on its own media server, and those it has blocklisted), so a page can have fewer than
    /// `moviesPerPage`. Seerr leaves out shows in languages other than the one set for discovering in it,
    /// if one is. Checked against Seerr's route (`server/routes/discover.ts`) and spec at v3.5.2: `page`
    /// is always sent, since the route hands TMDb `Number(req.query.page)`, and `language` never is, as it
    /// filters by original language.
    ///
    /// - Throws: as `trendingMovies(page:session:)`.
    ///
    /// - Parameter genreNames: TMDb's TV genres' names, by ID, as for
    ///   `rankedTrendingShows(page:genreNames:session:)`.
    public func popularShows(page: Int, genreNames: [Int: String] = [:], session: SeerrSession) async throws -> (shows: [MediaItem], pageCount: Int) {
        let query = [URLQueryItem(name: "page", value: String(page)), URLQueryItem(name: "sortBy", value: "popularity.desc")]
        let listed = try await value(SeerrAPI.ShowPage.self, of: request("discover/tv", on: session.server.url, query: query), session: session)
        return (listed.results.filter(\.isOffered).map { MediaItem($0, genreNames: genreNames) }, min(listed.totalPages ?? page, Self.lastPage))
    }

    /// TMDb's movie genres, by name, as Seerr lists them (`GET /genres/movie`), for
    /// `popularMovies(in:page:session:)`: each identified by TMDb's ID for it.
    ///
    /// - Throws: as `trendingMovies(page:session:)`.
    public func movieGenres(session: SeerrSession) async throws -> [Genre] {
        let genres = try await value([SeerrAPI.Genre].self, of: request("genres/movie", on: session.server.url), session: session)
        return genres.compactMap { genre in
            guard let name = genre.name, !name.isEmpty else { return nil }
            return Genre(id: String(genre.id), name: name)
        }
    }

    /// A page of one of Seerr's lists of movies at `path`, asked with `query`: those to offer.
    private func moviePage(_ path: String, query: [URLQueryItem], page: Int, genreNames: [Int: String] = [:], session: SeerrSession) async throws -> (movies: [MediaItem], pageCount: Int) {
        let listed = try await listedPage(path, query: query, page: page, session: session)
        return (listed.results.filter(\.isOffered).map { MediaItem($0, genreNames: genreNames) }, listed.pageCount)
    }

    /// A page of one of Seerr's lists of movies at `path`, asked with `query`, every movie on it.
    private func listedPage(_ path: String, query: [URLQueryItem], page: Int, session: SeerrSession) async throws -> (results: [SeerrAPI.MovieResult], pageCount: Int) {
        let request = request(path, on: session.server.url, query: [URLQueryItem(name: "page", value: String(page))] + query)
        let listed = try await value(SeerrAPI.MoviePage.self, of: request, session: session)
        return (listed.results, min(listed.totalPages ?? page, Self.lastPage))
    }
}

extension SeerrAPI {
    /// A page of one of Seerr's lists of movies to discover: `GET /discover/movies` and `/discover/trending`,
    /// which also say which page it is and how many results there are.
    struct MoviePage: Decodable {
        let totalPages: Int?
        /// Its movies. A result that isn't one is left out: an older Seerr's trending, which takes no
        /// `mediaType` before 3.2, lists shows and people (`TvResult`, `PersonResult`) among them.
        let results: [MovieResult]

        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            totalPages = try? container.decodeIfPresent(Int.self, forKey: .totalPages)
            results = try container.decode([Listed].self, forKey: .results).compactMap(\.movie)
        }

        private enum CodingKeys: String, CodingKey {
            case totalPages, results
        }

        /// One of a list's results, if it's a movie that reads as one.
        private struct Listed: Decodable {
            let movie: MovieResult?

            init(from decoder: any Decoder) throws {
                let mediaType = try? decoder.container(keyedBy: CodingKeys.self).decodeIfPresent(String.self, forKey: .mediaType)
                movie = mediaType == nil || mediaType == "movie" ? try? MovieResult(from: decoder) : nil
            }

            private enum CodingKeys: String, CodingKey {
                case mediaType
            }
        }
    }

    /// `Genre`, as `GET /genres/movie` lists them: TMDb's.
    struct Genre: Decodable {
        let id: Int
        let name: String?
    }
}

extension SeerrAPI.MovieResult {
    /// Whether it's one to offer someone to ask for: Seerr hasn't seen it on its own media server, hasn't
    /// blocklisted it, it isn't adult, and it has a poster (the owner's call: a title without one is seldom
    /// more than an odd release, and its card would show only a placeholder). One requested already is,
    /// for its card to say where that's got to.
    var isOffered: Bool {
        adult != true && ![SeerrAPI.MediaInfo.available, SeerrAPI.MediaInfo.partiallyAvailable, SeerrAPI.MediaInfo.blocklisted].contains(mediaInfo?.status)
            && nonEmpty(posterPath) != nil
    }
}
