/// What someone may do in Seerr, as its `Permission` bits (`server/lib/permissions.ts`, at v3.5.2), which
/// `GET /auth/me` sends as `permissions`. Only those the app reads are named.
///
/// An admin may do anything: Seerr's `hasPermission` lets `ADMIN` through whatever's asked, and so does
/// `hasAny(of:)`.
public struct SeerrPermissions: OptionSet, Hashable, Sendable {
    public let rawValue: Int

    public init(rawValue: Int) {
        self.rawValue = rawValue
    }

    public static let admin = SeerrPermissions(rawValue: 2)
    public static let manageRequests = SeerrPermissions(rawValue: 16)
    public static let request = SeerrPermissions(rawValue: 32)
    public static let request4K = SeerrPermissions(rawValue: 1024)
    public static let request4KMovie = SeerrPermissions(rawValue: 2048)
    public static let request4KTV = SeerrPermissions(rawValue: 4096)
    public static let requestAdvanced = SeerrPermissions(rawValue: 8192)
    public static let requestMovie = SeerrPermissions(rawValue: 262_144)
    public static let requestTV = SeerrPermissions(rawValue: 524_288)
    public static let manageIssues = SeerrPermissions(rawValue: 1_048_576)
    public static let createIssues = SeerrPermissions(rawValue: 4_194_304)

    /// Whether they have any of `permissions`, or are an admin, as Seerr's `hasPermission` checks a list
    /// with `type: 'or'`.
    public func hasAny(of permissions: [SeerrPermissions]) -> Bool {
        contains(.admin) || permissions.contains { !isDisjoint(with: $0) }
    }

    /// Whether they may ask for a movie's 4K version, which Seerr sends to its 4K Radarr server: with
    /// Request 4K or Request 4K Movies (`MediaRequest.request`).
    public var canRequest4KMovies: Bool {
        hasAny(of: [.request4K, .request4KMovie])
    }

    /// Whether they may ask for a show's 4K version, which Seerr sends to its 4K Sonarr server: with
    /// Request 4K or Request 4K Series (`MediaRequest.request`).
    public var canRequest4KShows: Bool {
        hasAny(of: [.request4K, .request4KTV])
    }

    /// Whether they may ask for shows at all: with Request or Request Series (`MediaRequest.request`).
    public var canRequestShows: Bool {
        hasAny(of: [.request, .requestTV])
    }

    /// Whether they may report a problem with a title, such as its subtitles, as an issue: with Create
    /// Issues or Manage Issues (`POST /issue`'s `isAuthenticated`, `type: 'or'`).
    public var canReportIssues: Bool {
        hasAny(of: [.createIssues, .manageIssues])
    }

    /// Whether Seerr takes the server, quality profile and root folder they choose for a request, and a
    /// show's language profile: with Advanced Requests or Manage Requests (`MediaRequest.request`'s
    /// `isAdvanced`). It ignores them from anyone else.
    public var canChooseRequestOptions: Bool {
        hasAny(of: [.requestAdvanced, .manageRequests])
    }
}
