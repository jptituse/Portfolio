import Foundation
import PortfolioShared
import PortfolioSharedJellyfinClient
import PortfolioSharedSeerrClient
import PortfolioSharedTestSupport
import Testing

@testable import PortfolioSharedUI

/// Seerr through the profile's server, where Portfolio's plugin reaches a Seerr for them as their own
/// Seerr account, so nothing is connected or signed in to on this device.
@MainActor
struct MovieRequestsThroughServerTests {
    let client = JellyfinServerClient.mocked
    let sessionManager = SessionManager(store: MediaServerStore(storage: InMemorySecureStorage()), authority: JellyfinServerClient.mocked)
    let preferences = DevicePreferences(defaults: .forTesting())

    /// Arrival is on the server; Seerr recommends Contact for it, which isn't.
    let jellyfin: MockJellyfinServer = {
        var arrival = MockJellyfinServer.Item(name: "Arrival")
        arrival.tmdbID = 1
        return MockJellyfinServer(accounts: [.init(name: "alex", password: "hunter2")], items: [arrival])
    }()

    let seerr: MockSeerrServer

    init() {
        var arrival = MockSeerrServer.Movie(id: 1, title: "Arrival")
        arrival.recommendations = [3]
        seerr = MockSeerrServer(jellyfin: jellyfin, movies: [arrival, .init(id: 3, title: "Contact")])
    }

    /// Alex's profile open, with Seerr's accounts as `accounts` keeps them.
    func open(_ accounts: SeerrAccounts = .mocked()) async throws -> (profile: ProfileID, requests: MovieRequests) {
        let info = try await client.validateServer(at: jellyfin.url)
        let alex = try await client.signIn(to: info, username: "alex", password: "hunter2")
        try sessionManager.signIn(alex)
        let current = CurrentProfileViewModel(client: client, sessionManager: sessionManager, seerr: accounts, devicePreferences: preferences, defaults: .forTesting())
        return (ProfileID(serverID: info.id, userID: alex.user.id), current.movieRequests)
    }

    /// Arrival, as the server lists it.
    func watched() async throws -> MediaItem {
        let session = try #require(sessionManager.state.session)
        return try #require(try await client.recentlyAdded(for: session).first { $0.name == "Arrival" })
    }

    /// What was asked of Seerr through the server: not the plugin's own checks of titles, which a profile
    /// signed in to a Seerr of its own asks too.
    func throughServer() -> [URLRequest] {
        jellyfin.requests.filter { $0.url?.path.hasPrefix("/Portfolio/Seerr/api/v1/") == true }
    }

    @Test func reachesSeerrThroughTheServerWithNothingToSignIn() async throws {
        jellyfin.portfolioPlugin = .init(seerr: seerr)
        let accounts = SeerrAccounts.mocked()
        let (profile, requests) = try await open(accounts)
        #expect(!requests.isAvailable)

        await requests.findSeerrThroughServer(waitingAtMost: .seconds(10))

        #expect(requests.isAvailable)
        #expect(accounts.seerrThroughServer(for: profile)?.account?.user.name == "alex")
        #expect(accounts.seerrThroughServer(for: profile)?.account?.version == seerr.version)
        #expect(accounts.session(for: profile) == nil)
        let suggested = await requests.suggestions(like: try await watched())
        #expect(suggested.map(\.name) == ["Contact"])
        #expect(throughServer().contains { $0.url?.path == "/Portfolio/Seerr/api/v1/movie/1/recommendations" })
        // Signed in to the server, never to Seerr.
        #expect(!seerr.requests.contains { $0.url?.path.hasPrefix("/api/v1/auth/jellyfin") == true })
    }

    @Test func requestsAsTheProfilesOwnSeerrAccount() async throws {
        jellyfin.portfolioPlugin = .init(seerr: seerr)
        let (_, requests) = try await open()
        await requests.findSeerrThroughServer(waitingAtMost: .seconds(10))
        let contact = try #require(await requests.suggestions(like: try await watched()).first)

        _ = try await requests.request(contact, options: nil)

        #expect(seerr.movieRequests.map(\.requestedBy) == ["alex"])
        #expect(seerr.movieRequests.map(\.tmdbID) == [3])
    }

    @Test func reportsSubtitlesThroughTheServerAsTheProfilesOwnSeerrAccount() async throws {
        seerr.movies[0].mediaStatus = 5
        seerr.permissions = ["alex": MockSeerrServer.createIssuesPermission]
        jellyfin.portfolioPlugin = .init(seerr: seerr)
        let (_, requests) = try await open()
        await requests.findSeerrThroughServer(waitingAtMost: .seconds(10))
        let arrival = try await watched()

        #expect(await requests.canReportIssues())
        let target = try #require(try await requests.reportTarget(for: arrival))
        let id = try await requests.report(.subtitles, of: target, in: "English")
        seerr.resolveIssue(id)

        #expect(seerr.issues.map(\.issueType) == [3])
        #expect(seerr.issues.map(\.reportedBy) == ["alex"])
        #expect(throughServer().contains { $0.httpMethod == "POST" && $0.url?.path == "/Portfolio/Seerr/api/v1/issue" })
        // Followed through the server too, until it's marked fixed.
        #expect(try await requests.issue(id)?.isResolved == true)
        #expect(throughServer().contains { $0.httpMethod == "GET" && $0.url?.path == "/Portfolio/Seerr/api/v1/issue/\(id)" })
    }

    @Test func asksTheServerOnceWhileItsWordStands() async throws {
        jellyfin.portfolioPlugin = .init(seerr: seerr)
        let (_, requests) = try await open()

        await requests.findSeerrThroughServer(waitingAtMost: .seconds(10))
        await requests.findSeerrThroughServer(waitingAtMost: .seconds(10))

        #expect(throughServer().count { $0.url?.path == "/Portfolio/Seerr/api/v1/auth/me" } == 1)
    }

    @Test func asksTheServerAgainOnceItsWordIsOld() async throws {
        jellyfin.portfolioPlugin = .init(seerr: seerr)
        let accounts = SeerrAccounts.mocked()
        let (profile, requests) = try await open(accounts)
        await requests.findSeerrThroughServer(waitingAtMost: .seconds(10))
        requests.throughServerLifetime = .zero
        jellyfin.portfolioPlugin = .init()

        // What it said stands meanwhile, without waiting for it.
        await requests.findSeerrThroughServer(waitingAtMost: .seconds(10))
        for _ in 0..<300 where accounts.seerrThroughServer(for: profile) != SeerrThroughServer.none {
            try? await Task.sleep(for: .milliseconds(10))
        }

        #expect(accounts.seerrThroughServer(for: profile) == SeerrThroughServer.none)
        #expect(!requests.isAvailable)
    }

    @Test func isntAvailableWithoutThePlugin() async throws {
        let accounts = SeerrAccounts.mocked()
        let (profile, requests) = try await open(accounts)

        await requests.findSeerrThroughServer(waitingAtMost: .seconds(10))

        #expect(accounts.seerrThroughServer(for: profile) == SeerrThroughServer.none)
        #expect(!requests.isAvailable)
        #expect(await requests.suggestions(like: try await watched()).isEmpty)
    }

    @Test func isntAvailableWithoutASeerrAccount() async throws {
        jellyfin.portfolioPlugin = .init(seerr: seerr, usersWithoutSeerrAccounts: ["alex"])
        let accounts = SeerrAccounts.mocked()
        let (profile, requests) = try await open(accounts)

        await requests.findSeerrThroughServer(waitingAtMost: .seconds(10))

        #expect(accounts.seerrThroughServer(for: profile) == .noAccount)
        #expect(!requests.isAvailable)
    }

    @Test func asksTheServerAgainOnceSeerrTurnsARequestThroughItAway() async throws {
        jellyfin.portfolioPlugin = .init(seerr: seerr)
        let accounts = SeerrAccounts.mocked()
        let (profile, requests) = try await open(accounts)
        await requests.findSeerrThroughServer(waitingAtMost: .seconds(10))
        // Seerr's account for them goes, and the plugin can't give them another.
        jellyfin.portfolioPlugin = .init(seerr: seerr, usersWithoutSeerrAccounts: ["alex"])

        let suggested = await requests.suggestions(like: try await watched())

        #expect(suggested.isEmpty)
        #expect(accounts.seerrThroughServer(for: profile) == .noAccount)
        #expect(!requests.isAvailable)
    }

    /// The owner's call: "Server's plugin wins".
    @Test func theServersSeerrWinsOverASignInOfTheirOwn() async throws {
        jellyfin.portfolioPlugin = .init(seerr: seerr)
        let accounts = SeerrAccounts.mocked()
        let (profile, requests) = try await open(accounts)
        try accounts.connect(try await accounts.client.validateServer(at: seerr.url), to: profile.serverID)
        try await accounts.signIn(as: try #require(sessionManager.state.session), jellyfin: client)

        await requests.findSeerrThroughServer(waitingAtMost: .seconds(10))
        let suggested = await requests.suggestions(like: try await watched())

        #expect(suggested.map(\.name) == ["Contact"])
        #expect(requests.seerrSession?.isThroughServer == true)
        #expect(throughServer().contains { $0.url?.path == "/Portfolio/Seerr/api/v1/movie/1/recommendations" })
        // Their own sign-in stays, should the server stop reaching Seerr for them.
        #expect(accounts.session(for: profile) != nil)
    }

    @Test func aSignInOfTheirOwnStandsWhereTheServersSeerrHasNoAccountForThem() async throws {
        jellyfin.portfolioPlugin = .init(seerr: seerr, usersWithoutSeerrAccounts: ["alex"])
        let accounts = SeerrAccounts.mocked()
        let (profile, requests) = try await open(accounts)
        try accounts.connect(try await accounts.client.validateServer(at: seerr.url), to: profile.serverID)
        try await accounts.signIn(as: try #require(sessionManager.state.session), jellyfin: client)

        await requests.findSeerrThroughServer(waitingAtMost: .seconds(10))
        let suggested = await requests.suggestions(like: try await watched())

        #expect(accounts.seerrThroughServer(for: profile) == .noAccount)
        #expect(suggested.map(\.name) == ["Contact"])
        #expect(requests.seerrSession?.isThroughServer == false)
        #expect(!throughServer().contains { $0.url?.path == "/Portfolio/Seerr/api/v1/movie/1/recommendations" })
    }

    @Test func waitsNoLongerThanAskedForTheServersWord() async throws {
        jellyfin.portfolioPlugin = .init(seerr: seerr)
        jellyfin.hold("/Portfolio/Seerr/api/v1/auth/me")
        defer { jellyfin.release("/Portfolio/Seerr/api/v1/auth/me") }
        let (_, requests) = try await open()

        let started = ContinuousClock.now
        await requests.findSeerrThroughServer(waitingAtMost: .milliseconds(100))

        #expect(ContinuousClock.now - started < .seconds(5))
        #expect(!requests.isAvailable)
    }
}
