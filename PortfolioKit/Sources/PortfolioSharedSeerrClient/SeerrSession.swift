import Foundation

/// A Seerr server: where it is, and its version.
public struct SeerrServer: Hashable, Sendable, Codable {
    public let url: URL
    /// Its version, such as "3.5.2".
    public let version: String

    public init(url: URL, version: String) {
        self.url = url
        self.version = version
    }

    /// Seerr's icon, the largest its web app offers for home screens. It needs no sign-in.
    public var iconURL: URL {
        url.appending(path: "android-chrome-512x512.png")
    }
}

/// Someone on a Seerr server, as Seerr knows them.
public struct SeerrUser: Hashable, Sendable, Codable {
    /// Their identifier on Seerr.
    public let id: Int
    /// Their name on Seerr: the one they set there, else their Jellyfin username.
    public let name: String

    public init(id: Int, name: String) {
        self.id = id
        self.name = name
    }
}

/// Someone signed in to a Seerr server, with the session every request they make carries: Seerr's
/// session cookie, which it keeps for 30 days.
public struct SeerrSession: Hashable, Sendable, Codable {
    public let server: SeerrServer
    public let user: SeerrUser
    /// The value of Seerr's session cookie, `connect.sid`.
    let cookie: String

    package init(server: SeerrServer, user: SeerrUser, cookie: String) {
        self.server = server
        self.user = user
        self.cookie = cookie
    }

    /// The same sign-in, reaching its Seerr at `server`, such as at a new address.
    func moved(to server: SeerrServer) -> SeerrSession {
        SeerrSession(server: server, user: user, cookie: cookie)
    }
}

extension SeerrSession: CustomStringConvertible, CustomDebugStringConvertible {
    /// Never includes the cookie, so sessions are safe to log.
    public var description: String { "SeerrSession(user: \(user.name), server: \(server.url.absoluteString))" }
    public var debugDescription: String { description }
}
