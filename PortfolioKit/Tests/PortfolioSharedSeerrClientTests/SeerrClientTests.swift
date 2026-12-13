import Foundation
import PortfolioShared
import PortfolioSharedJellyfinClient
import PortfolioSharedTestSupport
import Testing

@testable import PortfolioSharedSeerrClient

/// Finding Seerr, and signing in to it with a Jellyfin account and out again.
struct SeerrClientTests {
    let client = SeerrClient.mocked
    let jellyfinClient = JellyfinServerClient.mocked

    /// Someone signed in to `jellyfin`, as a profile is.
    func profile(on jellyfin: MockJellyfinServer) async throws -> UserSession {
        let server = try await jellyfinClient.validateServer(at: jellyfin.url)
        return try await jellyfinClient.signIn(to: server, username: "alex", password: "hunter2")
    }

    /// Signs `profile` in to `seerr` through Quick Connect, entering the code on Jellyfin as the app does.
    func signIn(_ profile: UserSession, to seerr: MockSeerrServer) async throws -> SeerrSession {
        let server = try await client.validateServer(at: seerr.url)
        return try await client.signIn(to: server) { [jellyfinClient] code in
            try await jellyfinClient.authorizeQuickConnect(code: code, session: profile)
        }
    }

    // MARK: Finding Seerr

    @Test func triesATypedAddressOverHTTPSThenOverHTTPOnSeerrsPort() {
        #expect(SeerrClient.candidates(for: "seerr.local").map(\.absoluteString) == ["https://seerr.local", "http://seerr.local:5055"])
        #expect(SeerrClient.candidates(for: " 192.168.1.10:8000 ").map(\.absoluteString) == ["https://192.168.1.10:8000", "http://192.168.1.10:8000"])
        #expect(SeerrClient.candidates(for: "http://seerr.local:5055/").map(\.absoluteString) == ["http://seerr.local:5055"])
        #expect(SeerrClient.candidates(for: "https://example.com/seerr").map(\.absoluteString) == ["https://example.com/seerr"])
        #expect(SeerrClient.candidates(for: "").isEmpty)
        #expect(SeerrClient.candidates(for: "two words").isEmpty)
        #expect(SeerrClient.candidates(for: "ftp://seerr.local").isEmpty)
    }

    @Test func findsSeerrAndItsVersion() async throws {
        let seerr = MockSeerrServer(version: "3.5.2")

        let server = try await client.validateServer(at: seerr.url)

        #expect(server == SeerrServer(url: seerr.url, version: "3.5.2"))
        #expect(seerr.requests.last?.url?.path == "/api/v1/status")
    }

    @Test func findsSeerrOverHTTPOnItsPortWhenTheAddressHasNoScheme() async throws {
        let seerr = MockSeerrServer(url: MockSeerrServer.uniqueURL(scheme: "http", port: 5055))

        let server = try await client.validateServer(at: try #require(seerr.url.host()))

        #expect(server.url == seerr.url)
    }

    @Test func saysWhenSomethingElseAnswers() async throws {
        let router = MockSeerrServer(behavior: .otherWebServer(status: 404))
        await #expect(throws: SeerrError.notSeerr) { try await client.validateServer(at: router.url) }

        let nothing = MockSeerrServer(behavior: .offline)
        await #expect(throws: SeerrError.unreachable) { try await client.validateServer(at: nothing.url) }
    }

    // MARK: Signing in

    @Test func signsInWithTheProfilesJellyfinAccountThroughQuickConnect() async throws {
        let jellyfin = MockJellyfinServer()
        let seerr = MockSeerrServer(jellyfin: jellyfin)
        let profile = try await profile(on: jellyfin)

        let session = try await signIn(profile, to: seerr)

        #expect(session.user.name == "alex")
        #expect(seerr.activeSessions == [session.cookie])
        // The code Seerr showed was entered on Jellyfin, as the profile.
        #expect(jellyfin.requests.contains { $0.url?.path == "/QuickConnect/Authorize" })
        #expect(try await client.user(of: session).name == "alex")
    }

    @Test func sendsNoPasswordToSignInThroughQuickConnect() async throws {
        let jellyfin = MockJellyfinServer()
        let seerr = MockSeerrServer(jellyfin: jellyfin)

        _ = try await signIn(try await profile(on: jellyfin), to: seerr)

        let paths = seerr.requests.compactMap(\.url?.path)
        #expect(paths.contains("/api/v1/auth/jellyfin/quickconnect/initiate"))
        #expect(paths.contains("/api/v1/auth/jellyfin/quickconnect/authenticate"))
        #expect(!paths.contains("/api/v1/auth/jellyfin"))
    }

    @Test func saysWhenSeerrCantUseQuickConnect() async throws {
        let jellyfin = MockJellyfinServer()
        let profile = try await profile(on: jellyfin)

        // Older than 3.4.
        let older = MockSeerrServer(version: "3.3.0", jellyfin: jellyfin, supportsQuickConnect: false)
        await #expect(throws: SeerrError.quickConnectUnavailable) { try await signIn(profile, to: older) }

        // Its Jellyfin server has Quick Connect off.
        let off = MockSeerrServer(jellyfin: MockJellyfinServer(isQuickConnectEnabled: false))
        await #expect(throws: SeerrError.quickConnectUnavailable) { try await signIn(profile, to: off) }
    }

    @Test func saysWhenTheCodeIsntOneTheProfilesServerMade() async throws {
        // Seerr goes with another Jellyfin server, which made the code.
        let seerr = MockSeerrServer(jellyfin: MockJellyfinServer())
        let profilesServer = MockJellyfinServer()
        let profile = try await profile(on: profilesServer)

        await #expect(throws: JellyfinError.serverError(statusCode: 404)) { try await signIn(profile, to: seerr) }
        #expect(seerr.activeSessions.isEmpty)
    }

    @Test func saysWhenSeerrDoesntLetTheAccountIn() async throws {
        let jellyfin = MockJellyfinServer()
        let seerr = MockSeerrServer(jellyfin: jellyfin, allowsNewUsers: false)
        let profile = try await profile(on: jellyfin)

        await #expect(throws: SeerrError.accessDenied) { try await signIn(profile, to: seerr) }
        let server = try await client.validateServer(at: seerr.url)
        await #expect(throws: SeerrError.accessDenied) {
            try await client.signIn(to: server, username: "alex", password: "hunter2")
        }
    }

    @Test func letsInAnAccountSeerrHasImported() async throws {
        let jellyfin = MockJellyfinServer()
        let seerr = MockSeerrServer(jellyfin: jellyfin, allowsNewUsers: false, importedUsers: ["alex"])

        let session = try await signIn(try await profile(on: jellyfin), to: seerr)

        #expect(session.user == SeerrUser(id: 1, name: "alex"))
    }

    @Test func signsInWithAJellyfinPassword() async throws {
        let seerr = MockSeerrServer(jellyfin: MockJellyfinServer(), supportsQuickConnect: false)
        let server = try await client.validateServer(at: seerr.url)

        let session = try await client.signIn(to: server, username: "alex", password: "hunter2")

        #expect(session.user.name == "alex")
        await #expect(throws: SeerrError.wrongPassword) {
            try await client.signIn(to: server, username: "alex", password: "wrong")
        }
    }

    @Test func remembersWhichJellyfinAccountSignedIn() async throws {
        let jellyfin = MockJellyfinServer(accounts: [.init(name: "alex", password: "hunter2"), .init(name: "sam", password: "swordfish")])
        let seerr = MockSeerrServer(jellyfin: jellyfin)
        let profile = try await profile(on: jellyfin)

        // Through Quick Connect, as whoever entered the code, and with a password, as whoever's it is.
        let quickConnected = try await signIn(profile, to: seerr)
        let server = try await client.validateServer(at: seerr.url)
        let withPassword = try await client.signIn(to: server, username: "sam", password: "swordfish")

        #expect(quickConnected.account == .jellyfin(userID: profile.user.id))
        #expect(withPassword.account == .jellyfin(userID: jellyfin.accounts[1].id))
    }

    @Test func signsInWithOneOfSeerrsOwnAccountsByItsEmailAddress() async throws {
        let seerr = MockSeerrServer(jellyfin: MockJellyfinServer(), localAccounts: [.init(email: "kim@example.com", password: "letmein")])
        let server = try await client.validateServer(at: seerr.url)

        // Seerr reads the address in lowercase.
        let session = try await client.signIn(to: server, email: "Kim@Example.com", password: "letmein")

        #expect(session.account == .local)
        #expect(session.user.name == "kim@example.com")
        #expect(seerr.activeSessions == [session.cookie])
        #expect(seerr.requests.contains { $0.url?.path == "/api/v1/auth/local" })
        #expect(try await client.user(of: session).name == "kim@example.com")
        // An address Seerr doesn't know is turned away as a wrong password is.
        await #expect(throws: SeerrError.wrongPassword) {
            try await client.signIn(to: server, email: "kim@example.com", password: "wrong")
        }
        await #expect(throws: SeerrError.wrongPassword) {
            try await client.signIn(to: server, email: "nobody@example.com", password: "letmein")
        }
    }

    @Test func saysWhenSeerrTakesNoPasswordsOfAKind() async throws {
        let seerr = MockSeerrServer(
            jellyfin: MockJellyfinServer(),
            localAccounts: [.init(email: "kim@example.com", password: "letmein")],
            allowsJellyfinSignIn: false,
            allowsLocalSignIn: false
        )
        let server = try await client.validateServer(at: seerr.url)

        await #expect(throws: SeerrError.jellyfinSignInOff) {
            try await client.signIn(to: server, username: "alex", password: "hunter2")
        }
        await #expect(throws: SeerrError.localSignInOff) {
            try await client.signIn(to: server, email: "kim@example.com", password: "letmein")
        }
    }

    @Test func signsOutOnSeerr() async throws {
        let jellyfin = MockJellyfinServer()
        let seerr = MockSeerrServer(jellyfin: jellyfin)
        let session = try await signIn(try await profile(on: jellyfin), to: seerr)

        try await client.signOut(session)

        #expect(seerr.activeSessions.isEmpty)
        await #expect(throws: SeerrError.signedOut) { try await client.user(of: session) }
    }

    @Test func saysWhenSeerrHasLetTheSessionGo() async throws {
        let jellyfin = MockJellyfinServer()
        let seerr = MockSeerrServer(jellyfin: jellyfin)
        let session = try await signIn(try await profile(on: jellyfin), to: seerr)

        seerr.expireAllSessions()

        await #expect(throws: SeerrError.signedOut) { try await client.user(of: session) }
    }

    @Test func keepsEachPersonsSessionToTheirOwnRequests() async throws {
        let jellyfin = MockJellyfinServer(accounts: [.init(name: "alex", password: "hunter2"), .init(name: "sam", password: "swordfish")])
        let seerr = MockSeerrServer(jellyfin: jellyfin, supportsQuickConnect: false)
        let server = try await client.validateServer(at: seerr.url)

        let alex = try await client.signIn(to: server, username: "alex", password: "hunter2")
        let sam = try await client.signIn(to: server, username: "sam", password: "swordfish")

        #expect(try await client.user(of: alex).name == "alex")
        #expect(try await client.user(of: sam).name == "sam")
        // No cookie of its own: each request carries only its session's.
        let cookies = seerr.requests.filter { $0.url?.path == "/api/v1/auth/me" }.compactMap { $0.value(forHTTPHeaderField: "Cookie") }
        #expect(cookies == ["connect.sid=\(alex.cookie)", "connect.sid=\(sam.cookie)"])
    }

    @Test func sendsSeerrsCSRFTokenWithEachPostWhileItsProtectionIsOn() async throws {
        let jellyfin = MockJellyfinServer()
        let seerr = MockSeerrServer(jellyfin: jellyfin, csrfProtection: true, movies: [.init(id: 1, title: "Arrival")])

        let session = try await signIn(try await profile(on: jellyfin), to: seerr)
        let request = try await client.requestMovie(1, session: session)

        #expect(request.status == .requested)
        let post = try #require(seerr.requests.last { $0.httpMethod == "POST" })
        #expect(post.value(forHTTPHeaderField: "X-XSRF-TOKEN") != nil)
        #expect(post.value(forHTTPHeaderField: "Cookie")?.contains("_csrf=") == true)
    }

    @Test func neverLogsTheSessionCookie() {
        let session = SeerrSession(
            server: SeerrServer(url: URL(string: "http://seerr.local:5055")!, version: "3.5.2"),
            user: SeerrUser(id: 1, name: "alex"),
            account: .local,
            cookie: "s%3Asecret"
        )

        #expect(!String(describing: session).contains("secret"))
        #expect(!String(reflecting: session).contains("secret"))
    }
}
