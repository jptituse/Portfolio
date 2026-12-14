import Foundation
import PortfolioShared
import PortfolioSharedTestSupport
import Testing

@testable import PortfolioSharedJellyfinClient

struct JellyfinServerClientMediaTests {
    let client = JellyfinServerClient.mocked

    func signIn(to mock: MockJellyfinServer) async throws -> UserSession {
        let server = try await client.validateServer(at: mock.url)
        return try await client.signIn(to: server, username: "alex", password: "hunter2")
    }

    @Test func listsTheItemsAddedMostRecentlyWithTheirImages() async throws {
        let mock = MockJellyfinServer(items: [
            .init(name: "Arrival", imageTags: ["Primary": "p1", "Thumb": "t1"], backdropTags: ["b0"], primaryImageAspectRatio: 16.0 / 9),
            .init(name: "Severance", type: "Series"),
        ])
        let session = try await signIn(to: mock)

        let items = try await client.recentlyAdded(for: session)

        #expect(items.map(\.name) == ["Arrival", "Severance"])
        #expect(items.map(\.kind) == [.movie, .series])
        #expect(items[0].images == [.primary: "p1", .thumb: "t1", .backdrop(): "b0"])
        #expect(items[0].primaryImageAspectRatio == 16.0 / 9)
    }

    @Test func asksForTheUsersItemsWithEveryImageTheCardsUse() async throws {
        let mock = MockJellyfinServer()
        let session = try await signIn(to: mock)

        _ = try await client.recentlyAdded(for: session, limit: 12)

        let request = try #require(mock.requests.last)
        let query = try #require(request.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }?.queryItems)
        #expect(request.url?.path == "/Items/Latest")
        #expect(query.contains(URLQueryItem(name: "userId", value: session.user.id)))
        #expect(query.contains(URLQueryItem(name: "limit", value: "12")))
        // The SDK sends a list as one query item per value.
        #expect(query.filter { $0.name == "enableImageTypes" }.map(\.value) == ["Primary", "Thumb", "Logo", "Backdrop"])
        // The posters' shapes, so the row can lay them out before they load.
        #expect(query.contains(URLQueryItem(name: "fields", value: "PrimaryImageAspectRatio")))
    }

    @Test func limitsHowManyItCanList() async throws {
        let mock = MockJellyfinServer(items: (1...5).map { .init(name: "Movie \($0)") })
        let session = try await signIn(to: mock)

        #expect(try await client.recentlyAdded(for: session, limit: 3).count == 3)
    }

    @Test func reportsASessionTheServerNoLongerAccepts() async throws {
        let mock = MockJellyfinServer()
        let session = try await signIn(to: mock)
        mock.revokeAllSessions()

        await #expect(throws: JellyfinError.unauthorized) { try await client.recentlyAdded(for: session) }
    }

    @Test func reportsAServerItCannotReach() async throws {
        let mock = MockJellyfinServer()
        let session = try await signIn(to: mock)
        let unreachable = UserSession(
            server: ServerInfo(id: session.server.id, name: "Gone", version: "10.11.2", url: MockJellyfinServer.uniqueURL()),
            user: session.user,
            accessToken: session.accessToken
        )

        await #expect(throws: JellyfinError.unreachable) { try await client.recentlyAdded(for: unreachable) }
    }

    // MARK: Home

    func query(of request: URLRequest?) throws -> [URLQueryItem] {
        try #require(request?.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }?.queryItems)
    }

    @Test func listsTheLatestOfOneLibrary() async throws {
        let movies = MockJellyfinServer.Library(name: "Movies", collectionType: "movies")
        let mock = MockJellyfinServer(libraries: [movies], items: [
            .init(name: "Arrival", libraryID: movies.id),
            .init(name: "Severance", type: "Series", libraryID: "shows"),
        ])
        let session = try await signIn(to: mock)

        let items = try await client.recentlyAdded(for: session, in: movies.id)

        #expect(items.map(\.name) == ["Arrival"])
        #expect(try query(of: mock.requests.last).contains(URLQueryItem(name: "parentId", value: movies.id)))
    }

    @Test func listsASeasonWithNewEpisodesAsItsShowOnce() async throws {
        let shows = MockJellyfinServer.Library(name: "TV Shows", collectionType: "tvshows")
        // Elsewhere, so only its seasons are among the latest.
        let stick = MockJellyfinServer.Item(name: "Stick", type: "Series", libraryID: "elsewhere")
        var seasonOne = MockJellyfinServer.Item(name: "Season 1", type: "Season", libraryID: shows.id)
        seasonOne.seriesID = stick.id
        var seasonTwo = MockJellyfinServer.Item(name: "Season 2", type: "Season", libraryID: shows.id)
        seasonTwo.seriesID = stick.id
        let mock = MockJellyfinServer(libraries: [shows], items: [
            seasonTwo,
            .init(name: "Severance", type: "Series", libraryID: shows.id),
            seasonOne,
            stick,
        ])
        let session = try await signIn(to: mock)

        let items = try await client.recentlyAdded(for: session, in: shows.id)

        #expect(items.map(\.name) == ["Stick", "Severance"])
        #expect(items.map(\.kind) == [.series, .series])
        #expect(items.map(\.hasNewSeason) == [true, false])
        #expect(try query(of: mock.requests.last).contains(URLQueryItem(name: "ids", value: stick.id)))
    }

    @Test func listsAnEpisodeAddedOnItsOwnAsItsShow() async throws {
        let shows = MockJellyfinServer.Library(name: "TV Shows", collectionType: "tvshows")
        // Elsewhere, so only its episodes are among the latest.
        let stick = MockJellyfinServer.Item(name: "Stick", type: "Series", primaryImageAspectRatio: 2.0 / 3, libraryID: "elsewhere")
        var episode = MockJellyfinServer.Item(name: "Pilot", type: "Episode", primaryImageAspectRatio: 16.0 / 9, libraryID: shows.id)
        episode.seriesID = stick.id
        let mock = MockJellyfinServer(libraries: [shows], items: [
            episode,
            .init(name: "Severance", type: "Series", libraryID: shows.id),
            stick,
        ])
        let session = try await signIn(to: mock)

        let items = try await client.recentlyAdded(for: session, in: shows.id)

        // The show, with its poster's shape rather than the episode's still's.
        #expect(items.map(\.name) == ["Stick", "Severance"])
        #expect(items.map(\.kind) == [.series, .series])
        #expect(items.first?.primaryImageAspectRatio == 2.0 / 3)
        #expect(items.map(\.hasNewSeason) == [false, false])
        #expect(try query(of: mock.requests.last).contains(URLQueryItem(name: "ids", value: stick.id)))
    }

    @Test func listsWhatsPartlyWatchedWithHowFar() async throws {
        var arrival = MockJellyfinServer.Item(name: "Arrival")
        arrival.runtimeMinutes = 120
        arrival.watchedMinutes = 30
        let mock = MockJellyfinServer(items: [arrival, .init(name: "Dune")])
        let session = try await signIn(to: mock)

        let items = try await client.resumeItems(for: session)

        #expect(items.map(\.name) == ["Arrival"])
        #expect(items.first?.userData.playbackPosition == .seconds(30 * 60))
        #expect(items.first?.runtime == .seconds(120 * 60))
        let request = mock.requests.last
        #expect(request?.url?.path == "/UserItems/Resume")
        #expect(try query(of: request).contains(URLQueryItem(name: "mediaTypes", value: "Video")))
    }

    @Test func listsTheNextEpisodesLeavingOutStartedOnes() async throws {
        var episode = MockJellyfinServer.Item(name: "The Bridge", type: "Episode")
        episode.isNextUp = true
        episode.seriesName = "Andor"
        episode.seasonNumber = 1
        episode.episodeNumber = 5
        let mock = MockJellyfinServer(items: [episode, .init(name: "Dune")])
        let session = try await signIn(to: mock)

        let items = try await client.nextUp(for: session)

        #expect(items.map(\.name) == ["The Bridge"])
        #expect(items.first?.episode?.seasonNumber == 1)
        #expect(items.first?.episode?.episodeNumber == 5)
        let request = mock.requests.last
        #expect(request?.url?.path == "/Shows/NextUp")
        #expect(try query(of: request).contains(URLQueryItem(name: "enableResumable", value: "false")))
    }

    @Test func readsWhichLibrariesTheUserLeftOutOfTheirLatest() async throws {
        let mock = MockJellyfinServer(librariesLeftOutOfLatest: ["kids", "4k"])
        let session = try await signIn(to: mock)

        #expect(try await client.librariesLeftOutOfLatest(for: session) == ["kids", "4k"])
    }

    @Test func givesEachCardItsTMDbIDFromItsProviderIDs() async throws {
        var arrival = MockJellyfinServer.Item(name: "Arrival")
        arrival.tmdbID = 329_865
        let mock = MockJellyfinServer(items: [arrival, .init(name: "Home Video")])
        let session = try await signIn(to: mock)

        let items = try await client.recentlyAdded(for: session)

        #expect(items.map(\.tmdbID) == [329_865, nil])
        #expect(items.allSatisfy { $0.isOnServer })
        #expect(try query(of: mock.requests.last).contains(URLQueryItem(name: "fields", value: "ProviderIds")))
    }

    @Test func listsTheTMDbIDsOfTheMoviesTheUserCanSee() async throws {
        var arrival = MockJellyfinServer.Item(name: "Arrival")
        arrival.tmdbID = 329_865
        var dune = MockJellyfinServer.Item(name: "Dune")
        dune.tmdbID = 438_631
        let mock = MockJellyfinServer(items: [arrival, dune, .init(name: "Home Video")])
        let session = try await signIn(to: mock)

        // By each movie's identifier on the server, so a movie's own is found among them too.
        #expect(try await client.movieTMDbIDs(for: session) == [arrival.id: 329_865, dune.id: 438_631])
        let query = try query(of: mock.requests.last)
        #expect(query.contains(URLQueryItem(name: "includeItemTypes", value: "Movie")))
        #expect(query.contains(URLQueryItem(name: "hasTmdbId", value: "true")))
        #expect(query.contains(URLQueryItem(name: "recursive", value: "true")))
        // Only what it needs: no images or user data for a whole library.
        #expect(query.contains(URLQueryItem(name: "enableImages", value: "false")))
        #expect(query.contains(URLQueryItem(name: "enableUserData", value: "false")))
    }

    @Test func readsTheTMDbIDWhateverCaseItsProviderIsIn() {
        #expect(tmdbProviderID(in: ["Tmdb": "603"]) == 603)
        #expect(tmdbProviderID(in: ["tmdb": "603", "Imdb": "tt0133093"]) == 603)
        #expect(tmdbProviderID(in: ["Imdb": "tt0133093"]) == nil)
        #expect(tmdbProviderID(in: ["Tmdb": "not a number"]) == nil)
        #expect(tmdbProviderID(in: nil) == nil)
    }
}
