import Foundation
import PortfolioShared

extension SeerrClient {
    /// Seerr's own number for its record of the movie `tmdbID` (`GET /movie/{id}`'s `mediaInfo.id`), which
    /// an issue names, or nil where it has none: it keeps one for what's been asked for, and for what its
    /// scan of its media server has found there.
    ///
    /// - Throws: `SeerrError.signedOut`, `.unreachable` or `.serverError`; `CancellationError` if the task
    ///   is cancelled.
    public func mediaID(ofMovie tmdbID: Int, session: SeerrSession) async throws -> Int? {
        try await value(SeerrAPI.MovieRecord.self, of: request("movie/\(tmdbID)", on: session.server.url), session: session).mediaInfo?.id
    }

    /// The same for the show `tmdbID` (`GET /tv/{id}`), whose episodes an issue names by number.
    ///
    /// - Throws: as `mediaID(ofMovie:session:)`.
    public func mediaID(ofShow tmdbID: Int, session: SeerrSession) async throws -> Int? {
        try await value(SeerrAPI.MovieRecord.self, of: request("tv/\(tmdbID)", on: session.server.url), session: session).mediaInfo?.id
    }

    /// Reports a problem with the audio or subtitles of Seerr's record `mediaID` (`POST /issue`, type 2,
    /// Audio, or 3, Subtitle), as whoever's signed in, with `message`, which Seerr keeps as the issue's first
    /// comment, and for a show, the season and episode it's in (0 for none, as Seerr keeps them). Seerr
    /// notifies whoever runs it, as its own Report an Issue does.
    ///
    /// Checked against `server/routes/issue.ts`, `server/constants/issue.ts` and `server/entity/Issue.ts`
    /// at v3.5.2: it needs Create Issues or Manage Issues, answers 404 for a record it doesn't have, and
    /// 201 with the issue.
    ///
    /// - Returns: Seerr's number for the issue, to follow it by (`issue(_:session:)`).
    /// - Throws: `SeerrError.notAllowed` for someone without the permission; `.signedOut`, `.unreachable`
    ///   or `.serverError`, which is 404 for a record Seerr doesn't have, and for an answer without the
    ///   issue; `CancellationError` if the task is cancelled.
    public func reportIssue(
        _ kind: TrackReport.Kind,
        of mediaID: Int,
        season: Int? = nil,
        episode: Int? = nil,
        message: String,
        session: SeerrSession
    ) async throws -> Int {
        let body = try JSONSerialization.data(withJSONObject: Self.issueBody(kind, of: mediaID, season: season, episode: episode, message: message))
        return try await value(SeerrAPI.Issue.self, of: post("issue", on: session.server.url, body: body), session: session).id
    }

    /// What `POST /issue` is sent.
    static func issueBody(_ kind: TrackReport.Kind, of mediaID: Int, season: Int?, episode: Int?, message: String) -> [String: Any] {
        [
            "issueType": issueType(of: kind),
            "message": message,
            "mediaId": mediaID,
            "problemSeason": season ?? 0,
            "problemEpisode": episode ?? 0,
        ]
    }

    /// Seerr's `IssueType` for `kind`: `AUDIO` or `SUBTITLES`.
    static func issueType(of kind: TrackReport.Kind) -> Int {
        switch kind {
        case .audio: 2
        case .subtitles: 3
        }
    }

    /// Where the issue `id` has got to: open or resolved, with the last reply from someone other than
    /// whoever reported it. Nil once Seerr no longer has it, as when someone deleted it.
    ///
    /// Checked against `server/routes/issue.ts` at v3.5.2: `GET /issue/{id}` answers whoever reported it,
    /// and anyone with Manage Issues or View Issues, with its status (`IssueStatus`: 1 open, 2 resolved)
    /// and its comments, each with who wrote it, in no order its query sets, so they're put in the order
    /// Seerr numbered them; it says "Issue not found." with 500 for one it doesn't have, which it also says
    /// for a failure of its own, and 403 to anyone else.
    ///
    /// - Throws: `SeerrError.notAllowed` for someone who may not see it; `.signedOut`, `.unreachable` or
    ///   `.serverError`; `CancellationError` if the task is cancelled.
    public func issue(_ id: Int, session: SeerrSession) async throws -> ReportedIssue? {
        let (data, response) = try await send(request("issue/\(id)", on: session.server.url), on: session.server.url, session: session)
        if response.statusCode == 500, Self.failure(in: data)?.message == SeerrAPI.issueNotFound { return nil }
        guard (200..<300).contains(response.statusCode) else { throw Self.failure(status: response.statusCode, data: data) }
        return Self.reportedIssue(try Self.decoded(SeerrAPI.Issue.self, from: (data, response.statusCode)))
    }

    /// `issue` as it's followed: resolved or not, with the last comment by someone other than whoever
    /// reported it, as what they said of it.
    static func reportedIssue(_ issue: SeerrAPI.Issue) -> ReportedIssue {
        let reporter = issue.createdBy?.id
        let reply = issue.comments?.sorted { $0.id < $1.id }.last { comment in
            comment.user?.id != reporter && !(comment.message ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        return ReportedIssue(
            isResolved: issue.status == SeerrAPI.Issue.resolved,
            reply: reply.flatMap { comment in
                comment.message.map { ReportedIssue.Reply(author: comment.user?.name, message: $0.trimmingCharacters(in: .whitespacesAndNewlines)) }
            }
        )
    }
}
