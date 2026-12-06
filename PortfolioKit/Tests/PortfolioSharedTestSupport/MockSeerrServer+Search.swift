import Foundation

/// Seerr's search, as `server/routes/search.ts` answers it, from TMDb's multi search (`/search/multi`,
/// without adult titles): the shows, movies and people whose names contain the query, ignoring case and
/// accents, a movie by any title TMDb knows it by (`Movie.alternativeTitles`), all mixed together, the most
/// popular first, as TMDb mixes them, 20 to a page, with what Seerr knows of each movie, as it adds to any
/// list. Someone is as popular as the most popular movie they're in. A page past the last has nothing on
/// it, as TMDb answers. A query of the form "tmdb:603" finds the movie with that TMDb ID, on whichever page
/// is asked, as Seerr's own search answers it (`server/lib/search.ts`).
extension MockSeerrServer {
    func search(_ request: URLRequest) -> Response {
        let items = request.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false)?.queryItems } ?? []
        // Seerr checks each request against its spec, which requires the query.
        guard let query = items.first(where: { $0.name == "query" })?.value else {
            return Response(status: 400, json: ["message": "request/query must have required property 'query'"])
        }
        if query.lowercased().hasPrefix("tmdb:"), let id = Int(query.dropFirst("tmdb:".count)) {
            let found = movies.filter { $0.id == id }.map(resultJSON)
            return Response(status: 200, json: ["page": 1, "totalPages": 1, "totalResults": found.count, "results": found] as [String: Any])
        }
        let page = max(1, Int(items.first { $0.name == "page" }?.value ?? "") ?? 1)
        let movies = self.movies.filter { !$0.adult }
        let shows = self.shows.filter { Self.name($0.name, contains: query) }.map { ($0.popularity, showResultJSON($0)) }
        let titles = movies.filter { movie in ([movie.title] + movie.alternativeTitles).contains { Self.name($0, contains: query) } }
            .map { ($0.popularity, resultJSON($0)) }
        var named: Set<String> = []
        let people = movies.flatMap { $0.cast + [$0.director].compactMap(\.self) }
            .filter { Self.name($0, contains: query) && named.insert($0).inserted }
            .enumerated()
            .map { index, name in
                let popularity = movies.filter { $0.cast.contains(name) || $0.director == name }.map(\.popularity).max() ?? 0
                let json: [String: Any] = ["id": 5000 + index, "mediaType": "person", "name": name, "adult": false, "profilePath": NSNull(), "knownFor": []]
                return (popularity, json)
            }
        // The most popular first, and in the order above where they're as popular.
        let found = (shows + titles + people).enumerated()
            .sorted { ($0.element.0, -$0.offset) > ($1.element.0, -$1.offset) }
            .map(\.element.1)
        let perPage = Self.moviesPerPage
        return Response(status: 200, json: [
            "page": page,
            "totalPages": max(1, (found.count + perPage - 1) / perPage),
            "totalResults": found.count,
            "results": Array(found.dropFirst((page - 1) * perPage).prefix(perPage)),
        ] as [String: Any])
    }

    /// `TvResult`, as Seerr lists a show.
    private func showResultJSON(_ show: Show) -> [String: Any] {
        var json: [String: Any] = [
            "id": show.id,
            "mediaType": "tv",
            "name": show.name,
            "originalName": show.name,
            "genreIds": show.genres.compactMap { Self.movieGenreID($0) },
            "popularity": show.popularity,
            "posterPath": show.posterPath ?? NSNull(),
            "backdropPath": show.backdropPath ?? NSNull(),
            "originCountry": ["US"],
        ]
        json["overview"] = show.overview ?? ""
        json["firstAirDate"] = show.firstAirDate ?? ""
        return json
    }

    private static func name(_ name: String, contains query: String) -> Bool {
        name.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil
    }
}
