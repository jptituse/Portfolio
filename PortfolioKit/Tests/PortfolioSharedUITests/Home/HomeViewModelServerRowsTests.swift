import Foundation
import PortfolioShared
import PortfolioSharedJellyfinClient
import PortfolioSharedSeerrClient
import PortfolioSharedTestSupport
import Testing

@testable import PortfolioSharedUI

/// Home's rows after Continue Watching where Portfolio's plugin ranks and places them on the server
/// (`GET /Portfolio/Home/Rows`): shown in its order, titled as Home's own, asked for a page at a time
/// ahead of focus, with Seerr's titles in their places while Seerr is available, against a mock Jellyfin
/// server.
@MainActor
struct HomeViewModelServerRowsTests {
    let client = JellyfinServerClient.mocked
    let sessionManager = SessionManager(store: MediaServerStore(storage: InMemorySecureStorage()), authority: JellyfinServerClient.mocked)
    let movies = MockJellyfinServer.Library(name: "Movies", collectionType: "movies")

    func signIn(to mock: MockJellyfinServer) async throws -> UserSession {
        let server = try await client.validateServer(at: mock.url)
        return try await client.signIn(to: server, username: "alex", password: "hunter2")
    }

    /// Arrival, which the profile is partway through, then Dune, Heat, Contact, and a collection of Dune
    /// and Heat.
    func makeJellyfin() -> MockJellyfinServer {
        var arrival = MockJellyfinServer.Item(name: "Arrival", libraryID: movies.id)
        arrival.runtimeMinutes = 116
        arrival.watchedMinutes = 30
        let collection = MockJellyfinServer.Item(name: "Desert Collection", type: "BoxSet")
        var dune = MockJellyfinServer.Item(name: "Dune", libraryID: movies.id)
        dune.collectionIDs = [collection.id]
        var heat = MockJellyfinServer.Item(name: "Heat", libraryID: movies.id)
        heat.collectionIDs = [collection.id]
        let contact = MockJellyfinServer.Item(name: "Contact", libraryID: movies.id)
        return MockJellyfinServer(libraries: [movies], items: [arrival, dune, heat, contact, collection])
    }

    func id(_ name: String, on mock: MockJellyfinServer) -> String {
        mock.items.first { $0.name == name }!.id
    }

    /// The asks for the plugin's rows, each as the query it was asked with.
    func rowAsks(to mock: MockJellyfinServer) -> [[URLQueryItem]] {
        mock.requests.filter { $0.url?.path == "/Portfolio/Home/Rows" }.map { request in
            request.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }?.queryItems ?? []
        }
    }

    /// `count` rows of one movie each, every one Contact, titled by genre.
    func genreRows(_ count: Int, on mock: MockJellyfinServer) -> [MockJellyfinServer.PortfolioPlugin.HomeRow] {
        (0..<count).map { index in
            .init(id: "genre-movies-\(index)", kind: "GenreMovies", name: "Genre \(index)", titles: [.item(id("Contact", on: mock))])
        }
    }

    // MARK: The rows

    @Test func marksAShowListedForASeasonJustAdded() async throws {
        let mock = makeJellyfinWithRows { mock in
            [
                .init(
                    id: "latest-movies", kind: "Latest", name: "Movies",
                    titles: [.newSeason(id("Dune", on: mock)), .item(id("Heat", on: mock))]
                ),
            ]
        }
        let home = HomeViewModel(client: client, session: try await signIn(to: mock))

        await home.load()

        let latest = try #require(home.groups.first { $0.title == "Latest Movies" })
        #expect(latest.items.map(\.hasNewSeason) == [true, false])
    }

    @Test func showsTheServersRowsInItsOrderAfterContinueWatching() async throws {
        let mock = makeJellyfinWithRows { mock in
            [
                .init(id: "top-movies", kind: "TopMovies", titles: [.item(id("Heat", on: mock)), .item(id("Dune", on: mock))]),
                .init(id: "tailored-for-you", kind: "TailoredForYou", titles: [.item(id("Contact", on: mock))]),
                .init(
                    id: "recommendation-watched-1", kind: "Recommendation", name: "Arrival", reason: "Watched",
                    titles: [.item(id("Contact", on: mock))]
                ),
                .init(
                    id: "collection-1", kind: "Collection", collectionID: id("Desert Collection", on: mock),
                    titles: [.item(id("Dune", on: mock)), .item(id("Heat", on: mock))]
                ),
            ]
        }
        let home = HomeViewModel(client: client, session: try await signIn(to: mock))

        await home.load()
        await home.goDownToTheLastRow()

        #expect(home.groups.map(\.title) == [
            "Continue Watching", "Top 10 Movies Today", "We Think You'll Love These", "Because You Watched Arrival", "Desert Collection",
        ])
        #expect(home.groups[1].style == .ranked)
        #expect(home.groups[1].items.map(\.name) == ["Heat", "Dune"])
        let collection = try #require(home.collections.first)
        #expect(collection.name == "Desert Collection")
        #expect(home.groups[4].style == .collection(collection))
        // Ranking is the server's: Home asks nothing for rows of its own.
        #expect(!mock.requests.contains { $0.url?.path == "/Movies/Recommendations" })
        #expect(!mock.requests.contains { $0.url?.query()?.contains("BoxSet") == true })
    }

    @Test func titlesEachRowAsHomeTitlesItsOwn() {
        func title(_ kind: ServerHomeRow.Kind, _ name: String? = nil, _ reason: ServerHomeRow.Reason? = nil) -> String? {
            HomeViewModel.title(of: ServerHomeRow(id: "row", kind: kind, name: name, reason: reason, collection: nil, titles: []))
        }

        #expect(title(.recommendation, "Dune", .liked) == "Because You Liked Dune")
        #expect(title(.person, "Denis Villeneuve", .directedBy) == "Directed by Denis Villeneuve")
        #expect(title(.person, "Amy Adams", .starring) == "Starring Amy Adams")
        #expect(title(.latest, "Movies") == "Latest Movies")
        #expect(title(.genreShows, "Drama") == "Drama Shows")
        #expect(title(.popularGenreMoviesToRequest, "Science Fiction") == "Popular Science Fiction Movies to Request")
        // A row named for something the server didn't name isn't shown.
        #expect(title(.recommendation, "Dune") == nil)
        #expect(title(.genreMovies) == nil)
    }

    @Test func asksForTheServersRowsAPageAtATimeAsFocusComesNear() async throws {
        let mock = makeJellyfinWithRows { genreRows(25, on: $0) }
        let home = HomeViewModel(client: client, session: try await signIn(to: mock))

        await home.load()

        // One page has more than Home shows ahead of focus.
        #expect(rowAsks(to: mock).count == 1)
        #expect(rowAsks(to: mock).first?.contains(URLQueryItem(name: "startIndex", value: "0")) == true)
        #expect(rowAsks(to: mock).first?.contains(URLQueryItem(name: "limit", value: "\(HomeViewModel.serverRowsPerAsk)")) == true)

        await home.goDownToTheLastRow()

        #expect(home.groups.map(\.id) == [HomeViewModel.continueWatchingID] + (0..<25).map { "genre-movies-\($0)" })
        // The third page said there are no more.
        #expect(rowAsks(to: mock).map { $0.first { $0.name == "startIndex" }?.value } == ["0", "10", "20"])
    }

    @Test func asksForThePagesItHadAgainAsItLoadsAgain() async throws {
        let mock = makeJellyfinWithRows { genreRows(25, on: $0) }
        let home = HomeViewModel(client: client, session: try await signIn(to: mock))
        await home.load()
        await home.goDownToTheLastRow()
        let rows = home.groups

        mock.portfolioPlugin?.homeRows?.remove(at: 3)
        // Up at Home's top, so rows loaded again show as they loaded.
        home.focusEnteredBanner()
        await home.load()

        #expect(rowAsks(to: mock).count == 6)
        #expect(home.groups.count == rows.count - 1)
        #expect(!home.groups.contains { $0.id == "genre-movies-3" })
    }

    @Test func keepsItsOwnRowsWhereTheServerDoesntRankThem() async throws {
        let mock = makeJellyfin()
        mock.portfolioPlugin = .init()
        let home = HomeViewModel(client: client, session: try await signIn(to: mock))

        await home.load()
        await home.goDownToTheLastRow()

        #expect(home.groups.contains { $0.title == "Latest Movies" })
        #expect(rowAsks(to: mock).isEmpty)
    }

    // MARK: Seerr

    @Test func leavesSeerrsTitlesOutWhileSeerrIsntAvailable() async throws {
        let mock = makeJellyfinWithRows { mock in
            [.init(id: "favorites", kind: "Favorites", titles: [.seerrMovie(tmdbID: 77, title: "Solaris"), .item(id("Contact", on: mock))])]
        }
        let home = HomeViewModel(client: client, session: try await signIn(to: mock))

        await home.load()

        #expect(home.groups.last?.items.map(\.name) == ["Contact"])
        #expect(rowAsks(to: mock).first?.contains(URLQueryItem(name: "seerr", value: "false")) == true)
    }

    @Test func showsSeerrsTitlesInTheirPlacesThroughTheServer() async throws {
        let mock = makeJellyfin()
        let seerr = MockSeerrServer(jellyfin: mock, movies: [.init(id: 77, title: "Solaris")])
        mock.portfolioPlugin = .init(seerr: seerr, homeRows: [
            .init(
                id: "popular-movies-to-request", kind: "PopularMoviesToRequest",
                titles: [.item(id("Contact", on: mock)), .seerrMovie(tmdbID: 77, title: "Solaris"), .item(id("Heat", on: mock))]
            ),
        ])
        let session = try await signIn(to: mock)
        try sessionManager.signIn(session)
        let profile = CurrentProfileViewModel(
            client: client,
            sessionManager: sessionManager,
            seerr: .mocked(),
            devicePreferences: DevicePreferences(defaults: .forTesting()),
            defaults: .forTesting()
        )
        let home = HomeViewModel(client: client, session: session, preferences: profile.preferences, movieRequests: profile.movieRequests)

        await home.load()

        let row = try #require(home.groups.last)
        #expect(row.title == "Popular Movies to Request")
        #expect(row.items.map(\.name) == ["Contact", "Solaris", "Heat"])
        #expect(row.items[1].isOnServer == false)
        #expect(row.items[1].tmdbID == 77)
        #expect(rowAsks(to: mock).first?.contains(URLQueryItem(name: "seerr", value: "true")) == true)
        // Hidden unless the profile turns it off.
        #expect(rowAsks(to: mock).first?.contains(URLQueryItem(name: "hidesAdultContent", value: "true")) == true)
    }

    @Test func followsTheProfilesSeerrSettingsThroughTheServer() async throws {
        let mock = makeJellyfin()
        let seerr = MockSeerrServer(jellyfin: mock, movies: [.init(id: 77, title: "Solaris")])
        mock.portfolioPlugin = .init(seerr: seerr, homeRows: [
            .init(id: "popular-movies-to-request", kind: "PopularMoviesToRequest",
                  titles: [.item(id("Contact", on: mock)), .seerrMovie(tmdbID: 77, title: "Solaris")]),
        ])
        let session = try await signIn(to: mock)
        try sessionManager.signIn(session)
        let profile = CurrentProfileViewModel(
            client: client,
            sessionManager: sessionManager,
            seerr: .mocked(),
            devicePreferences: DevicePreferences(defaults: .forTesting()),
            defaults: .forTesting()
        )
        let preferences = try #require(profile.preferences)
        let home = HomeViewModel(client: client, session: session, preferences: preferences, movieRequests: profile.movieRequests)

        // Seerr off, as Settings turns it off, with the server still reaching it for them.
        preferences.usesSeerr = false
        await home.load()

        #expect(home.groups.last?.items.map(\.name) == ["Contact"])
        #expect(rowAsks(to: mock).last?.contains(URLQueryItem(name: "seerr", value: "false")) == true)

        // Back on, showing adult content.
        preferences.usesSeerr = true
        preferences.hidesAdultContent = false
        home.focusEnteredBanner()
        await home.load()

        #expect(home.groups.last?.items.map(\.name) == ["Contact", "Solaris"])
        #expect(rowAsks(to: mock).last?.contains(URLQueryItem(name: "seerr", value: "true")) == true)
        #expect(rowAsks(to: mock).last?.contains(URLQueryItem(name: "hidesAdultContent", value: "false")) == true)
    }

    @Test func keepsItsOwnRowsForAProfileSignedInToASeerrOfTheirOwn() async throws {
        let mock = makeJellyfinWithRows { genreRows(1, on: $0) }
        let seerrServer = MockSeerrServer(jellyfin: mock, movies: [])
        let accounts = SeerrAccounts.mocked()
        let info = try await client.validateServer(at: mock.url)
        let session = try await client.signIn(to: info, username: "alex", password: "hunter2")
        try sessionManager.signIn(session)
        try accounts.connect(try await accounts.client.validateServer(at: seerrServer.url), to: info.id)
        try await accounts.signIn(as: session, jellyfin: client)
        let profile = CurrentProfileViewModel(
            client: client,
            sessionManager: sessionManager,
            seerr: accounts,
            devicePreferences: DevicePreferences(defaults: .forTesting()),
            defaults: .forTesting()
        )
        let home = HomeViewModel(client: client, session: session, preferences: profile.preferences, movieRequests: profile.movieRequests)

        await home.load()
        await home.goDownToTheLastRow()

        #expect(rowAsks(to: mock).isEmpty)
        #expect(home.groups.contains { $0.title == "Latest Movies" })
    }

    /// The owner's call: "Server's plugin wins".
    @Test func ranksRowsOnTheServerWhereItReachesSeerrForAProfileSignedInToOneOfTheirOwn() async throws {
        let mock = makeJellyfin()
        let seerr = MockSeerrServer(jellyfin: mock, movies: [.init(id: 77, title: "Solaris")])
        mock.portfolioPlugin = .init(seerr: seerr, homeRows: [
            .init(id: "popular-movies-to-request", kind: "PopularMoviesToRequest",
                  titles: [.item(id("Contact", on: mock)), .seerrMovie(tmdbID: 77, title: "Solaris")]),
        ])
        let accounts = SeerrAccounts.mocked()
        let info = try await client.validateServer(at: mock.url)
        let session = try await client.signIn(to: info, username: "alex", password: "hunter2")
        try sessionManager.signIn(session)
        try accounts.connect(try await accounts.client.validateServer(at: seerr.url), to: info.id)
        try await accounts.signIn(as: session, jellyfin: client)
        let profile = CurrentProfileViewModel(
            client: client,
            sessionManager: sessionManager,
            seerr: accounts,
            devicePreferences: DevicePreferences(defaults: .forTesting()),
            defaults: .forTesting()
        )
        let home = HomeViewModel(client: client, session: session, preferences: profile.preferences, movieRequests: profile.movieRequests)

        await home.load()

        #expect(home.groups.last?.items.map(\.name) == ["Contact", "Solaris"])
        #expect(rowAsks(to: mock).first?.contains(URLQueryItem(name: "seerr", value: "true")) == true)
    }

    /// `makeJellyfin()`, its plugin ranking `rows` for Home.
    func makeJellyfinWithRows(_ rows: (MockJellyfinServer) -> [MockJellyfinServer.PortfolioPlugin.HomeRow]) -> MockJellyfinServer {
        let mock = makeJellyfin()
        mock.portfolioPlugin = .init(homeRows: rows(mock))
        return mock
    }
}
