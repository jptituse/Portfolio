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

    /// Reports a problem with the subtitles of Seerr's record `mediaID` (`POST /issue`, type 3, Subtitle),
    /// as whoever's signed in, with `message`, which Seerr keeps as the issue's first comment, and for a
    /// show, the season and episode it's in (0 for none, as Seerr keeps them). Seerr notifies whoever runs
    /// it, as its own Report an Issue does.
    ///
    /// Checked against `server/routes/issue.ts`, `server/constants/issue.ts` and `server/entity/Issue.ts`
    /// at v3.5.2: it needs Create Issues or Manage Issues, answers 404 for a record it doesn't have, and
    /// 201 with the issue.
    ///
    /// - Throws: `SeerrError.notAllowed` for someone without the permission; `.signedOut`, `.unreachable`
    ///   or `.serverError`, which is 404 for a record Seerr doesn't have; `CancellationError` if the task
    ///   is cancelled.
    public func reportSubtitles(of mediaID: Int, season: Int? = nil, episode: Int? = nil, message: String, session: SeerrSession) async throws {
        let body = try JSONSerialization.data(withJSONObject: Self.subtitleIssueBody(of: mediaID, season: season, episode: episode, message: message))
        _ = try await answer(to: post("issue", on: session.server.url, body: body), session: session)
    }

    /// What `POST /issue` is sent for subtitles.
    static func subtitleIssueBody(of mediaID: Int, season: Int?, episode: Int?, message: String) -> [String: Any] {
        [
            "issueType": Self.subtitleIssueType,
            "message": message,
            "mediaId": mediaID,
            "problemSeason": season ?? 0,
            "problemEpisode": episode ?? 0,
        ]
    }

    /// Seerr's `IssueType.SUBTITLES`.
    static let subtitleIssueType = 3
}
