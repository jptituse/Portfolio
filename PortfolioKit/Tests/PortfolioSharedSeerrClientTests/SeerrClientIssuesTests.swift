import Foundation
import PortfolioShared
import PortfolioSharedTestSupport
import Testing

@testable import PortfolioSharedSeerrClient

/// Reporting a title's audio or subtitles missing or wrong, as an issue in Seerr (#75), and following it
/// until it's marked fixed.
struct SeerrClientIssuesTests {
    let client = SeerrClient.mocked

    func signIn(to seerr: MockSeerrServer, as name: String = "alex") async throws -> SeerrSession {
        let server = try await client.validateServer(at: seerr.url)
        return try await client.signIn(to: server, username: name, password: "hunter2")
    }

    /// A Seerr with Arrival on its media server, Dune not, and Severance, where alex and sam may report
    /// issues.
    func makeSeerr(permissions: Int = MockSeerrServer.createIssuesPermission | MockSeerrServer.requestPermission) -> MockSeerrServer {
        let jellyfin = MockJellyfinServer(accounts: [.init(name: "alex", password: "hunter2"), .init(name: "sam", password: "hunter2")])
        var arrival = MockSeerrServer.Movie(id: 329_865, title: "Arrival", releaseDate: "2016-11-10")
        arrival.mediaStatus = 5
        let dune = MockSeerrServer.Movie(id: 438_631, title: "Dune", releaseDate: "2021-09-15")
        let seerr = MockSeerrServer(jellyfin: jellyfin, movies: [arrival, dune])
        var severance = MockSeerrServer.Show(id: 95_396, name: "Severance", firstAirDate: "2022-02-17")
        severance.mediaStatus = 5
        seerr.shows = [severance]
        seerr.permissions = ["alex": permissions, "sam": MockSeerrServer.createIssuesPermission]
        return seerr
    }

    @Test func findsSeerrsOwnRecordOfATitle() async throws {
        let seerr = makeSeerr()
        let session = try await signIn(to: seerr)

        #expect(try await client.mediaID(ofMovie: 329_865, session: session) == MockSeerrServer.recordID(ofMovie: 329_865))
        #expect(try await client.mediaID(ofShow: 95_396, session: session) == MockSeerrServer.recordID(ofShow: 95_396))
        // Never asked for, nor on its media server.
        #expect(try await client.mediaID(ofMovie: 438_631, session: session) == nil)
    }

    @Test func reportsAMoviesSubtitles() async throws {
        let seerr = makeSeerr()
        let session = try await signIn(to: seerr)

        let id = try await client.reportIssue(.subtitles, of: MockSeerrServer.recordID(ofMovie: 329_865), message: "No English subtitles.", session: session)

        #expect(id == 1)
        #expect(seerr.issues == [MockSeerrServer.Issue(
            issueType: 3, message: "No English subtitles.", mediaID: MockSeerrServer.recordID(ofMovie: 329_865), season: 0, episode: 0, reportedBy: "alex"
        )])
    }

    @Test func reportsAMoviesAudioAsAnAudioIssue() async throws {
        let seerr = makeSeerr()
        let session = try await signIn(to: seerr)

        _ = try await client.reportIssue(.subtitles, of: MockSeerrServer.recordID(ofMovie: 329_865), message: "No subtitles.", session: session)
        let id = try await client.reportIssue(.audio, of: MockSeerrServer.recordID(ofMovie: 329_865), message: "No French audio.", session: session)

        // Seerr's own number for it, to follow it by.
        #expect(id == 2)
        #expect(seerr.issues.map(\.issueType) == [3, 2])
        #expect(seerr.issues.last?.message == "No French audio.")
    }

    @Test func reportsAnEpisodesSubtitlesByItsSeasonAndNumber() async throws {
        let seerr = makeSeerr()
        let session = try await signIn(to: seerr)

        _ = try await client.reportIssue(.subtitles, of: MockSeerrServer.recordID(ofShow: 95_396), season: 1, episode: 4, message: "Out of sync.", session: session)

        #expect(seerr.issues.map(\.season) == [1])
        #expect(seerr.issues.map(\.episode) == [4])
    }

    @Test(arguments: [MockSeerrServer.createIssuesPermission, MockSeerrServer.manageIssuesPermission, MockSeerrServer.adminPermission])
    func reportsWithEitherPermissionOrAsAnAdmin(_ permission: Int) async throws {
        let seerr = makeSeerr(permissions: permission)
        let session = try await signIn(to: seerr)

        #expect(try await client.permissions(of: session).canReportIssues)
        _ = try await client.reportIssue(.subtitles, of: MockSeerrServer.recordID(ofMovie: 329_865), message: "Wrong.", session: session)
        #expect(seerr.issues.count == 1)
    }

    @Test func isTurnedAwayWithoutThePermission() async throws {
        let seerr = makeSeerr(permissions: MockSeerrServer.requestPermission)
        let session = try await signIn(to: seerr)

        #expect(try await !client.permissions(of: session).canReportIssues)
        let error = await #expect(throws: SeerrError.self) {
            try await client.reportIssue(.subtitles, of: MockSeerrServer.recordID(ofMovie: 329_865), message: "Wrong.", session: session)
        }
        guard case .notAllowed? = error else {
            Issue.record("Expected notAllowed, got \(String(describing: error))")
            return
        }
        #expect(seerr.issues.isEmpty)
    }

    @Test func readsAnIssueOpenThenMarkedFixedWithWhatWasSaid() async throws {
        let seerr = makeSeerr()
        let session = try await signIn(to: seerr)
        let id = try await client.reportIssue(.audio, of: MockSeerrServer.recordID(ofMovie: 329_865), message: "No French audio.", session: session)

        #expect(try await client.issue(id, session: session) == ReportedIssue(isResolved: false))

        seerr.reply(toIssue: id, "Looking into it.", by: "Admin")
        #expect(try await client.issue(id, session: session) == ReportedIssue(isResolved: false, reply: .init(author: "Admin", message: "Looking into it.")))

        seerr.resolveIssue(id, reply: "  Added the French track.  ", by: "Admin")
        // The last reply, whatever order Seerr lists its comments in, trimmed.
        #expect(try await client.issue(id, session: session) == ReportedIssue(isResolved: true, reply: .init(author: "Admin", message: "Added the French track.")))
    }

    @Test func leavesOutWhatTheReporterSaidThemself() async throws {
        let seerr = makeSeerr()
        let session = try await signIn(to: seerr)
        let id = try await client.reportIssue(.subtitles, of: MockSeerrServer.recordID(ofMovie: 329_865), message: "Wrong.", session: session)

        seerr.reply(toIssue: id, "Still wrong.", by: "alex")
        seerr.resolveIssue(id)

        #expect(try await client.issue(id, session: session) == ReportedIssue(isResolved: true))
    }

    @Test func isNilForAnIssueSeerrNoLongerHas() async throws {
        let seerr = makeSeerr()
        let session = try await signIn(to: seerr)
        let id = try await client.reportIssue(.subtitles, of: MockSeerrServer.recordID(ofMovie: 329_865), message: "Wrong.", session: session)

        seerr.deleteIssue(id)

        #expect(try await client.issue(id, session: session) == nil)
        #expect(try await client.issue(42, session: session) == nil)
    }

    @Test func isTurnedAwayFromSomeoneElsesIssue() async throws {
        let seerr = makeSeerr()
        let id = try await client.reportIssue(.subtitles, of: MockSeerrServer.recordID(ofMovie: 329_865), message: "Wrong.", session: try await signIn(to: seerr))
        let sam = try await signIn(to: seerr, as: "sam")

        let error = await #expect(throws: SeerrError.self) {
            try await client.issue(id, session: sam)
        }
        guard case .notAllowed? = error else {
            Issue.record("Expected notAllowed, got \(String(describing: error))")
            return
        }
    }

    @Test func sendsWhatSeerrsRouteReads() throws {
        #expect(SeerrClient.issueBody(.audio, of: 12, season: 1, episode: 4, message: "Missing.")["issueType"] as? Int == 2)
        let body = SeerrClient.issueBody(.subtitles, of: 12, season: nil, episode: nil, message: "Missing.")
        #expect(body["issueType"] as? Int == 3)
        #expect(body["mediaId"] as? Int == 12)
        #expect(body["message"] as? String == "Missing.")
        #expect(body["problemSeason"] as? Int == 0)
        #expect(body["problemEpisode"] as? Int == 0)
    }
}
