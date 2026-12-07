import Foundation

/// Someone asking a request service, such as Seerr, to add something to the server: a movie it
/// suggested from beyond it (`MediaItem.isOnServer`), say, or a show someone asked for on the service
/// itself.
public struct MediaRequest: Hashable, Sendable, Identifiable {
    /// Its identifier on the request service.
    public let id: String
    public let status: Status
    /// What was asked for, a movie or a show, as the service describes it, marked as not on the server:
    /// nil where only the request itself is known, or the service couldn't say what it's for.
    public let item: MediaItem?
    /// Who asked, by their name on the service, if known.
    public let requestedBy: String?
    /// When they asked, if known.
    public let requestedAt: Date?
    /// The seasons asked for, by number, for a show; none for a movie.
    public let seasons: [Int]
    /// Whether it asks for a 4K version, which the service keeps apart from the rest.
    public let is4K: Bool

    public init(
        id: String,
        status: Status,
        item: MediaItem? = nil,
        requestedBy: String? = nil,
        requestedAt: Date? = nil,
        seasons: [Int] = [],
        is4K: Bool = false
    ) {
        self.id = id
        self.status = status
        self.item = item
        self.requestedBy = requestedBy
        self.requestedAt = requestedAt
        self.seasons = seasons
        self.is4K = is4K
    }

    /// The same request, now at `status`, such as once someone has approved it.
    public func with(status: Status) -> MediaRequest {
        MediaRequest(id: id, status: status, item: item, requestedBy: requestedBy, requestedAt: requestedAt, seasons: seasons, is4K: is4K)
    }

    /// Where asking for something has got to, as the request service has it.
    public enum Status: Hashable, Sendable {
        /// No one has asked for it, or it was asked for and later removed from the server.
        case notRequested
        /// Asked for, and waiting for someone who runs the server to approve it.
        case requested
        /// Approved, and waiting for its download to start.
        case approved
        /// Approved, and downloading on its way to the server: `progress` of it has arrived, from 0 to 1.
        case downloading(progress: Double)
        /// Turned down. It can be asked for again.
        case declined
        /// Some of it is on the server, such as some of a show's seasons. The rest can be asked for.
        case partiallyAvailable
        /// On the server.
        case available

        /// Whether asking for it is on its way: waiting for approval, approved or downloading, so the
        /// service has more to say of it before long.
        public var isUnderway: Bool {
            switch self {
            case .requested, .approved, .downloading: true
            case .notRequested, .declined, .partiallyAvailable, .available: false
            }
        }
    }
}

extension MediaRequest {
    /// Where asking for each of a show's seasons has got to, by season number, for its standard version
    /// and its 4K one, which a request service such as Seerr keeps apart: a season asked for in one can
    /// still be asked for in the other. A season it doesn't list hasn't been asked for.
    public struct SeasonStatuses: Hashable, Sendable {
        public let standard: [Int: Status]
        public let fourK: [Int: Status]

        public init(standard: [Int: Status] = [:], fourK: [Int: Status] = [:]) {
            self.standard = standard
            self.fourK = fourK
        }

        /// Where asking for `season` has got to, in the 4K version or the standard one.
        public func status(of season: Int, is4K: Bool) -> Status {
            (is4K ? fourK : standard)[season] ?? .notRequested
        }

        /// Whether `season` can't be asked for in that version: it's asked for already, waiting for
        /// approval, approved or downloading, or some or all of it is on the server.
        public func isTaken(_ season: Int, is4K: Bool) -> Bool {
            switch status(of: season, is4K: is4K) {
            case .notRequested, .declined: false
            case .requested, .approved, .downloading, .partiallyAvailable, .available: true
            }
        }

        /// Where asking for `season` has got to, as a show's page says it: its standard version's, else,
        /// while nothing's asked for that, its 4K version's, as a movie's status is read.
        public func shownStatus(of season: Int) -> Status {
            let standard = status(of: season, is4K: false)
            let fourK = status(of: season, is4K: true)
            let isAsked = { (status: Status) in status != .notRequested && status != .declined }
            return !isAsked(standard) && isAsked(fourK) ? fourK : standard
        }
    }
}
