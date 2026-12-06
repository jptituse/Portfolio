import Foundation
import PortfolioShared
import PortfolioSharedJellyfinClient
import PortfolioSharedTestSupport
import Testing

@testable import PortfolioSharedSeerrClient

/// The Seerr each server goes with, and each profile's own sign-in to it, kept in the Keychain.
@MainActor
struct SeerrAccountsTests {
    let storage = InMemorySecureStorage()
    let jellyfin = MockJellyfinServer(accounts: [.init(name: "alex", password: "hunter2"), .init(name: "sam", password: "swordfish")])
    let mediaServer = "living-room"

    var alex: ProfileID { ProfileID(serverID: mediaServer, userID: "alex-id") }
    var sam: ProfileID { ProfileID(serverID: mediaServer, userID: "sam-id") }

    /// A Seerr set up with `jellyfin`, signing in with passwords.
    func makeSeerr() -> MockSeerrServer {
        MockSeerrServer(jellyfin: jellyfin, supportsQuickConnect: false)
    }

    /// Accounts with `seerr` connected to the media server.
    func connected(to seerr: MockSeerrServer) async throws -> SeerrAccounts {
        let accounts = SeerrAccounts.mocked(storage: storage)
        try accounts.connect(try await accounts.client.validateServer(at: seerr.url), to: mediaServer)
        return accounts
    }

    @Test func keepsEachProfilesSignInAcrossLaunches() async throws {
        let seerr = makeSeerr()
        let accounts = try await connected(to: seerr)

        try await accounts.signIn(alex, username: "alex", password: "hunter2")
        try await accounts.signIn(sam, username: "sam", password: "swordfish")

        let relaunched = SeerrAccounts.mocked(storage: storage)
        #expect(relaunched.server(for: mediaServer)?.url == seerr.url)
        #expect(relaunched.session(for: alex)?.user.name == "alex")
        #expect(relaunched.session(for: sam)?.user.name == "sam")
        #expect(relaunched.session(for: alex) != relaunched.session(for: sam))
    }

    @Test func signsInOnlyOnceASeerrIsConnected() async throws {
        let accounts = SeerrAccounts.mocked(storage: storage)

        await #expect(throws: SeerrError.notConnected) { try await accounts.signIn(alex, username: "alex", password: "hunter2") }
    }

    @Test func keepsTheSignInsOfASeerrThatMoved() async throws {
        let seerr = makeSeerr()
        let accounts = try await connected(to: seerr)
        try await accounts.signIn(alex, username: "alex", password: "hunter2")

        let moved = SeerrServer(url: URL(string: "http://seerr.example:5055")!, version: "3.5.2")
        try accounts.connect(moved, to: mediaServer)

        #expect(accounts.session(for: alex)?.server == moved)
        #expect(accounts.session(for: alex)?.user.name == "alex")
    }

    @Test func signsOutHereAndOnSeerr() async throws {
        let seerr = makeSeerr()
        let accounts = try await connected(to: seerr)
        try await accounts.signIn(alex, username: "alex", password: "hunter2")

        await accounts.signOut(alex)

        #expect(accounts.session(for: alex) == nil)
        #expect(SeerrAccounts.mocked(storage: storage).session(for: alex) == nil)
        #expect(seerr.activeSessions.isEmpty)
        // Still connected, for signing in again.
        #expect(accounts.server(for: mediaServer) != nil)
    }

    @Test func disconnectingSignsEveryoneOnTheServerOut() async throws {
        let seerr = makeSeerr()
        let accounts = try await connected(to: seerr)
        try await accounts.signIn(alex, username: "alex", password: "hunter2")
        try await accounts.signIn(sam, username: "sam", password: "swordfish")
        let elsewhere = ProfileID(serverID: "other-server", userID: "alex-id")
        try accounts.connect(try await accounts.client.validateServer(at: seerr.url), to: "other-server")
        try await accounts.signIn(elsewhere, username: "alex", password: "hunter2")

        try await accounts.disconnect(mediaServer)

        #expect(accounts.server(for: mediaServer) == nil)
        #expect(accounts.session(for: alex) == nil)
        #expect(accounts.session(for: sam) == nil)
        // Another server's Seerr stays.
        #expect(accounts.session(for: elsewhere) != nil)
        #expect(seerr.activeSessions.count == 1)
    }

    @Test func keepsOnlyWhatGoesWithTheServersAndAccountsStillHere() async throws {
        let seerr = makeSeerr()
        let accounts = try await connected(to: seerr)
        try await accounts.signIn(alex, username: "alex", password: "hunter2")
        try await accounts.signIn(sam, username: "sam", password: "swordfish")
        try accounts.connect(SeerrServer(url: URL(string: "http://seerr.example:5055")!, version: "3.5.2"), to: "removed-server")
        // Sam signed out of the server; the other server was removed.
        let server = MediaServer(
            server: ServerInfo(id: mediaServer, name: "Living Room", version: "10.11.2", url: URL(string: "http://tv.local:8096")!),
            users: [
                User(id: "alex-id", name: "alex", serverID: mediaServer, primaryImageTag: nil),
                User(id: "sam-id", name: "sam", serverID: mediaServer, primaryImageTag: nil),
            ],
            accessTokens: ["alex-id": "token"]
        )

        accounts.keep(only: [server])

        #expect(accounts.session(for: alex) != nil)
        #expect(accounts.session(for: sam) == nil)
        #expect(accounts.server(for: "removed-server") == nil)
        #expect(accounts.server(for: mediaServer) != nil)
    }

    @Test func forgetsEverythingAsTheAppStartsOver() async throws {
        let seerr = makeSeerr()
        let accounts = try await connected(to: seerr)
        try await accounts.signIn(alex, username: "alex", password: "hunter2")

        try await accounts.removeAll()

        #expect(accounts.servers.isEmpty)
        #expect(storage.contents[SeerrStore.key] == nil)
        #expect(seerr.activeSessions.isEmpty)
    }

    @Test func startsOverWhenWhatsSavedCantBeRead() {
        storage.setRaw(Data("not json".utf8), forKey: SeerrStore.key)

        let accounts = SeerrAccounts.mocked(storage: storage)

        #expect(accounts.servers.isEmpty)
        #expect(storage.contents[SeerrStore.key] == nil)
    }

    @Test func changesNothingIfItCantSave() async throws {
        let accounts = SeerrAccounts.mocked(storage: storage)
        storage.failAllCalls(with: TestError())

        #expect(throws: TestError.self) {
            try accounts.connect(SeerrServer(url: URL(string: "http://seerr.local:5055")!, version: "3.5.2"), to: mediaServer)
        }
        #expect(accounts.server(for: mediaServer) == nil)
    }

    // MARK: TMDb

    @Test func usesTheKeyTheAppShipsWith() throws {
        let key = try #require(TMDbKey(MockTMDbServer.sampleAPIKey))

        #expect(SeerrAccounts.mocked(storage: storage, tmdbKey: key).tmdbCredential == key)
        #expect(SeerrAccounts.mocked(storage: storage).tmdbCredential == nil)
        // It's the app's, not kept with anything.
        #expect(storage.contents.isEmpty)
    }

    @Test func stopsUsingTheKeyOnceTMDbTurnsItDown() throws {
        let key = try #require(TMDbKey(MockTMDbServer.sampleAPIKey))
        let accounts = SeerrAccounts.mocked(storage: storage, tmdbKey: key)

        accounts.tmdbKeyWasTurnedDown(try #require(TMDbKey("ffffffffffffffffffffffffffffffff")))
        #expect(accounts.tmdbCredential == key)

        accounts.tmdbKeyWasTurnedDown(key)
        #expect(accounts.isTMDbKeyTurnedDown)
        #expect(accounts.tmdbCredential == nil)
    }

    @Test func keepsTheKeyThroughRemovingEverything() async throws {
        let key = try #require(TMDbKey(MockTMDbServer.sampleAPIKey))
        let accounts = SeerrAccounts.mocked(storage: storage, tmdbKey: key)
        let seerr = makeSeerr()
        try accounts.connect(try await accounts.client.validateServer(at: seerr.url), to: mediaServer)

        try await accounts.removeAll()

        #expect(accounts.tmdbCredential == key)
    }
}
