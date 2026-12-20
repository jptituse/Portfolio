import Foundation
import PortfolioShared
import PortfolioSharedJellyfinClient
import PortfolioSharedSeerrClient
import PortfolioSharedTestSupport
import Testing

@testable import PortfolioSharedUI

/// Signing an account in to Seerr with its Seerr menu's form of Seerr's address, a username and a
/// password (Settings › Profile & Accounts › the server › Seerr): Alex's profile is open on
/// a mock Jellyfin server that a mock Seerr is set up with, where Sam and Pat have accounts too, and Kim
/// has one of Seerr's own.
@MainActor
struct SeerrSignInTests {
    let client = JellyfinServerClient.mocked
    let sessionManager = SessionManager(store: MediaServerStore(storage: InMemorySecureStorage()), authority: JellyfinServerClient.mocked)
    let seerrStorage = InMemorySecureStorage()
    let jellyfin = MockJellyfinServer(name: "Living Room", accounts: [
        .init(name: "alex", password: "hunter2"),
        .init(name: "sam", password: "swordfish"),
        .init(name: "pat@example.com", password: "opensesame"),
    ])

    var sam: MockJellyfinServer.Account { jellyfin.accounts[1] }

    func makeSeerr(supportsQuickConnect: Bool = true) -> MockSeerrServer {
        MockSeerrServer(jellyfin: jellyfin, supportsQuickConnect: supportsQuickConnect, localAccounts: [.init(email: "kim@example.com", password: "letmein")])
    }

    /// Settings for Alex's open profile.
    ///
    /// - Parameters:
    ///   - samSignedIn: whether this device has Sam signed in, or only knows Sam as the server lists
    ///     them; nil, it doesn't know them.
    ///   - connecting: a Seerr to connect for the server first, as someone else on it would have.
    func settings(samSignedIn: Bool? = nil, connecting seerr: MockSeerrServer? = nil) async throws -> SettingsViewModel {
        let server = try await client.validateServer(at: jellyfin.url)
        if samSignedIn == true {
            try sessionManager.add(try await client.signIn(to: server, username: "sam", password: "swordfish"))
        }
        let session = try await client.signIn(to: server, username: "alex", password: "hunter2")
        try sessionManager.signIn(session)
        if samSignedIn == false {
            sessionManager.updateListedUsers(try await client.listedUsers(on: server), on: server.id)
        }
        let settings = SettingsViewModel(
            devicePreferences: DevicePreferences(defaults: .forTesting()),
            profilePreferences: ProfilePreferences(profile: ProfileID(serverID: server.id, userID: session.user.id), defaults: .forTesting()),
            sessionManager: sessionManager,
            client: client,
            seerr: .mocked(storage: seerrStorage),
            engine: ("AetherEngine", "7.59.0"),
            appVersion: "1.0 (12)"
        )
        if let seerr {
            try settings.seerr.connect(try await settings.seerr.client.validateServer(at: seerr.url.absoluteString), to: server.id)
        }
        return settings
    }

    /// The form to sign Alex in with, as the TV shows it over Settings, the address typed where none is
    /// connected yet.
    func signIn(to seerr: MockSeerrServer, in settings: SettingsViewModel) throws -> SeerrSignInViewModel {
        settings.signInToSeerr(try alex)
        let signIn = try #require(settings.seerrSignIn)
        if signIn.address.address.isEmpty { signIn.address = SeerrAddressFields(host: seerr.url.absoluteString) }
        return signIn
    }

    var alex: ProfileID {
        get throws {
            try #require(sessionManager.state.session.map { ProfileID(serverID: $0.server.id, userID: $0.user.id) })
        }
    }

    func signedIn(_ settings: SettingsViewModel) throws -> SeerrSession? {
        settings.seerr.session(for: try alex)
    }

    func accountRow(in settings: SettingsViewModel) throws -> SettingsMenu.Row? {
        settings.menu(.seerr(try alex)).row("account")
    }

    @Test func startsOnTheSeerrConnectedAndNamesTheAccountInItsPlaceholders() async throws {
        let seerr = makeSeerr()
        let settings = try await settings(connecting: seerr)
        let signIn = settings.makeSeerrSignIn(for: try alex)

        #expect(signIn.address == SeerrAddressFields(url: seerr.url))
        #expect(signIn.username.isEmpty)
        #expect(signIn.usernamePlaceholder == "alex")
        #expect(signIn.passwordPlaceholder == "alex’s sign-in to Living Room")
        #expect(signIn.tile?.name == "alex")
        #expect(signIn.tile?.detail == "Living Room")
        #expect(signIn.seerrDetails == "Seerr 3.5.2 at \(seerr.url.absoluteString)")
        #expect(signIn.canSignIn)
        // Nothing is asked of Seerr until it signs in.
        #expect(seerr.activeSessions.isEmpty)
    }

    /// As the TV types it, in one field.
    @Test func showsTheSeerrConnectedInOneFieldWithItsPort() async throws {
        let seerr = makeSeerr()
        let settings = try await settings(connecting: seerr)
        let signIn = settings.makeSeerrSignIn(for: try alex)

        #expect(signIn.addressText == "\(try #require(seerr.url.host())):5055")

        signIn.addressText = "seerr.example.com:6000"
        #expect(signIn.address == SeerrAddressFields(host: "seerr.example.com:6000"))
        #expect(signIn.address.address == "seerr.example.com:6000")
    }

    @Test func connectsSeerrAndSignsInAsTheAccountWithNoPasswordWhileItsFieldsAreEmpty() async throws {
        let seerr = makeSeerr()
        let settings = try await settings()
        settings.signInToSeerr(try alex)
        let signIn = try #require(settings.seerrSignIn)
        #expect(signIn.address == SeerrAddressFields())
        #expect(signIn.seerrDetails == nil)
        #expect(!signIn.canSignIn)

        signIn.address = SeerrAddressFields(host: seerr.url.absoluteString)
        #expect(signIn.canSignIn)
        await signIn.signIn()

        #expect(signIn.errorMessage == nil)
        #expect(settings.seerr.server(for: try alex.serverID)?.url == seerr.url)
        let session = try #require(try signedIn(settings))
        #expect(session.user.name == "alex")
        #expect(session.account == .jellyfin(userID: try alex.userID))
        // Through Quick Connect: no password went to Seerr.
        #expect(!seerr.requests.contains { $0.url?.path == "/api/v1/auth/jellyfin" })
        #expect(settings.seerrSignIn == nil)
        #expect(try accountRow(in: settings)?.title == "Sign Out")
        #expect(try accountRow(in: settings)?.value == "alex")
        #expect(try accountRow(in: settings)?.description == "Signed in to Seerr with your account on Living Room. Signs out on this Apple TV.")
    }

    @Test func signsInAsTheAccountWithItsPassword() async throws {
        let seerr = makeSeerr()
        let settings = try await settings(connecting: seerr)
        let signIn = try signIn(to: seerr, in: settings)

        signIn.password = "hunter2"
        await signIn.signIn()

        #expect(try signedIn(settings)?.account == .jellyfin(userID: try alex.userID))
        #expect(seerr.requests.contains { $0.url?.path == "/api/v1/auth/jellyfin" })
        #expect(signIn.password.isEmpty)
    }

    @Test func signsInAsAnotherAccountSignedInHereWithoutAPassword() async throws {
        let seerr = makeSeerr()
        let settings = try await settings(samSignedIn: true, connecting: seerr)
        let signIn = try signIn(to: seerr, in: settings)

        signIn.username = "Sam"
        await signIn.signIn()

        let session = try #require(try signedIn(settings))
        #expect(session.user.name == "sam")
        #expect(session.account == .jellyfin(userID: sam.id))
        #expect(!seerr.requests.contains { $0.url?.path == "/api/v1/auth/jellyfin" })
        #expect(try accountRow(in: settings)?.description == "Signed in to Seerr with sam’s account on Living Room. Signs out on this Apple TV.")
    }

    @Test func signsInAsAnotherAccountNotSignedInHereWithItsPassword() async throws {
        let seerr = makeSeerr()
        let settings = try await settings(samSignedIn: false, connecting: seerr)
        let signIn = try signIn(to: seerr, in: settings)

        signIn.username = " sam "
        signIn.password = "swordfish"
        await signIn.signIn()

        let session = try #require(try signedIn(settings))
        #expect(session.user.name == "sam")
        // Seerr says which Jellyfin account it is.
        #expect(session.account == .jellyfin(userID: sam.id))
        #expect(seerr.requests.contains { $0.url?.path == "/api/v1/auth/jellyfin" })
        #expect(!seerr.requests.contains { $0.url?.path == "/api/v1/auth/local" })
        // Sam isn't signed in here, so Seerr letting the sign-in go needs the password again.
        #expect(try accountRow(in: settings)?.description == "Signed in to Seerr with sam’s account on Living Room. Signs out on this Apple TV. Seerr lets a sign-in go after 30 days, and signing in again then needs the password.")
    }

    @Test func signsInWithOneOfSeerrsOwnAccountsByItsEmailAddress() async throws {
        let seerr = makeSeerr()
        let settings = try await settings(connecting: seerr)
        let signIn = try signIn(to: seerr, in: settings)

        signIn.username = "kim@example.com"
        // Seerr's own accounts always have a password.
        #expect(!signIn.canSignIn)
        signIn.password = "letmein"
        await signIn.signIn()

        let session = try #require(try signedIn(settings))
        #expect(session.account == .local)
        #expect(session.user.name == "kim@example.com")
        #expect(seerr.requests.contains { $0.url?.path == "/api/v1/auth/local" })
        #expect(!seerr.requests.contains { $0.url?.path == "/api/v1/auth/jellyfin" })
        #expect(try accountRow(in: settings)?.value == "kim@example.com")
        #expect(try accountRow(in: settings)?.description == "Signed in to Seerr with its own account, kim@example.com. Signs out on this Apple TV. Seerr lets a sign-in go after 30 days, and signing in again then needs the password.")
    }

    @Test func triesAnEmailAddressAsAJellyfinUsernameToo() async throws {
        let seerr = makeSeerr()
        let settings = try await settings(connecting: seerr)
        let signIn = try signIn(to: seerr, in: settings)

        signIn.username = "pat@example.com"
        signIn.password = "opensesame"
        await signIn.signIn()

        let session = try #require(try signedIn(settings))
        #expect(session.user.name == "pat@example.com")
        #expect(session.account == .jellyfin(userID: jellyfin.accounts[2].id))
        // Seerr's own accounts first, then Jellyfin's.
        let paths = seerr.requests.compactMap(\.url?.path).filter { $0.hasPrefix("/api/v1/auth/") }
        #expect(paths == ["/api/v1/auth/local", "/api/v1/auth/jellyfin"])
    }

    @Test func saysWhenAPasswordIsWrong() async throws {
        let seerr = makeSeerr()
        let settings = try await settings(connecting: seerr)
        let signIn = try signIn(to: seerr, in: settings)

        signIn.username = "kim@example.com"
        signIn.password = "wrong"
        await signIn.signIn()
        #expect(signIn.errorMessage == "The username, email address or password is incorrect.")
        #expect(signIn.password.isEmpty)
        #expect(try signedIn(settings) == nil)

        signIn.username = ""
        signIn.password = "wrong"
        await signIn.signIn()
        #expect(signIn.errorMessage == "That password is incorrect.")
        #expect(try signedIn(settings) == nil)
        #expect(settings.seerrSignIn === signIn)
    }

    @Test func saysWhenSeerrTakesNoEmailAddresses() async throws {
        let seerr = MockSeerrServer(jellyfin: jellyfin, allowsLocalSignIn: false)
        let settings = try await settings(connecting: seerr)
        let signIn = try signIn(to: seerr, in: settings)

        signIn.username = "kim@example.com"
        signIn.password = "letmein"
        await signIn.signIn()

        // Nor a Jellyfin username like it, so what Seerr's own accounts said stands.
        #expect(signIn.errorMessage == "Seerr doesn't take email addresses and passwords: someone who runs it turned off Local Sign-In, in Seerr's Users settings.")
    }

    @Test func asksForThePasswordWhereQuickConnectCantSignIn() async throws {
        let seerr = makeSeerr(supportsQuickConnect: false)
        let settings = try await settings(connecting: seerr)
        let signIn = try signIn(to: seerr, in: settings)

        await signIn.signIn()

        #expect(signIn.errorMessage == "Seerr couldn’t sign alex in with Quick Connect. Enter alex’s password on Living Room to sign in to Seerr as them.")
        #expect(try signedIn(settings) == nil)
        signIn.password = "hunter2"
        await signIn.signIn()
        #expect(try signedIn(settings)?.account == .jellyfin(userID: try alex.userID))
    }

    @Test func saysWhenSeerrIsntAtTheAddressAndConnectsNothing() async throws {
        let settings = try await settings()
        let notSeerr = MockSeerrServer(behavior: .otherWebServer(status: 404))
        let signIn = try signIn(to: notSeerr, in: settings)

        await signIn.signIn()

        #expect(signIn.errorMessage?.hasPrefix("Seerr isn't at that address.") == true)
        #expect(settings.seerr.server(for: try alex.serverID) == nil)
        #expect(try signedIn(settings) == nil)
    }

    @Test func anotherAddressConnectsThatSeerrForTheServerInPlaceOfTheOneThere() async throws {
        let first = makeSeerr()
        let second = makeSeerr()
        let settings = try await settings(connecting: first)
        let signIn = try signIn(to: second, in: settings)

        signIn.address = SeerrAddressFields(host: second.url.absoluteString)
        await signIn.signIn()

        #expect(settings.seerr.server(for: try alex.serverID)?.url == second.url)
        #expect(try signedIn(settings)?.server.url == second.url)
    }

    @Test func signsInAnAccountOtherThanTheOpenProfile() async throws {
        let seerr = makeSeerr()
        let settings = try await settings(samSignedIn: true, connecting: seerr)
        let samProfile = ProfileID(serverID: try alex.serverID, userID: sam.id)
        #expect(settings.menu(.seerr(samProfile)).row("account")?.title == "Sign In")

        let signIn = settings.makeSeerrSignIn(for: samProfile)
        #expect(signIn.usernamePlaceholder == "sam")
        await signIn.signIn()

        #expect(settings.seerr.session(for: samProfile)?.account == .jellyfin(userID: sam.id))
        #expect(try signedIn(settings) == nil)
        #expect(settings.menu(.seerr(samProfile)).row("account")?.title == "Sign Out")
        #expect(settings.menu(.seerr(samProfile)).row("account")?.description == "Signed in to Seerr with your account on Living Room. Signs out on this Apple TV.")
    }

    @Test func signingTheAccountOutLetsGoOfItsSeerrSignInWhoeverItIs() async throws {
        let seerr = makeSeerr()
        let settings = try await settings(samSignedIn: true, connecting: seerr)
        let signIn = try signIn(to: seerr, in: settings)
        signIn.username = "sam"
        await signIn.signIn()
        #expect(seerr.activeSessions.count == 1)
        let alex = try alex
        settings.path = [.accounts, .server(alex.serverID), .seerr(alex)]

        settings.confirmSigningOut(alex)
        let signOut = try #require(settings.confirmation?.actions.first { $0.title == "Sign Out" })
        signOut.perform()
        for _ in 0..<300 where !seerr.activeSessions.isEmpty {
            try? await Task.sleep(for: .milliseconds(10))
        }

        // Back out of the account's menus first.
        #expect(settings.path == [.accounts])
        #expect(settings.seerr.session(for: alex) == nil)
        #expect(seerr.activeSessions.isEmpty)
    }

    @Test func removingTheServerLetsGoOfItsSeerrAndSignIns() async throws {
        let seerr = makeSeerr()
        let settings = try await settings(samSignedIn: true, connecting: seerr)
        let signIn = try signIn(to: seerr, in: settings)
        await signIn.signIn()
        let alex = try alex

        settings.confirmRemoving(alex.serverID)
        let remove = try #require(settings.confirmation?.actions.first)
        remove.perform()
        for _ in 0..<300 where settings.seerr.server(for: alex.serverID) != nil || !seerr.activeSessions.isEmpty {
            try? await Task.sleep(for: .milliseconds(10))
        }

        #expect(settings.seerr.server(for: alex.serverID) == nil)
        #expect(settings.seerr.session(for: alex) == nil)
        #expect(seerr.activeSessions.isEmpty)
        #expect(SeerrAccounts.mocked(storage: seerrStorage).servers.isEmpty)
    }
}

/// What counts as an email address, which signs in as one of Seerr's own accounts.
struct SeerrSignInEmailTests {
    @Test(arguments: [
        ("kim@example.com", true),
        ("kim@nas", true),
        ("kim", false),
        ("kim@", false),
        ("@example.com", false),
        ("kim@home@example.com", false),
        ("kim @example.com", false),
    ])
    func readsAnEmailAddress(_ text: String, isEmailAddress: Bool) {
        #expect(SeerrSignInViewModel.isEmailAddress(text) == isEmailAddress)
    }
}
