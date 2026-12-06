import Foundation
import PortfolioShared
import PortfolioSharedTestSupport
import Testing

@testable import PortfolioSharedSeerrClient

/// Seerr's search, as Search asks it for movies beyond the server.
struct SeerrClientSearchTests {
    let client = SeerrClient.mocked

    /// Someone signed in to `seerr` with their Jellyfin password.
    func signIn(to seerr: MockSeerrServer) async throws -> SeerrSession {
        let server = try await client.validateServer(at: seerr.url)
        return try await client.signIn(to: server, username: "alex", password: "hunter2")
    }

    func movie(_ id: Int, _ title: String, popularity: Double = 0, genres: [String] = []) -> MockSeerrServer.Movie {
        var movie = MockSeerrServer.Movie(id: id, title: title, posterPath: "/\(id).jpg", releaseDate: "2021-09-15")
        movie.popularity = popularity
        movie.genres = genres
        return movie
    }

    func makeSeerr(movies: [MockSeerrServer.Movie]) -> MockSeerrServer {
        MockSeerrServer(jellyfin: MockJellyfinServer(), movies: movies)
    }

    func searchRequests(to seerr: MockSeerrServer) -> [URLRequest] {
        seerr.requests.filter { $0.url?.path == "/api/v1/search" }
    }

    @Test func findsTheMoviesWhoseTitlesMatchTheBestFirst() async throws {
        let seerr = makeSeerr(movies: [
            movie(1, "Dune", popularity: 5), movie(2, "Dune: Part Two", popularity: 9), movie(3, "Arrival"),
        ])
        let session = try await signIn(to: seerr)

        let found = try await client.searchMovies(matching: "dune", session: session).movies.map(\.movie)

        #expect(found.map(\.name) == ["Dune: Part Two", "Dune"])
        #expect(found.map(\.id) == ["seerr-movie-2", "seerr-movie-1"])
        #expect(found.map(\.tmdbID) == [2, 1])
        #expect(found.allSatisfy { !$0.isOnServer && $0.kind == .movie })
        #expect(found[0].images[.primary] == "/2.jpg")
        #expect(found[0].productionYear == 2021)
    }

    @Test func findsAMovieByAnotherTitleTMDbKnowsItBy() async throws {
        var seven = movie(807, "Se7en")
        seven.alternativeTitles = ["Seven"]
        let seerr = makeSeerr(movies: [seven])
        let session = try await signIn(to: seerr)

        let found = try await client.searchMovies(matching: "seven", session: session).movies

        #expect(found.map(\.movie.name) == ["Se7en"])
    }

    @Test func keepsOnlyTheMoviesAmongTheShowsAndPeopleItFinds() async throws {
        var dune = movie(1, "Dune")
        dune.cast = ["Dune Actor"]
        let seerr = makeSeerr(movies: [dune])
        seerr.shows = [MockSeerrServer.Show(id: 900, name: "Dune: Prophecy")]
        let session = try await signIn(to: seerr)

        let found = try await client.searchMovies(matching: "dune", session: session).movies

        #expect(found.map(\.movie.name) == ["Dune"])
    }

    @Test func findsMoviesOnItsSecondAndThirdPagesToo() async throws {
        // Shows as popular as the most popular movies come between them, so the movies run on through
        // three pages of 20, and a fourth.
        let movies = (1...50).map { movie($0, "Star \($0)", popularity: Double(100 - $0)) }
        let seerr = makeSeerr(movies: movies)
        seerr.shows = (1...25).map { number in
            var show = MockSeerrServer.Show(id: 900 + number, name: "Star Show \(number)")
            show.popularity = Double(100 - number * 2) + 0.5
            return show
        }
        let session = try await signIn(to: seerr)

        let found = try await client.searchMovies(matching: "star", session: session).movies

        // The first 60 of what it finds, mixed, are 20 shows and 40 movies, the last 20 movies on pages
        // 2 and 3.
        #expect(found.map(\.movie.name) == (1...40).map { "Star \($0)" })
        let pages = searchRequests(to: seerr).compactMap { request in
            request.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }?.queryItems?.first { $0.name == "page" }?.value
        }
        #expect(pages.sorted() == ["1", "2", "3"], "It should ask for the first three pages")
    }

    @Test func keepsEachMovieOnceThoughSeerrListsItOnEveryPage() async throws {
        let seerr = makeSeerr(movies: [movie(603, "The Matrix"), movie(604, "The Matrix Reloaded")])
        let session = try await signIn(to: seerr)

        // Seerr answers "tmdb:" the same on every page.
        let found = try await client.searchMovies(matching: "tmdb:603", session: session).movies

        #expect(searchRequests(to: seerr).count == 3)
        #expect(found.map(\.movie.name) == ["The Matrix"])
    }

    @Test func saysWhichItOffersToAskFor() async throws {
        var available = movie(2, "Dune (1984)")
        available.mediaStatus = 5
        var partlyAvailable = movie(3, "Dune Drifter")
        partlyAvailable.mediaStatus = 4
        var blocklisted = movie(4, "Dune World")
        blocklisted.mediaStatus = 6
        var requested = movie(5, "Dune: Part Two")
        requested.mediaStatus = 2
        let seerr = makeSeerr(movies: [movie(1, "Dune"), available, partlyAvailable, blocklisted, requested])
        let session = try await signIn(to: seerr)

        let found = try await client.searchMovies(matching: "dune", session: session).movies

        // Each, whatever Seerr has of it, so one on the server can be found there. One already requested
        // is offered, for its card to say where that's got to.
        #expect(Set(found.map(\.movie.name)) == ["Dune", "Dune (1984)", "Dune Drifter", "Dune World", "Dune: Part Two"])
        #expect(Set(found.filter(\.isOffered).map(\.movie.name)) == ["Dune", "Dune: Part Two"])
    }

    @Test func asksForGenresAlongsideUnlessTheyreKnown() async throws {
        let seerr = makeSeerr(movies: [movie(1, "Dune", genres: ["Science Fiction", "Adventure"])])
        let session = try await signIn(to: seerr)
        let genreRequests = { seerr.requests.count { $0.url?.path == "/api/v1/genres/movie" } }

        let asking = try await client.searchMovies(matching: "dune", session: session)
        #expect(genreRequests() == 1)
        let genres = try #require(asking.genres)
        let knowing = try await client.searchMovies(matching: "dune", genres: genres, session: session)

        #expect(asking.movies.first?.movie.genres == ["Science Fiction", "Adventure"])
        #expect(knowing.movies.first?.movie.genres == ["Science Fiction", "Adventure"])
        #expect(knowing.genres == nil)
        #expect(genreRequests() == 1, "Genres it was given shouldn't be asked for again")
    }

    @Test func sendsTheTermAsSeerrsWebAppDoes() async throws {
        let seerr = makeSeerr(movies: [movie(1, "C++ & (Friends)! 100% Amélie's")])
        let session = try await signIn(to: seerr)

        let found = try await client.searchMovies(matching: "C++ & (Friends)! 100% Amélie's", session: session).movies

        #expect(found.map(\.movie.name) == ["C++ & (Friends)! 100% Amélie's"])
        let queries = Set(searchRequests(to: seerr).compactMap { $0.url?.query(percentEncoded: true) })
        #expect(queries == Set((1...3).map { "query=C%2B%2B%20%26%20%28Friends%29%21%20100%25%20Am%C3%A9lie's&page=\($0)" }))
    }

    @Test func findsNothingForATermNothingMatches() async throws {
        let seerr = makeSeerr(movies: [movie(1, "Dune")])
        let session = try await signIn(to: seerr)

        #expect(try await client.searchMovies(matching: "zzz", session: session).movies.isEmpty)
    }

    @Test func saysWhenSeerrHasLetTheSignInGo() async throws {
        let seerr = makeSeerr(movies: [movie(1, "Dune")])
        let session = try await signIn(to: seerr)
        seerr.expireAllSessions()

        await #expect(throws: SeerrError.signedOut) {
            try await client.searchMovies(matching: "dune", session: session)
        }
    }
}
