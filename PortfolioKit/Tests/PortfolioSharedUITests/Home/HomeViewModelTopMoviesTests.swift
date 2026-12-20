import Foundation
import PortfolioShared
import PortfolioSharedJellyfinClient
import PortfolioSharedSeerrClient
import PortfolioSharedTestSupport
import Testing

@testable import PortfolioSharedUI

/// Home's Top 10: the movies trending today, as Seerr ranks them, those the profile can see on the server
/// as the server's, the rest as Seerr's suggestions to request, against a mock Jellyfin server and a mock
/// Seerr set up with it.
@MainActor
struct HomeViewModelTopMoviesTests {
    let client = JellyfinServerClient.mocked
    let sessionManager = SessionManager(store: MediaServerStore(storage: InMemorySecureStorage()), authority: JellyfinServerClient.mocked)
    let seerr = SeerrAccounts.mocked()
    let movies = MockJellyfinServer.Library(name: "Movies", collectionType: "movies")

    func movie(_ name: String, tmdbID: Int?) -> MockJellyfinServer.Item {
        var item = MockJellyfinServer.Item(name: name, libraryID: movies.id)
        item.tmdbID = tmdbID
        return item
    }

    /// Arrival (TMDb 1), which the profile is partway through, and Heat (5) are on the server.
    func makeJellyfin(items: [MockJellyfinServer.Item] = []) -> MockJellyfinServer {
        var arrival = movie("Arrival", tmdbID: 1)
        arrival.runtimeMinutes = 116
        arrival.watchedMinutes = 30
        return MockJellyfinServer(libraries: [movies], items: [arrival, movie("Heat", tmdbID: 5)] + items)
    }

    /// Trending today, in this order: Dune; Arrival and Heat, which Seerr has seen on its media server;
    /// one it marks adult; Contact; one it has blocklisted; one it has on its media server where the
    /// profile can't see it; then `extra` more ("Extra 1"…).
    func makeSeerr(jellyfin: MockJellyfinServer, extra: Int = 10) -> MockSeerrServer {
        func trending(_ id: Int, _ title: String, rank: Int) -> MockSeerrServer.Movie {
            var movie = MockSeerrServer.Movie(id: id, title: title)
            movie.trendingRank = rank
            return movie
        }
        var arrival = trending(1, "Arrival", rank: 2)
        arrival.mediaStatus = 5
        var heat = trending(5, "Heat", rank: 6)
        heat.mediaStatus = 5
        var adult = trending(20, "Adult", rank: 3)
        adult.adult = true
        var blocked = trending(21, "Blocklisted", rank: 5)
        blocked.mediaStatus = 6
        var elsewhere = trending(22, "Elsewhere", rank: 7)
        elsewhere.mediaStatus = 5
        let extras = (0..<extra).map { trending(100 + $0, "Extra \($0 + 1)", rank: 8 + $0) }
        return MockSeerrServer(jellyfin: jellyfin, movies: [
            trending(2, "Dune", rank: 1), arrival, adult, trending(3, "Contact", rank: 4), blocked, heat, elsewhere,
            // Not trending.
            MockSeerrServer.Movie(id: 4, title: "Interstellar"),
        ] + extras)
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

    func topMovies(in home: HomeViewModel) -> RelatedMediaGroup? {
        home.groups.first { $0.id == HomeViewModel.topMoviesID }
    }

    /// Requests that ask Seerr which movies are trending, apart from the Top 10 Shows' for shows.
    func trendingRequests(to server: MockSeerrServer) -> [URLRequest] {
        server.requests.filter { request in
            let query = request.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }?.queryItems ?? []
            return request.url?.path == "/api/v1/discover/trending" && query.contains(URLQueryItem(name: "mediaType", value: "movie"))
        }
    }

    @Test func ranksTheMoviesTrendingTodayAsSeerrDoes() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin)
        let (_, home) = try await home(jellyfin: jellyfin, seerr: server)

        await home.load()

        let top = try #require(topMovies(in: home))
        #expect(top.title == "Top 10 Movies Today")
        #expect(top.style == .ranked)
        #expect(top.items.map(\.name) == ["Dune", "Arrival", "Contact", "Heat"] + (1...6).map { "Extra \($0)" })
        // Today's: only movies, asked once.
        let query = try #require(trendingRequests(to: server).first?.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }?.queryItems)
        #expect(query.contains(URLQueryItem(name: "mediaType", value: "movie")))
        #expect(trendingRequests(to: server).count == 1)
    }

    @Test func showsTheServersOwnMoviesAsTheServersWithWhereTheProfileGotTo() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin)
        let (_, home) = try await home(jellyfin: jellyfin, seerr: server)

        await home.load()

        let top = try #require(topMovies(in: home))
        let arrival = try #require(top.items.first { $0.name == "Arrival" })
        #expect(arrival.isOnServer)
        #expect(arrival.id == jellyfin.items[0].id)
        #expect(arrival.userData.playbackPosition == .seconds(30 * 60))
        #expect(top.items.first { $0.name == "Heat" }?.isOnServer == true)
        // The rest are Seerr's, to request.
        let dune = try #require(top.items.first)
        #expect(!dune.isOnServer)
        #expect(dune.id == "seerr-movie-2")
        #expect(dune.requestStatus == .notRequested)
        // The server's are asked for together.
        let byID = jellyfin.requests.filter { request in
            let query = request.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }?.queryItems ?? []
            return query.contains { $0.name == "ids" }
        }
        #expect(byID.count == 1)
    }

    @Test func passesOverWhatSeerrWouldntOfferForTheNext() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin)
        let (_, home) = try await home(jellyfin: jellyfin, seerr: server)

        await home.load()

        // Not the adult one, the one blocklisted, nor the one on Seerr's server the profile can't see.
        let names = try #require(topMovies(in: home)).items.map(\.name)
        #expect(!names.contains("Adult"))
        #expect(!names.contains("Blocklisted"))
        #expect(!names.contains("Elsewhere"))
        #expect(names.count == HomeViewModel.topMovieCount)
    }

    @Test func passesOverSeerrsMoviesNotOutAtHomeForTheNextButNotTheServers() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin, extra: 12)
        let lately = MockSeerrServer.Movie.date(daysFromNow: -20)
        func set(_ title: String, _ change: (inout MockSeerrServer.Movie) -> Void) throws {
            let index = try #require(server.movies.firstIndex { $0.title == title })
            change(&server.movies[index])
        }
        // Dune came out lately and is only in theaters, and Contact is still to come; Extra 1 came out
        // lately and is on disc already. Arrival is on the server, whatever Seerr says of it.
        try set("Dune") { $0.releaseDate = lately }
        try set("Contact") { $0.releaseDate = MockSeerrServer.Movie.date(daysFromNow: 10) }
        try set("Extra 1") { movie in
            movie.releaseDate = lately
            movie.releases = [.physical(on: MockSeerrServer.Movie.date(daysFromNow: -1), in: "FR")]
        }
        try set("Arrival") { $0.releaseDate = lately }
        try set("Extra 9") { $0.releaseDate = lately }
        try set("Extra 11") { $0.releaseDate = lately }
        let (profile, home) = try await home(jellyfin: jellyfin, seerr: server)
        let expected = ["Arrival", "Heat"] + (1...8).map { "Extra \($0)" }

        // Asked for alone first: Home loads Popular Movies to Request alongside, which asks about the
        // popular movies out lately too.
        let found = try await profile.movieRequests.topMovies(limit: HomeViewModel.topMovieCount)
        #expect(found.map(\.name) == expected)
        // Only Seerr's out lately, all together, up to where those that need nothing asked make up ten
        // (with Extra 10): Extra 9 too, though Extra 1 is enough, and not Extra 11.
        let topMoviesRequests = server.requests
        func detailsAsked(_ id: Int) -> Int {
            topMoviesRequests.count { $0.url?.path == "/api/v1/movie/\(id)" }
        }
        #expect(detailsAsked(2) == 1)
        #expect(detailsAsked(100) == 1)
        #expect(detailsAsked(108) == 1)
        #expect(detailsAsked(1) == 0)
        #expect(detailsAsked(3) == 0)
        #expect(detailsAsked(110) == 0)
        // Nor their Rotten Tomatoes scores, which Seerr looks up as it's asked.
        #expect(!server.requests.contains { $0.url?.path.hasSuffix("/ratings") == true })

        await home.load()

        #expect(topMovies(in: home)?.items.map(\.name) == expected)
    }

    @Test func asksForTheNextPageWhileItLooksIntoOneThatCantMakeTenWithoutLookups() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin, extra: 30)
        // Every one of Seerr's on the first page came out lately; the first four are on disc already.
        let lately = MockSeerrServer.Movie.date(daysFromNow: -20)
        for index in server.movies.indices where (8...20).contains(server.movies[index].trendingRank ?? 0) {
            server.movies[index].releaseDate = lately
            if server.movies[index].trendingRank ?? 0 < 12 {
                server.movies[index].releases = [.digital(on: MockSeerrServer.Movie.date(daysFromNow: -2))]
            }
        }
        let (_, home) = try await home(jellyfin: jellyfin, seerr: server)

        await home.load()

        let top = try #require(topMovies(in: home))
        #expect(top.items.map(\.name) == ["Dune", "Arrival", "Contact", "Heat"] + (1...4).map { "Extra \($0)" } + ["Extra 14", "Extra 15"])
        // The second page was asked for while the first's were looked into, and no further.
        #expect(trendingRequests(to: server).count == 2)
        let pages = trendingRequests(to: server).compactMap { request in
            request.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }?.queryItems?.first { $0.name == "page" }?.value
        }
        #expect(pages == ["1", "2"])
    }

    @Test func passesOverSeerrsAdultContentForTheNextButNeverTheServersOwnMovies() async throws {
        // Contact (TMDb 3) is on the server as The Thomas Crown Affair, as Seerr names it too; Dune and
        // Extra 2 are adult content by their overviews.
        let jellyfin = makeJellyfin(items: [movie("The Thomas Crown Affair", tmdbID: 3)])
        let server = makeSeerr(jellyfin: jellyfin)
        for (id, overview) in [(2, "A tale of seduction on a desert planet."), (101, "Full of nudity.")] {
            let index = try #require(server.movies.firstIndex { $0.id == id })
            server.movies[index].overview = overview
        }
        let contact = try #require(server.movies.firstIndex { $0.id == 3 })
        server.movies[contact].title = "The Thomas Crown Affair"
        let (profile, home) = try await home(jellyfin: jellyfin, seerr: server)

        await home.load()

        // Still ten, reading on past them.
        let top = try #require(topMovies(in: home))
        #expect(top.items.map(\.name) == ["Arrival", "The Thomas Crown Affair", "Heat", "Extra 1"] + (3...8).map { "Extra \($0)" })
        #expect(top.items.first { $0.name == "The Thomas Crown Affair" }?.isOnServer == true)

        // Turned off, they show as Home next loads.
        profile.preferences?.hidesAdultContent = false
        await home.load()
        #expect(topMovies(in: home)?.items.map(\.name) == ["Dune", "Arrival", "The Thomas Crown Affair", "Heat"] + (1...6).map { "Extra \($0)" })
    }

    @Test func goesOnToTheNextPageToMakeTen() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin, extra: 30)
        // The first page's last 13 are adult.
        for index in server.movies.indices where (8...20).contains(server.movies[index].trendingRank ?? 0) {
            server.movies[index].adult = true
        }
        let (_, home) = try await home(jellyfin: jellyfin, seerr: server)

        await home.load()

        let top = try #require(topMovies(in: home))
        #expect(top.items.map(\.name) == ["Dune", "Arrival", "Contact", "Heat"] + (14...19).map { "Extra \($0)" })
        #expect(trendingRequests(to: server).count == 2)
    }

    @Test func showsFewerWhenTodaysListRunsOut() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin, extra: 2)
        let (_, home) = try await home(jellyfin: jellyfin, seerr: server)

        await home.load()

        #expect(topMovies(in: home)?.items.map(\.name) == ["Dune", "Arrival", "Contact", "Heat", "Extra 1", "Extra 2"])
    }

    @Test func waitsForTheRowsItSharesTitlesWithToBeTwoRowsBack() async throws {
        // Gravity is watched, and the server finds six science fiction movies like it, which suit the
        // profile too.
        let space = (1...6).map { index in
            var movie = movie("Space \(index)", tmdbID: nil)
            movie.genres = ["Science Fiction"]
            movie.communityRating = 7 - Double(index) / 10
            return movie
        }
        var watched = movie("Gravity", tmdbID: 30)
        watched.genres = ["Science Fiction"]
        watched.isPlayed = true
        watched.playCount = 1
        watched.lastPlayed = Date(timeIntervalSince1970: 1_780_000_000)
        watched.similar = space.map(\.id)
        let jellyfin = makeJellyfin(items: space + [watched])
        let server = makeSeerr(jellyfin: jellyfin)
        let (_, home) = try await home(jellyfin: jellyfin, seerr: server)

        await home.load()
        await home.goDownToTheLastRow()

        // Below Tailored for You, every row of the server's has the Space movies it has, or Arrival, in
        // Continue Watching, so Popular Movies to Request, sharing nothing, goes next, though it scores
        // lower. The Top 10 has Arrival and Seerr's movies trending today, most of them popular too, so it
        // waits until neither is among the two rows before it; the rest, with nothing more to come, go in
        // sharing fewest first, the fullest of those sharing as few.
        #expect(home.groups.map(\.title) == [
            "Continue Watching", "We Think You'll Love These", "Popular Movies to Request", "Latest Movies",
            "Because You Watched Gravity", "Top 10 Movies Today", "Science Fiction Movies",
        ])
    }

    @Test func asksNothingOfSeerrWhileItsOffForTheProfile() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin)
        let (profile, home) = try await home(jellyfin: jellyfin, seerr: server)
        profile.preferences?.usesSeerr = false

        await home.load()

        #expect(topMovies(in: home) == nil)
        #expect(trendingRequests(to: server).isEmpty)
        #expect(home.groups.contains { $0.title == "Latest Movies" })
    }

    @Test func leavesTheRowOutWhenSeerrIsSlow() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin)
        let (_, home) = try await home(jellyfin: jellyfin, seerr: server, timeout: .milliseconds(300))
        server.responseDelay = .seconds(10)
        let start = ContinuousClock.now

        await home.load()

        #expect(topMovies(in: home) == nil)
        #expect(home.groups.contains { $0.title == "Latest Movies" })
        #expect(ContinuousClock.now - start < .seconds(5))
    }

    @Test func showsTheRowOnceSeerrIsQuickAgain() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin)
        let (_, home) = try await home(jellyfin: jellyfin, seerr: server, timeout: .milliseconds(300))
        server.responseDelay = .seconds(10)
        await home.load()
        #expect(topMovies(in: home) == nil)

        server.responseDelay = .zero
        await home.load()
        await home.goDownToTheLastRow()

        #expect(topMovies(in: home)?.items.count == HomeViewModel.topMovieCount)
    }
}
