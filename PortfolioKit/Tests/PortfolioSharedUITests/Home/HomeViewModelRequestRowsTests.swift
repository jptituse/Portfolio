import Foundation
import PortfolioShared
import PortfolioSharedJellyfinClient
import PortfolioSharedSeerrClient
import PortfolioSharedTestSupport
import Testing

@testable import PortfolioSharedUI

/// Home's rows of Seerr's popular movies and shows to request, and of the popular movies of the genres
/// the profile watches most, with the server's recommendations further down asking Seerr only for their
/// own, against a mock Jellyfin server and a mock Seerr set up with it.
@MainActor
struct HomeViewModelRequestRowsTests {
    let client = JellyfinServerClient.mocked
    let sessionManager = SessionManager(store: MediaServerStore(storage: InMemorySecureStorage()), authority: JellyfinServerClient.mocked)
    let seerr = SeerrAccounts.mocked()
    let movies = MockJellyfinServer.Library(name: "Movies", collectionType: "movies")
    let shows = MockJellyfinServer.Library(name: "TV Shows", collectionType: "tvshows")
    let lastNight = Date(timeIntervalSince1970: 1_780_000_000)

    func movie(_ name: String, tmdbID: Int?, genres: [String] = [], playedDaysBefore days: Double? = nil) -> MockJellyfinServer.Item {
        var item = MockJellyfinServer.Item(name: name, libraryID: movies.id, genres: genres)
        item.tmdbID = tmdbID
        if let days {
            item.isPlayed = true
            item.playCount = 1
            item.lastPlayed = lastNight.addingTimeInterval(-days * 24 * 60 * 60)
        }
        return item
    }

    /// The profile watched Arrival (TMDb 1, "science fiction", as the server names it) last night,
    /// Spirited Away (Anime, which TMDb has no movie genre for) 10 days ago, and Heat (TMDb 5, Crime) 20
    /// days ago. Severance (TMDb 95396) is on the server.
    func makeJellyfin() -> MockJellyfinServer {
        var severance = MockJellyfinServer.Item(name: "Severance", type: "Series", libraryID: shows.id)
        severance.tmdbID = 95396
        return MockJellyfinServer(libraries: [movies, shows], items: [
            movie("Arrival", tmdbID: 1, genres: ["science fiction"], playedDaysBefore: 0),
            movie("Spirited Away", tmdbID: 50, genres: ["Anime"], playedDaysBefore: 10),
            movie("Heat", tmdbID: 5, genres: ["Crime"], playedDaysBefore: 20),
            severance,
        ])
    }

    func seerrMovie(_ id: Int, _ title: String, popularity: Double, genres: [String]) -> MockSeerrServer.Movie {
        var movie = MockSeerrServer.Movie(id: id, title: title)
        movie.popularity = popularity
        movie.genres = genres
        return movie
    }

    func seerrShow(_ id: Int, _ name: String, popularity: Double, firstAirDate: String? = "2016-07-15") -> MockSeerrServer.Show {
        var show = MockSeerrServer.Show(id: id, name: name, posterPath: "/tv-\(id).jpg", firstAirDate: firstAirDate)
        show.popularity = popularity
        return show
    }

    /// The most popular movies: Arrival, on the server; one still to come; then "Sci-Fi 1" to 7
    /// (Science Fiction), then "Crime 1" to 6. The most popular shows: Severance, on the server; one still
    /// to air; then "Show 1" to 6.
    func makeSeerr(jellyfin: MockJellyfinServer) -> MockSeerrServer {
        var upcoming = seerrMovie(400, "Upcoming", popularity: 99, genres: ["Science Fiction"])
        upcoming.releaseDate = MockSeerrServer.Movie.date(daysFromNow: 30)
        let server = MockSeerrServer(jellyfin: jellyfin, movies: [
            seerrMovie(1, "Arrival", popularity: 100, genres: ["Science Fiction"]),
            upcoming,
        ] + (1...7).map { seerrMovie(200 + $0, "Sci-Fi \($0)", popularity: 90 - Double($0), genres: ["Science Fiction"]) }
            + (1...6).map { seerrMovie(300 + $0, "Crime \($0)", popularity: 50 - Double($0), genres: ["Crime"]) })
        server.shows = [
            seerrShow(95396, "Severance", popularity: 100),
            seerrShow(31, "Not Yet", popularity: 99, firstAirDate: MockSeerrServer.Movie.date(daysFromNow: 30)),
        ] + (1...6).map { seerrShow(100 + $0, "Show \($0)", popularity: 50 - Double($0)) }
        return server
    }

    /// The open profile, connected to `seerrServer` and signed in to it, and its Home, which waits
    /// `timeout` for Seerr.
    func home(
        jellyfin: MockJellyfinServer,
        seerr seerrServer: MockSeerrServer,
        timeout: Duration = HomeViewModel.suggestionsTimeout
    ) async throws -> (profile: CurrentProfileViewModel, home: HomeViewModel) {
        let info = try await client.validateServer(at: jellyfin.url)
        let session = try await client.signIn(to: info, username: "alex", password: "hunter2")
        try sessionManager.signIn(session)
        try seerr.connect(try await seerr.client.validateServer(at: seerrServer.url), to: info.id)
        try await seerr.signIn(as: session, jellyfin: client)
        let profile = CurrentProfileViewModel(
            client: client,
            sessionManager: sessionManager,
            seerr: seerr,
            devicePreferences: DevicePreferences(defaults: .forTesting()),
            defaults: .forTesting()
        )
        let home = HomeViewModel(
            client: client,
            session: session,
            preferences: profile.preferences,
            movieRequests: profile.movieRequests,
            suggestionsTimeout: timeout
        )
        return (profile, home)
    }

    /// Focus goes down Home's rows one by one to the last, each loaded by the time it gets there.
    func goDownToTheLastRow(of home: HomeViewModel) async {
        var row = 0
        while row < home.groups.count {
            await home.focusEntered(row: home.groups[row].id)
            row += 1
        }
    }

    func row(_ title: String, in home: HomeViewModel) -> RelatedMediaGroup? {
        home.groups.first { $0.title == title }
    }

    func requestRowTitles(in home: HomeViewModel) -> [String] {
        home.groups.map(\.title).filter { $0.hasPrefix("Popular") }
    }

    /// Requests that ask Seerr for a list of popular movies or shows.
    func popularRequests(to server: MockSeerrServer) -> Int {
        server.requests.count { ["/api/v1/discover/movies", "/api/v1/discover/tv"].contains($0.url?.path) }
    }

    // MARK: The rows

    @Test func showsSeerrsPopularMoviesAndShowsThenTheGenresWatchedMostInTurn() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin)
        let (_, home) = try await home(jellyfin: jellyfin, seerr: server)

        await home.load()
        await goDownToTheLastRow(of: home)

        // Anime has no movie genre on TMDb, so Crime follows Science Fiction.
        #expect(requestRowTitles(in: home) == [
            "Popular Movies to Request", "Popular Shows to Request",
            "Popular Science Fiction Movies to Request", "Popular Crime Movies to Request",
        ])
        let titles = home.groups.map(\.title)
        let latest = try #require(titles.firstIndex(of: "Latest Movies"))
        let popular = try #require(titles.firstIndex(of: "Popular Movies to Request"))
        #expect(latest < popular)
    }

    @Test func leavesOutOfPopularMoviesWhatsOnTheServerAndWhatIsntOutAtHome() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin)
        let (_, home) = try await home(jellyfin: jellyfin, seerr: server)

        await home.load()
        await goDownToTheLastRow(of: home)

        let popular = try #require(row("Popular Movies to Request", in: home))
        #expect(popular.id == HomeViewModel.popularMoviesToRequestID)
        #expect(popular.items.map(\.name) == (1...7).map { "Sci-Fi \($0)" } + (1...6).map { "Crime \($0)" })
        #expect(popular.items.allSatisfy { !$0.isOnServer })
        let sciFi = try #require(row("Popular Science Fiction Movies to Request", in: home))
        #expect(sciFi.items.map(\.name) == (1...7).map { "Sci-Fi \($0)" })
        let genre = try #require(MockSeerrServer.movieGenreID("Science Fiction"))
        #expect(server.requests.contains { request in
            request.url?.path == "/api/v1/discover/movies" && request.url?.query()?.contains("genre=\(genre)") == true
        })
    }

    @Test func leavesOutOfPopularShowsWhatsOnTheServerAndWhatHasntAired() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin)
        let (_, home) = try await home(jellyfin: jellyfin, seerr: server)

        await home.load()
        await goDownToTheLastRow(of: home)

        let popular = try #require(row("Popular Shows to Request", in: home))
        #expect(popular.id == HomeViewModel.popularShowsToRequestID)
        #expect(popular.items.map(\.name) == (1...6).map { "Show \($0)" })
        #expect(popular.items.allSatisfy { !$0.isOnServer && $0.kind == .series })
    }

    @Test func showsARowToRequestOnlyWithSixTitles() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin)
        server.shows.removeLast()
        server.movies.removeAll { $0.title == "Crime 6" }
        let (_, home) = try await home(jellyfin: jellyfin, seerr: server)

        await home.load()
        await goDownToTheLastRow(of: home)

        #expect(row("Popular Shows to Request", in: home) == nil)
        #expect(row("Popular Crime Movies to Request", in: home) == nil)
        #expect(row("Popular Movies to Request", in: home) != nil)
    }

    @Test func matchesTheServersGenresToSeerrsWhateverTheirCaseAndAccents() async throws {
        #expect(MovieRequests.genreKey("science fiction") == MovieRequests.genreKey("Science Fiction"))
        #expect(MovieRequests.genreKey("Comédie") == MovieRequests.genreKey("comedie"))
        #expect(MovieRequests.genreKey("Drama") != MovieRequests.genreKey("Dramedy"))
    }

    @Test func asksSeerrNothingWhileItsOffForTheProfile() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin)
        let (profile, home) = try await home(jellyfin: jellyfin, seerr: server)
        profile.preferences?.usesSeerr = false

        await home.load()
        await goDownToTheLastRow(of: home)

        #expect(requestRowTitles(in: home).isEmpty)
        #expect(popularRequests(to: server) == 0)
    }

    // MARK: More recommendations

    /// The profile watched W1 to W5 (TMDb 11 to 15), W1 the most recently, and the server finds six movies
    /// like each.
    func makeJellyfinWithFiveRecommendations() -> MockJellyfinServer {
        var items: [MockJellyfinServer.Item] = []
        for number in 1...5 {
            let like = (1...6).map { movie("Like W\(number) \($0)", tmdbID: nil) }
            var watched = movie("W\(number)", tmdbID: 10 + number, playedDaysBefore: Double(number))
            watched.similar = like.map(\.id)
            items += [watched] + like
        }
        return MockJellyfinServer(libraries: [movies], items: items)
    }

    @Test func asksSeerrForTheSuggestionsOfEachChunkOfRecommendationsOnlyAsItLoads() async throws {
        let jellyfin = makeJellyfinWithFiveRecommendations()
        let server = MockSeerrServer(jellyfin: jellyfin, movies: (11...15).map { MockSeerrServer.Movie(id: $0, title: "W\($0 - 10)") })
        let (_, home) = try await home(jellyfin: jellyfin, seerr: server)
        func suggestionsAsked(forMovie id: Int) -> Bool {
            server.requests.contains { $0.url?.path == "/api/v1/movie/\(id)/recommendations" }
        }

        await home.load()

        #expect((11...14).allSatisfy(suggestionsAsked))
        #expect(!suggestionsAsked(forMovie: 15))

        await goDownToTheLastRow(of: home)

        #expect(row("Because You Watched W5", in: home) != nil)
        #expect(suggestionsAsked(forMovie: 15))
    }

    // MARK: Kept and asked again

    @Test func showsItsRowsToRequestAgainWithoutAskingSeerr() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin)
        let (_, home) = try await home(jellyfin: jellyfin, seerr: server)
        await home.load()
        await goDownToTheLastRow(of: home)
        let rows = home.groups
        let asked = popularRequests(to: server)

        await home.load()

        #expect(home.groups == rows)
        #expect(popularRequests(to: server) == asked)
    }

    @Test func asksSeerrAgainOnceAdultContentIsShownOrHidden() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin)
        let (profile, home) = try await home(jellyfin: jellyfin, seerr: server)
        await home.load()
        await goDownToTheLastRow(of: home)
        let asked = popularRequests(to: server)

        profile.preferences?.hidesAdultContent = false
        await home.load()

        #expect(popularRequests(to: server) > asked)
    }

    @Test func leavesOutItsRowsToRequestOnceSeerrIsTurnedOff() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin)
        let (profile, home) = try await home(jellyfin: jellyfin, seerr: server)
        await home.load()
        await goDownToTheLastRow(of: home)
        #expect(requestRowTitles(in: home).count == 4)
        let asked = popularRequests(to: server)

        profile.preferences?.usesSeerr = false
        // From Home's top: with focus in the rows, the rows above it keep their places until then.
        home.focusEnteredBanner()
        await home.load()

        #expect(requestRowTitles(in: home).isEmpty)
        #expect(popularRequests(to: server) == asked)
    }

    @Test func asksAgainForARowSeerrWasTooSlowFor() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin)
        let (_, home) = try await home(jellyfin: jellyfin, seerr: server, timeout: .milliseconds(500))
        server.responseDelay = .seconds(10)
        await home.load()
        await goDownToTheLastRow(of: home)
        #expect(requestRowTitles(in: home).isEmpty)

        server.responseDelay = .zero
        await home.load()
        await goDownToTheLastRow(of: home)

        #expect(requestRowTitles(in: home).count == 4)
    }
}
