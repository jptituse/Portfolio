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
    public static let requestAdvanced = SeerrPermissions(rawValue: 8192)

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

    /// Whether Seerr takes the server, quality profile and root folder they choose for a request: with
    /// Advanced Requests or Manage Requests (`MediaRequest.request`'s `isAdvanced`). It ignores them from
    /// anyone else.
    public var canChooseRequestOptions: Bool {
        hasAny(of: [.requestAdvanced, .manageRequests])
    }
}
