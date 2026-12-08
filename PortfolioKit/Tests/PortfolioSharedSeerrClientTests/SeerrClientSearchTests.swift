import Foundation
import PortfolioShared
import PortfolioSharedTestSupport
import Testing

@testable import PortfolioSharedSeerrClient

/// Seerr's search, as Search asks it for movies and shows beyond the server.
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

        let found = try await client.searchTitles(matching: "dune", session: session).titles.map(\.title)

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

        let found = try await client.searchTitles(matching: "seven", session: session).titles

        #expect(found.map(\.title.name) == ["Se7en"])
    }

    @Test func findsShowsAmongTheMoviesInItsOrderButNotPeople() async throws {
        var dune = movie(1, "Dune", popularity: 5)
        dune.cast = ["Dune Actor"]
        var prophecy = MockSeerrServer.Show(id: 900, name: "Dune: Prophecy", posterPath: "/900.jpg", firstAirDate: "2024-11-17")
        prophecy.popularity = 7
        var documentary = MockSeerrServer.Show(id: 901, name: "Dune Worlds")
        documentary.popularity = 2
        let seerr = makeSeerr(movies: [dune])
        seerr.shows = [prophecy, documentary]
        let session = try await signIn(to: seerr)

        let found = try await client.searchTitles(matching: "dune", session: session).titles.map(\.title)

        #expect(found.map(\.name) == ["Dune: Prophecy", "Dune", "Dune Worlds"])
        #expect(found.map(\.id) == ["seerr-tv-900", "seerr-movie-1", "seerr-tv-901"])
        #expect(found.map(\.kind) == [.series, .movie, .series])
        #expect(found.map(\.tmdbID) == [900, 1, 901])
        #expect(found.allSatisfy { !$0.isOnServer })
        #expect(found[0].images[.primary] == "/900.jpg")
        #expect(found[0].productionYear == 2024)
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

        let found = try await client.searchTitles(matching: "star", session: session).titles

        // The first 60 of what it finds, mixed, are 20 shows and 40 movies, the last 20 movies on pages
        // 2 and 3.
        #expect(found.count == 60)
        #expect(found.filter { $0.title.kind == .movie }.map(\.title.name) == (1...40).map { "Star \($0)" })
        #expect(found.filter { $0.title.kind == .series }.map(\.title.name) == (1...20).map { "Star Show \($0)" })
        let pages = searchRequests(to: seerr).compactMap { request in
            request.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }?.queryItems?.first { $0.name == "page" }?.value
        }
        #expect(pages.sorted() == ["1", "2", "3"], "It should ask for the first three pages")
    }

    @Test func findsThePagesAskedForAndSaysHowManyThereAre() async throws {
        // 75 in all, as above: four pages, the last with 5 shows and 10 movies.
        let movies = (1...50).map { movie($0, "Star \($0)", popularity: Double(100 - $0)) }
        let seerr = makeSeerr(movies: movies)
        seerr.shows = (1...25).map { number in
            var show = MockSeerrServer.Show(id: 900 + number, name: "Star Show \(number)")
            show.popularity = Double(100 - number * 2) + 0.5
            return show
        }
        let session = try await signIn(to: seerr)

        let first = try await client.searchTitles(matching: "star", session: session)
        let further = try await client.searchTitles(matching: "star", pages: 4...6, session: session)

        #expect(first.pageCount == 4)
        #expect(further.pageCount == 4)
        #expect(further.titles.filter { $0.title.kind == .movie }.map(\.title.name) == (41...50).map { "Star \($0)" })
        #expect(further.titles.filter { $0.title.kind == .series }.map(\.title.name) == (21...25).map { "Star Show \($0)" })
        let pages = searchRequests(to: seerr).compactMap { request in
            request.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }?.queryItems?.first { $0.name == "page" }?.value
        }
        #expect(pages.sorted() == ["1", "2", "3", "4", "5", "6"])
    }

    @Test func keepsEachMovieOnceThoughSeerrListsItOnEveryPage() async throws {
        let seerr = makeSeerr(movies: [movie(603, "The Matrix"), movie(604, "The Matrix Reloaded")])
        let session = try await signIn(to: seerr)

        // Seerr answers "tmdb:" the same on every page.
        let found = try await client.searchTitles(matching: "tmdb:603", session: session).titles

        #expect(searchRequests(to: seerr).count == 3)
        #expect(found.map(\.title.name) == ["The Matrix"])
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
        var posterless = movie(6, "Dune Short")
        posterless.posterPath = nil
        let seerr = makeSeerr(movies: [movie(1, "Dune"), available, partlyAvailable, blocklisted, requested, posterless])
        var showThere = MockSeerrServer.Show(id: 900, name: "Dune: The Series")
        showThere.mediaStatus = 5
        var showPartlyThere = MockSeerrServer.Show(id: 901, name: "Dune: Prophecy")
        showPartlyThere.mediaStatus = 4
        var showBlocklisted = MockSeerrServer.Show(id: 902, name: "Dune Talk")
        showBlocklisted.mediaStatus = 6
        seerr.shows = [
            showThere, showPartlyThere, showBlocklisted, MockSeerrServer.Show(id: 903, name: "Dune Worlds"),
            MockSeerrServer.Show(id: 904, name: "Dune Vlog", posterPath: nil),
        ]
        seerr.collections = [
            MockSeerrServer.Collection(id: 263, name: "Dune Collection", movieIDs: [1, 5]),
            MockSeerrServer.Collection(id: 264, name: "Dune Shorts Collection", movieIDs: [6], posterPath: nil),
        ]
        let session = try await signIn(to: seerr)

        let found = try await client.searchTitles(matching: "dune", session: session).titles

        // Each, whatever Seerr has of it, so one on the server can be found there. One already requested
        // is offered, for its card to say where that's got to, and a show with some seasons there, for
        // the rest of it; none without a poster.
        #expect(Set(found.map(\.title.name)) == [
            "Dune", "Dune (1984)", "Dune Drifter", "Dune World", "Dune: Part Two", "Dune Short",
            "Dune: The Series", "Dune: Prophecy", "Dune Talk", "Dune Worlds", "Dune Vlog",
            "Dune Collection", "Dune Shorts Collection",
        ])
        #expect(Set(found.filter(\.isOffered).map(\.title.name)) == ["Dune", "Dune: Part Two", "Dune: Prophecy", "Dune Worlds", "Dune Collection"])
        #expect(found.first { $0.title.name == "Dune: Prophecy" }?.title.requestStatus == .partiallyAvailable)
    }

    @Test func saysHowManyPeopleRatedEach() async throws {
        var dune = movie(1, "Dune")
        dune.voteAverage = 7.8
        dune.voteCount = 13_000
        var prophecy = MockSeerrServer.Show(id: 900, name: "Dune: Prophecy")
        prophecy.voteAverage = 7.1
        prophecy.voteCount = 9
        let seerr = makeSeerr(movies: [dune])
        seerr.shows = [prophecy]
        let session = try await signIn(to: seerr)

        let found = try await client.searchTitles(matching: "dune", session: session).titles.map(\.title)

        #expect(found.first { $0.name == "Dune" }?.communityRating == 7.8)
        #expect(found.first { $0.name == "Dune" }?.communityRatingCount == 13_000)
        #expect(found.first { $0.name == "Dune: Prophecy" }?.communityRatingCount == 9)
    }

    @Test func asksForGenresAlongsideUnlessTheyreKnown() async throws {
        let seerr = makeSeerr(movies: [movie(1, "Dune", popularity: 5, genres: ["Science Fiction", "Adventure"])])
        // TMDb numbers a show's genres apart from a movie's: 10765 is Sci-Fi & Fantasy, no movie genre.
        var prophecy = MockSeerrServer.Show(id: 900, name: "Dune: Prophecy")
        prophecy.genres = ["Sci-Fi & Fantasy", "Drama"]
        seerr.shows = [prophecy]
        let session = try await signIn(to: seerr)
        let genreRequests = { (kind: String) in seerr.requests.count { $0.url?.path == "/api/v1/genres/\(kind)" } }

        let asking = try await client.searchTitles(matching: "dune", session: session)
        #expect(genreRequests("movie") == 1)
        #expect(genreRequests("tv") == 1)
        let movieGenres = try #require(asking.movieGenres)
        let showGenres = try #require(asking.showGenres)
        let knowing = try await client.searchTitles(matching: "dune", movieGenres: movieGenres, showGenres: showGenres, session: session)

        for found in [asking.titles, knowing.titles] {
            #expect(found.map(\.title.name) == ["Dune", "Dune: Prophecy"])
            #expect(found.first?.title.genres == ["Science Fiction", "Adventure"])
            #expect(found.last?.title.genres == ["Sci-Fi & Fantasy", "Drama"])
        }
        #expect(knowing.movieGenres == nil)
        #expect(knowing.showGenres == nil)
        #expect(genreRequests("movie") == 1, "Genres it was given shouldn't be asked for again")
        #expect(genreRequests("tv") == 1, "Genres it was given shouldn't be asked for again")
    }

    @Test func sendsTheTermAsSeerrsWebAppDoes() async throws {
        let seerr = makeSeerr(movies: [movie(1, "C++ & (Friends)! 100% Amélie's")])
        let session = try await signIn(to: seerr)

        let found = try await client.searchTitles(matching: "C++ & (Friends)! 100% Amélie's", session: session).titles

        #expect(found.map(\.title.name) == ["C++ & (Friends)! 100% Amélie's"])
        let queries = Set(searchRequests(to: seerr).compactMap { $0.url?.query(percentEncoded: true) })
        #expect(queries == Set((1...3).map { "query=C%2B%2B%20%26%20%28Friends%29%21%20100%25%20Am%C3%A9lie's&page=\($0)" }))
    }

    @Test func findsNothingForATermNothingMatches() async throws {
        let seerr = makeSeerr(movies: [movie(1, "Dune")])
        let session = try await signIn(to: seerr)

        #expect(try await client.searchTitles(matching: "zzz", session: session).titles.isEmpty)
    }

    @Test func saysWhenSeerrHasLetTheSignInGo() async throws {
        let seerr = makeSeerr(movies: [movie(1, "Dune")])
        let session = try await signIn(to: seerr)
        seerr.expireAllSessions()

        await #expect(throws: SeerrError.signedOut) {
            try await client.searchTitles(matching: "dune", session: session)
        }
    }
}
