import Foundation

/// A title's audio or subtitles the profile reported missing or wrong from here, as an issue for whoever
/// runs the profile's request service (Seerr), and where that has got to: open until someone marks it
/// fixed. Kept on this device only, since the service keeps no language for it.
public struct TrackReport: Hashable, Sendable, Codable, Identifiable {
    /// What was reported.
    public enum Kind: String, Hashable, Sendable, Codable {
        case audio
        case subtitles
    }

    /// Where the report has got to.
    public enum Status: String, Hashable, Sendable, Codable {
        /// Waiting for someone to fix it.
        case open
        /// Marked fixed.
        case resolved
    }

    /// The request service's own number for the issue.
    public let issueID: Int
    /// The title it's about.
    public let item: MediaItem.Key
    /// What the title's called where it's named: a movie's name, or an episode's show and number
    /// ("Severance S1E5").
    public let title: String
    public let kind: Kind
    /// The language, by its ISO 639-2 code, such as "fre", and by name.
    public let language: String
    public let languageName: String
    public let reportedAt: Date
    public var status: Status
    /// When it was found marked fixed.
    public var resolvedAt: Date?

    public var id: Int { issueID }

    public init(
        issueID: Int,
        item: MediaItem.Key,
        title: String,
        kind: Kind,
        language: String,
        languageName: String,
        reportedAt: Date,
        status: Status = .open,
        resolvedAt: Date? = nil
    ) {
        self.issueID = issueID
        self.item = item
        self.title = title
        self.kind = kind
        self.language = language
        self.languageName = languageName
        self.reportedAt = reportedAt
        self.status = status
        self.resolvedAt = resolvedAt
    }
}

/// Where an issue reported to the request service has got to, as it says: open or marked fixed, and the
/// last reply from someone other than whoever reported it, such as what was done.
public struct ReportedIssue: Hashable, Sendable {
    /// A reply, and who wrote it.
    public struct Reply: Hashable, Sendable {
        public let author: String?
        public let message: String

        public init(author: String?, message: String) {
            self.author = author
            self.message = message
        }
    }

    public let isResolved: Bool
    public let reply: Reply?

    public init(isResolved: Bool, reply: Reply? = nil) {
        self.isResolved = isResolved
        self.reply = reply
    }
}
