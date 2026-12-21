import Foundation
import PortfolioShared
import PortfolioSharedJellyfinClient
import PortfolioSharedSeerrClient
import PortfolioSharedTestSupport
import Testing

@testable import PortfolioSharedUI

/// Reporting a title's audio missing or wrong through Seerr, and following the profile's reports of audio
/// and subtitles until they're marked fixed, when a notice says so.
@MainActor
struct TrackReportsTests {
    /// The notices shown, each its header and text.
    @MainActor final class Notices {
        var shown: [String] = []
    }

    /// Today, as a test moves it on.
    @MainActor final class Clock {
        var now = Date(timeIntervalSince1970: 1_800_000_000)
    }

    let client = JellyfinServerClient.mocked
    let sessionManager = SessionManager(store: MediaServerStore(storage: InMemorySecureStorage()), authority: JellyfinServerClient.mocked)
    let seerr = SeerrAccounts.mocked()
    let film: MockJellyfinServer.Item
    let other: MockJellyfinServer.Item

    init() {
        var film = MockJellyfinServer.Item(name: "Arrival")
        film.tmdbID = 329_865
        self.film = film
        var other = MockJellyfinServer.Item(name: "Contact")
        other.tmdbID = 686
        self.other = other
    }

    /// A server with Arrival and Contact, where alex may find subtitles, or not.
    func server(managesSubtitles: Bool = false) -> MockJellyfinServer {
        var alex = MockJellyfinServer.Account(name: "alex", password: "hunter2")
        alex.managesSubtitles = managesSubtitles
        let mock = MockJellyfinServer(accounts: [alex], items: [film, other])
        mock.subtitleProviders = ["Open Subtitles"]
        return mock
    }

    /// Seerr with Arrival and Contact on its media server, where alex may report issues, or not.
    func makeSeerr(on jellyfin: MockJellyfinServer, permissions: Int = MockSeerrServer.createIssuesPermission) -> MockSeerrServer {
        var arrival = MockSeerrServer.Movie(id: 329_865, title: "Arrival")
        arrival.mediaStatus = 5
        var contact = MockSeerrServer.Movie(id: 686, title: "Contact")
        contact.mediaStatus = 5
        let seerr = MockSeerrServer(jellyfin: jellyfin, movies: [arrival, contact])
        seerr.permissions = ["alex": permissions]
        return seerr
    }

    /// The open profile, signed in to `jellyfin` and `seerrServer`, its Settings' audio language French.
    func profile(on jellyfin: MockJellyfinServer, seerr seerrServer: MockSeerrServer) async throws -> CurrentProfileViewModel {
        let info = try await client.validateServer(at: jellyfin.url)
        let session = try await client.signIn(to: info, username: "alex", password: "hunter2")
        try sessionManager.signIn(session)
        try seerr.connect(try await seerr.client.validateServer(at: seerrServer.url), to: info.id)
        try await seerr.signIn(as: session, jellyfin: client)
        let profile = CurrentProfileViewModel(client: client, sessionManager: sessionManager, seerr: seerr, devicePreferences: DevicePreferences(defaults: .forTesting()), defaults: .forTesting())
        profile.preferences?.audioLanguage = .language("fre")
        return profile
    }

    var arrival: MediaItem { MediaItem(id: film.id, name: film.name, kind: .movie, tmdbID: 329_865) }
    var contact: MediaItem { MediaItem(id: other.id, name: other.name, kind: .movie, tmdbID: 686) }
    var french: Language { Language(code: "fre", name: "French", twoLetterCode: "fr") }
    var english: Language { Language(code: "eng", name: "English", twoLetterCode: "en") }

    func report(of item: MediaItem, for profile: CurrentProfileViewModel) async throws -> AudioReportViewModel {
        let report = try #require(profile.subtitles.makeAudioReport(for: item))
        await report.prepare()
        return report
    }

    func waitUntil(_ condition: () -> Bool) async {
        for _ in 0..<300 where !condition() {
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    // MARK: Reporting audio

    @Test func offersReportingAudioToAnyoneSeerrLetsThemSettingsLanguageFirst() async throws {
        // Even someone the server lets find subtitles: it can't find audio.
        let mock = server(managesSubtitles: true)
        let seerrServer = makeSeerr(on: mock)
        let report = try await report(of: arrival, for: try await profile(on: mock, seerr: seerrServer))

        #expect(report.isOffered)
        #expect(report.suggestedLanguages.map(\.code) == ["fre", "eng"])
        #expect(report.menu()?.title == "Report Audio")
        #expect(report.menu()?.sections.map(\.header) == ["Report", "All Languages"])
    }

    @Test func offersNoAudioReportWhereSeerrDoesntLetThem() async throws {
        let mock = server()
        let seerrServer = makeSeerr(on: mock, permissions: MockSeerrServer.requestPermission)
        let report = try await report(of: arrival, for: try await profile(on: mock, seerr: seerrServer))

        #expect(!report.isOffered)
        #expect(report.menu() == nil)
    }

    @Test func reportsTheAudioInALanguageAndKeepsTheReport() async throws {
        let mock = server()
        let seerrServer = makeSeerr(on: mock)
        let profile = try await profile(on: mock, seerr: seerrServer)
        let report = try await report(of: arrival, for: profile)

        report.report(in: french)
        #expect(report.status(in: french) == .reporting)
        await waitUntil { report.status(in: french) != .reporting }

        #expect(report.status(in: french) == .reported)
        #expect(report.detail(in: french) == "Reported")
        let issue = try #require(seerrServer.issues.first)
        #expect(issue.issueType == 2)
        #expect(issue.mediaID == MockSeerrServer.recordID(ofMovie: 329_865))
        #expect(issue.message == "The French audio is missing or wrong. Reported from Portfolio.")
        let kept = try #require(profile.trackReports.reports.first)
        #expect(kept.issueID == 1)
        #expect(kept.kind == .audio)
        #expect(kept.language == "fre")
        #expect(kept.title == "Arrival")
        // Its subtitles in French are another report.
        #expect(profile.trackReports.report(of: arrival, .subtitles, in: "fre") == nil)
        // Once is enough while it's open.
        report.report(in: french)
        #expect(seerrServer.issues.count == 1)
    }

    @Test func thePlayersAudioMenuOffersReportAudio() async throws {
        let mock = server()
        let seerrServer = makeSeerr(on: mock)
        let profile = try await profile(on: mock, seerr: seerrServer)
        let engine = FakePlaybackEngine()
        let player = profile.makePlayer(for: arrival) { engine }
        player.start()
        await waitUntil { engine.loads.count == 1 && player.audioReport?.isOffered == true }

        let audio = try #require(player.menu("audio"))
        let item = try #require(audio.sections.flatMap(\.items).first { $0.id == "report" })
        #expect(item.title == "Report Audio…")
        player.choose(item)
        let french = try #require(player.menu(AudioReportViewModel.menuID)?.sections.flatMap(\.items).first { $0.id == "fre" })
        player.choose(french)
        await waitUntil { seerrServer.issues.count == 1 }

        #expect(seerrServer.issues.map(\.issueType) == [2])
        #expect(player.menu(AudioReportViewModel.menuID)?.sections.flatMap(\.items).first { $0.id == "fre" }?.isChecked == true)
    }

    // MARK: Following

    @Test func saysSoOnceSeerrMarksOneFixedWithWhatWasSaid() async throws {
        let mock = server()
        let seerrServer = makeSeerr(on: mock)
        let profile = try await profile(on: mock, seerr: seerrServer)
        let notices = Notices()
        profile.trackReports.onNotice = { notices.shown.append("\($0): \($1)") }
        let report = try await report(of: arrival, for: profile)
        report.report(in: french)
        await waitUntil { report.status(in: french) == .reported }

        // Still open: nothing to say.
        await profile.trackReports.check()
        #expect(notices.shown.isEmpty)

        seerrServer.resolveIssue(1, reply: "Added the French track.", by: "Admin")
        await profile.trackReports.check()

        #expect(notices.shown == ["Audio Fixed: The French audio of Arrival was marked fixed.\nAdmin: “Added the French track.”"])
        #expect(report.status(in: french) == .fixed)
        #expect(report.detail(in: french) == "Marked fixed")
        // Told once.
        await profile.trackReports.check()
        #expect(notices.shown.count == 1)
        #expect(seerrServer.requests.filter { $0.url?.path == "/api/v1/issue/1" }.count == 2)
    }

    @Test func tellsOfSeveralFixedAtOnceTogether() async throws {
        let mock = server()
        let seerrServer = makeSeerr(on: mock)
        let profile = try await profile(on: mock, seerr: seerrServer)
        let notices = Notices()
        profile.trackReports.onNotice = { notices.shown.append("\($0): \($1)") }
        let audio = try await report(of: arrival, for: profile)
        audio.report(in: french)
        let subtitles = try #require(profile.subtitles.makeSearch(for: contact))
        await subtitles.prepare()
        subtitles.report(in: english)
        await waitUntil { profile.trackReports.reports.count == 2 }

        seerrServer.resolveIssue(1)
        seerrServer.resolveIssue(2)
        await profile.trackReports.check()

        #expect(notices.shown == ["Reports Fixed: Marked fixed: the French audio of Arrival and the English subtitles of Contact."])
    }

    @Test func forgetsOneSeerrNoLongerHas() async throws {
        let mock = server()
        let seerrServer = makeSeerr(on: mock)
        let profile = try await profile(on: mock, seerr: seerrServer)
        let report = try await report(of: arrival, for: profile)
        report.report(in: french)
        await waitUntil { report.status(in: french) == .reported }

        seerrServer.deleteIssue(1)
        await profile.trackReports.check()

        #expect(profile.trackReports.reports.isEmpty)
        #expect(report.status(in: french) == nil)
    }

    @Test func keepsOneOpenWhileSeerrCantSay() async throws {
        let mock = server()
        let seerrServer = makeSeerr(on: mock)
        let profile = try await profile(on: mock, seerr: seerrServer)
        let report = try await report(of: arrival, for: profile)
        report.report(in: french)
        await waitUntil { report.status(in: french) == .reported }

        // No longer allowed to see issues, Seerr turns the ask away.
        seerrServer.permissions = ["alex": MockSeerrServer.requestPermission]
        seerrServer.resolveIssue(1)
        await profile.trackReports.check()

        #expect(profile.trackReports.reports.map(\.status) == [.open])
    }

    @Test func asksNothingWhileNoneIsOpen() async throws {
        let mock = server()
        let seerrServer = makeSeerr(on: mock)
        let profile = try await profile(on: mock, seerr: seerrServer)

        await profile.trackReports.check()

        #expect(!seerrServer.requests.contains { $0.url?.path.hasPrefix("/api/v1/issue") == true })
    }

    @Test func keepsReportsForTheProfileAcrossLaunches() async throws {
        let mock = server()
        let seerrServer = makeSeerr(on: mock)
        let profile = try await profile(on: mock, seerr: seerrServer)
        let report = try await report(of: arrival, for: profile)
        report.report(in: french)
        await waitUntil { report.status(in: french) == .reported }

        // As the profile next opens, its reports are read back from its preferences.
        let again = TrackReports(preferences: profile.preferences, movieRequests: profile.movieRequests)
        #expect(again.reports == profile.trackReports.reports)
        #expect(again.isOpen(arrival, .audio, in: "FRE"))
    }

    @Test func forgetsOnesMarkedFixedAMonthAgo() async throws {
        let mock = server()
        let seerrServer = makeSeerr(on: mock)
        let profile = try await profile(on: mock, seerr: seerrServer)
        let clock = Clock()
        let reports = TrackReports(preferences: profile.preferences, movieRequests: profile.movieRequests, now: { clock.now })
        try await reports.report(.audio, of: arrival, in: french)
        seerrServer.resolveIssue(1)
        await reports.check()
        #expect(reports.reports.map(\.status) == [.resolved])

        clock.now += TrackReports.keptAfterResolving - 60
        await reports.check()
        #expect(reports.reports.count == 1)

        clock.now += 120
        await reports.check()
        #expect(reports.reports.isEmpty)
    }

    @Test func namesAnEpisodeByItsShowAndNumber() {
        let episode = MediaItem(
            id: "episode", name: "Half Loop", kind: .episode,
            episode: EpisodeInfo(seriesName: "Severance", seriesID: "show", seasonNumber: 1, episodeNumber: 3)
        )
        #expect(TrackReports.title(of: episode) == "Severance S1E3")
        #expect(TrackReports.title(of: arrival) == "Arrival")
    }

    @Test func noticeSaysWhoRepliedOnlyWhenSeerrNamesThem() throws {
        let report = TrackReport(
            issueID: 1, item: arrival.key, title: "Arrival", kind: .subtitles, language: "eng", languageName: "English", reportedAt: Date()
        )
        let named = try #require(TrackReports.notice(for: [(report, ReportedIssue(isResolved: true, reply: .init(author: "Kim", message: "Synced.")))]))
        #expect(named.header == "Subtitles Fixed")
        #expect(named.text == "The English subtitles of Arrival were marked fixed.\nKim: “Synced.”")
        let unnamed = try #require(TrackReports.notice(for: [(report, ReportedIssue(isResolved: true, reply: .init(author: nil, message: "Synced.")))]))
        #expect(unnamed.text == "The English subtitles of Arrival were marked fixed.\n“Synced.”")
        #expect(TrackReports.notice(for: []) == nil)
    }
}
