import Foundation
import PortfolioShared
import PortfolioSharedJellyfinClient
import PortfolioSharedSeerrClient
import PortfolioSharedTestSupport
import Testing

@testable import PortfolioSharedUI

/// Settings › Services › Seerr, with a profile signed in to a mock Jellyfin server that a mock Seerr is
/// set up with.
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

    func row(_ id: String, in settings: SettingsViewModel) -> SettingsMenu.Row? {
        settings.menu(settings.current).row(id)
    }

    func select(_ id: String, in settings: SettingsViewModel) throws {
        let row = try #require(row(id, in: settings), "No row \(id) in \(settings.current)")
        let select = try #require(row.select, "\(id) can't be selected")
        select()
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

    /// Opens Services › Seerr.
    func openSeerr(in settings: SettingsViewModel) throws {
        try select("Services", in: settings)
        try select("Seerr", in: settings)
        #expect(settings.path == [.services, .seerr])
    }

    /// Types Seerr's address, and waits for the picker of who signs in to it.
    func connect(_ seerr: MockSeerrServer, in settings: SettingsViewModel) async throws -> SeerrAccountPickerViewModel {
        try select("address", in: settings)
        try type(seerr.url.absoluteString, in: settings)
        await waitUntil { settings.seerrSignIn != nil || settings.confirmation != nil }
        return try #require(settings.seerrSignIn, "No picker: \(settings.confirmation?.message ?? "")")
    }

    /// Types Seerr's address, and signs the profile in as themselves.
    func connectAndSignIn(_ seerr: MockSeerrServer, in settings: SettingsViewModel) async throws {
        let picker = try await connect(seerr, in: settings)
        await picker.pick(try #require(picker.initialFocus))
        await waitUntil { row("account", in: settings)?.title == "Sign Out" }
    }

    @Test func listsSeerrUnderServicesOffUntilItsConnected() async throws {
        let settings = try await settings()

        try select("Services", in: settings)

        #expect(settings.menu(.services).rows.map(\.title) == ["Seerr"])
        #expect(row("Seerr", in: settings)?.value == "Off")
        // iPhone, iPad and Mac show a form to connect one.
        #expect(!settings.showsSeerrMenu)
    }

    /// The host of the icon Seerr's menu shows, if it's an image.
    func tileHost(in settings: SettingsViewModel) -> String? {
        guard case .image(let url, _) = settings.menu(.seerr).tile else { return nil }
        return url?.host()
    }

    /// Connects `seerr` here and signs alex in to it, before the server reaches one for them, then has
    /// Settings ask the server again, as it does as Seerr's menu opens, once it does.
    func signInOfTheirOwn(to seerr: MockSeerrServer, in settings: SettingsViewModel) async throws {
        try openSeerr(in: settings)
        try await connectAndSignIn(seerr, in: settings)
        jellyfin.portfolioPlugin = .init(seerr: seerr)
        await settings.findSeerrThroughServer()
    }

    @Test func showsTheServersSeerrAsSignedInWithNothingToSignOutOfOrDisconnect() async throws {
        jellyfin.portfolioPlugin = .init(seerr: MockSeerrServer(jellyfin: jellyfin))
        let settings = try await settings()

        try openSeerr(in: settings)
        await waitUntil { row("account", in: settings) != nil }

        // The menu of a Seerr signed in to, with what's theirs to change, on iPhone, iPad and Mac too, and
        // no address to set.
        #expect(settings.showsSeerrMenu)
        #expect(!settings.isSeerrConnected)
        #expect(settings.menu(.seerr).rows.map(\.id) == ["usesSeerr", "hidesAdultContent", "account", "disconnect"])
        #expect(settings.menu(.seerr).sections.map(\.header) == [nil, "Account", nil])
        #expect(row("usesSeerr", in: settings)?.select != nil)
        #expect(row("hidesAdultContent", in: settings)?.select != nil)
        // Signed in by the server, to a Seerr its admin set up.
        #expect(row("account", in: settings)?.title == "Sign Out")
        #expect(row("account", in: settings)?.value == "alex")
        #expect(row("account", in: settings)?.select == nil)
        #expect(row("disconnect", in: settings)?.select == nil)
        #expect(settings.menu(.services).row("Seerr")?.value == "On")
    }

    @Test func turnsTheServersSeerrOffAndOnAndShowsAdultContentForThem() async throws {
        jellyfin.portfolioPlugin = .init(seerr: MockSeerrServer(jellyfin: jellyfin))
        let settings = try await settings()
        try openSeerr(in: settings)
        await waitUntil { row("account", in: settings) != nil }

        try select("usesSeerr", in: settings)
        try select("hidesAdultContent", in: settings)

        // Still the server's Seerr, signed in, only off for them.
        #expect(settings.menu(.seerr).rows.map(\.id) == ["usesSeerr", "hidesAdultContent", "account", "disconnect"])
        #expect(row("usesSeerr", in: settings)?.isOn == false)
        #expect(row("hidesAdultContent", in: settings)?.isOn == false)
        #expect(row("account", in: settings)?.value == "alex")
        #expect(settings.menu(.services).row("Seerr")?.value == "Off")

        try select("usesSeerr", in: settings)

        #expect(row("usesSeerr", in: settings)?.isOn == true)
        #expect(settings.menu(.services).row("Seerr")?.value == "On")
    }

    @Test func showsTheServersSeerrIconFromWhereSeerrSaysItIs() async throws {
        let seerr = MockSeerrServer(jellyfin: jellyfin)
        seerr.applicationURL = "https://seerr.example.com/"
        jellyfin.portfolioPlugin = .init(seerr: seerr)
        let settings = try await settings()

        try openSeerr(in: settings)
        await waitUntil { row("account", in: settings) != nil }

        #expect(tileHost(in: settings) == "seerr.example.com")
        #expect(row("address", in: settings) == nil)
        #expect(!settings.isSeerrConnected)
    }

    @Test func aSeerrSignInOfTheirOwnTakesThePlaceOfTheServers() async throws {
        let seerr = MockSeerrServer(jellyfin: jellyfin)
        let settings = try await settings()

        try await signInOfTheirOwn(to: seerr, in: settings)

        #expect(settings.menu(.seerr).rows.map(\.id) == ["address", "usesSeerr", "hidesAdultContent", "account", "disconnect"])
        #expect(row("account", in: settings)?.select != nil)
        #expect(row("disconnect", in: settings)?.select != nil)
    }

    @Test func showsTheServersSeerrSignedInOverOneConnectedHereWithoutASignIn() async throws {
        let seerr = MockSeerrServer(jellyfin: jellyfin)
        seerr.applicationURL = "https://seerr.example.com"
        let settings = try await settings()
        try await signInOfTheirOwn(to: seerr, in: settings)

        // Signed out of their own, still connected here.
        try select("account", in: settings)
        await waitUntil { row("account", in: settings)?.select == nil }

        #expect(settings.isSeerrConnected)
        #expect(settings.showsSeerrMenu)
        #expect(settings.menu(.seerr).rows.map(\.id) == ["usesSeerr", "hidesAdultContent", "account", "disconnect"])
        #expect(row("account", in: settings)?.title == "Sign Out")
        #expect(row("account", in: settings)?.value == "alex")
        #expect(row("disconnect", in: settings)?.select == nil)
        #expect(tileHost(in: settings) == "seerr.example.com")
        #expect(settings.menu(.services).row("Seerr")?.value == "On")
    }

    @Test func saysTheServersSeerrHasNoAccountForThemAndOffersOneOfTheirOwn() async throws {
        jellyfin.portfolioPlugin = .init(seerr: MockSeerrServer(jellyfin: jellyfin), usersWithoutSeerrAccounts: ["alex"])
        let settings = try await settings()

        try openSeerr(in: settings)
        await waitUntil { row("account", in: settings) != nil }

        #expect(settings.menu(.seerr).rows.map(\.id) == ["address", "account", "disconnect"])
        #expect(row("address", in: settings)?.value == "Not Set")
        #expect(row("address", in: settings)?.select != nil)
        #expect(row("account", in: settings)?.title == "Sign In")
        #expect(row("account", in: settings)?.value == nil)
        #expect(row("account", in: settings)?.select == nil)
        #expect(row("disconnect", in: settings)?.select == nil)
        #expect(settings.menu(.services).row("Seerr")?.value == "Off")
    }

    @Test func connectsSeerrByItsAddressThenAsksWhoSignsInToIt() async throws {
        let seerr = MockSeerrServer(jellyfin: jellyfin)
        let settings = try await settings()
        try openSeerr(in: settings)
        #expect(settings.menu(.seerr).rows.map(\.id) == ["address"])
        #expect(row("address", in: settings)?.value == "Not Set")

        try select("address", in: settings)
        try type(try #require(seerr.url.host()), in: settings)
        await waitUntil { settings.seerrSignIn != nil }

        #expect(row("address", in: settings)?.value == "\(seerr.url.host() ?? ""):5055")
        // Nobody is signed in yet: the picker asks who.
        #expect(seerr.activeSessions.isEmpty)
        #expect(row("account", in: settings)?.title == "Sign In")
        let picker = try #require(settings.seerrSignIn)
        #expect(picker.title == "Sign In to Seerr As")
        #expect(picker.tiles.map(\.name) == ["alex"])
        #expect(picker.tiles.first?.detail == "Living Room")
        #expect(picker.initialFocus == picker.tiles.first?.id)

        await picker.pick(try #require(picker.initialFocus))

        #expect(settings.seerrSignIn == nil)
        #expect(row("account", in: settings)?.title == "Sign Out")
        #expect(row("account", in: settings)?.value == "alex")
        #expect(row("account", in: settings)?.description == "Signed in to Seerr with your account on Living Room. Signs out on this Apple TV.")
        #expect(row("usesSeerr", in: settings)?.value == "On")
        #expect(settings.menu(.seerr).rows.map(\.id) == ["address", "usesSeerr", "hidesAdultContent", "account", "disconnect"])
        #expect(settings.menu(.services).row("Seerr")?.value == "On")
        // Signed in with Quick Connect: the code was entered on Jellyfin, and no password was asked for.
        #expect(jellyfin.requests.contains { $0.url?.path == "/QuickConnect/Authorize" })
        #expect(picker.path.isEmpty)
        #expect(settings.textEdit == nil)
        #expect(settings.confirmation == nil)
    }

    /// As iPhone, iPad and Mac type it: its address and port in fields of their own.
    @Test func connectsSeerrByItsAddressAndPortThenAsksWhoSignsInToIt() async throws {
        let seerr = MockSeerrServer(jellyfin: jellyfin)
        let settings = try await settings()
        try openSeerr(in: settings)
        #expect(!settings.isSeerrConnected)
        #expect(settings.seerrAddressFields == SeerrAddressFields())

        let host = try #require(seerr.url.host())
        let connected = await settings.connectSeerr(SeerrAddressFields(host: host, port: "5055"))

        #expect(connected)
        #expect(settings.isSeerrConnected)
        #expect(settings.seerrSignIn != nil)
        #expect(settings.seerrAddressFields == SeerrAddressFields(host: host, port: "5055"))
        #expect(row("address", in: settings)?.value == "\(host):5055")
    }

    @Test func saysWhySeerrCouldntBeConnectedByItsAddressAndPort() async throws {
        let seerr = MockSeerrServer(jellyfin: jellyfin)
        let settings = try await settings()
        try openSeerr(in: settings)

        let connected = await settings.connectSeerr(SeerrAddressFields(host: try #require(seerr.url.host()), port: "6000"))

        #expect(!connected)
        #expect(!settings.isSeerrConnected)
        #expect(settings.seerrSignIn == nil)
        #expect(settings.confirmation?.title == "Couldn't Connect Seerr")
    }

    @Test func keepsTheSignInSoTheProfileStaysSignedInAfterARelaunch() async throws {
        let seerr = MockSeerrServer(jellyfin: jellyfin)
        let settings = try await settings()
        try openSeerr(in: settings)
        try await connectAndSignIn(seerr, in: settings)

        let relaunched = SeerrAccounts.mocked(storage: seerrStorage)
        let profile = try #require(sessionManager.state.session.map { ProfileID(serverID: $0.server.id, userID: $0.user.id) })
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
        #expect(settings.menu(.services).row("Seerr")?.value == "Off")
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
        try openSeerr(in: settings)
        try await connectAndSignIn(seerr, in: settings)

        try select("account", in: settings)
        await waitUntil { row("account", in: settings)?.title == "Sign In" && seerr.activeSessions.isEmpty }

        #expect(seerr.activeSessions.isEmpty)
        #expect(row("usesSeerr", in: settings) == nil)
        #expect(row("hidesAdultContent", in: settings) == nil)
        #expect(settings.menu(.services).row("Seerr")?.value == "Not Signed In")

        // Signing in again asks who, as connecting did.
        try select("account", in: settings)
        let picker = try #require(settings.seerrSignIn)
        await picker.pick(try #require(picker.initialFocus))
        #expect(row("account", in: settings)?.title == "Sign Out")
        #expect(seerr.activeSessions.count == 1)
    }

    @Test func asksForTheJellyfinPasswordWhereQuickConnectCant() async throws {
        let seerr = MockSeerrServer(version: "3.3.0", jellyfin: jellyfin, supportsQuickConnect: false)
        let settings = try await settings()
        try openSeerr(in: settings)
        let picker = try await connect(seerr, in: settings)

        await picker.pick(try #require(picker.initialFocus))

        let step = try #require(picker.path.last)
        #expect(step.asksForPassword)
        #expect(!step.asksForUsername)
        #expect(step.title == "alex")
        #expect(step.prompt == "Seerr couldn’t sign alex in with Quick Connect. Enter alex’s password on Living Room to sign in to Seerr as them. It goes to Seerr once, and isn’t kept.")
        step.password = "hunter2"
        await step.signIn()

        #expect(settings.seerrSignIn == nil)
        #expect(row("account", in: settings)?.value == "alex")
        // The password is let go of.
        #expect(step.password.isEmpty)
    }

    @Test func saysWhenThePasswordIsWrong() async throws {
        let seerr = MockSeerrServer(jellyfin: jellyfin, supportsQuickConnect: false)
        let settings = try await settings()
        try openSeerr(in: settings)
        let picker = try await connect(seerr, in: settings)
        await picker.pick(try #require(picker.initialFocus))
        let step = try #require(picker.path.last)

        step.password = "wrong"
        await step.signIn()

        #expect(step.errorMessage == "That password is incorrect.")
        #expect(step.password.isEmpty)
        #expect(settings.seerrSignIn === picker)
        #expect(row("account", in: settings)?.title == "Sign In")
    }

    @Test func saysWhenSeerrDoesntLetTheProfileIn() async throws {
        let seerr = MockSeerrServer(jellyfin: jellyfin, allowsNewUsers: false)
        let settings = try await settings()
        try openSeerr(in: settings)
        let picker = try await connect(seerr, in: settings)

        await picker.pick(try #require(picker.initialFocus))

        #expect(picker.errorMessage == "Seerr doesn't let alex sign in. Someone who runs it can import them from Jellyfin, in Seerr's Users.")
        #expect(picker.path.isEmpty)
        #expect(row("account", in: settings)?.title == "Sign In")
    }

    @Test func goingBackOutOfThePickerSignsNoOneIn() async throws {
        let seerr = MockSeerrServer(jellyfin: jellyfin)
        let settings = try await settings()
        try openSeerr(in: settings)
        _ = try await connect(seerr, in: settings)

        // As Menu dismissing it does.
        settings.seerrSignIn = nil

        #expect(seerr.activeSessions.isEmpty)
        #expect(row("account", in: settings)?.title == "Sign In")
        #expect(row("address", in: settings)?.value != "Not Set")
    }

    @Test func saysWhenSeerrIsntAtTheAddress() async throws {
        let router = MockSeerrServer(behavior: .otherWebServer(status: 404))
        let settings = try await settings()
        try openSeerr(in: settings)
        try select("address", in: settings)
        try type(router.url.absoluteString, in: settings)
        await waitUntil { settings.confirmation != nil }

        #expect(settings.confirmation?.title == "Couldn't Connect Seerr")
        #expect(row("address", in: settings)?.value == "Not Set")
    }

    @Test func sharesTheSeerrWithEveryoneOnTheServerEachSignedInAsThemselves() async throws {
        let seerr = MockSeerrServer(jellyfin: jellyfin)
        let alexSettings = try await settings()
        try openSeerr(in: alexSettings)
        try await connectAndSignIn(seerr, in: alexSettings)

        let samSettings = try await settings(as: "sam", password: "swordfish")
        try openSeerr(in: samSettings)

        #expect(row("address", in: samSettings)?.value == row("address", in: alexSettings)?.value)
        #expect(row("account", in: samSettings)?.title == "Sign In")
        try select("account", in: samSettings)
        let picker = try #require(samSettings.seerrSignIn)
        // Sam's own account first, then Alex's, which is signed in here too.
        #expect(picker.tiles.map(\.name) == ["sam", "alex"])
        await picker.pick(try #require(picker.initialFocus))
        #expect(row("account", in: samSettings)?.value == "sam")
    }

    @Test func disconnectsSeerrOnceItsMenuHasGone() async throws {
        let seerr = MockSeerrServer(jellyfin: jellyfin)
        let settings = try await settings()
        try openSeerr(in: settings)
        try await connectAndSignIn(seerr, in: settings)

        try select("disconnect", in: settings)
        let disconnect = try #require(settings.confirmation?.actions.first)
        #expect(disconnect.isDestructive)
        disconnect.perform()

        #expect(settings.path == [.services])
        await waitUntil { seerr.activeSessions.isEmpty }
        #expect(settings.menu(.services).row("Seerr")?.value == "Off")
        #expect(settings.menu(.seerr).rows.map(\.id) == ["address"])
    }

    @Test func removingAllServersForgetsSeerrToo() async throws {
        let seerr = MockSeerrServer(jellyfin: jellyfin)
        let settings = try await settings()
        try openSeerr(in: settings)
        try await connectAndSignIn(seerr, in: settings)
        settings.back()
        settings.back()

        try select("Servers", in: settings)
        try select("removeAll", in: settings)
        let removeAll = try #require(settings.confirmation?.actions.first)
        removeAll.perform()
        await waitUntil { seerrStorage.contents.isEmpty && seerr.activeSessions.isEmpty }

        #expect(seerrStorage.contents.isEmpty)
        #expect(seerr.activeSessions.isEmpty)
    }
}
