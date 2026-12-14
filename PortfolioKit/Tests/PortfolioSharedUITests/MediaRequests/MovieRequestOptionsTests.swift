import Foundation
import PortfolioShared
import PortfolioSharedJellyfinClient
import PortfolioSharedSeerrClient
import PortfolioSharedTestSupport
import Testing

@testable import PortfolioSharedUI

/// Request's panel of choices on a movie's page: who gets which, what each starts on, what's sent, and
/// asking at once where there's nothing to choose or Seerr can't say.
@MainActor
struct MovieRequestOptionsTests {
    let client = JellyfinServerClient.mocked
    let sessionManager = SessionManager(store: MediaServerStore(storage: InMemorySecureStorage()), authority: JellyfinServerClient.mocked)
    let seerr = SeerrAccounts.mocked()
    let jellyfin = MockJellyfinServer(name: "Living Room")

    /// A Seerr with Dune (TMDb 2), where alex has `permissions`, with `servers`: unless told, two standard
    /// servers, the first the default, and a 4K one.
    func makeSeerr(permissions: Int, servers: [MockSeerrServer.RadarrServer]? = nil) -> MockSeerrServer {
        let seerr = MockSeerrServer(jellyfin: jellyfin, movies: [.init(id: 2, title: "Dune")])
        seerr.permissions = ["alex": permissions]
        seerr.radarrServers = servers ?? [Self.radarr, Self.archive, Self.radarr4K]
        return seerr
    }

    static let radarr = {
        var radarr = MockSeerrServer.RadarrServer(id: 0, name: "Radarr", isDefault: true, activeProfileId: 4, activeDirectory: "/movies")
        radarr.profiles = [(1, "Any"), (4, "HD-1080p")]
        radarr.rootFolders = [("/movies", 2_000_000_000_000), ("/movies-kids", 500_000_000_000)]
        return radarr
    }()

    static let archive = {
        var archive = MockSeerrServer.RadarrServer(id: 1, name: "Radarr Archive", activeProfileId: 1, activeDirectory: "/archive")
        archive.profiles = [(1, "Any")]
        archive.rootFolders = [("/archive", 9_000_000_000_000)]
        return archive
    }()

    static let radarr4K = {
        var radarr4K = MockSeerrServer.RadarrServer(id: 2, name: "Radarr 4K", is4k: true, isDefault: true, activeProfileId: 5, activeDirectory: "/movies-4k")
        radarr4K.profiles = [(5, "Ultra-HD")]
        radarr4K.rootFolders = [("/movies-4k", 5_000_000_000_000)]
        return radarr4K
    }()

    /// The open profile, signed in to `server`.
    func profile(on server: MockSeerrServer) async throws -> CurrentProfileViewModel {
        let info = try await client.validateServer(at: jellyfin.url)
        let session = try await client.signIn(to: info, username: "alex", password: "hunter2")
        try sessionManager.signIn(session)
        try seerr.connect(try await seerr.client.validateServer(at: server.url), to: info.id)
        try await seerr.signIn(as: session, jellyfin: client)
        return CurrentProfileViewModel(client: client, sessionManager: sessionManager, seerr: seerr, devicePreferences: DevicePreferences(defaults: .forTesting()), defaults: .forTesting())
    }

    let dune = MediaItem(id: "seerr-movie-2", name: "Dune", kind: .movie, tmdbID: 2, isOnServer: false, requestStatus: .notRequested)

    /// Dune's page, for someone signed in to `server`.
    func page(on server: MockSeerrServer, profile: CurrentProfileViewModel? = nil) async throws -> MovieRequestViewModel {
        let profile = if let profile { profile } else { try await self.profile(on: server) }
        return profile.makeMovieRequest(forMovie: dune)
    }

    /// Request pressed, once it has opened its panel or asked.
    func pressRequest(on page: MovieRequestViewModel) async {
        page.request()
        await waitUntil { page.requestOptions != nil || !page.isRequesting }
    }

    func waitUntil(_ condition: () -> Bool) async {
        for _ in 0..<200 where !condition() {
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    func item(_ id: String, in menu: PlayerMenu) throws -> PlayerMenu.Item {
        try #require(menu.sections.flatMap(\.items).first { $0.id == id })
    }

    func asked(_ path: String, of server: MockSeerrServer) -> Int {
        server.requests.filter { $0.url?.path == "/api/v1/\(path)" }.count
    }

    // MARK: Who gets which

    @Test func asksAtOnceForSomeoneWithNothingToChoose() async throws {
        let server = makeSeerr(permissions: MockSeerrServer.requestPermission)
        let page = try await page(on: server)

        await pressRequest(on: page)

        #expect(page.requestOptions == nil)
        #expect(server.movieRequests.map(\.tmdbID) == [2])
        #expect(page.status == .requested)
        // As before: nothing chosen, so nothing but the movie is sent.
        #expect(try #require(server.requestBodies.last).keys.sorted() == ["mediaId", "mediaType"])
        // Their servers aren't asked for: there's nothing for them to choose on them.
        #expect(asked("service/radarr", of: server) == 0)
    }

    @Test func confirmsForSomeoneWithNothingToChooseWhereAskedTo() async throws {
        let server = makeSeerr(permissions: MockSeerrServer.requestPermission)
        let page = try await page(on: server)
        page.confirmsWithoutChoices = true

        await pressRequest(on: page)

        // A panel with nothing in it but Request, which asks as Request would have at once.
        let options = try #require(page.requestOptions)
        #expect(options.menu.sections.isEmpty)
        #expect(options.requestButton.title == "Request")
        #expect(server.movieRequests.isEmpty)

        options.choose(options.requestButton)
        await waitUntil { !page.isRequesting && page.status == .requested }

        #expect(page.requestOptions == nil)
        #expect(server.movieRequests.map(\.tmdbID) == [2])
        #expect(try #require(server.requestBodies.last).keys.sorted() == ["mediaId", "mediaType"])
    }

    @Test func closingTheConfirmationAsksNothing() async throws {
        let server = makeSeerr(permissions: MockSeerrServer.requestPermission)
        let page = try await page(on: server)
        page.confirmsWithoutChoices = true
        await pressRequest(on: page)

        try #require(page.requestOptions).back()

        #expect(page.requestOptions == nil)
        #expect(server.movieRequests.isEmpty)
        #expect(page.status == .notRequested)
    }

    @Test func offersTheVersionToSomeoneWhoMayAskFor4K() async throws {
        let server = makeSeerr(permissions: MockSeerrServer.requestPermission | MockSeerrServer.request4KMoviePermission)
        let page = try await page(on: server)

        await pressRequest(on: page)

        let options = try #require(page.requestOptions)
        #expect(options.menu.sections.map(\.header) == ["Version"])
        #expect(options.menu.sections.flatMap(\.items).map(\.title) == ["Standard", "4K"])
        #expect(try item("standard", in: options.menu).isChecked)
        // Request is the button under them, with focus.
        #expect(options.requestButton.title == "Request")
        #expect(options.focusTarget == options.requestButton.id)
        #expect(server.movieRequests.isEmpty)
    }

    @Test func offersNo4KWithoutADefault4KServer() async throws {
        let server = makeSeerr(permissions: MockSeerrServer.requestPermission | MockSeerrServer.request4KPermission, servers: [Self.radarr])
        let page = try await page(on: server)

        await pressRequest(on: page)

        #expect(page.requestOptions == nil)
        #expect(server.movieRequests.map(\.is4k) == [false])
    }

    @Test func offersTheServerProfileAndFolderToSomeoneSeerrLetsChoose() async throws {
        let server = makeSeerr(permissions: MockSeerrServer.requestPermission | MockSeerrServer.requestAdvancedPermission)
        let page = try await page(on: server)

        await pressRequest(on: page)

        let options = try #require(page.requestOptions)
        // No version: they may not ask for 4K.
        #expect(options.menu.sections.map(\.header) == ["Advanced"])
        let advanced = try #require(options.menu.sections.last?.items)
        #expect(advanced.map(\.title) == ["Server", "Quality Profile", "Root Folder"])
        #expect(advanced.map(\.detail) == ["Radarr", "HD-1080p", "/movies"])
    }

    @Test func offersTheServerOnlyWhileTheresMoreThanOne() async throws {
        let server = makeSeerr(permissions: MockSeerrServer.manageRequestsPermission, servers: [Self.radarr, Self.radarr4K])
        let page = try await page(on: server)

        await pressRequest(on: page)

        let options = try #require(page.requestOptions)
        #expect(options.menu.sections.last?.items.map(\.title) == ["Quality Profile", "Root Folder"])
    }

    @Test func offersAnAdminEverything() async throws {
        let server = makeSeerr(permissions: MockSeerrServer.adminPermission)
        let page = try await page(on: server)

        await pressRequest(on: page)

        let options = try #require(page.requestOptions)
        #expect(options.menu.sections.map(\.header) == ["Version", "Advanced"])
        #expect(options.menu.sections.flatMap(\.items).map(\.id) == ["standard", "4k", "server", "profile", "folder"])
    }

    // MARK: Defaults

    @Test func startsOnSeerrsDefaults() async throws {
        let server = makeSeerr(permissions: MockSeerrServer.adminPermission)
        let page = try await page(on: server)
        await pressRequest(on: page)
        let options = try #require(page.requestOptions)

        #expect(!options.is4K)
        #expect(options.serverID == 0)
        #expect(options.profileID == 4)
        #expect(options.rootFolder == "/movies")
        // The server named, and its defaults left to Seerr, so its override rules still apply.
        #expect(options.options == MovieRequestOptions(is4K: false, serverID: 0))

        options.choose(try item("4k", in: options.menu))

        #expect(options.is4K)
        #expect(options.serverID == 2)
        #expect(options.profileID == 5)
        #expect(options.rootFolder == "/movies-4k")
        #expect(options.requestButton.title == "Request in 4K")
        // One 4K server: none to choose.
        #expect(options.menu.sections.last?.items.map(\.id) == ["profile", "folder"])
    }

    @Test func marksSeerrsDefaultsAndWhatsChosenInASubmenu() async throws {
        let server = makeSeerr(permissions: MockSeerrServer.adminPermission)
        let page = try await page(on: server)
        await pressRequest(on: page)
        let options = try #require(page.requestOptions)

        options.choose(try item("folder", in: options.menu))

        #expect(options.depth == 2)
        #expect(options.openMenu.title == "Root Folder")
        #expect(options.openMenu.sections.flatMap(\.items).map(\.title) == ["/movies (Default)", "/movies-kids"])
        #expect(options.openMenu.sections.flatMap(\.items).map(\.detail) == ["2 TB free", "500 GB free"])
        #expect(options.openMenu.sections.flatMap(\.items).map(\.isChecked) == [true, false])
        // Focus lands on what's chosen.
        #expect(options.focusTarget == "folder./movies")
    }

    // MARK: Requesting

    @Test func requestsWithWhatsChosen() async throws {
        let server = makeSeerr(permissions: MockSeerrServer.requestPermission | MockSeerrServer.requestAdvancedPermission)
        let page = try await page(on: server)
        await pressRequest(on: page)
        let options = try #require(page.requestOptions)

        // Quality Profile, then Any: back in the panel, on Quality Profile, which says so.
        options.choose(try item("profile", in: options.menu))
        options.choose(try item("profile.1", in: options.openMenu))
        #expect(options.depth == 1)
        #expect(options.focusTarget == "profile")
        #expect(try item("profile", in: options.menu).detail == "Any")

        options.choose(options.requestButton)
        #expect(page.requestOptions == nil)
        #expect(page.isRequesting)
        await waitUntil { !page.isRequesting }

        let body = try #require(server.requestBodies.last)
        #expect(body["mediaId"] as? Int == 2)
        #expect(body["is4k"] as? Bool == false)
        #expect(body["serverId"] as? Int == 0)
        #expect(body["profileId"] as? Int == 1)
        // The folder was left on Seerr's default.
        #expect(body["rootFolder"] == nil)
        #expect(server.movieRequests.last?.profileID == 1)
        #expect(page.status == .requested)
    }

    @Test func choosingAnotherServerStartsOnItsDefaults() async throws {
        let server = makeSeerr(permissions: MockSeerrServer.adminPermission)
        let page = try await page(on: server)
        await pressRequest(on: page)
        let options = try #require(page.requestOptions)

        options.choose(try item("server", in: options.menu))
        options.choose(try item("server.1", in: options.openMenu))

        #expect(options.serverID == 1)
        #expect(options.profileID == 1)
        #expect(options.rootFolder == "/archive")
        #expect(try item("server", in: options.menu).detail == "Radarr Archive")
        #expect(options.options == MovieRequestOptions(is4K: false, serverID: 1))
    }

    @Test func requestsThe4KVersionAndShowsItsAskedForAsItsFollowed() async throws {
        let server = makeSeerr(permissions: MockSeerrServer.requestPermission | MockSeerrServer.request4KPermission)
        let profile = try await profile(on: server)
        let card = MediaCardViewModel(item: dune, images: profile.movieRequests.images, requestUpdates: profile.movieRequests.updates)
        let page = MovieRequestViewModel(card: card, requests: profile.movieRequests, serverName: "Living Room", followInterval: .milliseconds(20))
        await pressRequest(on: page)
        let options = try #require(page.requestOptions)

        options.choose(try item("4k", in: options.menu))
        options.choose(options.requestButton)
        await waitUntil { !page.isRequesting }

        #expect(server.movieRequests.map(\.is4k) == [true])
        let body = try #require(server.requestBodies.last)
        #expect(body["is4k"] as? Bool == true)
        // Not allowed to choose a server: none is sent.
        #expect(body["serverId"] == nil)
        #expect(page.status == .requested)
        // Seerr keeps the 4K version apart: following it along, it stays asked for.
        let asks = asked("movie/2", of: server)
        await waitUntil { asked("movie/2", of: server) >= asks + 2 }
        #expect(page.status == .requested)
        #expect(!page.canRequest)
    }

    @Test func requestsFromASubmenuWithoutGoingBackOutOfIt() async throws {
        let server = makeSeerr(permissions: MockSeerrServer.adminPermission)
        let page = try await page(on: server)
        await pressRequest(on: page)
        let options = try #require(page.requestOptions)

        // Root Folder, then Request, still under it: asked with the folder chosen before, the panel
        // closing on the submenu, rather than pushing the panel back in as it shrinks.
        options.choose(try item("folder", in: options.menu))
        options.choose(try item("folder./movies-kids", in: options.openMenu))
        options.choose(try item("profile", in: options.menu))
        #expect(options.depth == 2)
        #expect(options.requestButton.title == "Request")
        options.choose(options.requestButton)

        #expect(page.requestOptions == nil)
        #expect(options.depth == 2)
        await waitUntil { !page.isRequesting }
        let body = try #require(server.requestBodies.last)
        #expect(body["rootFolder"] as? String == "/movies-kids")
        #expect(body["profileId"] == nil)
        #expect(page.status == .requested)
    }

    // MARK: Closing and falling back

    @Test func menuGoesBackOutOfASubmenuThenClosesWithoutAsking() async throws {
        let server = makeSeerr(permissions: MockSeerrServer.adminPermission)
        let page = try await page(on: server)
        await pressRequest(on: page)
        let options = try #require(page.requestOptions)
        options.choose(try item("profile", in: options.menu))

        options.back()
        #expect(options.depth == 1)
        #expect(options.focusTarget == "profile")
        #expect(page.requestOptions != nil)

        options.back()
        #expect(page.requestOptions == nil)
        #expect(server.movieRequests.isEmpty)
        #expect(page.canRequest)

        // Request opens it again, at once.
        page.request()
        #expect(page.requestOptions != nil)
    }

    @Test func asksAtOnceWhenSeerrCantListItsServers() async throws {
        let server = makeSeerr(permissions: MockSeerrServer.adminPermission)
        server.failsToListServers = true
        let page = try await page(on: server)

        await pressRequest(on: page)

        #expect(page.requestOptions == nil)
        #expect(server.movieRequests.map(\.tmdbID) == [2])
        #expect(try #require(server.requestBodies.last).keys.sorted() == ["mediaId", "mediaType"])
    }

    @Test func asksSeerrWhatThereIsToChooseOncePerProfile() async throws {
        let server = makeSeerr(permissions: MockSeerrServer.adminPermission)
        let profile = try await profile(on: server)
        let first = try await page(on: server, profile: profile)
        await pressRequest(on: first)
        #expect(first.requestOptions != nil)

        let second = try await page(on: server, profile: profile)
        await pressRequest(on: second)

        #expect(second.requestOptions != nil)
        #expect(asked("service/radarr", of: server) == 1)
    }

    @Test func asksAsThePageOpensSoThePanelOpensAtOnce() async throws {
        let server = makeSeerr(permissions: MockSeerrServer.adminPermission)
        let page = try await page(on: server)
        // Asked of Seerr as the page opened, with nothing pressed, and its answer read: a fixed wait once
        // Seerr was asked wasn't always long enough with other suites running.
        await waitUntil { page.knownOffer != nil }
        #expect(asked("service/radarr/2", of: server) == 1)

        page.request()

        #expect(asked("service/radarr/2", of: server) == 1)
        #expect(page.requestOptions != nil)
        #expect(!page.isRequesting)
    }
}
