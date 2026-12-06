import Foundation
import PortfolioShared
import PortfolioSharedTestSupport
import Testing

@testable import PortfolioSharedSeerrClient

/// Seerr's lists of movies to discover, a page at a time, and its movie genres, as Discover asks for them.
struct SeerrClientDiscoverTests {
    let client = SeerrClient.mocked

    /// Someone signed in to `seerr` with their Jellyfin password.
    func signIn(to seerr: MockSeerrServer) async throws -> SeerrSession {
        let server = try await client.validateServer(at: seerr.url)
        return try await client.signIn(to: server, username: "alex", password: "hunter2")
    }

    func movie(_ id: Int, _ title: String, popularity: Double = 0, trendingRank: Int? = nil, genres: [String] = []) -> MockSeerrServer.Movie {
        var movie = MockSeerrServer.Movie(id: id, title: title)
        movie.popularity = popularity
        movie.trendingRank = trendingRank
        movie.genres = genres
        return movie
    }

    func makeSeerr(version: String = "3.5.2", movies: [MockSeerrServer.Movie]) -> MockSeerrServer {
        MockSeerrServer(version: version, jellyfin: MockJellyfinServer(), movies: movies)
    }

    func request(to seerr: MockSeerrServer, at path: String) throws -> URLRequest {
        try #require(seerr.requests.last { $0.url?.path == "/api/v1/" + path })
    }

    func query(of request: URLRequest) -> [String: String] {
        let items = request.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false)?.queryItems } ?? []
        return items.reduce(into: [:]) { $0[$1.name] = $1.value }
    }

    // MARK: Trending

    @Test func listsTheMoviesTrendingTodayInOrder() async throws {
        let seerr = makeSeerr(movies: [
            movie(1, "Arrival", trendingRank: 2), movie(2, "Dune", trendingRank: 1), movie(3, "Contact"),
        ])
        let session = try await signIn(to: seerr)

        let trending = try await client.trendingMovies(page: 1, session: session)

        #expect(trending.movies.map(\.name) == ["Dune", "Arrival"])
        #expect(trending.movies.allSatisfy { !$0.isOnServer && $0.kind == .movie })
        #expect(trending.movies.map(\.tmdbID) == [2, 1])
        #expect(trending.pageCount == 1)
        #expect(query(of: try request(to: seerr, at: "discover/trending")) == ["page": "1", "mediaType": "movie"])
    }

    @Test func leavesOutTheShowsAndPeopleAnOlderSeerrListsAsTrending() async throws {
        let seerr = makeSeerr(version: "3.3.0", movies: [movie(1, "Arrival", trendingRank: 1)])
        let session = try await signIn(to: seerr)

        let trending = try await client.trendingMovies(page: 1, session: session)

        #expect(trending.movies.map(\.name) == ["Arrival"])
    }

    @Test func leavesOutWhatSeerrHasOnItsServerBlocklistedAndAdultMovies() async throws {
        var available = movie(2, "On Seerr's Server", trendingRank: 1)
        available.mediaStatus = 5
        var partlyAvailable = movie(3, "Partly There", trendingRank: 2)
        partlyAvailable.mediaStatus = 4
        var blocklisted = movie(4, "Blocklisted", trendingRank: 3)
        blocklisted.mediaStatus = 6
        var adult = movie(5, "Adult", trendingRank: 4)
        adult.adult = true
        var requested = movie(6, "Requested", trendingRank: 5)
        requested.mediaStatus = 2
        let seerr = makeSeerr(movies: [available, partlyAvailable, blocklisted, adult, requested])
        let session = try await signIn(to: seerr)

        let trending = try await client.trendingMovies(page: 1, session: session)

        #expect(trending.movies.map(\.name) == ["Requested"])
    }

    // MARK: Popular and genres

    @Test func listsTheMostPopularMoviesAPageAtATime() async throws {
        let movies = (1...45).map { movie($0, "Movie \($0)", popularity: Double($0)) }
        let seerr = makeSeerr(movies: movies)
        let session = try await signIn(to: seerr)

        let first = try await client.popularMovies(page: 1, session: session)
        let third = try await client.popularMovies(page: 3, session: session)

        #expect(first.movies.count == SeerrClient.moviesPerPage)
        #expect(first.movies.first?.name == "Movie 45")
        #expect(third.movies.map(\.name) == ["Movie 5", "Movie 4", "Movie 3", "Movie 2", "Movie 1"])
        #expect(first.pageCount == 3)
        #expect(query(of: try request(to: seerr, at: "discover/movies")) == ["page": "3", "sortBy": "popularity.desc"])
    }

    @Test func listsAGenresMostPopularMoviesByItsTMDbID() async throws {
        let seerr = makeSeerr(movies: [
            movie(1, "Arrival", popularity: 5, genres: ["Science Fiction", "Drama"]),
            movie(2, "Dune", popularity: 9, genres: ["Science Fiction", "Adventure"]),
            movie(3, "Paddington", popularity: 7, genres: ["Comedy", "Family"]),
        ])
        let session = try await signIn(to: seerr)
        let genres = try await client.movieGenres(session: session)
        let scienceFiction = try #require(genres.first { $0.name == "Science Fiction" })

        let listed = try await client.popularMovies(in: scienceFiction, page: 1, session: session)

        #expect(listed.movies.map(\.name) == ["Dune", "Arrival"])
        #expect(query(of: try request(to: seerr, at: "discover/movies"))["genre"] == "878")
    }

    @Test func namesTMDbsMovieGenresByNameWithTheirIDs() async throws {
        let seerr = makeSeerr(movies: [])
        let session = try await signIn(to: seerr)

        let genres = try await client.movieGenres(session: session)

        #expect(genres.first == Genre(id: "28", name: "Action"))
        #expect(genres.map(\.name).contains("Science Fiction"))
        #expect(genres.count == MockSeerrServer.movieGenres.count)
        _ = try request(to: seerr, at: "genres/movie")
    }

    // MARK: Failing

    @Test func saysWhenSeerrHasLetTheSessionGo() async throws {
        let seerr = makeSeerr(movies: [movie(1, "Arrival", trendingRank: 1)])
        let session = try await signIn(to: seerr)
        seerr.expireAllSessions()

        await #expect(throws: SeerrError.signedOut) { try await client.trendingMovies(page: 1, session: session) }
        await #expect(throws: SeerrError.signedOut) { try await client.movieGenres(session: session) }
    }

    @Test func countsNoPagesPastTheLastTMDbGives() async throws {
        // A page more than TMDb gives, which Seerr fails to list.
        let seerr = makeSeerr(movies: (1...(500 * SeerrClient.moviesPerPage + 1)).map { movie($0, "Movie \($0)") })
        let session = try await signIn(to: seerr)

        #expect(try await client.popularMovies(page: 1, session: session).pageCount == 500)
        await #expect(throws: SeerrError.serverError(statusCode: 500)) { try await client.popularMovies(page: 501, session: session) }
    }
}
