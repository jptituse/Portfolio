import Foundation
import PortfolioShared
import PortfolioSharedJellyfinClient
import PortfolioSharedSeerrClient
import PortfolioSharedTestSupport
import Testing

@testable import PortfolioSharedUI

/// A show beyond the server that Seerr suggested, on a page laid out as an item's: its details, seasons,
/// cast, shows like it and facts; Request's panel of seasons, with the version and Advanced for whoever
/// may choose them; what's sent; and where asking for it, and for each season, has got to.
@MainActor
struct ShowRequestTests {
    let client = JellyfinServerClient.mocked
    let sessionManager = SessionManager(store: MediaServerStore(storage: InMemorySecureStorage()), authority: JellyfinServerClient.mocked)
    let seerr = SeerrAccounts.mocked()
    let jellyfin: MockJellyfinServer

    init() {
        // Lost (TMDb 3) is on the server.
        let shows = MockJellyfinServer.Library(name: "TV Shows", collectionType: "tvshows")
        var lost = MockJellyfinServer.Item(name: "Lost", type: "Series", libraryID: shows.id)
        lost.tmdbID = 3
        jellyfin = MockJellyfinServer(name: "Living Room", libraries: [shows], items: [lost])
    }

    /// Severance (TMDb 95396): its specials, a first season there, a second asked for in Seerr's own app,
    /// waiting for approval, a third not asked for, and a fourth still to come, with no episodes yet. TMDb
    /// finds Dark, Lost and a show still to air like it, and Mr. Robot. Alex has `permissions`.
    func makeSeerr(permissions: Int = MockSeerrServer.requestPermission, autoApproves: Bool = false) -> MockSeerrServer {
        let server = MockSeerrServer(jellyfin: jellyfin, autoApproves: autoApproves)
        server.permissions = ["alex": permissions]
        var show = MockSeerrServer.Show(id: 95396, name: "Severance", backdropPath: "/lumon.jpg", firstAirDate: "2022-02-17")
        show.genres = ["Drama", "Mystery"]
        show.contentRating = "TV-MA"
        show.episodeRunTime = 50
        show.seasons = [
            .init(number: 0, episodeCount: 2),
            .init(number: 1, episodeCount: 9, airDate: "2022-02-17"),
            .init(number: 2, episodeCount: 10, airDate: "2025-01-16"),
            .init(number: 3, episodeCount: 8, airDate: "2026-06-01"),
            .init(number: 4, episodeCount: 0),
        ]
        show.mediaStatus = 4
        show.seasonStatuses = [1: 5]
        show.cast = ["Adam Scott"]
        show.creators = ["Dan Erickson"]
        show.networks = ["Apple TV+"]
        show.criticsScore = 97
        show.recommendations = [1, 3, 5]
        show.similar = [2]
        var dark = MockSeerrServer.Show(id: 1, name: "Dark", firstAirDate: "2017-12-01")
        dark.seasons = [.init(number: 1, episodeCount: 10), .init(number: 2, episodeCount: 8)]
        server.shows = [
            show,
            dark,
            MockSeerrServer.Show(id: 2, name: "Mr. Robot", firstAirDate: "2015-06-24"),
            MockSeerrServer.Show(id: 3, name: "Lost", firstAirDate: "2004-09-22"),
            MockSeerrServer.Show(id: 5, name: "Not Yet", firstAirDate: "2099-01-01"),
        ]
        server.addRequest(forShow: 95396, seasons: [2], by: "jamie", at: .now)
        return server
    }

    /// Two standard Sonarr servers, the first the default, with its profiles, folders, language profiles
    /// and anime defaults, and a 4K one.
    static let sonarrServers: [MockSeerrServer.SonarrServer] = {
        var sonarr = MockSeerrServer.SonarrServer(id: 0, name: "Sonarr", isDefault: true, activeProfileId: 4, activeDirectory: "/tv")
        sonarr.activeLanguageProfileId = 1
        sonarr.activeAnimeProfileId = 6
        sonarr.activeAnimeDirectory = "/anime"
        sonarr.profiles = [(1, "Any"), (4, "HD-1080p"), (6, "Anime")]
        sonarr.rootFolders = [("/tv", 3_000_000_000_000), ("/anime", 1_000_000_000_000)]
        sonarr.languageProfiles = [(1, "English"), (2, "Japanese")]
        var archive = MockSeerrServer.SonarrServer(id: 1, name: "Sonarr Archive", activeProfileId: 1, activeDirectory: "/archive")
        archive.profiles = [(1, "Any")]
        archive.rootFolders = [("/archive", 9_000_000_000_000)]
        var sonarr4K = MockSeerrServer.SonarrServer(id: 2, name: "Sonarr 4K", is4k: true, isDefault: true, activeProfileId: 5, activeDirectory: "/tv-4k")
        sonarr4K.profiles = [(5, "Ultra-HD")]
        sonarr4K.rootFolders = [("/tv-4k", 6_000_000_000_000)]
        return [sonarr, archive, sonarr4K]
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

    /// Severance as a row suggests it: some of it there.
    let severance = MediaItem(id: "seerr-tv-95396", name: "Severance", kind: .series, tmdbID: 95396, isOnServer: false, requestStatus: .partiallyAvailable)
    let dark = MediaItem(id: "seerr-tv-1", name: "Dark", kind: .series, tmdbID: 1, isOnServer: false, requestStatus: .notRequested)

    /// Severance's page, for someone signed in to `server`, once it has loaded.
    func page(on server: MockSeerrServer, of show: MediaItem? = nil, profile: CurrentProfileViewModel? = nil) async throws -> MovieRequestViewModel {
        let profile = if let profile { profile } else { try await self.profile(on: server) }
        let page = profile.makeMovieRequest(forMovie: show ?? severance)
        await page.page.load()
        return page
    }

    /// Request pressed, once it has opened its panel or asked.
    func pressRequest(on page: MovieRequestViewModel) async {
        page.request()
        await waitUntil { page.requestOptions != nil || !page.isRequesting }
    }

    /// `row` chosen in the panel, or the submenu open, as Select on it does.
    func choose(_ row: String, in options: MovieRequestOptionsViewModel) throws {
        options.choose(try item(row, in: options.openMenu))
    }

    /// Request chosen in the panel, once Seerr has answered.
    func request(with options: MovieRequestOptionsViewModel, on page: MovieRequestViewModel) async throws {
        options.choose(options.requestButton)
        await waitUntil { !page.isRequesting }
    }

    func waitUntil(_ condition: () -> Bool) async {
        for _ in 0..<200 where !condition() {
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    func item(_ id: String, in menu: PlayerMenu) throws -> PlayerMenu.Item {
        try #require(menu.sections.flatMap(\.items).first { $0.id == id })
    }

    func submenu(_ id: String, of options: MovieRequestOptionsViewModel) throws -> PlayerMenu {
        try #require(try item(id, in: options.menu).submenu)
    }

    // MARK: Its page

    @Test func showsTheShowAsAnItemsPageShowsOne() async throws {
        let server = makeSeerr()
        let page = try await page(on: server)

        // The card at the top.
        #expect(page.card.item.kind == .series)
        #expect(page.card.item.runtime == .seconds(50 * 60))
        #expect(page.card.item.genres == ["Drama", "Mystery"])
        #expect(page.card.detailInfo.criticScore == 97)
        // Its seasons with episodes, the specials last, each saying where asking for it has got to.
        let seasons = page.page.requestSeasons
        #expect(seasons.map(\.id) == [1, 2, 3, 0])
        #expect(seasons.map(\.name) == ["Season 1", "Season 2", "Season 3", "Specials"])
        #expect(seasons.map(\.detail) == ["9 Episodes · 2022", "10 Episodes · 2025", "8 Episodes · 2026", "2 Episodes"])
        #expect(seasons.map(\.statusName) == ["Available", "Pending", "Not Requested", "Not Requested"])
        #expect(seasons.map(\.indicator) == [nil, .requested, nil, nil])
        #expect(seasons.map(\.isThere) == [true, false, false, false])
        // Cast & Crew: who made it, then the cast, who open nothing.
        #expect(page.page.people.map(\.name) == ["Dan Erickson", "Adam Scott"])
        #expect(!page.page.opensPeople)
        // Related: shows like it that aren't on the server and have aired, each to be requested.
        #expect(page.page.similar.map(\.item.name) == ["Dark", "Mr. Robot"])
        #expect(page.page.similar.map(\.requestLabel) == ["Request Show", "Request Show"])
        // The facts.
        let facts = Dictionary(page.page.columns.flatMap(\.facts).map { ($0.label, $0.value) }) { first, _ in first }
        #expect(facts["Network"] == "Apple TV+")
        #expect(facts["First Aired"] == "February 17, 2022")
        #expect(facts["Status"] == "Returning Series")
        #expect(facts["Seasons"] == "3 · 27 Episodes")
        #expect(facts["Released"] == nil)
        // Request: some of it is there, and a season is left to ask for.
        #expect(page.status == .partiallyAvailable)
        #expect(page.canRequest)
        #expect(page.requestTitle == "Request More")
        #expect(page.requestIndicator == .requestable)
        #expect(page.actions.isEnabled)
    }

    @Test func asksTheServerNothingAboutIt() async throws {
        let server = makeSeerr()
        _ = try await page(on: server)

        // Only which shows are on it, to leave them out of Related.
        let asked = jellyfin.requests.compactMap { $0.url?.absoluteString }
        #expect(!asked.contains { $0.contains("seerr-tv") })
        #expect(asked.contains { $0.contains("includeItemTypes=Series") })
    }

    @Test func leavesAdultContentOutOfRelated() async throws {
        let server = makeSeerr()
        let dark = try #require(server.shows.firstIndex { $0.id == 1 })
        server.shows[dark].overview = "A town's secrets: an affair, a missing boy, and time travel."

        let page = try await page(on: server)

        #expect(page.page.similar.map(\.item.name) == ["Mr. Robot"])
    }

    // MARK: Its panel

    @Test func opensItsSeasonsForSomeoneWhoMayOnlyAsk() async throws {
        let server = makeSeerr()
        let page = try await page(on: server)

        await pressRequest(on: page)

        let options = try #require(page.requestOptions)
        // The seasons, over Request: no version or Advanced, which they may not choose.
        #expect(options.menu.sections.map(\.id) == ["seasons"])
        #expect(options.requestButton.title == "Request 1 Season")
        #expect(try item("seasons", in: options.menu).detail == "All Seasons")
        #expect(options.focusTarget == "request")
        // Those asked for or there are checked, saying so, and can't be picked; the specials aren't
        // listed, as Seerr doesn't take them.
        let seasons = try submenu("seasons", of: options)
        let rows = seasons.sections.flatMap(\.items)
        #expect(rows.map(\.title) == ["All Seasons", "Season 1", "Season 2", "Season 3"])
        #expect(rows.map(\.detail) == [nil, "Available", "Pending", "8 Episodes"])
        #expect(rows.map(\.isEnabled) == [true, false, false, true])
        #expect(rows.map(\.isChecked) == [true, true, true, true])
        // Their servers aren't asked for: there's nothing for them to choose on them.
        #expect(!server.requests.contains { $0.url?.path == "/api/v1/service/sonarr" })

        try await request(with: options, on: page)

        let body = try #require(server.requestBodies.last)
        #expect(body["mediaType"] as? String == "tv")
        #expect(body["seasons"] as? [Int] == [3])
        #expect(body["is4k"] as? Bool == false)
        #expect(body["serverId"] == nil)
        #expect(page.requestOptions == nil)
        // Nothing is left to ask for: it says where asking for the rest has got to.
        #expect(page.page.requestSeasons.map(\.statusName) == ["Available", "Pending", "Pending", "Not Requested"])
        #expect(page.requestTitle == "Requested")
        #expect(page.requestIndicator == .requested)
        #expect(!page.canRequest)
        #expect(!page.actions.isEnabled)
    }

    @Test func picksAndUnpicksSeasonsInPlace() async throws {
        let server = makeSeerr()
        server.shows[0].seasonStatuses = [:]
        server.shows[0].mediaStatus = nil
        let page = try await page(on: server)
        await pressRequest(on: page)
        let options = try #require(page.requestOptions)
        #expect(options.pickedSeasons == [1, 3])
        #expect(options.requestButton.title == "Request 2 Seasons")

        try choose("seasons", in: options)
        #expect(options.depth == 2)
        #expect(options.focusTarget == "season.all")
        try choose("season.1", in: options)
        // Picked in place, the submenu staying open.
        #expect(options.depth == 2)
        #expect(options.pickedSeasons == [3])
        #expect(try item("season.all", in: options.openMenu).isChecked == false)
        try choose("season.all", in: options)
        #expect(options.pickedSeasons == [1, 3])
        try choose("season.all", in: options)
        #expect(options.pickedSeasons.isEmpty)
        // A season asked for already can't be picked.
        try choose("season.2", in: options)
        #expect(options.pickedSeasons.isEmpty)

        options.back()
        #expect(options.depth == 1)
        #expect(options.focusTarget == "seasons")
        #expect(try item("seasons", in: options.menu).detail == "None")
        let request = options.requestButton
        #expect(request.title == "Select Seasons")
        #expect(!request.isEnabled)
        options.choose(request)
        #expect(server.requestBodies.isEmpty)

        options.back()
        #expect(page.requestOptions == nil)
        #expect(server.movieRequests.count == 1)
    }

    @Test func leavesTheSpecialsUnpickedToStartWhereSeerrTakesThem() async throws {
        let server = makeSeerr()
        server.enableSpecialEpisodes = true
        let page = try await page(on: server)
        await pressRequest(on: page)
        let options = try #require(page.requestOptions)
        // Listed last, not picked with the rest, so not every season is: All Seasons starts unchecked.
        #expect(try submenu("seasons", of: options).sections.flatMap(\.items).map(\.title) == ["All Seasons", "Season 1", "Season 2", "Season 3", "Specials"])
        #expect(options.pickedSeasons == [3])
        #expect(!(try item("season.all", in: try submenu("seasons", of: options)).isChecked))
        #expect(try item("seasons", in: options.menu).detail == "Season 3")

        try choose("seasons", in: options)
        try choose("season.0", in: options)
        // Picked, the specials make every season.
        #expect(try item("season.all", in: options.openMenu).isChecked)
        options.back()

        #expect(try item("seasons", in: options.menu).detail == "All Seasons")
        #expect(options.requestButton.title == "Request 2 Seasons")
        try await request(with: options, on: page)
        #expect(server.requestBodies.last?["seasons"] as? [Int] == [0, 3])
        #expect(server.movieRequests.last?.seasons == [0, 3])
    }

    @Test func allSeasonsPicksEverySeasonListedTheSpecialsTooUnlessTheyAreAllPicked() async throws {
        let server = makeSeerr()
        server.enableSpecialEpisodes = true
        server.shows[0].seasonStatuses = [:]
        server.shows[0].mediaStatus = nil
        let page = try await page(on: server)
        await pressRequest(on: page)
        let options = try #require(page.requestOptions)
        // Seasons 1 and 3 and the specials can be asked for; the second is asked for already.
        #expect(options.openSeasons.map(\.number) == [1, 3, 0])
        #expect(options.pickedSeasons == [1, 3])
        try choose("seasons", in: options)
        func checked() throws -> [Bool] {
            try ["season.all", "season.1", "season.3", "season.0"].map { try item($0, in: options.openMenu).isChecked }
        }
        #expect(try checked() == [false, true, true, false])

        // From the start, it picks the specials too.
        try choose("season.all", in: options)
        #expect(options.pickedSeasons == [0, 1, 3])
        #expect(try checked() == [true, true, true, true])
        #expect(options.depth == 2)

        // With every season picked, it unpicks them all.
        try choose("season.all", in: options)
        #expect(options.pickedSeasons.isEmpty)
        #expect(try checked() == [false, false, false, false])
        #expect(!options.requestButton.isEnabled)

        // From some picked, it picks them all.
        try choose("season.0", in: options)
        #expect(try checked() == [false, false, false, true])
        try choose("season.all", in: options)
        #expect(options.pickedSeasons == [0, 1, 3])
        #expect(try checked() == [true, true, true, true])

        // Picked one by one, they check it too.
        try choose("season.all", in: options)
        for season in ["season.1", "season.3"] { try choose(season, in: options) }
        #expect(try checked() == [false, true, true, false])
        try choose("season.0", in: options)
        #expect(try checked() == [true, true, true, true])

        options.back()
        #expect(try item("seasons", in: options.menu).detail == "All Seasons")
        #expect(options.requestButton.title == "Request 3 Seasons")
        try await request(with: options, on: page)
        #expect(server.requestBodies.last?["seasons"] as? [Int] == [0, 1, 3])
    }

    @Test func startsOnTheSeasonsWhileRequestCantAsk() async throws {
        let server = makeSeerr()
        server.enableSpecialEpisodes = true
        // Every season but the specials asked for: none is picked to start with.
        server.addRequest(forShow: 95396, seasons: [3], by: "jamie", at: .now)
        let page = try await page(on: server)
        // Only the specials are left, which Request offers once it knows Seerr takes them.
        await waitUntil { page.knownOffer != nil }
        await pressRequest(on: page)
        let options = try #require(page.requestOptions)
        #expect(options.pickedSeasons.isEmpty)
        #expect(options.requestButton.title == "Select Seasons")
        #expect(!options.requestButton.isEnabled)
        // Request can't take focus, so the panel starts on its first row.
        #expect(options.focusTarget == "seasons")
    }

    @Test func asksForEverySeasonLeftWhereSeerrTakesThemOnlyAllTogether() async throws {
        let server = makeSeerr()
        server.partialRequestsEnabled = false
        let page = try await page(on: server)

        await pressRequest(on: page)

        let options = try #require(page.requestOptions)
        // Nothing to pick: Request alone, as Seerr's own window has it, under no rows.
        #expect(options.menu.sections.map(\.id).isEmpty)
        #expect(options.requestButton.title == "Request")
        try await request(with: options, on: page)
        // Every season not asked for yet, named, as Seerr's own window sends them.
        #expect(server.requestBodies.last?["seasons"] as? [Int] == [3])
    }

    @Test func offersTheVersionServerProfileFolderAndLanguageProfileToAnAdmin() async throws {
        let server = makeSeerr(permissions: MockSeerrServer.adminPermission)
        server.sonarrServers = Self.sonarrServers
        let page = try await page(on: server)

        await pressRequest(on: page)

        let options = try #require(page.requestOptions)
        #expect(options.menu.sections.map(\.id) == ["seasons", "version", "advanced"])
        let advanced = try #require(options.menu.sections.last?.items)
        #expect(advanced.map(\.title) == ["Server", "Quality Profile", "Root Folder", "Language Profile"])
        #expect(advanced.map(\.detail) == ["Sonarr", "HD-1080p", "/tv", "English"])
        let languages = try submenu("language", of: options).sections.flatMap(\.items)
        #expect(languages.map(\.title) == ["English (Default)", "Japanese"])

        try choose("language", in: options)
        #expect(options.focusTarget == "language.1")
        try choose("language.2", in: options)
        #expect(options.depth == 1)
        #expect(options.focusTarget == "language")
        #expect(options.options == MovieRequestOptions(is4K: false, seasons: [3], serverID: 0, languageProfileID: 2))

        // In 4K, nothing of it is asked for or there, so every season is picked, on the 4K server.
        try choose("4k", in: options)
        #expect(options.pickedSeasons == [1, 2, 3])
        #expect(options.requestButton.title == "Request 3 Seasons in 4K")
        #expect(options.menu.sections.last?.items.map(\.title) == ["Quality Profile", "Root Folder"])
        try await request(with: options, on: page)

        let body = try #require(server.requestBodies.last)
        #expect(body["is4k"] as? Bool == true)
        #expect(body["seasons"] as? [Int] == [1, 2, 3])
        #expect(body["serverId"] as? Int == 2)
        #expect(body["profileId"] == nil)
        #expect(body["languageProfileId"] == nil)
        let made = try #require(server.movieRequests.last)
        #expect(made.is4k)
        #expect(made.serverID == 2)
    }

    @Test func offersThe4KVersionToSomeoneWhoMayAskForItInShows() async throws {
        let server = makeSeerr(permissions: MockSeerrServer.requestPermission | MockSeerrServer.request4KTVPermission)
        server.sonarrServers = Self.sonarrServers
        let page = try await page(on: server)

        await pressRequest(on: page)

        let options = try #require(page.requestOptions)
        #expect(options.menu.sections.map(\.id) == ["seasons", "version"])
        try choose("4k", in: options)
        try await request(with: options, on: page)
        let body = try #require(server.requestBodies.last)
        #expect(body["is4k"] as? Bool == true)
        // Seerr takes no server from them.
        #expect(body["serverId"] == nil)
    }

    @Test func offersNo4KToSomeoneWhoMayAskForItOnlyInMovies() async throws {
        let server = makeSeerr(permissions: MockSeerrServer.requestPermission | MockSeerrServer.request4KMoviePermission)
        server.sonarrServers = Self.sonarrServers
        let page = try await page(on: server)

        await pressRequest(on: page)

        #expect(try #require(page.requestOptions).menu.sections.map(\.id) == ["seasons"])
    }

    @Test func startsOnAnAnimeShowsDefaults() async throws {
        let server = makeSeerr(permissions: MockSeerrServer.requestAdvancedPermission | MockSeerrServer.requestPermission)
        server.sonarrServers = Self.sonarrServers
        server.shows[0].isAnime = true
        let page = try await page(on: server)

        await pressRequest(on: page)

        let options = try #require(page.requestOptions)
        #expect(options.menu.sections.last?.items.map(\.detail) == ["Sonarr", "Anime", "/anime", "English"])
        #expect(try submenu("profile", of: options).sections.flatMap(\.items).map(\.title) == ["Any", "HD-1080p", "Anime (Default)"])
        // Seerr's own defaults, so it's left to pick them, and its override rules.
        #expect(options.options == MovieRequestOptions(is4K: false, seasons: [3], serverID: 0))
    }

    @Test func startsIn4KWhenOnlyThe4KVersionHasSeasonsLeft() async throws {
        let server = makeSeerr(permissions: MockSeerrServer.adminPermission)
        server.sonarrServers = Self.sonarrServers
        server.shows[0].seasonStatuses = [1: 5, 3: 5]
        let page = try await page(on: server)
        // Once it knows the profile may ask for the 4K version, there's more to ask for.
        await waitUntil { page.knownOffer != nil }
        #expect(page.requestTitle == "Request More")

        await pressRequest(on: page)

        let options = try #require(page.requestOptions)
        #expect(options.is4K)
        #expect(options.pickedSeasons == [1, 2, 3])
        // Standard has nothing left.
        try choose("standard", in: options)
        let request = options.requestButton
        #expect(request.title == "Already Requested")
        #expect(!request.isEnabled)
        #expect(!(try item("seasons", in: options.menu).isEnabled))
    }

    @Test func opensItsSeasonsWhereSeerrCantListItsServers() async throws {
        let server = makeSeerr(permissions: MockSeerrServer.adminPermission)
        server.sonarrServers = Self.sonarrServers
        server.failsToListServers = true
        let profile = try await profile(on: server)
        let page = try await page(on: server, profile: profile)

        await pressRequest(on: page)

        let options = try #require(page.requestOptions)
        #expect(options.menu.sections.map(\.id) == ["seasons"])

        // Asked again next time.
        server.failsToListServers = false
        options.back()
        let again = try await self.page(on: server, profile: profile)
        await pressRequest(on: again)
        #expect(try #require(again.requestOptions).menu.sections.map(\.id) == ["seasons", "version", "advanced"])
    }

    // MARK: Requesting

    @Test func requestsAShowAndTurnsItsPostersToRequested() async throws {
        let server = makeSeerr()
        let profile = try await profile(on: server)
        let poster = MediaCardViewModel(item: dark, requestUpdates: profile.movieRequests.updates)
        #expect(poster.requestLabel == "Request Show")
        #expect(poster.requestIndicator == .requestable)
        let page = try await page(on: server, of: dark, profile: profile)
        #expect(page.requestTitle == "Request for Living Room")

        await pressRequest(on: page)
        let options = try #require(page.requestOptions)
        #expect(options.requestButton.title == "Request 2 Seasons")
        try await request(with: options, on: page)

        #expect(server.movieRequests.last?.seasons == [1, 2])
        #expect(page.status == .requested)
        #expect(page.requestTitle == "Requested")
        #expect(!page.actions.isEnabled)
        #expect(poster.requestLabel == "Requested")
        #expect(poster.requestIndicator == .requested)
    }

    @Test func showsARequestApprovedAtOnce() async throws {
        let server = makeSeerr(autoApproves: true)
        let page = try await page(on: server, of: dark)

        await pressRequest(on: page)
        try await request(with: try #require(page.requestOptions), on: page)

        #expect(page.status == .approved)
        #expect(page.page.requestSeasons.map(\.statusName) == ["Approved", "Approved"])
        #expect(page.requestIndicator == .approved(progress: 0))
    }

    @Test func showsWhereItsGotToWhenSomeoneElseAskedFirst() async throws {
        let server = makeSeerr()
        let page = try await page(on: server)
        await pressRequest(on: page)
        let options = try #require(page.requestOptions)
        // The third season asked for meanwhile, by someone else.
        server.addRequest(forShow: 95396, seasons: [3], by: "jamie", at: .now)

        try await request(with: options, on: page)

        #expect(page.failure == nil)
        #expect(page.page.requestSeasons.first { $0.id == 3 }?.statusName == "Pending")
        #expect(page.requestTitle == "Requested")
    }

    @Test func saysWhySeerrWontTakeTheRequestInAnAlert() async throws {
        let server = makeSeerr(permissions: MockSeerrServer.request4KMoviePermission)
        let page = try await page(on: server)
        await pressRequest(on: page)

        try await request(with: try #require(page.requestOptions), on: page)

        // Nothing beside Request says it: an alert, in Seerr's words.
        #expect(page.failureTitle == "Couldn't Request Severance")
        #expect(page.failure == "You do not have permission to make series requests.")
        #expect(page.requestTitle == "Request More")
        #expect(page.actions == MovieRequestActions(status: .partiallyAvailable, kind: .series, serverName: "Living Room", canRequestMore: true))
        page.dismissFailure()
        #expect(page.failure == nil)
    }

    @Test func saysWhenSeerrCantFindTheShow() async throws {
        let server = makeSeerr()
        let page = try await page(on: server, of: MediaItem(id: "seerr-tv-9", name: "Gone", kind: .series, tmdbID: 9, isOnServer: false))

        #expect(page.status == nil)
        #expect(!page.canRequest)
        page.request()
        #expect(page.requestOptions == nil)
        #expect(page.failure == "Seerr ran into a problem finding this show. Try again in a moment.")
    }

    @Test func requestWaitsForTheShowsSeasons() async throws {
        let server = makeSeerr()
        let profile = try await profile(on: server)
        // Pressed before the page has loaded.
        let page = profile.makeMovieRequest(forMovie: severance)

        page.request()
        #expect(page.isRequesting)
        #expect(page.requestTitle == "Requesting…")
        await waitUntil { page.requestOptions != nil }

        #expect(!page.isRequesting)
        #expect(try #require(page.requestOptions).requestButton.title == "Request 1 Season")
    }

    // MARK: Following

    @Test func followsASeasonsDownloadOnThePage() async throws {
        let server = makeSeerr()
        server.shows[0].seasonStatuses = [1: 5, 2: 3]
        let profile = try await profile(on: server)
        let card = MediaCardViewModel(item: severance, images: profile.movieRequests.images, requestUpdates: profile.movieRequests.updates)
        let page = MovieRequestViewModel(card: card, requests: profile.movieRequests, serverName: "Living Room", followInterval: .milliseconds(20))
        await page.page.load()
        #expect(page.page.requestSeasons.first { $0.id == 2 }?.indicator == .approved(progress: 0))

        server.shows[0].downloads = [2: .init(size: 1_000, sizeLeft: 600)]
        await waitUntil { page.page.requestSeasons.first { $0.id == 2 }?.status == .downloading(progress: 0.4) }

        let season = try #require(page.page.requestSeasons.first { $0.id == 2 })
        #expect(season.statusName == "Downloading · 40%")
        #expect(season.indicator == .approved(progress: 0.4))
        // A season's still left to ask for.
        #expect(page.requestTitle == "Request More")

        server.shows[0].downloads = [:]
        server.shows[0].seasonStatuses = [1: 5, 2: 5]
        await waitUntil { page.page.requestSeasons.first { $0.id == 2 }?.isThere == true }
        #expect(page.page.requestSeasons.first { $0.id == 2 }?.statusName == "Available")
    }

    // MARK: Its poster and platter

    @Test func itsPosterAndPlatterSayWhereAskingForItHasGotTo() async throws {
        let server = makeSeerr()
        let profile = try await profile(on: server)
        let poster = MediaCardViewModel(item: severance, requestUpdates: profile.movieRequests.updates)

        // Some of it there: asked for again, in its poster's corner and under its platter.
        #expect(poster.requestLabel == "Request Episodes")
        #expect(poster.requestIndicator == .requestable)
        let actions = poster.requestActions(serverName: "Living Room")
        #expect(actions.title == "Request More")
        #expect(actions.indicator == .requestable)
        #expect(actions.isEnabled)

        // Highlighted, the platter asks Seerr for its details, and the server nothing.
        profile.prepareDetails(for: poster)
        await waitUntil { poster.item.runtime != nil }
        #expect(poster.item.genres == ["Drama", "Mystery"])
        #expect(poster.detailInfo.criticScore == 97)
        #expect(!jellyfin.requests.contains { $0.url?.absoluteString.contains("seerr-tv") == true })
    }
}
