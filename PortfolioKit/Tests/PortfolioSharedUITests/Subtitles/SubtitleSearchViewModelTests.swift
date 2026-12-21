import Foundation
import PortfolioShared
import PortfolioSharedJellyfinClient
import PortfolioSharedSeerrClient
import PortfolioSharedTestSupport
import Testing

@testable import PortfolioSharedUI

/// Finding subtitles for a film on the server, downloading them and playing them from the player, or,
/// for someone the server doesn't let, reporting them through Seerr (#75).
@MainActor
struct SubtitleSearchViewModelTests {
    let client = JellyfinServerClient.mocked
    let sessionManager = SessionManager(store: MediaServerStore(storage: InMemorySecureStorage()), authority: JellyfinServerClient.mocked)
    let seerr = SeerrAccounts.mocked()
    let film: MockJellyfinServer.Item

    init() {
        var film = MockJellyfinServer.Item(name: "Arrival")
        film.tmdbID = 329_865
        self.film = film
    }

    /// A server where alex may find subtitles, or not, with OpenSubtitles finding two in English and
    /// one in French.
    func server(managesSubtitles: Bool = true) -> MockJellyfinServer {
        var alex = MockJellyfinServer.Account(name: "alex", password: "hunter2")
        alex.managesSubtitles = managesSubtitles
        let mock = MockJellyfinServer(accounts: [alex], items: [film])
        mock.subtitleProviders = ["Open Subtitles"]
        mock.remoteSubtitles = [film.id: [
            .init(id: "os-1", name: "Arrival.2016.1080p.BluRay", language: "eng"),
            .init(id: "os-2", name: "Arrival.2016.WEB", language: "eng", isHashMatch: true),
            .init(id: "os-3", name: "Arrival.2016.fre", language: "fre"),
        ]]
        return mock
    }

    /// Seerr with Arrival on its media server, where alex may report issues, or not.
    func makeSeerr(on jellyfin: MockJellyfinServer, permissions: Int = MockSeerrServer.createIssuesPermission) -> MockSeerrServer {
        var arrival = MockSeerrServer.Movie(id: 329_865, title: "Arrival")
        arrival.mediaStatus = 5
        let seerr = MockSeerrServer(jellyfin: jellyfin, movies: [arrival])
        seerr.permissions = ["alex": permissions]
        return seerr
    }

    /// The open profile, signed in to `jellyfin`, and to `seerrServer` if there's one, its Settings'
    /// subtitle language Spanish.
    func profile(on jellyfin: MockJellyfinServer, seerr seerrServer: MockSeerrServer? = nil) async throws -> CurrentProfileViewModel {
        let info = try await client.validateServer(at: jellyfin.url)
        let session = try await client.signIn(to: info, username: "alex", password: "hunter2")
        try sessionManager.signIn(session)
        if let seerrServer {
            try seerr.connect(try await seerr.client.validateServer(at: seerrServer.url), to: info.id)
            try await seerr.signIn(as: session, jellyfin: client)
        }
        let profile = CurrentProfileViewModel(client: client, sessionManager: sessionManager, seerr: seerr, devicePreferences: DevicePreferences(defaults: .forTesting()), defaults: .forTesting())
        profile.preferences?.subtitleLanguage = "spa"
        return profile
    }

    /// Finding subtitles for Arrival as `profile` may, asking the server again every few milliseconds
    /// for what it's downloaded, for at most `pollLimit`.
    func search(for profile: CurrentProfileViewModel, of item: MediaItem? = nil, pollLimit: Duration = .seconds(2)) async throws -> SubtitleSearchViewModel {
        let finding = SubtitleFinding(
            client: client, sessionManager: sessionManager, movieRequests: profile.movieRequests, reports: profile.trackReports, preferences: profile.preferences,
            pollInterval: .milliseconds(10), pollLimit: pollLimit
        )
        let search = try #require(finding.makeSearch(for: item ?? arrival))
        await search.prepare()
        return search
    }

    var arrival: MediaItem { MediaItem(id: film.id, name: film.name, kind: .movie, tmdbID: 329_865) }

    /// Arrival as the server with `serverID` lists it.
    func arrival(on serverID: String) -> MediaItem {
        MediaItem(id: film.id, name: film.name, kind: .movie, tmdbID: 329_865, serverID: serverID)
    }

    /// Joins the open profile's account on `mock` to it, giving that server's ID.
    func join(_ mock: MockJellyfinServer) async throws -> String {
        let info = try await client.validateServer(at: mock.url)
        let session = try await client.signIn(to: info, username: "alex", password: "hunter2")
        try sessionManager.add(session, joining: try #require(sessionManager.state.profile?.id))
        return info.id
    }

    var english: Language { Language(code: "eng", name: "English", twoLetterCode: "en") }

    func waitUntil(_ condition: () -> Bool) async {
        for _ in 0..<300 where !condition() {
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    // MARK: Who's offered what

    @Test func offersFindingSubtitlesToSomeoneTheServerLets() async throws {
        let mock = server()
        let search = try await search(for: try await profile(on: mock))

        #expect(search.offer == .find)
        #expect(search.title == "Find Subtitles")
        // Settings' subtitle language first, each language once.
        #expect(search.suggestedLanguages.first?.code == "spa")
        #expect(search.allLanguages.map(\.code) == ["eng", "fre", "spa"])
        #expect(search.otherLanguages.allSatisfy { !search.suggestedLanguages.contains($0) })
    }

    @Test func offersNothingToSomeoneElseWithoutSeerr() async throws {
        let mock = server(managesSubtitles: false)
        let search = try await search(for: try await profile(on: mock))

        #expect(search.offer == nil)
        #expect(search.menu(inPlayer: true) == nil)
        #expect(!mock.requests.contains { $0.url?.path.contains("RemoteSearch") == true })
    }

    @Test func offersSomeoneElseReportingThroughSeerr() async throws {
        let mock = server(managesSubtitles: false)
        let seerrServer = makeSeerr(on: mock)
        let search = try await search(for: try await profile(on: mock, seerr: seerrServer))

        #expect(search.offer == .report)
        #expect(search.title == "Report Subtitles")
    }

    @Test func offersNothingWhereSeerrDoesntLetThemReport() async throws {
        let mock = server(managesSubtitles: false)
        let seerrServer = makeSeerr(on: mock, permissions: MockSeerrServer.requestPermission)
        let search = try await search(for: try await profile(on: mock, seerr: seerrServer))

        #expect(search.offer == nil)
    }

    @Test func offersNothingForWhatTheServerHasNoFileOf() throws {
        let show = MediaItem(id: "show", name: "Severance", kind: .series)
        let beyond = MediaItem(id: "seerr-movie-2", name: "Dune", kind: .movie, tmdbID: 2, isOnServer: false)
        #expect(!SubtitleFinding.isOffered(for: show))
        #expect(!SubtitleFinding.isOffered(for: beyond))
        #expect(SubtitleFinding.isOffered(for: MediaItem(id: "e", name: "Good News About Hell", kind: .episode)))
    }

    @Test func suggestsSettingsLanguageThenTheDevicesThenEnglish() {
        let languages = [
            Language(code: "fre", name: "French", twoLetterCode: "fr"), english, Language(code: "spa", name: "Spanish", twoLetterCode: "es"),
            Language(code: "jpn", name: "Japanese", twoLetterCode: "ja"),
        ]
        let ordered = SubtitleFinding.ordered(languages, preferring: "jpn", device: "fr")
        #expect(ordered.suggested.map(\.code) == ["jpn", "fre", "eng"])
        #expect(ordered.all.map(\.name) == ["English", "French", "Japanese", "Spanish"])
        // Each once.
        #expect(SubtitleFinding.ordered(languages, preferring: "eng", device: "en").suggested.map(\.code) == ["eng"])
    }

    // MARK: Finding and downloading

    @Test func findsSubtitlesInALanguageThoseMatchingTheFileFirst() async throws {
        let mock = server()
        let search = try await search(for: try await profile(on: mock))

        search.open(english)
        #expect(search.searches["eng"] == .searching)
        await waitUntil { search.searches["eng"] != .searching }

        guard case .found(let found) = search.searches["eng"] else {
            Issue.record("Found nothing")
            return
        }
        #expect(found.map(\.id) == ["os-2", "os-1"])
        #expect(search.chosenLanguage == english)
        #expect(search.searchDetail(in: english) == "2 found")
        #expect(SubtitleSearchViewModel.description(of: found[0]).hasPrefix("Matches this file · SRT"))
    }

    @Test func downloadsSubtitlesAndSaysOnceTheServerListsThem() async throws {
        let mock = server()
        // Its refresh takes a moment.
        mock.readsBeforeListingSubtitles = 2
        let search = try await search(for: try await profile(on: mock))
        var added: [SubtitleSearchViewModel.Added] = []
        search.onAdded = { added.append($0) }
        search.open(english)
        await waitUntil { search.searches["eng"] != .searching }
        guard case .found(let found) = search.searches["eng"], let subtitle = found.first(where: { $0.id == "os-1" }) else {
            Issue.record("Found nothing")
            return
        }

        search.download(subtitle)
        #expect(search.downloads["os-1"] == .downloading)
        #expect(search.searchDetail(in: english) == "Downloading…")
        await waitUntil { search.downloads["os-1"] != .downloading }

        #expect(search.downloads["os-1"] == .added)
        #expect(search.searchDetail(in: english) == "Added")
        #expect(mock.downloadedSubtitles.map(\.subtitle) == ["os-1"])
        #expect(added.map(\.stream.index) == [2])
        #expect(added.map(\.stream.language) == ["eng"])
        // Once is enough.
        search.download(subtitle)
        #expect(mock.downloadedSubtitles.count == 1)
    }

    @Test func saysSoWhereTheServerNeverListsThem() async throws {
        let mock = server()
        mock.failsSubtitleDownloads = true
        let search = try await search(for: try await profile(on: mock), pollLimit: .milliseconds(100))
        search.open(english)
        await waitUntil { search.searches["eng"] != .searching }
        guard case .found(let found) = search.searches["eng"], let subtitle = found.first else {
            Issue.record("Found nothing")
            return
        }

        search.download(subtitle)
        await waitUntil { search.downloads[subtitle.id] != .downloading }

        #expect(search.downloads[subtitle.id] == .failed("Living Room couldn't download these subtitles."))
        // Tried again, it asks again.
        mock.failsSubtitleDownloads = false
        search.download(subtitle)
        await waitUntil { search.downloads[subtitle.id] != .downloading }
        #expect(search.downloads[subtitle.id] == .added)
    }

    @Test func thePlayersMenuOpensWhatsFoundAndDownloadsWhatsChosen() async throws {
        let mock = server()
        let search = try await search(for: try await profile(on: mock))

        let menu = try #require(search.menu(inPlayer: true))
        #expect(menu.title == "Find Subtitles")
        let spanish = try #require(menu.sections.first?.items.first)
        #expect(spanish.title == "Spanish")
        // Opening a language searches in it.
        let englishRow = try #require(menu.sections.flatMap(\.items).first { $0.id == "eng" })
        englishRow.action()
        await waitUntil { search.searches["eng"] != .searching }

        let results = try #require(search.menu(inPlayer: true)?.sections.flatMap(\.items).first { $0.id == "eng" }?.submenu)
        #expect(results.sections.flatMap(\.items).map(\.title) == ["Arrival.2016.WEB", "Arrival.2016.1080p.BluRay"])
        let chosen = try #require(results.sections.first?.items.first)
        guard case .choice = chosen.kind else {
            Issue.record("A result in the player is a choice, which closes its menu")
            return
        }
        chosen.action()
        await waitUntil { search.downloads["os-2"] == .added }
        #expect(mock.downloadedSubtitles.map(\.subtitle) == ["os-2"])
    }

    @Test func aPanelOnThePageStaysOpenAsSubtitlesArePicked() async throws {
        let mock = server()
        let search = try await search(for: try await profile(on: mock))
        var closed = false
        search.onClose = { closed = true }

        search.openPanel()
        #expect(search.depth == 1)
        let englishRow = try #require(search.openMenu?.sections.flatMap(\.items).first { $0.id == "eng" })
        search.choose(englishRow)
        #expect(search.depth == 2)
        await waitUntil { search.searches["eng"] != .searching }
        let result = try #require(search.openMenu?.sections.first?.items.first)
        guard case .toggle = result.kind else {
            Issue.record("A result on the page is picked in place")
            return
        }
        search.choose(result)
        #expect(search.depth == 2)
        #expect(search.focusTarget == result.id)

        search.back()
        #expect(search.depth == 1)
        #expect(search.focusTarget == "eng")
        search.back()
        #expect(closed)
    }

    // MARK: Playing what's added

    @Test func thePlayerPlaysSubtitlesAddedFromWherePlaybackIs() async throws {
        let mock = server()
        let profile = try await profile(on: mock)
        let engine = FakePlaybackEngine()
        let player = profile.makePlayer(for: arrival) { engine }
        player.start()
        await waitUntil { engine.loads.count == 1 && player.subtitleSearch?.isOffered == true }
        let search = try #require(player.subtitleSearch)
        let playing = try #require(engine.loads.first?.source)

        // Subtitles › Language offers it.
        let language = try #require(player.menu("subtitles.language"))
        let find = try #require(language.sections.flatMap(\.items).first { $0.id == "find" })
        #expect(find.title == "Find Subtitles…")
        #expect(find.isSearch)

        search.open(english)
        await waitUntil { search.searches["eng"] != .searching }
        guard case .found(let found) = search.searches["eng"], let subtitle = found.first(where: { $0.id == "os-1" }) else {
            Issue.record("Found nothing")
            return
        }
        search.download(subtitle)
        await waitUntil { engine.loads.count == 2 }

        // The same file opened again, with them, on the same audio as it's numbered now.
        let reopened = try #require(engine.loads.last?.source)
        #expect(reopened.subtitleTrack == 2)
        #expect(reopened.subtitleTracks.contains { $0.id == 2 && $0.language == "eng" })
        #expect(playing.audioTrack.map { $0 + 1 } == reopened.audioTrack)
        #expect(player.subtitleTrack == 2)
    }

    // MARK: Reporting through Seerr

    @Test func reportsTheSubtitlesInALanguageToSeerr() async throws {
        let mock = server(managesSubtitles: false)
        let seerrServer = makeSeerr(on: mock)
        let search = try await search(for: try await profile(on: mock, seerr: seerrServer))

        search.report(in: english)
        #expect(search.reportStatus(in: english) == .reporting)
        await waitUntil { search.reportStatus(in: english) != .reporting }

        #expect(search.reportStatus(in: english) == .reported)
        #expect(search.reportDetail(in: english) == "Reported")
        let issue = try #require(seerrServer.issues.first)
        #expect(issue.issueType == 3)
        #expect(issue.mediaID == MockSeerrServer.recordID(ofMovie: 329_865))
        #expect(issue.message == "The English subtitles are missing or wrong. Reported from Portfolio.")
        // Once is enough.
        search.report(in: english)
        #expect(seerrServer.issues.count == 1)
        // The menu shows it reported, in place.
        let row = try #require(search.menu(inPlayer: true)?.sections.flatMap(\.items).first { $0.id == "eng" })
        #expect(row.isChecked)
    }

    @Test func saysItsReportedUntilItsMarkedFixedThenReportsAgain() async throws {
        let mock = server(managesSubtitles: false)
        let seerrServer = makeSeerr(on: mock)
        let profile = try await profile(on: mock, seerr: seerrServer)
        let search = try await search(for: profile)
        search.report(in: english)
        await waitUntil { search.reportStatus(in: english) != .reporting }

        // Kept on this device: another search for it, as the player next opens, says so too.
        let again = try await self.search(for: profile)
        #expect(again.reportStatus(in: english) == .reported)
        #expect(again.reportDetail(in: english) == "Reported")

        seerrServer.resolveIssue(1, reply: "Replaced them.", by: "Admin")
        await profile.trackReports.check()

        #expect(search.reportStatus(in: english) == .fixed)
        #expect(search.reportDetail(in: english) == "Marked fixed")
        let row = try #require(search.menu(inPlayer: true)?.sections.flatMap(\.items).first { $0.id == "eng" })
        #expect(!row.isChecked)
        // Fixed, it can be reported again.
        search.report(in: english)
        await waitUntil { search.reportStatus(in: english) != .reporting }
        #expect(search.reportStatus(in: english) == .reported)
        #expect(seerrServer.issues.count == 2)
    }

    @Test func reportsAnEpisodeBySeasonAndNumberInItsShow() async throws {
        var show = MockJellyfinServer.Item(name: "Severance", type: "Series")
        show.tmdbID = 95_396
        var alex = MockJellyfinServer.Account(name: "alex", password: "hunter2")
        alex.managesSubtitles = false
        let mock = MockJellyfinServer(accounts: [alex], items: [show])
        let seerrServer = MockSeerrServer(jellyfin: mock)
        var severance = MockSeerrServer.Show(id: 95_396, name: "Severance", firstAirDate: "2022-02-17")
        severance.mediaStatus = 5
        seerrServer.shows = [severance]
        seerrServer.permissions = ["alex": MockSeerrServer.createIssuesPermission]
        let profile = try await profile(on: mock, seerr: seerrServer)
        let episode = MediaItem(
            id: "episode", name: "Half Loop", kind: .episode,
            episode: EpisodeInfo(seriesName: "Severance", seriesID: show.id, seasonNumber: 1, episodeNumber: 3)
        )
        let search = try #require(profile.subtitles.makeSearch(for: episode))
        await search.prepare()

        search.report(in: english)
        await waitUntil { search.reportStatus(in: english) != .reporting }

        #expect(search.reportStatus(in: english) == .reported)
        #expect(seerrServer.issues.map(\.mediaID) == [MockSeerrServer.recordID(ofShow: 95_396)])
        #expect(seerrServer.issues.map(\.season) == [1])
        #expect(seerrServer.issues.map(\.episode) == [3])
    }

    @Test func saysSoWhereSeerrDoesntKnowTheTitle() async throws {
        let mock = server(managesSubtitles: false)
        let seerrServer = makeSeerr(on: mock)
        seerrServer.movies[0].mediaStatus = nil
        let search = try await search(for: try await profile(on: mock, seerr: seerrServer))

        search.report(in: english)
        await waitUntil { search.reportStatus(in: english) != .reporting }

        #expect(search.reportStatus(in: english) == .failed("Seerr doesn't know Arrival yet, so it can't be reported there."))
        #expect(seerrServer.issues.isEmpty)
    }

    // MARK: Another of the profile's servers

    @Test func findsAndDownloadsSubtitlesOnTheServerATitleIsOn() async throws {
        // The profile's first server doesn't let them; the one Arrival is on does.
        let home = server(managesSubtitles: false)
        let office = server()
        let profile = try await profile(on: home)
        let officeID = try await join(office)
        let search = try await search(for: profile, of: arrival(on: officeID))
        #expect(search.offer == .find)

        search.open(english)
        await waitUntil { search.searches["eng"] != .searching }
        guard case .found(let found) = search.searches["eng"], let subtitle = found.first(where: { $0.id == "os-1" }) else {
            Issue.record("Found nothing")
            return
        }
        search.download(subtitle)
        await waitUntil { search.downloads["os-1"] != .downloading }

        #expect(search.downloads["os-1"] == .added)
        #expect(office.downloadedSubtitles.map(\.subtitle) == ["os-1"])
        #expect(home.downloadedSubtitles.isEmpty)
        #expect(!home.requests.contains { $0.url?.path.contains("RemoteSearch") == true })
    }

    @Test func reportsThroughSeerrOnlyWhatsOnTheServerItGoesWith() async throws {
        // Seerr goes with the profile's first server, and holds issues only for what's on it.
        let home = server(managesSubtitles: false)
        let office = server(managesSubtitles: false)
        let seerrServer = makeSeerr(on: home)
        let profile = try await profile(on: home, seerr: seerrServer)
        let officeID = try await join(office)

        let onHome = try await search(for: profile)
        let onOffice = try await search(for: profile, of: arrival(on: officeID))

        #expect(onHome.offer == .report)
        #expect(onOffice.offer == nil)
    }
}
