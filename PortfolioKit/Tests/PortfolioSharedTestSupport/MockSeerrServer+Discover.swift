import Foundation

/// Seerr's lists of movies to discover, as `server/routes/discover.ts` and `server/routes/index.ts` answer
/// them, from TMDb's: the most popular (`/discover/movies`, by `popularity`, only a `genre`'s if asked),
/// those trending today (`/discover/trending`, by `trendingRank`), and TMDb's movie and TV genres
/// (`/genres/movie`, `/genres/tv`). Each lists
/// 20 to a page, as TMDb does, and Seerr adds what it knows of each movie, as it does to any list.
extension MockSeerrServer {
    /// TMDb's movie genres, by name, with TMDb's IDs for them.
    public static let movieGenres: [(id: Int, name: String)] = [
        (28, "Action"), (12, "Adventure"), (16, "Animation"), (35, "Comedy"), (80, "Crime"), (99, "Documentary"),
        (18, "Drama"), (10751, "Family"), (14, "Fantasy"), (36, "History"), (27, "Horror"), (10402, "Music"),
        (9648, "Mystery"), (10749, "Romance"), (878, "Science Fiction"), (10770, "TV Movie"), (53, "Thriller"),
        (10752, "War"), (37, "Western"),
    ]

    /// TMDb's ID for a movie genre, by name.
    public static func movieGenreID(_ name: String) -> Int? {
        movieGenres.first { $0.name == name }?.id
    }

    /// TMDb's TV genres, by name, with TMDb's IDs for them: apart from movies', some of them the same.
    public static let showGenres: [(id: Int, name: String)] = [
        (10759, "Action & Adventure"), (16, "Animation"), (35, "Comedy"), (80, "Crime"), (99, "Documentary"),
        (18, "Drama"), (10751, "Family"), (10762, "Kids"), (9648, "Mystery"), (10763, "News"), (10764, "Reality"),
        (10765, "Sci-Fi & Fantasy"), (10766, "Soap"), (10767, "Talk"), (10768, "War & Politics"), (37, "Western"),
    ]

    /// TMDb's ID for a TV genre, by name.
    public static func showGenreID(_ name: String) -> Int? {
        showGenres.first { $0.name == name }?.id
    }

    /// How many movies TMDb lists to a page.
    static let moviesPerPage = 20

    func discover(_ parts: [String], _ request: URLRequest) -> Response {
        let query = queryItems(of: request)
        switch parts.dropFirst().joined(separator: "/") {
        case "movie" where parts.first == "genres":
            return Response(status: 200, json: Self.movieGenres.map { ["id": $0.id, "name": $0.name] as [String: Any] })
        case "tv" where parts.first == "genres":
            return Response(status: 200, json: Self.showGenres.map { ["id": $0.id, "name": $0.name] as [String: Any] })
        case "movies":
            var listed = movies.filter { !$0.adult }
            if let genre = query["genre"] {
                let name = Self.movieGenres.first { String($0.id) == genre }?.name
                listed = listed.filter { movie in name.map(movie.genres.contains) ?? false }
            }
            return page(of: listed.sorted { $0.popularity > $1.popularity }, query)
        case "trending":
            let listed = movies.filter { $0.trendingRank != nil }.sorted { ($0.trendingRank ?? 0) < ($1.trendingRank ?? 0) }
            if takesTrendingMediaType, query["mediaType"] == "movie" { return page(of: listed, query) }
            // What's trending of every kind: before 3.4, Seerr took no `mediaType`.
            return page(of: listed, query, leading: [
                ["id": 1399, "mediaType": "tv", "name": "A Show", "firstAirDate": "2011-04-17", "posterPath": NSNull()],
                ["id": 287, "mediaType": "person", "name": "Someone", "profilePath": NSNull()],
            ])
        default:
            return Response(status: 404, json: ["message": "not found"])
        }
    }

    /// Whether this version of Seerr lists only movies trending when asked (`mediaType=movie`): since 3.4.
    private var takesTrendingMediaType: Bool {
        let parts = version.split(separator: ".").compactMap { Int($0) }
        return (parts.first ?? 0, parts.dropFirst().first ?? 0) >= (3, 4)
    }

    /// The page of `listed` the request asks for, as Seerr sends one, with `leading` first among its
    /// results. TMDb gives none past its 500th page, and Seerr fails with it.
    private func page(of listed: [Movie], _ query: [String: String], leading: [[String: Any]] = []) -> Response {
        let page = max(1, Int(query["page"] ?? "") ?? 1)
        guard page <= 500 else { return Response(status: 500, json: ["message": "Unable to retrieve movies."]) }
        let results = listed.dropFirst((page - 1) * Self.moviesPerPage).prefix(Self.moviesPerPage).map(resultJSON)
        return Response(status: 200, json: [
            "page": page,
            "totalPages": (listed.count + Self.moviesPerPage - 1) / Self.moviesPerPage,
            "totalResults": listed.count,
            "results": (page == 1 ? leading : []) + results,
        ] as [String: Any])
    }

    private func queryItems(of request: URLRequest) -> [String: String] {
        let items = request.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false)?.queryItems } ?? []
        return items.reduce(into: [:]) { $0[$1.name] = $1.value }
    }
}
