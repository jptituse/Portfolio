import Foundation
import PortfolioShared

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
    /// Their name on Seerr: the one they set there, else their Jellyfin username, or for one of Seerr's
    /// own accounts, the email address they signed in with.
    public let name: String

    public init(id: Int, name: String) {
        self.id = id
        self.name = name
    }
}

/// Someone signed in to a Seerr server, with the session every request they make carries: Seerr's
/// session cookie, which it keeps for 30 days. It says which account it is (`account`), so it can be
/// signed in again as that account once Seerr lets it go.
public struct SeerrSession: Hashable, Sendable, Codable {
    public let server: SeerrServer
    public let user: SeerrUser
    /// Which account signed in: a Jellyfin account, or Seerr's own.
    public let account: Account
    /// The value of Seerr's session cookie, `connect.sid`.
    let cookie: String

    package init(server: SeerrServer, user: SeerrUser, account: Account, cookie: String) {
        self.server = server
        self.user = user
        self.account = account
        self.cookie = cookie
    }

    /// The same sign-in, reaching its Seerr at `server`, such as at a new address.
    func moved(to server: SeerrServer) -> SeerrSession {
        SeerrSession(server: server, user: user, account: account, cookie: cookie)
    }
}

extension SeerrSession {
    /// Which account a sign-in to Seerr is, as Seerr said when it signed in.
    public enum Account: Hashable, Sendable, Codable {
        /// An account on Seerr's Jellyfin server, by its identifier there (Seerr's `jellyfinUserId`),
        /// however it signed in: through Quick Connect, or with its password. While it's signed in on
        /// this device, it signs in again through Quick Connect.
        case jellyfin(userID: User.ID)
        /// One of Seerr's own accounts, signed in with an email address and a password
        /// (`POST /auth/local`), which aren't kept: only signing in with them again renews it. A sign-in
        /// whose answer didn't say which Jellyfin account it is counts as one too, which Seerr 3.5.2's
        /// always says.
        case local

        /// The Jellyfin account it is among those this device knows on `mediaServer`, signed in here or
        /// not: none for Seerr's own account, or one this device doesn't know.
        public func user(on mediaServer: MediaServer) -> User? {
            guard case .jellyfin(let userID) = self else { return nil }
            let id = Self.normalized(userID)
            return mediaServer.users.first { Self.normalized($0.id) == id }
        }

        /// Jellyfin writes its identifiers as 32 hexadecimal digits, in lowercase, without dashes;
        /// read either way, in case one of them spells it otherwise.
        private static func normalized(_ id: String) -> String {
            id.lowercased().replacingOccurrences(of: "-", with: "")
        }
    }
}

extension SeerrSession: CustomStringConvertible, CustomDebugStringConvertible {
    /// Never includes the cookie, so sessions are safe to log.
    public var description: String { "SeerrSession(user: \(user.name), server: \(server.url.absoluteString))" }
    public var debugDescription: String { description }
}
