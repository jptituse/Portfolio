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

    @Test func listsSeerrUnderServicesOffUntilItsConnected() async throws {
        let settings = try await settings()

        try select("Services", in: settings)

        #expect(settings.menu(.services).rows.map(\.title) == ["Seerr"])
        #expect(row("Seerr", in: settings)?.value == "Off")
    }

    @Test func connectsSeerrByItsAddressAndSignsTheProfileInWithoutAPassword() async throws {
        let seerr = MockSeerrServer(jellyfin: jellyfin)
        let settings = try await settings()
        try openSeerr(in: settings)
        #expect(settings.menu(.seerr).rows.map(\.id) == ["address"])
        #expect(row("address", in: settings)?.value == "Not Set")

        try select("address", in: settings)
        try type(try #require(seerr.url.host()), in: settings)
        await waitUntil { row("account", in: settings)?.title == "Sign Out" }

        #expect(row("address", in: settings)?.value == "\(seerr.url.host() ?? ""):5055")
        #expect(row("account", in: settings)?.value == "alex")
        #expect(row("usesSeerr", in: settings)?.value == "On")
        #expect(settings.menu(.seerr).rows.map(\.id) == ["address", "usesSeerr", "hidesAdultContent", "account", "disconnect"])
        #expect(settings.menu(.services).row("Seerr")?.value == "On")
        // Signed in with Quick Connect: the code was entered on Jellyfin, and no password was asked for.
        #expect(jellyfin.requests.contains { $0.url?.path == "/QuickConnect/Authorize" })
        #expect(settings.textEdit == nil)
        #expect(settings.confirmation == nil)
    }

    @Test func keepsTheSignInSoTheProfileStaysSignedInAfterARelaunch() async throws {
        let seerr = MockSeerrServer(jellyfin: jellyfin)
        let settings = try await settings()
        try openSeerr(in: settings)
        try select("address", in: settings)
        try type(seerr.url.absoluteString, in: settings)
        await waitUntil { row("account", in: settings)?.title == "Sign Out" }

        let relaunched = SeerrAccounts.mocked(storage: seerrStorage)
        let profile = try #require(sessionManager.state.session.map { ProfileID(serverID: $0.server.id, userID: $0.user.id) })
        #expect(relaunched.session(for: profile)?.user.name == "alex")
    }

    @Test func turnsSeerrOffForTheProfileWithoutSigningOut() async throws {
        let seerr = MockSeerrServer(jellyfin: jellyfin)
        let settings = try await settings()
        try openSeerr(in: settings)
        try select("address", in: settings)
        try type(seerr.url.absoluteString, in: settings)
        await waitUntil { row("usesSeerr", in: settings) != nil }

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
        try select("address", in: settings)
        try type(seerr.url.absoluteString, in: settings)
        await waitUntil { row("hidesAdultContent", in: settings) != nil }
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
        try select("address", in: settings)
        try type(seerr.url.absoluteString, in: settings)
        await waitUntil { row("account", in: settings)?.title == "Sign Out" }

        try select("account", in: settings)
        await waitUntil { row("account", in: settings)?.title == "Sign In" && seerr.activeSessions.isEmpty }

        #expect(seerr.activeSessions.isEmpty)
        #expect(row("usesSeerr", in: settings) == nil)
        #expect(row("hidesAdultContent", in: settings) == nil)
        #expect(settings.menu(.services).row("Seerr")?.value == "Not Signed In")

        try select("account", in: settings)
        await waitUntil { row("account", in: settings)?.title == "Sign Out" }
        #expect(seerr.activeSessions.count == 1)
    }

    @Test func asksForTheJellyfinPasswordWhereQuickConnectCant() async throws {
        let seerr = MockSeerrServer(version: "3.3.0", jellyfin: jellyfin, supportsQuickConnect: false)
        let settings = try await settings()
        try openSeerr(in: settings)
        try select("address", in: settings)
        try type(seerr.url.absoluteString, in: settings)
        await waitUntil { settings.textEdit != nil }

        let edit = try #require(settings.textEdit)
        #expect(edit.isSecure)
        #expect(edit.title == "Jellyfin Password")
        try type("hunter2", in: settings)
        await waitUntil { row("account", in: settings)?.title == "Sign Out" }

        #expect(row("account", in: settings)?.value == "alex")
        // The password is let go of.
        #expect(settings.textDraft.isEmpty)
    }

    @Test func saysWhenThePasswordIsWrong() async throws {
        let seerr = MockSeerrServer(jellyfin: jellyfin, supportsQuickConnect: false)
        let settings = try await settings()
        try openSeerr(in: settings)
        try select("address", in: settings)
        try type(seerr.url.absoluteString, in: settings)
        await waitUntil { settings.textEdit != nil }

        try type("wrong", in: settings)
        await waitUntil { settings.confirmation != nil }

        #expect(settings.confirmation?.title == "Couldn't Sign In to Seerr")
        #expect(settings.confirmation?.message == "Seerr didn't accept that password.")
        #expect(row("account", in: settings)?.title == "Sign In")
    }

    @Test func saysWhenSeerrDoesntLetTheProfileIn() async throws {
        let seerr = MockSeerrServer(jellyfin: jellyfin, allowsNewUsers: false)
        let settings = try await settings()
        try openSeerr(in: settings)
        try select("address", in: settings)
        try type(seerr.url.absoluteString, in: settings)
        await waitUntil { settings.confirmation != nil }

        #expect(settings.confirmation?.message == "Seerr doesn't let alex sign in. Someone who runs it can import them from Jellyfin, in Seerr's Users.")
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
        try select("address", in: alexSettings)
        try type(seerr.url.absoluteString, in: alexSettings)
        await waitUntil { row("account", in: alexSettings)?.title == "Sign Out" }

        let samSettings = try await settings(as: "sam", password: "swordfish")
        try openSeerr(in: samSettings)

        #expect(row("address", in: samSettings)?.value == row("address", in: alexSettings)?.value)
        #expect(row("account", in: samSettings)?.title == "Sign In")
        try select("account", in: samSettings)
        await waitUntil { row("account", in: samSettings)?.title == "Sign Out" }
        #expect(row("account", in: samSettings)?.value == "sam")
    }

    @Test func disconnectsSeerrOnceItsMenuHasGone() async throws {
        let seerr = MockSeerrServer(jellyfin: jellyfin)
        let settings = try await settings()
        try openSeerr(in: settings)
        try select("address", in: settings)
        try type(seerr.url.absoluteString, in: settings)
        await waitUntil { row("account", in: settings)?.title == "Sign Out" }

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
        try select("address", in: settings)
        try type(seerr.url.absoluteString, in: settings)
        await waitUntil { row("account", in: settings)?.title == "Sign Out" }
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
