/// Someone asking a request service, such as Seerr, to add something to the server: a movie it
/// suggested from beyond it (`MediaItem.isOnServer`), say.
public struct MediaRequest: Hashable, Sendable, Identifiable {
    /// Its identifier on the request service.
    public let id: String
    public let status: Status

    public init(id: String, status: Status) {
        self.id = id
        self.status = status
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
