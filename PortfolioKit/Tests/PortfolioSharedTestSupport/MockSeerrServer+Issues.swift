import Foundation
import Synchronization

/// Reporting an issue, as Seerr's server takes one (`server/routes/issue.ts`, at v3.5.2): from someone with
/// Create Issues or Manage Issues, or an admin, else 403 with `isAuthenticated`'s message; for one of its
/// media records by its own number (`mediaId`), not the TMDb ID, else 404; answered with 201. And reading
/// one back (`GET /issue/{id}`): for whoever reported it, or anyone with Manage Issues or View Issues, else
/// 403, with its status and comments, the reporter's message first; 500 "Issue not found." for one it
/// doesn't have. Tests mark one resolved, reply to it and delete it as whoever runs Seerr would.
extension MockSeerrServer {
    /// An issue someone reported.
    public struct Issue: Sendable, Equatable {
        /// Seerr's `IssueType`: 2 is Audio, 3 Subtitle.
        public var issueType: Int
        public var message: String
        /// Seerr's own number for the media record.
        public var mediaID: Int
        public var season: Int
        public var episode: Int
        /// Who reported it, by their name here.
        public var reportedBy: String
        /// Seerr's `IssueStatus`: 1 open, 2 resolved.
        public var status: Int
        /// Comments after the reporter's message, each by whom.
        public var replies: [(author: String, message: String)]
        public var isDeleted: Bool

        public init(
            issueType: Int,
            message: String,
            mediaID: Int,
            season: Int,
            episode: Int,
            reportedBy: String,
            status: Int = 1,
            replies: [(author: String, message: String)] = [],
            isDeleted: Bool = false
        ) {
            self.issueType = issueType
            self.message = message
            self.mediaID = mediaID
            self.season = season
            self.episode = episode
            self.reportedBy = reportedBy
            self.status = status
            self.replies = replies
            self.isDeleted = isDeleted
        }

        public static func == (lhs: Issue, rhs: Issue) -> Bool {
            lhs.issueType == rhs.issueType && lhs.message == rhs.message && lhs.mediaID == rhs.mediaID && lhs.season == rhs.season
                && lhs.episode == rhs.episode && lhs.reportedBy == rhs.reportedBy && lhs.status == rhs.status
                && lhs.replies.map(\.author) == rhs.replies.map(\.author) && lhs.replies.map(\.message) == rhs.replies.map(\.message)
                && lhs.isDeleted == rhs.isDeleted
        }
    }

    public static let manageIssuesPermission = 1_048_576
    public static let viewIssuesPermission = 2_097_152
    public static let createIssuesPermission = 4_194_304

    /// The issues reported, in order, but those deleted.
    public var issues: [Issue] { issueStore.withLock { $0 }.filter { !$0.isDeleted } }

    /// Marks the issue `id` (its number, from 1) resolved, as whoever runs Seerr would, with `reply` from
    /// `author` if given, as their comment.
    public func resolveIssue(_ id: Int, reply: String? = nil, by author: String = "Admin") {
        issueStore.withLock { issues in
            guard issues.indices.contains(id - 1) else { return }
            issues[id - 1].status = 2
            if let reply { issues[id - 1].replies.append((author, reply)) }
        }
    }

    /// Comments on the issue `id` as `author`, leaving it open.
    public func reply(toIssue id: Int, _ message: String, by author: String) {
        issueStore.withLock { issues in
            guard issues.indices.contains(id - 1) else { return }
            issues[id - 1].replies.append((author, message))
        }
    }

    /// Deletes the issue `id`, as whoever runs Seerr can.
    public func deleteIssue(_ id: Int) {
        issueStore.withLock { issues in
            guard issues.indices.contains(id - 1) else { return }
            issues[id - 1].isDeleted = true
        }
    }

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

    func issueDetails(_ idString: String, for user: String) -> Response {
        let permissions = permissionStore.withLock { $0[user] } ?? Self.requestPermission
        guard permissions & (Self.adminPermission | Self.manageIssuesPermission | Self.viewIssuesPermission | Self.createIssuesPermission) != 0 else {
            return Response(status: 403, json: ["message": "You do not have permission to access this endpoint"])
        }
        guard let id = Int(idString), let issue = issueStore.withLock({ $0.indices.contains(id - 1) ? $0[id - 1] : nil }), !issue.isDeleted else {
            return Response(status: 500, json: ["message": "Issue not found."])
        }
        guard issue.reportedBy == user || permissions & (Self.adminPermission | Self.manageIssuesPermission | Self.viewIssuesPermission) != 0 else {
            return Response(status: 403, json: ["message": "You do not have permission to view this issue."])
        }
        let reporter = commentAuthorJSON(issue.reportedBy)
        // Seerr's query doesn't order the comments, so they come newest first here, to be sure the client
        // orders them itself.
        let comments = ([(issue.reportedBy, issue.message)] + issue.replies).enumerated().map { index, comment in
            ["id": id * 100 + index, "message": comment.1, "user": commentAuthorJSON(comment.0)] as [String: Any]
        }.reversed()
        return Response(status: 200, json: [
            "id": id,
            "issueType": issue.issueType,
            "status": issue.status,
            "problemSeason": issue.season,
            "problemEpisode": issue.episode,
            "createdBy": reporter,
            "comments": Array(comments),
        ] as [String: Any])
    }

    /// Who wrote a comment, as Seerr names them: someone signed in here by their number, anyone else by
    /// one of their own.
    private func commentAuthorJSON(_ name: String) -> [String: Any] {
        ["id": users.withLock { $0[name] } ?? 900 + abs(name.hashValue % 99), "displayName": name]
    }

    /// Whether Seerr has a record `mediaID`: a movie or show it has a status for, or one asked for.
    private func hasRecord(_ mediaID: Int) -> Bool {
        movies.contains { Self.recordID(ofMovie: $0.id) == mediaID && ($0.mediaStatus != nil || $0.mediaStatus4k != nil) }
            || shows.contains { Self.recordID(ofShow: $0.id) == mediaID && ($0.mediaStatus != nil || $0.mediaStatus4k != nil) }
            || requestStore.withLock { $0 }.contains { Self.recordID(ofMovie: $0.tmdbID) == mediaID || Self.recordID(ofShow: $0.tmdbID) == mediaID }
    }
}
