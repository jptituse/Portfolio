import CoreGraphics
import Foundation
import PortfolioShared
import PortfolioSharedJellyfinClient
import PortfolioSharedSeerrClient
import PortfolioSharedTestSupport
import Testing

@testable import PortfolioSharedUI

/// Home's Top 10 Shows: the shows trending today, as Seerr ranks them, those the profile can see on the
/// server as the server's, the rest as Seerr's suggestions to request, against a mock Jellyfin server and
/// a mock Seerr set up with it.
@MainActor
struct HomeViewModelTopShowsTests {
    let client = JellyfinServerClient.mocked
    let sessionManager = SessionManager(store: MediaServerStore(storage: InMemorySecureStorage()), authority: JellyfinServerClient.mocked)
    let seerr = SeerrAccounts.mocked()
    let movies = MockJellyfinServer.Library(name: "Movies", collectionType: "movies")
    let shows = MockJellyfinServer.Library(name: "TV Shows", collectionType: "tvshows")

    func show(_ name: String, tmdbID: Int) -> MockJellyfinServer.Item {
        var item = MockJellyfinServer.Item(name: name, type: "Series", imageTags: ["Primary": "poster-tv-\(tmdbID)"])
        item.libraryID = shows.id
        item.tmdbID = tmdbID
        return item
    }

    /// Severance (TMDb 95396) and The Bear (136315) are on the server, and Heat, a movie whose TMDb ID,
    /// 1, is a show's too: TMDb numbers movies and shows apart.
    func makeJellyfin(items: [MockJellyfinServer.Item] = []) -> MockJellyfinServer {
        var heat = MockJellyfinServer.Item(name: "Heat", libraryID: movies.id)
        heat.tmdbID = 1
        return MockJellyfinServer(libraries: [movies, shows], items: [show("Severance", tmdbID: 95396), heat, show("The Bear", tmdbID: 136_315)] + items)
    }

    /// A show trending today at `rank`, which started airing long ago unless it says.
    static func trending(_ id: Int, _ name: String, rank: Int, firstAirDate: String? = "2016-07-15") -> MockSeerrServer.Show {
        var show = MockSeerrServer.Show(id: id, name: name, posterPath: "/tv-\(id).jpg", firstAirDate: firstAirDate)
        show.trendingRank = rank
        return show
    }

    /// Trending today, in this order: Pluribus (TMDb 1); Severance, which Seerr has seen on its media
    /// server; one it has blocklisted; The Bear, of which Seerr has no first air date; one still to air;
    /// one it has on its media server where the profile can't see it; one with no first air date; one
    /// some of which is on Seerr's media server; then `extra` more ("Extra 1"…).
    func makeSeerr(jellyfin: MockJellyfinServer, extra: Int = 10) -> MockSeerrServer {
        let server = MockSeerrServer(jellyfin: jellyfin)
        var severance = Self.trending(95396, "Severance", rank: 2)
        severance.mediaStatus = 5
        var blocked = Self.trending(30, "Blocklisted", rank: 3)
        blocked.mediaStatus = 6
        var elsewhere = Self.trending(32, "Elsewhere", rank: 6)
        elsewhere.mediaStatus = 5
        var partly = Self.trending(34, "Partly There", rank: 8)
        partly.mediaStatus = 4
        let extras = (0..<extra).map { Self.trending(100 + $0, "Extra \($0 + 1)", rank: 9 + $0) }
        server.shows = [
            Self.trending(1, "Pluribus", rank: 1), severance, blocked, Self.trending(136_315, "The Bear", rank: 4, firstAirDate: nil),
            Self.trending(31, "Not Yet", rank: 5, firstAirDate: MockSeerrServer.Movie.date(daysFromNow: 30)), elsewhere,
            Self.trending(33, "Undated", rank: 7, firstAirDate: nil), partly,
            // Not trending.
            MockSeerrServer.Show(id: 35, name: "Not Trending", firstAirDate: "2016-07-15"),
        ] + extras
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

    func topShows(in home: HomeViewModel) -> RelatedMediaGroup? {
        home.groups.first { $0.id == HomeViewModel.topShowsID }
    }

    /// Requests that ask Seerr which shows are trending.
    func trendingRequests(to server: MockSeerrServer) -> [URLRequest] {
        server.requests.filter { request in
            let query = request.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }?.queryItems ?? []
            return request.url?.path == "/api/v1/discover/trending" && query.contains(URLQueryItem(name: "mediaType", value: "tv"))
        }
    }

    @Test func ranksTheShowsTrendingTodayAsSeerrDoes() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin)
        let (_, home) = try await home(jellyfin: jellyfin, seerr: server)

        await home.load()

        let top = try #require(topShows(in: home))
        #expect(top.title == "Top 10 Shows Today")
        #expect(top.style == .ranked)
        #expect(top.items.map(\.name) == ["Pluribus", "Severance", "The Bear", "Partly There"] + (1...6).map { "Extra \($0)" })
        // Today's: only shows, asked once.
        #expect(trendingRequests(to: server).count == 1)
    }

    @Test func showsTheServersOwnShowsAsTheServers() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin)
        let (_, home) = try await home(jellyfin: jellyfin, seerr: server)

        await home.load()

        let top = try #require(topShows(in: home))
        let severance = try #require(top.items.first { $0.name == "Severance" })
        #expect(severance.isOnServer)
        #expect(severance.kind == .series)
        #expect(severance.id == jellyfin.items.first { $0.name == "Severance" }?.id)
        #expect(top.items.first { $0.name == "The Bear" }?.isOnServer == true)
        // The rest are Seerr's, to request: Pluribus, though a movie on the server has its TMDb ID.
        let pluribus = try #require(top.items.first)
        #expect(!pluribus.isOnServer)
        #expect(pluribus.kind == .series)
        #expect(pluribus.id == "seerr-tv-1")
        #expect(pluribus.requestStatus == .notRequested)
        // The server's are asked for together.
        let byID = jellyfin.requests.filter { request in
            let query = request.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }?.queryItems ?? []
            return query.contains { $0.name == "ids" }
        }
        #expect(byID.count == 1)
    }

    @Test func drawsSeerrsShowsAsSuggestionsToRequestAndTheServersAsItsOwn() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin)
        let (_, home) = try await home(jellyfin: jellyfin, seerr: server)

        await home.load()

        let top = try #require(topShows(in: home))
        func card(_ name: String) throws -> MediaCardViewModel {
            let show = try #require(top.items.first { $0.name == name })
            return MediaCardViewModel(item: show, images: home.images, requestUpdates: home.requestUpdates)
        }
        let size = CGSize(width: 200, height: 300)
        let pluribus = try card("Pluribus")
        #expect(pluribus.isRequestable)
        #expect(pluribus.requestLabel == "Request Show")
        #expect(pluribus.requestIndicator != nil)
        #expect(home.images?.url(for: pluribus.item, .primary, pixelSize: size)?.host() == "image.tmdb.org")
        #expect(try card("Partly There").requestLabel == "Request Episodes")
        let severance = try card("Severance")
        #expect(!severance.isRequestable)
        #expect(severance.requestLabel == nil)
        #expect(home.images?.url(for: severance.item, .primary, pixelSize: size)?.host() == jellyfin.url.host())
    }

    @Test func passesOverWhatSeerrWouldntOfferOrHasntAiredForTheNext() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin)
        let (_, home) = try await home(jellyfin: jellyfin, seerr: server)

        await home.load()

        // Not the one blocklisted, nor the one on Seerr's server the profile can't see, nor those not
        // airing yet, as far as Seerr knows.
        let top = try #require(topShows(in: home))
        let names = top.items.map(\.name)
        #expect(!names.contains("Blocklisted"))
        #expect(!names.contains("Elsewhere"))
        #expect(!names.contains("Not Yet"))
        #expect(!names.contains("Undated"))
        // The server's own, whatever Seerr says of it, and one some of which Seerr has, for the rest.
        #expect(names.contains("The Bear"))
        #expect(top.items.first { $0.name == "Partly There" }?.requestStatus == .partiallyAvailable)
        #expect(names.count == HomeViewModel.topShowCount)
    }

    @Test func passesOverSeerrsAdultContentForTheNextButNeverTheServersOwnShows() async throws {
        // The server names The Bear "The Affair"; Pluribus is adult content by its overview, and Extra 2
        // by its name.
        let jellyfin = makeJellyfin()
        let bear = try #require(jellyfin.items.firstIndex { $0.name == "The Bear" })
        jellyfin.items[bear].name = "The Affair"
        let server = makeSeerr(jellyfin: jellyfin)
        let pluribus = try #require(server.shows.firstIndex { $0.id == 1 })
        server.shows[pluribus].overview = "A seduction that spreads across the world."
        let extra = try #require(server.shows.firstIndex { $0.id == 101 })
        server.shows[extra].name = "Sex Education"
        let (profile, home) = try await home(jellyfin: jellyfin, seerr: server)

        await home.load()

        // Still ten, reading on past them.
        let top = try #require(topShows(in: home))
        #expect(top.items.map(\.name) == ["Severance", "The Affair", "Partly There", "Extra 1"] + (3...8).map { "Extra \($0)" })
        #expect(top.items.first { $0.name == "The Affair" }?.isOnServer == true)

        // Turned off, they show as Home next loads.
        profile.preferences?.hidesAdultContent = false
        await home.load()
        #expect(topShows(in: home)?.items.map(\.name) == ["Pluribus", "Severance", "The Affair", "Partly There", "Extra 1", "Sex Education"] + (3...6).map { "Extra \($0)" })
    }

    @Test func goesOnToTheNextPageToMakeTen() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin, extra: 30)
        // The first page's last 12 are blocklisted.
        for index in server.shows.indices where (9...20).contains(server.shows[index].trendingRank ?? 0) {
            server.shows[index].mediaStatus = 6
        }
        let (_, home) = try await home(jellyfin: jellyfin, seerr: server)

        await home.load()

        let top = try #require(topShows(in: home))
        #expect(top.items.map(\.name) == ["Pluribus", "Severance", "The Bear", "Partly There"] + (13...18).map { "Extra \($0)" })
        #expect(trendingRequests(to: server).count == 2)
    }

    @Test func showsFewerWhenTodaysListRunsOut() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin, extra: 2)
        let (_, home) = try await home(jellyfin: jellyfin, seerr: server)

        await home.load()

        #expect(topShows(in: home)?.items.map(\.name) == ["Pluribus", "Severance", "The Bear", "Partly There", "Extra 1", "Extra 2"])
    }

    @Test func comesAFewRowsAfterTheTopTenMovies() async throws {
        // Gravity is watched, and the server finds six science fiction movies like it, which suit the
        // profile too. Arrival is partway through.
        let space = (1...6).map { index in
            var movie = MockJellyfinServer.Item(name: "Space \(index)", libraryID: movies.id)
            movie.genres = ["Science Fiction"]
            movie.communityRating = 7 - Double(index) / 10
            return movie
        }
        var watched = MockJellyfinServer.Item(name: "Gravity", libraryID: movies.id)
        watched.genres = ["Science Fiction"]
        watched.isPlayed = true
        watched.playCount = 1
        watched.lastPlayed = Date(timeIntervalSince1970: 1_780_000_000)
        watched.similar = space.map(\.id)
        var arrival = MockJellyfinServer.Item(name: "Arrival", libraryID: movies.id)
        arrival.runtimeMinutes = 116
        arrival.watchedMinutes = 30
        let jellyfin = makeJellyfin(items: space + [watched, arrival])
        let server = makeSeerr(jellyfin: jellyfin)
        var dune = MockSeerrServer.Movie(id: 2, title: "Dune")
        dune.trendingRank = 1
        server.movies = [dune]
        let (_, home) = try await home(jellyfin: jellyfin, seerr: server)

        await home.load()
        await home.goDownToTheLastRow()

        // Four rows after the Top 10 Movies, and two after Latest TV Shows, which has Severance and The Bear
        // too, and Popular Shows to Request, which has the shows of Seerr's it trends with.
        #expect(home.groups.map(\.title) == [
            "Continue Watching", "We Think You'll Love These", "Top 10 Movies Today", "Latest TV Shows",
            "Because You Watched Gravity", "Popular Shows to Request", "Latest \(movies.name)", "Science Fiction Movies",
            "Top 10 Shows Today",
        ])
    }

    @Test func asksNothingOfSeerrWhileItsOffForTheProfile() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin)
        let (profile, home) = try await home(jellyfin: jellyfin, seerr: server)
        profile.preferences?.usesSeerr = false

        await home.load()

        #expect(topShows(in: home) == nil)
        #expect(trendingRequests(to: server).isEmpty)
        // Nor the server which shows it has, which only Seerr's need.
        #expect(!jellyfin.requests.contains { $0.url?.query?.contains("includeItemTypes=Series") == true && $0.url?.query?.contains("hasTmdbId=true") == true })
        #expect(home.groups.contains { $0.title == "Latest TV Shows" })
    }

    @Test func leavesTheRowOutWhenSeerrIsSlow() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin)
        let (_, home) = try await home(jellyfin: jellyfin, seerr: server, timeout: .milliseconds(300))
        server.responseDelay = .seconds(10)
        let start = ContinuousClock.now

        await home.load()

        #expect(topShows(in: home) == nil)
        #expect(home.groups.contains { $0.title == "Latest TV Shows" })
        #expect(ContinuousClock.now - start < .seconds(5))
    }

    @Test func showsTheRowOnceSeerrIsQuickAgain() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin)
        let (_, home) = try await home(jellyfin: jellyfin, seerr: server, timeout: .milliseconds(300))
        server.responseDelay = .seconds(10)
        await home.load()
        #expect(topShows(in: home) == nil)

        server.responseDelay = .zero
        await home.load()
        await home.goDownToTheLastRow()

        #expect(topShows(in: home)?.items.count == HomeViewModel.topShowCount)
    }
}
