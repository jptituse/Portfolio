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
        // Before 3.2, Seerr took no `mediaType`.
        let seerr = makeSeerr(version: "3.1.0", movies: [movie(1, "Arrival", trendingRank: 2)])
        seerr.shows = [show(1399, "A Show", trendingRank: 1)]
        let session = try await signIn(to: seerr)

        let trending = try await client.trendingMovies(page: 1, session: session)

        #expect(trending.movies.map(\.name) == ["Arrival"])
    }

    func show(_ id: Int, _ name: String, trendingRank: Int?, firstAirDate: String? = "2016-07-15") -> MockSeerrServer.Show {
        var show = MockSeerrServer.Show(id: id, name: name, posterPath: "/tv-\(id).jpg", firstAirDate: firstAirDate)
        show.trendingRank = trendingRank
        return show
    }

    @Test func ranksTheShowsTrendingTodayWithWhetherSeerrWouldOfferEach() async throws {
        let seerr = makeSeerr(movies: [movie(1, "Arrival", trendingRank: 1)])
        var available = show(2, "On Seerr's Server", trendingRank: 3)
        available.mediaStatus = 5
        var partlyAvailable = show(3, "Partly There", trendingRank: 4)
        partlyAvailable.mediaStatus = 4
        var blocklisted = show(4, "Blocklisted", trendingRank: 5)
        blocklisted.mediaStatus = 6
        var posterless = show(7, "Without a Poster", trendingRank: 6)
        posterless.posterPath = nil
        seerr.shows = [
            show(1, "Severance", trendingRank: 2), available, partlyAvailable, blocklisted, show(5, "Stranger Things", trendingRank: 1),
            show(6, "Not Trending", trendingRank: nil), posterless,
        ]
        let session = try await signIn(to: seerr)

        let trending = try await client.rankedTrendingShows(page: 1, session: session)

        // Only shows, every one, in rank order: TMDb numbers them apart from movies. One without a
        // poster isn't offered.
        #expect(trending.titles.map { $0.title.name } == ["Stranger Things", "Severance", "On Seerr's Server", "Partly There", "Blocklisted", "Without a Poster"])
        #expect(trending.titles.map { $0.isOffered } == [true, true, false, true, false, false])
        #expect(trending.titles.allSatisfy { !$0.title.isOnServer && $0.title.kind == .series })
        #expect(trending.titles.map { $0.title.id } == ["seerr-tv-5", "seerr-tv-1", "seerr-tv-2", "seerr-tv-3", "seerr-tv-4", "seerr-tv-7"])
        #expect(trending.titles[3].title.requestStatus == .partiallyAvailable)
        #expect(trending.titles[0].title.premiereDate != nil)
        #expect(trending.pageCount == 1)
        #expect(query(of: try request(to: seerr, at: "discover/trending")) == ["page": "1", "mediaType": "tv"])
    }

    @Test func listsTheShowsTrendingTodayAPageAtATime() async throws {
        let seerr = makeSeerr(movies: [])
        seerr.shows = (1...25).map { show($0, "Show \($0)", trendingRank: $0) }
        let session = try await signIn(to: seerr)

        let second = try await client.rankedTrendingShows(page: 2, session: session)

        #expect(second.titles.map { $0.title.name } == (21...25).map { "Show \($0)" })
        #expect(second.pageCount == 2)
    }

    @Test func leavesOutTheMoviesAndPeopleAnOlderSeerrListsAsTrendingShows() async throws {
        let seerr = makeSeerr(version: "3.1.0", movies: [movie(1, "Arrival", trendingRank: 1), movie(2, "Dune", trendingRank: 3)])
        seerr.shows = [show(1, "Severance", trendingRank: 2)]
        let session = try await signIn(to: seerr)

        let trending = try await client.rankedTrendingShows(page: 1, session: session)

        #expect(trending.titles.map { $0.title.name } == ["Severance"])
        #expect(trending.titles.first?.title.id == "seerr-tv-1")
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
        var posterless = movie(7, "Without a Poster", trendingRank: 6)
        posterless.posterPath = nil
        let seerr = makeSeerr(movies: [available, partlyAvailable, blocklisted, adult, requested, posterless])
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

    @Test func listsTheMostPopularShowsAPageAtATimeLeavingOutThoseSeerrWouldntOffer() async throws {
        let seerr = makeSeerr(movies: [movie(1, "Arrival", popularity: 99)])
        var shows = (1...25).map { index in
            var show = show(index, "Show \(index)", trendingRank: nil)
            show.popularity = Double(index)
            return show
        }
        shows[24].mediaStatus = 5
        shows[23].mediaStatus = 6
        shows[22].mediaStatus = 4
        seerr.shows = shows
        let session = try await signIn(to: seerr)

        let first = try await client.popularShows(page: 1, session: session)
        let second = try await client.popularShows(page: 2, session: session)

        // Not the one on Seerr's server, nor the one blocklisted; the one partly there is offered.
        #expect(first.shows.map(\.name) == ["Show 23"] + (6...22).reversed().map { "Show \($0)" })
        #expect(first.shows.allSatisfy { !$0.isOnServer && $0.kind == .series })
        #expect(second.shows.map(\.name) == ["Show 5", "Show 4", "Show 3", "Show 2", "Show 1"])
        #expect(first.pageCount == 2)
        #expect(query(of: try request(to: seerr, at: "discover/tv")) == ["page": "2", "sortBy": "popularity.desc"])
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
