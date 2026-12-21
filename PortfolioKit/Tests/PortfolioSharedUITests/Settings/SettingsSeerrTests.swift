import Foundation
import PortfolioShared
import PortfolioSharedJellyfinClient
import PortfolioSharedSeerrClient
import PortfolioSharedTestSupport
import Testing

@testable import PortfolioSharedUI

/// An account’s Seerr, Settings › Profile & Accounts › the server › Seerr, with a profile
/// signed in to a mock Jellyfin server that a mock Seerr is set up with.
@MainActor
struct SettingsSeerrTests {
    let client = JellyfinServerClient.mocked
    let sessionManager = SessionManager(store: MediaServerStore(storage: InMemorySecureStorage()), authority: JellyfinServerClient.mocked)
    let seerrStorage = InMemorySecureStorage()
    let jellyfin = MockJellyfinServer(name: "Living Room", accounts: [.init(name: "alex", password: "hunter2"), .init(name: "sam", password: "swordfish")])

    /// Settings for alex, or another account, signed in to `jellyfin`, with Seerr as `seerrStorage` keeps it.
    func settings(as name: String = "alex", password: String = "hunter2") async throws -> SettingsViewModel {
        let server = try await client.validateServer(at: jellyfin.url)
        let session = try await client.signIn(to: server, username: name, password: password)
        try sessionManager.signIn(session)
        return SettingsViewModel(
            devicePreferences: DevicePreferences(defaults: .forTesting()),
            profilePreferences: ProfilePreferences(profile: ProfileID(serverID: server.id, userID: session.user.id), defaults: .forTesting()),
            sessionManager: sessionManager,
            client: client,
            seerr: .mocked(storage: seerrStorage),
            engine: ("AetherEngine", "7.59.0"),
            appVersion: "1.0 (12)"
        )
    }

    /// The open profile.
    func profile(of settings: SettingsViewModel) throws -> ProfileID {
        try #require(settings.profile)
    }

    func row(_ id: String, in settings: SettingsViewModel) -> SettingsMenu.Row? {
        settings.menu(settings.current).row(id)
    }

    /// The Seerr row of the open profile's server's page, saying how its Seerr is.
    func seerrRow(in settings: SettingsViewModel) throws -> SettingsMenu.Row? {
        settings.menu(.server(try profile(of: settings).serverID)).row("seerr")
    }

    func select(_ id: String, in settings: SettingsViewModel) throws {
        let row = try #require(row(id, in: settings), "No row \(id) in \(settings.current)")
        let select = try #require(row.select, "\(id) can't be selected")
        select()
    }

    /// The menus up to a server's page: Profile & Accounts, then on the TV the Servers menu its row
    /// opens.
    static var toServers: [SettingsMenu.ID] {
        #if os(tvOS)
        [.accounts, .servers]
        #else
        [.accounts]
        #endif
    }

    /// Opens Profile & Accounts › the server with `serverID`: on the TV, through its Servers menu.
    func openServer(_ serverID: MediaServer.ID, in settings: SettingsViewModel) throws {
        try select("Profile & Accounts", in: settings)
        #if os(tvOS)
        try select("servers", in: settings)
        #endif
        try select(serverID, in: settings)
    }

    /// Types `text` into the alert showing, and saves it.
    func type(_ text: String, in settings: SettingsViewModel) throws {
        let edit = try #require(settings.textEdit)
        settings.textDraft = text
        edit.save()
        settings.textEdit = nil
    }

    func waitUntil(_ condition: () -> Bool) async {
        for _ in 0..<300 where !condition() {
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    /// Opens Profile & Accounts › the open profile's server › Seerr.
    func openSeerr(in settings: SettingsViewModel) throws {
        let profile = try profile(of: settings)
        try openServer(profile.serverID, in: settings)
        try select("seerr", in: settings)
        #expect(settings.path == Self.toServers + [.server(profile.serverID), .seerr(profile)])
    }

    /// Opens the form to sign in to Seerr with, from Seerr's Sign In.
    func signInForm(in settings: SettingsViewModel) throws -> SeerrSignInViewModel {
        try select("account", in: settings)
        return try #require(settings.seerrSignIn)
    }

    /// Signs the profile in to `seerr` as themselves, with no password, typing its address where none
    /// is connected.
    func connectAndSignIn(_ seerr: MockSeerrServer, in settings: SettingsViewModel) async throws {
        let signIn = try signInForm(in: settings)
        if signIn.address.address.isEmpty { signIn.address = SeerrAddressFields(host: seerr.url.absoluteString) }
        await signIn.signIn()
        #expect(signIn.errorMessage == nil)
        #expect(row("account", in: settings)?.title == "Sign Out")
    }

    @Test func listsSeerrUnderItsServersServicesOffUntilItsConnected() async throws {
        let settings = try await settings()

        // No Services menu of its own.
        #expect(!settings.menu(.root).rows.map(\.title).contains("Services"))
        let profile = try profile(of: settings)
        let server = settings.menu(.server(profile.serverID))
        #expect(server.sections.map(\.header) == [nil, "Services", nil])
        #expect(try seerrRow(in: settings)?.value == "Off")
        #expect(try seerrRow(in: settings)?.description == "Suggests movies that aren’t on Living Room, and requests them for alex.")

        try openSeerr(in: settings)

        // Signing in, which types its address.
        #expect(settings.menu(.seerr(profile)).rows.map(\.id) == ["account"])
        #expect(row("account", in: settings)?.title == "Sign In")
        // iPhone, iPad and Mac show the form in its place.
        #expect(!settings.showsSeerrMenu(for: profile))
    }

    /// The host of the icon Seerr's menu shows, if it's an image.
    func tileHost(in settings: SettingsViewModel) throws -> String? {
        guard case .image(let url, _) = settings.menu(.seerr(try profile(of: settings))).tile else { return nil }
        return url?.host()
    }

    @Test func showsTheServersSeerrAsSignedInWithNothingToSignOutOfOrDisconnect() async throws {
        jellyfin.portfolioPlugin = .init(seerr: MockSeerrServer(jellyfin: jellyfin))
        let settings = try await settings()
        let profile = try profile(of: settings)

        try openSeerr(in: settings)
        await waitUntil { row("account", in: settings)?.title == "Sign Out" }

        // The menu of a Seerr signed in to, with what's theirs to change, on iPhone, iPad and Mac too, and
        // no address to set.
        #expect(settings.showsSeerrMenu(for: profile))
        #expect(!settings.isSeerrConnected(for: profile))
        #expect(settings.menu(.seerr(profile)).rows.map(\.id) == ["usesSeerr", "hidesAdultContent", "account", "disconnect"])
        // Sign Out beside Disconnect Seerr, with no header.
        #expect(settings.menu(.seerr(profile)).sections.map(\.id) == ["seerr", "account"])
        #expect(settings.menu(.seerr(profile)).sections.map(\.header) == [nil, nil])
        #expect(row("usesSeerr", in: settings)?.select != nil)
        #expect(row("hidesAdultContent", in: settings)?.select != nil)
        // Signed in by the server, to a Seerr its admin set up.
        #expect(row("account", in: settings)?.value == "alex")
        #expect(row("account", in: settings)?.select == nil)
        #expect(row("disconnect", in: settings)?.select == nil)
        #expect(try seerrRow(in: settings)?.value == "On")
    }

    @Test func asksTheServerAboutItsSeerrAsItsPageOpens() async throws {
        jellyfin.portfolioPlugin = .init(seerr: MockSeerrServer(jellyfin: jellyfin))
        let settings = try await settings()
        let profile = try profile(of: settings)

        try openServer(profile.serverID, in: settings)
        await waitUntil { (try? seerrRow(in: settings)?.value) == "On" }

        #expect(try seerrRow(in: settings)?.value == "On")
    }

    @Test func turnsTheServersSeerrOffAndOnAndShowsAdultContentForThem() async throws {
        jellyfin.portfolioPlugin = .init(seerr: MockSeerrServer(jellyfin: jellyfin))
        let settings = try await settings()
        let profile = try profile(of: settings)
        try openSeerr(in: settings)
        await waitUntil { row("account", in: settings)?.title == "Sign Out" }

        try select("usesSeerr", in: settings)
        try select("hidesAdultContent", in: settings)

        // Still the server's Seerr, signed in, only off for them.
        #expect(settings.menu(.seerr(profile)).rows.map(\.id) == ["usesSeerr", "hidesAdultContent", "account", "disconnect"])
        #expect(row("usesSeerr", in: settings)?.isOn == false)
        #expect(row("hidesAdultContent", in: settings)?.isOn == false)
        #expect(row("account", in: settings)?.value == "alex")
        #expect(try seerrRow(in: settings)?.value == "Off")

        try select("usesSeerr", in: settings)

        #expect(row("usesSeerr", in: settings)?.isOn == true)
        #expect(try seerrRow(in: settings)?.value == "On")
    }

    @Test func showsTheServersSeerrIconFromWhereSeerrSaysItIs() async throws {
        let seerr = MockSeerrServer(jellyfin: jellyfin)
        seerr.applicationURL = "https://seerr.example.com/"
        jellyfin.portfolioPlugin = .init(seerr: seerr)
        let settings = try await settings()

        try openSeerr(in: settings)
        await waitUntil { row("account", in: settings)?.title == "Sign Out" }

        #expect(try tileHost(in: settings) == "seerr.example.com")
        #expect(row("address", in: settings) == nil)
        #expect(!settings.isSeerrConnected(for: try profile(of: settings)))
    }

    /// Signs alex in to `seerr` here, before the server reaches one for them, then has Settings ask the
    /// server again, as it does as Seerr's menu opens, once it does.
    func signInOfTheirOwn(to seerr: MockSeerrServer, in settings: SettingsViewModel) async throws {
        try openSeerr(in: settings)
        try await connectAndSignIn(seerr, in: settings)
        jellyfin.portfolioPlugin = .init(seerr: seerr)
        await settings.findSeerrThroughServer(for: try profile(of: settings))
    }

    @Test func theServersSeerrWinsOverASignInOfTheirOwn() async throws {
        let seerr = MockSeerrServer(jellyfin: jellyfin)
        seerr.applicationURL = "https://seerr.example.com"
        let settings = try await settings()
        let profile = try profile(of: settings)

        try await signInOfTheirOwn(to: seerr, in: settings)

        // The owner's call: "Server's plugin wins". Their own sign-in stays, unused, should the server stop
        // reaching Seerr for them.
        #expect(settings.seerr.session(for: profile) != nil)
        #expect(settings.menu(.seerr(profile)).rows.map(\.id) == ["usesSeerr", "hidesAdultContent", "account", "disconnect"])
        #expect(row("account", in: settings)?.select == nil)
        #expect(row("disconnect", in: settings)?.select == nil)
        #expect(try tileHost(in: settings) == "seerr.example.com")
        #expect(try seerrRow(in: settings)?.value == "On")
    }

    @Test func saysTheServersSeerrHasNoAccountForThemAndOffersOneOfTheirOwn() async throws {
        jellyfin.portfolioPlugin = .init(seerr: MockSeerrServer(jellyfin: jellyfin), usersWithoutSeerrAccounts: ["alex"])
        let settings = try await settings()
        let profile = try profile(of: settings)

        try openSeerr(in: settings)
        await waitUntil { row("throughServer", in: settings) != nil }

        #expect(settings.menu(.seerr(profile)).rows.map(\.id) == ["account", "throughServer"])
        #expect(row("account", in: settings)?.title == "Sign In")
        #expect(row("account", in: settings)?.select != nil)
        #expect(row("throughServer", in: settings)?.value == "None")
        #expect(!settings.showsSeerrMenu(for: profile))
        #expect(try seerrRow(in: settings)?.value == "Off")
    }

    @Test func connectsSeerrAndSignsInFromOneForm() async throws {
        let seerr = MockSeerrServer(jellyfin: jellyfin)
        let settings = try await settings()
        let profile = try profile(of: settings)
        try openSeerr(in: settings)

        let signIn = try signInForm(in: settings)
        #expect(signIn.address == SeerrAddressFields())
        signIn.address = SeerrAddressFields(host: try #require(seerr.url.host()))
        await signIn.signIn()

        #expect(settings.seerrSignIn == nil)
        #expect(row("address", in: settings)?.value == "\(seerr.url.host() ?? ""):5055")
        #expect(row("account", in: settings)?.title == "Sign Out")
        #expect(row("account", in: settings)?.value == "alex")
        #expect(row("account", in: settings)?.description == "Signed in to Seerr with your account on Living Room. Signs out on this Apple TV.")
        #expect(row("usesSeerr", in: settings)?.value == "On")
        #expect(settings.menu(.seerr(profile)).rows.map(\.id) == ["address", "usesSeerr", "hidesAdultContent", "account", "disconnect"])
        // Sign Out beside Disconnect Seerr, with no header.
        #expect(settings.menu(.seerr(profile)).sections.map(\.id) == ["seerr", "account"])
        #expect(settings.menu(.seerr(profile)).sections.map(\.header) == [nil, nil])
        #expect(try seerrRow(in: settings)?.value == "On")
        // Signed in with Quick Connect: the code was entered on Jellyfin, and no password was asked for.
        #expect(jellyfin.requests.contains { $0.url?.path == "/QuickConnect/Authorize" })
        #expect(settings.textEdit == nil)
        #expect(settings.confirmation == nil)
    }

    /// As iPhone, iPad and Mac type it: its address and port in fields of their own.
    @Test func movesSeerrToAnotherAddressAndPortKeepingTheSignIn() async throws {
        let seerr = MockSeerrServer(jellyfin: jellyfin)
        let settings = try await settings()
        let profile = try profile(of: settings)
        try openSeerr(in: settings)
        try await connectAndSignIn(seerr, in: settings)

        let host = try #require(seerr.url.host())
        let moved = await settings.connectSeerr(SeerrAddressFields(host: "http://\(host)", port: "5055"), for: profile)

        #expect(moved)
        #expect(settings.seerrAddressFields(for: profile) == SeerrAddressFields(host: host, port: "5055"))
        #expect(row("account", in: settings)?.title == "Sign Out")
        #expect(settings.seerrSignIn == nil)
    }

    @Test func saysWhySeerrCouldntBeMovedAndLeavesItWhereItWas() async throws {
        let seerr = MockSeerrServer(jellyfin: jellyfin)
        let settings = try await settings()
        let profile = try profile(of: settings)
        try openSeerr(in: settings)
        try await connectAndSignIn(seerr, in: settings)
        let address = row("address", in: settings)?.value

        let moved = await settings.connectSeerr(SeerrAddressFields(host: try #require(seerr.url.host()), port: "6000"), for: profile)

        #expect(!moved)
        #expect(settings.confirmation?.title == "Couldn't Connect Seerr")
        #expect(row("address", in: settings)?.value == address)
    }

    @Test func saysWhenSeerrIsntAtTheAddressTyped() async throws {
        let seerr = MockSeerrServer(jellyfin: jellyfin)
        let router = MockSeerrServer(behavior: .otherWebServer(status: 404))
        let settings = try await settings()
        try openSeerr(in: settings)
        try await connectAndSignIn(seerr, in: settings)
        let address = row("address", in: settings)?.value

        try select("address", in: settings)
        try type(router.url.absoluteString, in: settings)
        await waitUntil { settings.confirmation != nil }

        #expect(settings.confirmation?.title == "Couldn't Connect Seerr")
        #expect(row("address", in: settings)?.value == address)
    }

    @Test func keepsTheSignInSoTheProfileStaysSignedInAfterARelaunch() async throws {
        let seerr = MockSeerrServer(jellyfin: jellyfin)
        let settings = try await settings()
        try openSeerr(in: settings)
        try await connectAndSignIn(seerr, in: settings)

        let relaunched = SeerrAccounts.mocked(storage: seerrStorage)
        let profile = try profile(of: settings)
        #expect(relaunched.session(for: profile)?.user.name == "alex")
        #expect(relaunched.session(for: profile)?.account == .jellyfin(userID: profile.userID))
    }

    @Test func turnsSeerrOffForTheProfileWithoutSigningOut() async throws {
        let seerr = MockSeerrServer(jellyfin: jellyfin)
        let settings = try await settings()
        try openSeerr(in: settings)
        try await connectAndSignIn(seerr, in: settings)

        try select("usesSeerr", in: settings)

        #expect(row("usesSeerr", in: settings)?.value == "Off")
        #expect(settings.profilePreferences?.usesSeerr == false)
        #expect(row("account", in: settings)?.title == "Sign Out")
        #expect(try seerrRow(in: settings)?.value == "Off")
    }

    @Test func hidesAdultContentUnlessTheProfileTurnsItOff() async throws {
        let seerr = MockSeerrServer(jellyfin: jellyfin)
        let settings = try await settings()
        try openSeerr(in: settings)
        try await connectAndSignIn(seerr, in: settings)
        let row = try #require(row("hidesAdultContent", in: settings))
        #expect(row.title == "Hide Adult Content")
        #expect(row.value == "On")
        #expect(row.description == "Hides titles that aren’t on Living Room whose name or overview mentions sex, nudity, porn, prostitutes, strippers, an affair or the like, wherever Seerr suggests or finds them. Nothing on Living Room is hidden.")

        try select("hidesAdultContent", in: settings)

        #expect(self.row("hidesAdultContent", in: settings)?.value == "Off")
        #expect(settings.profilePreferences?.hidesAdultContent == false)
        // Seerr itself stays on.
        #expect(self.row("usesSeerr", in: settings)?.value == "On")
        try select("hidesAdultContent", in: settings)
        #expect(settings.profilePreferences?.hidesAdultContent == true)
    }

    @Test func signsOutAndInAgainOnTheSameRow() async throws {
        let seerr = MockSeerrServer(jellyfin: jellyfin)
        let settings = try await settings()
        let profile = try profile(of: settings)
        try openSeerr(in: settings)
        try await connectAndSignIn(seerr, in: settings)

        try select("account", in: settings)
        await waitUntil { row("account", in: settings)?.title == "Sign In" && seerr.activeSessions.isEmpty }

        #expect(seerr.activeSessions.isEmpty)
        #expect(settings.menu(.seerr(profile)).rows.map(\.id) == ["account", "disconnect"])
        #expect(try seerrRow(in: settings)?.value == "Not Signed In")

        // Signing in again starts on the Seerr still connected.
        let signIn = try signInForm(in: settings)
        #expect(signIn.address == SeerrAddressFields(url: seerr.url))
        await signIn.signIn()
        #expect(row("account", in: settings)?.title == "Sign Out")
        #expect(seerr.activeSessions.count == 1)
    }

    @Test func saysWhenSeerrDoesntLetTheProfileIn() async throws {
        let seerr = MockSeerrServer(jellyfin: jellyfin, allowsNewUsers: false)
        let settings = try await settings()
        try openSeerr(in: settings)
        let signIn = try signInForm(in: settings)
        signIn.address = SeerrAddressFields(host: seerr.url.absoluteString)

        await signIn.signIn()

        #expect(signIn.errorMessage == "Seerr doesn't let alex sign in. Someone who runs it can import them from Jellyfin, in Seerr's Users.")
        #expect(settings.seerrSignIn === signIn)
        #expect(row("account", in: settings)?.title == "Sign In")
    }

    @Test func goingBackOutOfTheFormConnectsAndSignsInNothing() async throws {
        let seerr = MockSeerrServer(jellyfin: jellyfin)
        let settings = try await settings()
        let profile = try profile(of: settings)
        try openSeerr(in: settings)
        let signIn = try signInForm(in: settings)
        signIn.address = SeerrAddressFields(host: seerr.url.absoluteString)

        // As Menu dismissing it does.
        settings.seerrSignIn = nil

        #expect(seerr.activeSessions.isEmpty)
        #expect(!settings.isSeerrConnected(for: profile))
        #expect(settings.menu(.seerr(profile)).rows.map(\.id) == ["account"])
    }

    @Test func sharesTheSeerrWithEveryoneOnTheServerEachSignedInAsThemselves() async throws {
        let seerr = MockSeerrServer(jellyfin: jellyfin)
        let alexSettings = try await settings()
        try openSeerr(in: alexSettings)
        try await connectAndSignIn(seerr, in: alexSettings)

        let samSettings = try await settings(as: "sam", password: "swordfish")
        try openSeerr(in: samSettings)

        #expect(row("account", in: samSettings)?.title == "Sign In")
        let signIn = try signInForm(in: samSettings)
        // Alex's Seerr, which is everyone's on the server, and Sam's own account.
        #expect(signIn.address == SeerrAddressFields(url: seerr.url))
        #expect(signIn.usernamePlaceholder == "sam")
        await signIn.signIn()
        #expect(row("account", in: samSettings)?.value == "sam")
        #expect(row("address", in: samSettings)?.value == row("address", in: alexSettings)?.value)
    }

    @Test func disconnectsSeerrOnceItsMenuHasGone() async throws {
        let seerr = MockSeerrServer(jellyfin: jellyfin)
        let settings = try await settings()
        let profile = try profile(of: settings)
        try openSeerr(in: settings)
        try await connectAndSignIn(seerr, in: settings)

        try select("disconnect", in: settings)
        let disconnect = try #require(settings.confirmation?.actions.first)
        #expect(disconnect.isDestructive)
        disconnect.perform()

        #expect(settings.path == Self.toServers + [.server(profile.serverID)])
        await waitUntil { seerr.activeSessions.isEmpty }
        #expect(try seerrRow(in: settings)?.value == "Off")
        #expect(settings.menu(.seerr(profile)).rows.map(\.id) == ["account"])
    }

    @Test func removingAllServersForgetsSeerrToo() async throws {
        let seerr = MockSeerrServer(jellyfin: jellyfin)
        let settings = try await settings()
        try openSeerr(in: settings)
        try await connectAndSignIn(seerr, in: settings)
        settings.path = []

        try select("Profile & Accounts", in: settings)
        try select("removeAll", in: settings)
        let removeAll = try #require(settings.confirmation?.actions.first)
        removeAll.perform()
        await waitUntil { seerrStorage.contents.isEmpty && seerr.activeSessions.isEmpty }

        #expect(seerrStorage.contents.isEmpty)
        #expect(seerr.activeSessions.isEmpty)
    }
}
