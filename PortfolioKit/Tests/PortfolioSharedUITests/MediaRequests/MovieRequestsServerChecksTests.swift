import Foundation
import PortfolioShared
import PortfolioSharedJellyfinClient
import PortfolioSharedSeerrClient
import PortfolioSharedTestSupport
import Testing

@testable import PortfolioSharedUI

/// Where the profile's server checks titles through Portfolio's plugin, whether each title beyond it is
/// adult content, and whether a movie out lately is out at home, are asked of it, in one ask for a list,
/// with or without a TMDb key of the app's, rather than of TMDb and Seerr title by title.
@MainActor
struct MovieRequestsServerChecksTests {
    let client = JellyfinServerClient.mocked
    let sessionManager = SessionManager(store: MediaServerStore(storage: InMemorySecureStorage()), authority: JellyfinServerClient.mocked)
    let tmdb = MockTMDbServer(movieKeywords: [2: ["erotic movie"]])

    /// Arrival (TMDb 1) is on the server.
    let jellyfin: MockJellyfinServer = {
        var arrival = MockJellyfinServer.Item(name: "Arrival")
        arrival.tmdbID = 1
        return MockJellyfinServer(items: [arrival])
    }()

    /// What Seerr suggests for Arrival and Dark, none of it giving itself away by its words: Night Games
    /// (2), Night Train (3) and Contact (4), out long ago, then Lately (5), out two months ago.
    func makeSeerr() -> MockSeerrServer {
        var arrival = MockSeerrServer.Movie(id: 1, title: "Arrival")
        arrival.recommendations = [2, 3, 4, 5]
        let server = MockSeerrServer(jellyfin: jellyfin, movies: [
            arrival,
            MockSeerrServer.Movie(id: 2, title: "Night Games"),
            MockSeerrServer.Movie(id: 3, title: "Night Train"),
            MockSeerrServer.Movie(id: 4, title: "Contact"),
            MockSeerrServer.Movie(id: 5, title: "Lately", releaseDate: MockSeerrServer.Movie.date(daysFromNow: -60)),
        ])
        var dark = MockSeerrServer.Show(id: 1, name: "Dark", firstAirDate: "2017-12-01")
        dark.recommendations = [11, 12]
        server.shows = [
            dark,
            MockSeerrServer.Show(id: 11, name: "Mr. Robot", firstAirDate: "2015-06-24"),
            MockSeerrServer.Show(id: 12, name: "Night Shift", firstAirDate: "2019-04-01"),
        ]
        return server
    }

    /// The open profile, signed in to `server` on this device, the app shipping `key`.
    func profile(on server: MockSeerrServer, key: String? = nil) async throws -> CurrentProfileViewModel {
        let seerr = SeerrAccounts.mocked(tmdb: .mocked(tmdb), tmdbKey: key.flatMap(TMDbKey.init))
        let info = try await client.validateServer(at: jellyfin.url)
        let session = try await client.signIn(to: info, username: "alex", password: "hunter2")
        try sessionManager.signIn(session)
        try seerr.connect(try await seerr.client.validateServer(at: server.url), to: info.id)
        try await seerr.signIn(as: session, jellyfin: client)
        return CurrentProfileViewModel(client: client, sessionManager: sessionManager, seerr: seerr, devicePreferences: DevicePreferences(defaults: .forTesting()), defaults: .forTesting())
    }

    func arrival() async throws -> MediaItem {
        let session = try #require(sessionManager.state.session)
        return try #require(try await client.recentlyAdded(for: session).first { $0.name == "Arrival" })
    }

    /// Each ask of the plugin's checks, its titles in no order.
    var asked: [Set<MockJellyfinServer.PortfolioPlugin.CheckedTitle>] {
        jellyfin.titleChecksAsked.map(Set.init)
    }

    func detailsAsked(ofMovie id: Int, on server: MockSeerrServer) -> Int {
        server.requests.count { $0.url?.path == "/api/v1/movie/\(id)" }
    }

    @Test func leavesOutWhatTheServerSaysIsAdultContentAskingOnceForTheList() async throws {
        let server = makeSeerr()
        jellyfin.portfolioPlugin = .init(seerr: server, adultTitles: [.movie(3)])
        let profile = try await profile(on: server)

        let suggested = await profile.movieRequests.suggestions(like: try await arrival())

        #expect(suggested.map(\.name) == ["Night Games", "Contact", "Lately"])
        #expect(asked == [[.movie(2), .movie(3), .movie(4), .movie(5)]])
        // Without a key of the app's, and nothing asked of TMDb, nor of Seerr about Lately's releases.
        #expect(tmdb.requests.isEmpty)
        #expect(detailsAsked(ofMovie: 5, on: server) == 0)
    }

    @Test func asksTheServerOnceForEachTitle() async throws {
        let server = makeSeerr()
        jellyfin.portfolioPlugin = .init(seerr: server, adultTitles: [.movie(3)])
        let profile = try await profile(on: server)
        let arrival = try await arrival()
        _ = await profile.movieRequests.suggestions(like: arrival)

        let again = await profile.movieRequests.suggestions(like: arrival)

        #expect(again.map(\.name) == ["Night Games", "Contact", "Lately"])
        #expect(jellyfin.titleChecksAsked.count == 1)
        #expect(jellyfin.requests.count { $0.url?.path == "/Portfolio/Info" } == 1)
    }

    @Test func asksWhetherTheServerChecksTitlesAgainOnceItsWordIsOld() async throws {
        let server = makeSeerr()
        jellyfin.portfolioPlugin = .init(seerr: server)
        let profile = try await profile(on: server)
        let arrival = try await arrival()
        _ = await profile.movieRequests.suggestions(like: arrival)
        profile.movieRequests.titleChecksLifetime = .zero

        _ = await profile.movieRequests.suggestions(like: arrival)
        // What it last said stands meanwhile.
        _ = await profile.movieRequests.titleChecksOffer?.finding.value

        #expect(jellyfin.requests.count { $0.url?.path == "/Portfolio/Info" } == 2)
    }

    @Test func leavesOutOneTheServerCouldntSayOfUntilItCan() async throws {
        let server = makeSeerr()
        jellyfin.portfolioPlugin = .init(seerr: server, uncheckedTitles: [.movie(4)])
        let profile = try await profile(on: server)
        let arrival = try await arrival()

        let suggested = await profile.movieRequests.suggestions(like: arrival)
        jellyfin.portfolioPlugin?.uncheckedTitles = []
        let again = await profile.movieRequests.suggestions(like: arrival)

        #expect(suggested.map(\.name) == ["Night Games", "Night Train", "Lately"])
        #expect(again.map(\.name) == ["Night Games", "Night Train", "Contact", "Lately"])
        #expect(asked.last == [.movie(4)])
    }

    @Test func leavesOutAMovieOutLatelyTheServerSaysIsntOutAtHome() async throws {
        let server = makeSeerr()
        jellyfin.portfolioPlugin = .init(seerr: server, moviesNotOutAtHome: [5])
        let profile = try await profile(on: server)
        profile.preferences?.hidesAdultContent = false

        let suggested = await profile.movieRequests.suggestions(like: try await arrival())

        #expect(suggested.map(\.name) == ["Night Games", "Night Train", "Contact"])
        // With adult content shown, only the one out lately is asked about.
        #expect(asked == [[.movie(5)]])
        #expect(detailsAsked(ofMovie: 5, on: server) == 0)
    }

    @Test func leavesOutShowsTheServerSaysAreAdultContent() async throws {
        let server = makeSeerr()
        jellyfin.portfolioPlugin = .init(seerr: server, adultTitles: [.show(12)])
        let profile = try await profile(on: server)
        let dark = MediaItem(id: "seerr-tv-1", name: "Dark", kind: .series, tmdbID: 1, isOnServer: false)

        let suggested = await profile.movieRequests.suggestions(like: dark)

        #expect(suggested.map(\.name) == ["Mr. Robot"])
        #expect(asked == [[.show(11), .show(12)]])
    }

    @Test func asksTMDbAndSeerrThemselvesWhereTheServerDoesntCheckTitles() async throws {
        let server = makeSeerr()
        jellyfin.portfolioPlugin = .init()
        let profile = try await profile(on: server, key: MockTMDbServer.sampleAPIKey)

        let suggested = await profile.movieRequests.suggestions(like: try await arrival())

        // TMDb tags Night Games as erotica; Lately's details list no release at home.
        #expect(suggested.map(\.name) == ["Night Train", "Contact"])
        #expect(jellyfin.titleChecksAsked.isEmpty)
        #expect(tmdb.keywordRequests.count == 4)
        #expect(detailsAsked(ofMovie: 5, on: server) == 1)
    }
}
