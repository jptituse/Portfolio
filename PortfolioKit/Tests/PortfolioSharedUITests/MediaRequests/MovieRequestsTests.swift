import Foundation
import PortfolioShared
import PortfolioSharedJellyfinClient
import PortfolioSharedSeerrClient
import PortfolioSharedTestSupport
import Testing

@testable import PortfolioSharedUI

/// What Seerr suggests beyond the open profile's server, and asking for it, as Home's rows and a
/// suggestion's card will.
@MainActor
struct MovieRequestsTests {
    let client = JellyfinServerClient.mocked
    let sessionManager = SessionManager(store: MediaServerStore(storage: InMemorySecureStorage()), authority: JellyfinServerClient.mocked)
    let seerr = SeerrAccounts.mocked()
    let preferences = DevicePreferences(defaults: .forTesting())

    /// Movie 1, Arrival, is on the Jellyfin server; Seerr recommends Dune (2), which is too, then
    /// Contact (3) and Interstellar (4), which aren't.
    let jellyfin: MockJellyfinServer = {
        var arrival = MockJellyfinServer.Item(name: "Arrival")
        arrival.tmdbID = 1
        var dune = MockJellyfinServer.Item(name: "Dune")
        dune.tmdbID = 2
        return MockJellyfinServer(items: [arrival, dune, .init(name: "Home Video")])
    }()

    func makeSeerr(supportsQuickConnect: Bool = true) -> MockSeerrServer {
        var arrival = MockSeerrServer.Movie(id: 1, title: "Arrival")
        arrival.recommendations = [2, 3]
        arrival.similar = [4]
        return MockSeerrServer(jellyfin: jellyfin, supportsQuickConnect: supportsQuickConnect, movies: [
            arrival, .init(id: 2, title: "Dune"), .init(id: 3, title: "Contact"), .init(id: 4, title: "Interstellar"),
        ])
    }

    /// The open profile's, signed in to `seerr` unless told otherwise.
    func movieRequests(seerr server: MockSeerrServer, signsIn: Bool = true) async throws -> CurrentProfileViewModel {
        let info = try await client.validateServer(at: jellyfin.url)
        let session = try await client.signIn(to: info, username: "alex", password: "hunter2")
        try sessionManager.signIn(session)
        try seerr.connect(try await seerr.client.validateServer(at: server.url), to: info.id)
        if signsIn { try await seerr.signIn(as: session, jellyfin: client) }
        return CurrentProfileViewModel(client: client, sessionManager: sessionManager, seerr: seerr, devicePreferences: preferences, defaults: .forTesting())
    }

    /// Arrival, as the server lists it.
    func watched() async throws -> MediaItem {
        let session = try #require(sessionManager.state.session)
        return try #require(try await client.recentlyAdded(for: session).first { $0.name == "Arrival" })
    }

    @Test func suggestsSeerrsMoviesThatArentOnTheServer() async throws {
        let server = makeSeerr()
        let profile = try await movieRequests(seerr: server)

        let suggested = await profile.movieRequests.suggestions(like: try await watched())

        #expect(suggested.map(\.name) == ["Contact", "Interstellar"])
        #expect(suggested.allSatisfy { !$0.isOnServer })
        #expect(profile.movieRequests.images is SeerrImageResolver)
    }

    @Test func suggestsNothingTheProfileHasOnAnotherOfItsServers() async throws {
        let server = makeSeerr()
        let profile = try await movieRequests(seerr: server)
        // Contact is on the profile's account on another server.
        var contact = MockJellyfinServer.Item(name: "Contact")
        contact.tmdbID = 3
        let office = MockJellyfinServer(name: "Office", items: [contact])
        let officeSession = try await client.signIn(to: try await client.validateServer(at: office.url), username: "alex", password: "hunter2")
        try sessionManager.add(officeSession, joining: try #require(sessionManager.state.profile?.id))

        let suggested = await profile.movieRequests.suggestions(like: try await watched())

        #expect(suggested.map(\.name) == ["Interstellar"])
    }

    @Test func keepsWhereAskingForEachMovieItSuggestsHasGotToForTheirCards() async throws {
        let server = makeSeerr()
        // Contact is asked for already; someone declined a request for Interstellar.
        server.movies[2].mediaStatus = 2
        server.movies[3].mediaStatus = 1
        let profile = try await movieRequests(seerr: server)
        let updates = profile.movieRequests.updates

        let suggested = await profile.movieRequests.suggestions(like: try await watched())

        #expect(suggested.map(\.requestStatus) == [.requested, .notRequested])
        // A card of Contact loaded before that knew nothing of the request.
        let stale = MediaItem(id: "seerr-movie-3", name: "Contact", kind: .movie, tmdbID: 3, isOnServer: false, requestStatus: .notRequested)
        #expect(updates.status(for: stale) == .requested)
        #expect(MediaCardViewModel(item: stale, requestUpdates: updates).requestLabel == "Requested")
    }

    @Test func suggestsMoviesLikeOneOnTheServerFoundByItsIdentifierThere() async throws {
        let server = makeSeerr()
        let profile = try await movieRequests(seerr: server)
        let arrival = try await watched()
        // Besides whether the server checks titles, which it's asked once whatever it suggests.
        func asked() -> Int { jellyfin.requests.count { $0.url?.path != "/Portfolio/Info" } }
        let before = asked()

        let suggested = await profile.movieRequests.suggestions(likeMovie: arrival.id)

        #expect(suggested.map(\.name) == ["Contact", "Interstellar"])
        // Its TMDb ID comes with what's on the server, asked anyway.
        #expect(asked() == before + 1)
    }

    @Test func suggestsNothingLikeAMovieTheServerDoesntHave() async throws {
        let server = makeSeerr()
        let profile = try await movieRequests(seerr: server)

        #expect(await profile.movieRequests.suggestions(likeMovie: "not-on-the-server").isEmpty)
        #expect(!server.requests.contains { $0.url?.path.hasSuffix("/recommendations") == true })
    }

    @Test func asksWhatsOnTheServerAheadOnce() async throws {
        let server = makeSeerr()
        let profile = try await movieRequests(seerr: server)
        let arrival = try await watched()

        profile.movieRequests.prepareSuggestions()
        _ = await profile.movieRequests.suggestions(likeMovie: arrival.id)

        #expect(jellyfin.requests.filter { $0.url?.path == "/Items" && $0.url?.query?.contains("hasTmdbId=true") == true }.count == 1)
    }

    @Test func usesWhatTheServerLastSaidItHasWhileItsAskedAgain() async throws {
        let server = makeSeerr()
        let profile = try await movieRequests(seerr: server)
        let known = try await profile.movieRequests.serverMovieIDs()
        profile.movieRequests.serverMoviesLifetime = .zero
        jellyfin.hold("/Items", query: Self.serverMoviesQuery)

        // At once, though the server is slow to say again.
        #expect(try await profile.movieRequests.serverMovieIDs() == known)

        for _ in 0..<300 where jellyfin.heldRequests(for: "/Items", query: Self.serverMoviesQuery) == 0 {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(jellyfin.heldRequests(for: "/Items", query: Self.serverMoviesQuery) == 1, "It should be asked again meanwhile")
        jellyfin.release("/Items", query: Self.serverMoviesQuery)
    }

    @Test func stopsWaitingForWhatsOnTheServerAtACancelWhileItsStillAsked() async throws {
        let server = makeSeerr()
        let profile = try await movieRequests(seerr: server)
        jellyfin.hold("/Items", query: Self.serverMoviesQuery)
        let waiting = Task { try await profile.movieRequests.serverMovieIDs() }
        for _ in 0..<300 where jellyfin.heldRequests(for: "/Items", query: Self.serverMoviesQuery) == 0 {
            try await Task.sleep(for: .milliseconds(10))
        }

        waiting.cancel()

        await #expect(throws: CancellationError.self) { try await waiting.value }
        // What the server says once it does is kept, for whoever asks next.
        jellyfin.release("/Items", query: Self.serverMoviesQuery)
        #expect(try await profile.movieRequests.serverMovieIDs().values.sorted() == [1, 2])
        #expect(jellyfin.requests.count { $0.url?.query?.contains(Self.serverMoviesQuery) == true } == 1)
    }

    @Test func signsInAgainOnceForEveryAskMeanwhile() async throws {
        let server = makeSeerr()
        let profile = try await movieRequests(seerr: server)
        let arrival = try await watched()
        server.expireAllSessions()

        async let first = profile.movieRequests.suggestions(likeMovie: arrival.id)
        async let second = profile.movieRequests.suggestions(likeMovie: arrival.id)
        let (one, two) = await (first, second)

        #expect(one.map(\.name) == ["Contact", "Interstellar"])
        #expect(two.map(\.name) == ["Contact", "Interstellar"])
        #expect(server.activeSessions.count == 1)
    }

    @Test func asksWhatsOnTheServerOnceForEveryRow() async throws {
        let server = makeSeerr()
        let profile = try await movieRequests(seerr: server)
        let arrival = try await watched()

        async let first = profile.movieRequests.suggestions(like: arrival)
        async let second = profile.movieRequests.suggestions(like: arrival)
        _ = await (first, second)

        #expect(jellyfin.requests.filter { $0.url?.path == "/Items" && $0.url?.query?.contains("hasTmdbId=true") == true }.count == 1)
    }

    @Test func suggestsNothingUntilTheProfileSignsIn() async throws {
        let server = makeSeerr()
        let profile = try await movieRequests(seerr: server, signsIn: false)

        #expect(!profile.movieRequests.isAvailable)
        #expect(await profile.movieRequests.suggestions(like: try await watched()).isEmpty)
    }

    @Test func suggestsNothingWhileTheProfileHasSeerrOff() async throws {
        let server = makeSeerr()
        let profile = try await movieRequests(seerr: server)
        profile.preferences?.usesSeerr = false

        #expect(!profile.movieRequests.isAvailable)
        #expect(await profile.movieRequests.suggestions(like: try await watched()).isEmpty)
    }

    @Test func suggestsNothingForAMovieWithoutATMDbID() async throws {
        let server = makeSeerr()
        let profile = try await movieRequests(seerr: server)

        #expect(await profile.movieRequests.suggestions(like: MediaItem(id: "home", name: "Home Video", kind: .movie)).isEmpty)
    }

    @Test func signsInAgainWhenSeerrHasLetTheSignInGo() async throws {
        let server = makeSeerr()
        let profile = try await movieRequests(seerr: server)
        let id = try #require(profileID)
        let before = try #require(seerr.session(for: id))
        server.expireAllSessions()

        let suggested = await profile.movieRequests.suggestions(like: try await watched())

        #expect(suggested.map(\.name) == ["Contact", "Interstellar"])
        let after = try #require(seerr.session(for: id))
        #expect(after != before)
        #expect(server.activeSessions.count == 1)
    }

    @Test func forgetsASignInItCantRenew() async throws {
        let server = makeSeerr(supportsQuickConnect: false)
        let info = try await client.validateServer(at: jellyfin.url)
        let session = try await client.signIn(to: info, username: "alex", password: "hunter2")
        try sessionManager.signIn(session)
        try seerr.connect(try await seerr.client.validateServer(at: server.url), to: info.id)
        let id = try #require(profileID)
        try await seerr.signIn(id, username: "alex", password: "hunter2")
        let profile = CurrentProfileViewModel(client: client, sessionManager: sessionManager, seerr: seerr, devicePreferences: preferences, defaults: .forTesting())
        // Seerr let it go, and it's older than Quick Connect, so it can't be signed in again without a
        // password.
        server.expireAllSessions()

        #expect(await profile.movieRequests.suggestions(like: try await watched()).isEmpty)

        #expect(seerr.session(for: id) == nil)
        #expect(!profile.movieRequests.isAvailable)
    }

    /// The server asked which movies it has, by TMDb ID.
    static let serverMoviesQuery = "hasTmdbId=true"

    private var profileID: ProfileID? {
        sessionManager.state.session.map { ProfileID(serverID: $0.server.id, userID: $0.user.id) }
    }
}
