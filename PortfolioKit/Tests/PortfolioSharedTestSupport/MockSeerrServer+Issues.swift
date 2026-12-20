import Foundation
import Synchronization

/// Reporting an issue, as Seerr's server takes one (`server/routes/issue.ts`, at v3.5.2): from someone with
/// Create Issues or Manage Issues, or an admin, else 403 with `isAuthenticated`'s message; for one of its
/// media records by its own number (`mediaId`), not the TMDb ID, else 404; answered with 201.
extension MockSeerrServer {
    /// An issue someone reported.
    public struct Issue: Sendable, Equatable {
        /// Seerr's `IssueType`: 3 is Subtitle.
        public var issueType: Int
        public var message: String
        /// Seerr's own number for the media record.
        public var mediaID: Int
        public var season: Int
        public var episode: Int
        /// Who reported it, by their name here.
        public var reportedBy: String

        public init(issueType: Int, message: String, mediaID: Int, season: Int, episode: Int, reportedBy: String) {
            self.issueType = issueType
            self.message = message
            self.mediaID = mediaID
            self.season = season
            self.episode = episode
            self.reportedBy = reportedBy
        }
    }

    public static let manageIssuesPermission = 1_048_576
    public static let createIssuesPermission = 4_194_304

    /// The issues reported, in order.
    public var issues: [Issue] { issueStore.withLock { $0 } }

    /// Seerr's own number for its record of the movie `tmdbID`, which isn't the TMDb ID: Seerr numbers its
    /// records itself, movies and shows together.
    public static func recordID(ofMovie tmdbID: Int) -> Int { 1_000_000 + tmdbID }

    /// The same for the show `tmdbID`.
    public static func recordID(ofShow tmdbID: Int) -> Int { 2_000_000 + tmdbID }

    func reportIssue(_ request: URLRequest, by user: String) -> Response {
        let permissions = permissionStore.withLock { $0[user] } ?? Self.requestPermission
        guard permissions & (Self.adminPermission | Self.manageIssuesPermission | Self.createIssuesPermission) != 0 else {
            return Response(status: 403, json: ["message": "You do not have permission to access this endpoint"])
        }
        let body = body(of: request) ?? [:]
        guard let mediaID = body["mediaId"] as? Int, let type = body["issueType"] as? Int, hasRecord(mediaID) else {
            return Response(status: 404, json: ["message": "Media does not exist."])
        }
        let issue = Issue(
            issueType: type,
            message: body["message"] as? String ?? "",
            mediaID: mediaID,
            season: body["problemSeason"] as? Int ?? 0,
            episode: body["problemEpisode"] as? Int ?? 0,
            reportedBy: user
        )
        let id = issueStore.withLock { issues in
            issues.append(issue)
            return issues.count
        }
        return Response(status: 201, json: ["id": id, "issueType": type, "status": 1, "problemSeason": issue.season, "problemEpisode": issue.episode] as [String: Any])
    }

    /// Whether Seerr has a record `mediaID`: a movie or show it has a status for, or one asked for.
    private func hasRecord(_ mediaID: Int) -> Bool {
        movies.contains { Self.recordID(ofMovie: $0.id) == mediaID && ($0.mediaStatus != nil || $0.mediaStatus4k != nil) }
            || shows.contains { Self.recordID(ofShow: $0.id) == mediaID && ($0.mediaStatus != nil || $0.mediaStatus4k != nil) }
            || requestStore.withLock { $0 }.contains { Self.recordID(ofMovie: $0.tmdbID) == mediaID || Self.recordID(ofShow: $0.tmdbID) == mediaID }
    }
}
