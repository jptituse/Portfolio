import Foundation
import PortfolioShared
import PortfolioSharedJellyfinClient
import PortfolioSharedSeerrClient
import PortfolioSharedTestSupport
import Testing

@testable import PortfolioSharedUI

/// Picking the account the open profile signs in to Seerr with, in Settings › Services › Seerr: Alex's
/// profile is open on a mock Jellyfin server that a mock Seerr is set up with, where Sam and Pat have
/// accounts too, and Kim has one of Seerr's own.
@MainActor
struct SeerrAccountPickerTests {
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

    /// Settings for Alex's open profile, with `seerr` connected, and the picker of who signs in to it.
    ///
    /// - Parameter samSignedIn: whether this device has Sam signed in, or only knows Sam as the server
    ///   lists them; nil, it doesn't know them.
    func picker(for seerr: MockSeerrServer, samSignedIn: Bool? = nil) async throws -> (SettingsViewModel, SeerrAccountPickerViewModel) {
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
        await settings.connectSeerr(at: seerr.url.absoluteString)
        return (settings, try #require(settings.seerrSignIn))
    }

    var profile: ProfileID {
        get throws {
            try #require(sessionManager.state.session.map { ProfileID(serverID: $0.server.id, userID: $0.user.id) })
        }
    }

    func signedIn(_ settings: SettingsViewModel) throws -> SeerrSession? {
        settings.seerr.session(for: try profile)
    }

    func accountRow(in settings: SettingsViewModel) -> SettingsMenu.Row? {
        settings.menu(.seerr).row("account")
    }

    @Test func listsTheAccountsOnTheServerTheProfileFirstThenAnother() async throws {
        let seerr = makeSeerr()
        let (_, picker) = try await picker(for: seerr, samSignedIn: false)

        #expect(picker.tiles.map(\.name) == ["alex", "sam", "pat@example.com"])
        #expect(picker.tiles.allSatisfy { $0.detail == "Living Room" })
        let alex = try profile
        #expect(picker.initialFocus == alex.userID)
        // Nothing is asked of Seerr until someone is picked.
        #expect(seerr.activeSessions.isEmpty)
    }

    @Test func signsInAsAnotherAccountSignedInHereWithoutAPassword() async throws {
        let seerr = makeSeerr()
        let (settings, picker) = try await picker(for: seerr, samSignedIn: true)
        #expect(picker.tiles.map(\.name) == ["alex", "sam"])

        await picker.pick(sam.id)

        #expect(picker.path.isEmpty)
        #expect(settings.seerrSignIn == nil)
        let session = try #require(try signedIn(settings))
        #expect(session.user.name == "sam")
        #expect(session.account == .jellyfin(userID: sam.id))
        // Through Quick Connect: no password went to Seerr.
        #expect(!seerr.requests.contains { $0.url?.path == "/api/v1/auth/jellyfin" })
        #expect(accountRow(in: settings)?.value == "sam")
        #expect(accountRow(in: settings)?.description == "Signed in to Seerr with sam’s account on Living Room. Signs out on this Apple TV.")
    }

    @Test func asksForThePasswordOfAnAccountNotSignedInHere() async throws {
        let seerr = makeSeerr()
        let (settings, picker) = try await picker(for: seerr, samSignedIn: false)

        await picker.pick(sam.id)

        let step = try #require(picker.path.last)
        #expect(step.title == "sam")
        #expect(step.tile?.name == "sam")
        #expect(!step.asksForUsername)
        #expect(step.asksForPassword)
        #expect(step.prompt == "Enter sam’s password on Living Room to sign in to Seerr as them. It goes to Seerr once, and isn’t kept.")
        #expect(step.seerrDetails == "Seerr 3.5.2 at \(seerr.url.absoluteString)")
        #expect(try signedIn(settings) == nil)

        step.password = "swordfish"
        await step.signIn()

        let session = try #require(try signedIn(settings))
        #expect(session.user.name == "sam")
        #expect(session.account == .jellyfin(userID: sam.id))
        #expect(settings.seerrSignIn == nil)
        #expect(step.password.isEmpty)
        // Sam isn't signed in here, so Seerr letting the sign-in go needs the password again.
        #expect(accountRow(in: settings)?.description == "Signed in to Seerr with sam’s account on Living Room. Signs out on this Apple TV. Seerr lets a sign-in go after 30 days, and signing in again then needs the password.")
    }

    @Test func signsInAsAnotherAccountByItsJellyfinUsername() async throws {
        let seerr = makeSeerr()
        let (settings, picker) = try await picker(for: seerr)

        picker.pickOtherAccount()

        let step = try #require(picker.path.last)
        #expect(step.title == "Other Account")
        #expect(step.tile == nil)
        #expect(step.asksForUsername)
        #expect(step.asksForPassword)
        #expect(!step.canSignIn)
        step.username = " sam "
        step.password = "swordfish"
        #expect(step.canSignIn)
        await step.signIn()

        let session = try #require(try signedIn(settings))
        #expect(session.user.name == "sam")
        // Seerr says which Jellyfin account it is, though this device doesn't know Sam.
        #expect(session.account == .jellyfin(userID: sam.id))
        #expect(seerr.requests.contains { $0.url?.path == "/api/v1/auth/jellyfin" })
        #expect(!seerr.requests.contains { $0.url?.path == "/api/v1/auth/local" })
        #expect(accountRow(in: settings)?.description == "Signed in to Seerr with an account on Living Room. Signs out on this Apple TV. Seerr lets a sign-in go after 30 days, and signing in again then needs the password.")
    }

    @Test func signsInWithOneOfSeerrsOwnAccountsByItsEmailAddress() async throws {
        let seerr = makeSeerr()
        let (settings, picker) = try await picker(for: seerr)
        picker.pickOtherAccount()
        let step = try #require(picker.path.last)

        step.username = "kim@example.com"
        // Seerr's own accounts always have a password.
        #expect(!step.canSignIn)
        step.password = "letmein"
        await step.signIn()

        let session = try #require(try signedIn(settings))
        #expect(session.account == .local)
        #expect(session.user.name == "kim@example.com")
        #expect(seerr.requests.contains { $0.url?.path == "/api/v1/auth/local" })
        #expect(!seerr.requests.contains { $0.url?.path == "/api/v1/auth/jellyfin" })
        #expect(accountRow(in: settings)?.value == "kim@example.com")
        #expect(accountRow(in: settings)?.description == "Signed in to Seerr with its own account, kim@example.com. Signs out on this Apple TV. Seerr lets a sign-in go after 30 days, and signing in again then needs the password.")
    }

    @Test func triesAnEmailAddressAsAJellyfinUsernameToo() async throws {
        let seerr = makeSeerr()
        let (settings, picker) = try await picker(for: seerr)
        picker.pickOtherAccount()
        let step = try #require(picker.path.last)

        step.username = "pat@example.com"
        step.password = "opensesame"
        await step.signIn()

        let session = try #require(try signedIn(settings))
        #expect(session.user.name == "pat@example.com")
        #expect(session.account == .jellyfin(userID: jellyfin.accounts[2].id))
        // Seerr's own accounts first, then Jellyfin's.
        let paths = seerr.requests.compactMap(\.url?.path).filter { $0.hasPrefix("/api/v1/auth/") }
        #expect(paths == ["/api/v1/auth/local", "/api/v1/auth/jellyfin"])
    }

    @Test func saysWhenAnotherAccountsPasswordIsWrong() async throws {
        let seerr = makeSeerr()
        let (settings, picker) = try await picker(for: seerr)
        picker.pickOtherAccount()
        let step = try #require(picker.path.last)

        step.username = "kim@example.com"
        step.password = "wrong"
        await step.signIn()

        #expect(step.errorMessage == "The username, email address or password is incorrect.")
        #expect(step.password.isEmpty)
        #expect(try signedIn(settings) == nil)

        step.username = "sam"
        step.password = "wrong"
        await step.signIn()
        #expect(step.errorMessage == "The username, email address or password is incorrect.")
    }

    @Test func saysWhenSeerrTakesNoEmailAddresses() async throws {
        let seerr = MockSeerrServer(jellyfin: jellyfin, allowsLocalSignIn: false)
        let (_, picker) = try await picker(for: seerr)
        picker.pickOtherAccount()
        let step = try #require(picker.path.last)

        step.username = "kim@example.com"
        step.password = "letmein"
        await step.signIn()

        // Nor a Jellyfin username like it, so what Seerr's own accounts said stands.
        #expect(step.errorMessage == "Seerr doesn't take email addresses and passwords: someone who runs it turned off Local Sign-In, in Seerr's Users settings.")
    }

    @Test func asksForThePasswordWhereQuickConnectCantSignInAnotherAccount() async throws {
        let seerr = makeSeerr(supportsQuickConnect: false)
        let (settings, picker) = try await picker(for: seerr, samSignedIn: true)

        await picker.pick(sam.id)

        let step = try #require(picker.path.last)
        #expect(step.prompt.hasPrefix("Seerr couldn’t sign sam in with Quick Connect."))
        step.password = "swordfish"
        await step.signIn()
        #expect(try signedIn(settings)?.account == .jellyfin(userID: sam.id))
    }

    @Test func signingTheProfileOutLetsGoOfItsSeerrSignInWhoeverItIs() async throws {
        let seerr = makeSeerr()
        let (settings, picker) = try await picker(for: seerr, samSignedIn: true)
        await picker.pick(sam.id)
        #expect(seerr.activeSessions.count == 1)
        let alex = try profile

        settings.confirmSigningOut(alex)
        let signOut = try #require(settings.confirmation?.actions.first { $0.title == "Sign Out" })
        signOut.perform()
        for _ in 0..<300 where !seerr.activeSessions.isEmpty {
            try? await Task.sleep(for: .milliseconds(10))
        }

        #expect(settings.seerr.session(for: alex) == nil)
        #expect(seerr.activeSessions.isEmpty)
    }

    @Test func removingTheServerLetsGoOfItsSeerrAndSignIns() async throws {
        let seerr = makeSeerr()
        let (settings, picker) = try await picker(for: seerr, samSignedIn: true)
        await picker.pick(sam.id)
        let alex = try profile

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
