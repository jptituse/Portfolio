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
