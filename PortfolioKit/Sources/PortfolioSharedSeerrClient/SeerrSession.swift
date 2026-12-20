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
///
/// Or someone's own Seerr account as their media server reaches it for them, through Portfolio's plugin
/// (`throughServer(_:at:authorization:jellyfinUserID:)`): its requests go to the server, signed in to it,
/// and the plugin passes them on as that account. Nothing of it is kept.
public struct SeerrSession: Hashable, Sendable, Codable {
    public let server: SeerrServer
    public let user: SeerrUser
    /// Which account signed in: a Jellyfin account, or Seerr's own.
    public let account: Account
    /// The value of Seerr's session cookie, `connect.sid`: empty through the server.
    let cookie: String
    /// The sign-in to the media server its requests carry, as the `Authorization` header Jellyfin reads,
    /// through the server; else nil.
    let serverAuthorization: String?

    package init(server: SeerrServer, user: SeerrUser, account: Account, cookie: String) {
        self.init(server: server, user: user, account: account, cookie: cookie, serverAuthorization: nil)
    }

    private init(server: SeerrServer, user: SeerrUser, account: Account, cookie: String, serverAuthorization: String?) {
        self.server = server
        self.user = user
        self.account = account
        self.cookie = cookie
        self.serverAuthorization = serverAuthorization
    }

    /// Someone's own Seerr account, `account`, as the media server at `mediaServerURL` reaches it for
    /// them, signed in to it with `authorization`, their Jellyfin account `jellyfinUserID`.
    public static func throughServer(_ account: SeerrServerAccount, at mediaServerURL: URL, authorization: String, jellyfinUserID: User.ID) -> SeerrSession {
        SeerrSession(
            server: SeerrServer(url: SeerrClient.throughServerURL(of: mediaServerURL), version: account.version),
            user: account.user,
            account: .jellyfin(userID: jellyfinUserID),
            cookie: "",
            serverAuthorization: authorization
        )
    }

    /// Whether it reaches Seerr through the media server, rather than signed in to Seerr itself.
    public var isThroughServer: Bool { serverAuthorization != nil }

    /// The same sign-in, reaching its Seerr at `server`, such as at a new address.
    func moved(to server: SeerrServer) -> SeerrSession {
        SeerrSession(server: server, user: user, account: account, cookie: cookie, serverAuthorization: serverAuthorization)
    }
}

/// Someone's own Seerr account, as their media server reaches Seerr for them through Portfolio's plugin:
/// who they are on Seerr, and which version it is.
public struct SeerrServerAccount: Hashable, Sendable {
    public let user: SeerrUser
    /// Seerr's version, such as "3.5.2".
    public let version: String
    /// Where Seerr says it's reached, if its admin has said: its Application URL, which Seerr puts in
    /// the links it sends. The server may reach it elsewhere, such as on its own machine.
    public let address: URL?

    public init(user: SeerrUser, version: String, address: URL? = nil) {
        self.user = user
        self.version = version
        self.address = address
    }
}

/// What a media server says of reaching Seerr for someone, through Portfolio's plugin.
public enum SeerrThroughServer: Hashable, Sendable {
    /// It doesn't: it hasn't the plugin, or its admin hasn't set a Seerr up there.
    case none
    /// It reaches a Seerr, which has no account for them, and gives them none.
    case noAccount
    /// It reaches Seerr as their own account.
    case account(SeerrServerAccount)

    /// Their account, if the server reaches Seerr as one.
    public var account: SeerrServerAccount? {
        guard case .account(let account) = self else { return nil }
        return account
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
    /// Never includes the cookie or the server's sign-in, so sessions are safe to log.
    public var description: String { "SeerrSession(user: \(user.name), server: \(server.url.absoluteString))" }
    public var debugDescription: String { description }
}
