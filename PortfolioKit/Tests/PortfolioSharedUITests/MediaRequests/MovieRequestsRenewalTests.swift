import Foundation
import PortfolioShared
import PortfolioSharedJellyfinClient
import PortfolioSharedSeerrClient
import PortfolioSharedTestSupport
import Testing

@testable import PortfolioSharedUI

/// Signing in to Seerr again once it has let the open profile's sign-in go: as the account the sign-in
/// is, which needn't be the profile's own.
@MainActor
struct MovieRequestsRenewalTests {
    let client = JellyfinServerClient.mocked
    let sessionManager = SessionManager(store: MediaServerStore(storage: InMemorySecureStorage()), authority: JellyfinServerClient.mocked)
    let seerrStorage = InMemorySecureStorage()
    let preferences = DevicePreferences(defaults: .forTesting())

    /// Arrival is on the server; Seerr recommends Contact for it, which isn't.
    let jellyfin: MockJellyfinServer = {
        var arrival = MockJellyfinServer.Item(name: "Arrival")
        arrival.tmdbID = 1
        return MockJellyfinServer(accounts: [.init(name: "alex", password: "hunter2"), .init(name: "sam", password: "swordfish")], items: [arrival])
    }()

    func makeSeerr() -> MockSeerrServer {
        var arrival = MockSeerrServer.Movie(id: 1, title: "Arrival")
        arrival.recommendations = [3]
        return MockSeerrServer(
            jellyfin: jellyfin,
            localAccounts: [.init(email: "kim@example.com", password: "letmein")],
            movies: [arrival, .init(id: 3, title: "Contact")]
        )
    }

    var sam: MockJellyfinServer.Account { jellyfin.accounts[1] }

    /// Alex's profile open, Sam signed in on this device too, and `server` connected for them, with
    /// Seerr's accounts as `seerrStorage` keeps them.
    func open(with server: MockSeerrServer) async throws -> (profile: ProfileID, sam: UserSession, seerr: SeerrAccounts) {
        let info = try await client.validateServer(at: jellyfin.url)
        let sam = try await client.signIn(to: info, username: "sam", password: "swordfish")
        try sessionManager.add(sam)
        let alex = try await client.signIn(to: info, username: "alex", password: "hunter2")
        try sessionManager.signIn(alex)
        let seerr = SeerrAccounts.mocked(storage: seerrStorage)
        try seerr.connect(try await seerr.client.validateServer(at: server.url), to: info.id)
        return (ProfileID(serverID: info.id, userID: alex.user.id), sam, seerr)
    }

    func currentProfile(_ seerr: SeerrAccounts) -> CurrentProfileViewModel {
        CurrentProfileViewModel(client: client, sessionManager: sessionManager, seerr: seerr, devicePreferences: preferences, defaults: .forTesting())
    }

    /// Arrival, as the server lists it.
    func watched() async throws -> MediaItem {
        let session = try #require(sessionManager.state.session)
        return try #require(try await client.recentlyAdded(for: session).first { $0.name == "Arrival" })
    }

    func quickConnects() -> Int {
        jellyfin.requests.count { $0.url?.path == "/QuickConnect/Authorize" }
    }

    @Test func signsInAgainAsTheAccountItIs() async throws {
        let server = makeSeerr()
        let (profile, sam, seerr) = try await open(with: server)
        let before = try await seerr.signIn(profile, as: sam, jellyfin: client)
        server.expireAllSessions()

        let suggested = await currentProfile(seerr).movieRequests.suggestions(like: try await watched())

        #expect(suggested.map(\.name) == ["Contact"])
        let after = try #require(seerr.session(for: profile))
        #expect(after != before)
        #expect(after.user.name == "sam")
        #expect(after.account == .jellyfin(userID: self.sam.id))
        #expect(server.activeSessions.count == 1)
    }

    @Test func forgetsASignInAsAnAccountNoLongerSignedInHere() async throws {
        let server = makeSeerr()
        let (profile, sam, seerr) = try await open(with: server)
        try await seerr.signIn(profile, as: sam, jellyfin: client)
        // Sam signs out of this device; the profile's sign-in to Seerr as Sam stays until Seerr lets it go.
        await sessionManager.signOut(sam.user.id, on: profile.serverID)
        #expect(seerr.session(for: profile) != nil)
        let current = currentProfile(seerr)
        server.expireAllSessions()

        #expect(await current.movieRequests.suggestions(like: try await watched()).isEmpty)

        #expect(seerr.session(for: profile) == nil)
        #expect(!current.movieRequests.isAvailable)
        // Not signed in as Alex instead.
        #expect(quickConnects() == 1)
        #expect(server.activeSessions.isEmpty)
    }

    @Test func forgetsASignInWithSeerrsOwnAccount() async throws {
        let server = makeSeerr()
        let (profile, _, seerr) = try await open(with: server)
        try await seerr.signIn(profile, email: "kim@example.com", password: "letmein")
        let current = currentProfile(seerr)
        server.expireAllSessions()

        #expect(await current.movieRequests.suggestions(like: try await watched()).isEmpty)

        #expect(seerr.session(for: profile) == nil)
        #expect(quickConnects() == 0)
        #expect(!server.requests.contains { $0.url?.path == "/api/v1/auth/jellyfin/quickconnect/initiate" })
    }

    @Test func signsInAgainASignInSavedBeforeSignInsSaidWhoTheyAreAsTheProfile() async throws {
        let server = makeSeerr()
        let (profile, _, _) = try await open(with: server)
        // As the version before saved it, with a cookie Seerr has let go of: no account.
        let saved = """
            {"version":1,
             "servers":[{"mediaServerID":"\(profile.serverID)","server":{"url":"\(server.url.absoluteString)","version":"3.5.2"}}],
             "sessions":[{"profile":{"serverID":"\(profile.serverID)","userID":"\(profile.userID)"},
                          "session":{"server":{"url":"\(server.url.absoluteString)","version":"3.5.2"},"user":{"id":1,"name":"alex"},"cookie":"s%3Agone"}}]}
            """
        let storage = InMemorySecureStorage()
        storage.setRaw(Data(saved.utf8), forKey: "seerr")
        let seerr = SeerrAccounts.mocked(storage: storage)
        #expect(seerr.session(for: profile)?.account == .jellyfin(userID: profile.userID))

        let suggested = await currentProfile(seerr).movieRequests.suggestions(like: try await watched())

        #expect(suggested.map(\.name) == ["Contact"])
        let renewed = try #require(seerr.session(for: profile))
        #expect(renewed.user.name == "alex")
        #expect(renewed.account == .jellyfin(userID: profile.userID))
        #expect(quickConnects() == 1)
    }
}
