import Foundation
import Observation
import PortfolioShared

/// The Seerr each media server added on this device goes with, and each profile's own sign-in to it,
/// kept in `SecureStorage` (the Keychain) as the servers and their sessions are. Profiles on the same
/// server share its Seerr, each with a sign-in of their own: as their own Jellyfin account, another one
/// on the server, or one of Seerr's own accounts, which each sign-in remembers (`SeerrSession.account`).
/// Settings connects a Seerr by its address and signs profiles in and out of it; what Seerr suggests
/// and requests goes through the open profile's sign-in.
///
/// It also holds the key to The Movie Database the app ships with (`tmdbKey`), for the logos Seerr's
/// answers leave out, and says whether to use it (`tmdbCredential`).
@MainActor
@Observable
public final class SeerrAccounts {
    public let client: SeerrClient
    /// Asks TMDb for what Seerr leaves out, with `tmdbCredential`.
    public let tmdb: TMDbClient
    /// The key to TMDb's API the app ships with, the owner's, from its `Secrets.plist`
    /// (`TMDbKey(secretsAt:)`): nil in a build without one, which asks TMDb nothing.
    public let tmdbKey: TMDbKey?
    /// Whether TMDb has turned `tmdbKey` down since launch, such as once it's been revoked: it isn't
    /// used again, and cards show their titles.
    public private(set) var isTMDbKeyTurnedDown = false
    /// The Seerr each media server goes with, by server.
    public private(set) var servers: [MediaServer.ID: SeerrServer]
    /// Each profile's sign-in to its server's Seerr.
    private var sessions: [ProfileID: SeerrSession]
    /// What each profile's media server last said of reaching Seerr for them through Portfolio's plugin,
    /// for this launch: kept nowhere, as the server says it again.
    private var throughServer: [ProfileID: SeerrThroughServer] = [:]

    @ObservationIgnored private let store: SeerrStore

    /// Loads what's saved. What can't be read is forgotten, leaving no Seerr connected.
    ///
    /// - Parameter tmdbKey: the key to TMDb the app ships with, which the app reads from its
    ///   `Secrets.plist` at launch, if it has one.
    public init(storage: any SecureStorage, client: SeerrClient = SeerrClient(), tmdb: TMDbClient = TMDbClient(), tmdbKey: TMDbKey? = nil) {
        self.client = client
        self.tmdb = tmdb
        self.tmdbKey = tmdbKey
        store = SeerrStore(storage: storage)
        let saved = store.load()
        servers = saved.servers
        sessions = saved.sessions
    }

    /// The Seerr `mediaServer` goes with, if one is connected.
    public func server(for mediaServer: MediaServer.ID) -> SeerrServer? {
        servers[mediaServer]
    }

    /// The profile's sign-in to its server's Seerr, if it's signed in: their own, not one through the
    /// media server, which takes its place while there's none (`seerrThroughServer(for:)`).
    public func session(for profile: ProfileID) -> SeerrSession? {
        sessions[profile]
    }

    /// What the profile's media server last said of reaching Seerr for them through Portfolio's plugin,
    /// if it has been asked this launch.
    public func seerrThroughServer(for profile: ProfileID) -> SeerrThroughServer? {
        throughServer[profile]
    }

    /// Keeps what the profile's media server says of reaching Seerr for them, until it says otherwise.
    public func setSeerrThroughServer(_ answer: SeerrThroughServer, for profile: ProfileID) {
        guard throughServer[profile] != answer else { return }
        throughServer[profile] = answer
    }

    // MARK: Connecting

    /// Connects Seerr to a media server, in place of any connected before. Its profiles' sign-ins reach
    /// Seerr there from now on, so a Seerr moved to a new address keeps them; another Seerr turns them
    /// away, and each signs in again.
    ///
    /// - Throws: the storage error if it couldn't be saved. Nothing changes then.
    public func connect(_ server: SeerrServer, to mediaServer: MediaServer.ID) throws {
        var servers = servers
        servers[mediaServer] = server
        var sessions = sessions
        for (profile, session) in sessions where profile.serverID == mediaServer {
            sessions[profile] = session.moved(to: server)
        }
        try save(servers, sessions)
    }

    /// Disconnects a media server's Seerr: it's forgotten, with its profiles' sign-ins, each of which is
    /// then ended on Seerr, best effort.
    ///
    /// - Throws: the storage error if it couldn't be saved. Nothing changes then.
    public func disconnect(_ mediaServer: MediaServer.ID) async throws {
        let ended = sessions.filter { $0.key.serverID == mediaServer }.values
        try save(servers.filter { $0.key != mediaServer }, sessions.filter { $0.key.serverID != mediaServer })
        for session in ended {
            try? await client.signOut(session)
        }
    }

    // MARK: Signing in and out

    /// Signs a profile in to its server's Seerr with a Jellyfin account through Quick Connect, with no
    /// password (`SeerrClient.signIn(to:authorizingWith:)`), and keeps the session: Seerr signs in as
    /// whoever `authorize` enters its code as, the profile's own account or another signed in here.
    ///
    /// - Throws: `SeerrError.notConnected` without a Seerr for the profile's server; what signing in
    ///   throws; the storage error if the session couldn't be saved.
    @discardableResult
    public func signIn(_ profile: ProfileID, authorizingWith authorize: @Sendable (_ code: String) async throws -> Void) async throws -> SeerrSession {
        guard let server = servers[profile.serverID] else { throw SeerrError.notConnected }
        let session = try await client.signIn(to: server, authorizingWith: authorize)
        try keep(session, for: profile)
        return session
    }

    /// Signs a profile in to its server's Seerr with a Jellyfin username and password, which aren't
    /// kept, and keeps the session.
    ///
    /// - Throws: as `signIn(_:authorizingWith:)`.
    @discardableResult
    public func signIn(_ profile: ProfileID, username: String, password: String) async throws -> SeerrSession {
        guard let server = servers[profile.serverID] else { throw SeerrError.notConnected }
        let session = try await client.signIn(to: server, username: username, password: password)
        try keep(session, for: profile)
        return session
    }

    /// Signs a profile in to its server's Seerr with one of Seerr's own accounts, by its email address
    /// and password, which aren't kept, and keeps the session.
    ///
    /// - Throws: as `signIn(_:authorizingWith:)`.
    @discardableResult
    public func signIn(_ profile: ProfileID, email: String, password: String) async throws -> SeerrSession {
        guard let server = servers[profile.serverID] else { throw SeerrError.notConnected }
        let session = try await client.signIn(to: server, email: email, password: password)
        try keep(session, for: profile)
        return session
    }

    #if DEBUG
    /// Keeps a sign-in to a Seerr made believe, without asking it, for UI tests: the sample session has
    /// no Seerr.
    ///
    /// - Throws: `SeerrError.notConnected` without a Seerr for the profile's server; the storage error if
    ///   it couldn't be saved.
    package func signInToSample(_ profile: ProfileID, as name: String, account: SeerrSession.Account) throws {
        guard let server = servers[profile.serverID] else { throw SeerrError.notConnected }
        try keep(SeerrSession(server: server, user: SeerrUser(id: 1, name: name), account: account, cookie: "sample"), for: profile)
    }
    #endif

    /// Signs a profile out of Seerr: it's forgotten here, then ended on Seerr, best effort, so signing
    /// out works offline too.
    public func signOut(_ profile: ProfileID) async {
        guard let session = sessions[profile] else { return }
        forget(profile)
        try? await client.signOut(session)
    }

    /// Forgets a profile's sign-in without telling Seerr, such as one Seerr no longer accepts. Saving is
    /// best effort: one left saved is turned away again.
    public func forget(_ profile: ProfileID) {
        sessions[profile] = nil
        try? store.save(servers: servers, sessions: sessions)
    }

    // MARK: Keeping in step with the servers

    /// Keeps only what goes with the servers added on this device, signed in as they are: a server
    /// removed takes its Seerr with it, and an account signed out its sign-in. Seerr isn't told, since
    /// these were let go of elsewhere.
    public func keep(only mediaServers: [MediaServer]) {
        let kept = Set(mediaServers.map(\.id))
        let keptServers = servers.filter { kept.contains($0.key) }
        let keptSessions = sessions.filter { profile, _ in
            mediaServers.first { $0.id == profile.serverID }?.isSignedIn(profile.userID) ?? false
        }
        let keptThroughServer = throughServer.filter { profile, _ in
            mediaServers.first { $0.id == profile.serverID }?.isSignedIn(profile.userID) ?? false
        }
        if keptThroughServer.count != throughServer.count { throughServer = keptThroughServer }
        guard keptServers.count != servers.count || keptSessions.count != sessions.count else { return }
        servers = keptServers
        sessions = keptSessions
        try? store.save(servers: servers, sessions: sessions)
    }

    /// Forgets every Seerr and every sign-in, each then ended on Seerr, best effort, as when the app
    /// starts over.
    ///
    /// - Throws: the storage error if they couldn't be removed. Nothing changes then.
    public func removeAll() async throws {
        let ended = sessions.values
        try store.removeAll()
        servers = [:]
        sessions = [:]
        throughServer = [:]
        for session in ended {
            try? await client.signOut(session)
        }
    }

    // MARK: TMDb

    /// The key to ask TMDb with, if any: the one the app ships with, unless TMDb has turned it down. The
    /// one place that says, so where the key comes from can change without what asks TMDb changing.
    public var tmdbCredential: TMDbKey? {
        isTMDbKeyTurnedDown ? nil : tmdbKey
    }

    /// TMDb turned `key` down: if it's the app's, it isn't used again until the app is launched again.
    public func tmdbKeyWasTurnedDown(_ key: TMDbKey) {
        if key == tmdbKey, !isTMDbKeyTurnedDown { isTMDbKeyTurnedDown = true }
    }

    /// Keeps a session signing in just made, unless its Seerr was disconnected or moved meanwhile: then
    /// it's ended on Seerr, best effort, as disconnecting would have.
    private func keep(_ session: SeerrSession, for profile: ProfileID) throws {
        guard servers[profile.serverID]?.url == session.server.url else {
            Task { [client] in try? await client.signOut(session) }
            throw SeerrError.notConnected
        }
        var sessions = sessions
        sessions[profile] = session
        try save(servers, sessions)
    }

    private func save(_ servers: [MediaServer.ID: SeerrServer], _ sessions: [ProfileID: SeerrSession]) throws {
        try store.save(servers: servers, sessions: sessions)
        self.servers = servers
        self.sessions = sessions
    }
}

/// Saves Seerr's servers and sign-ins in `SecureStorage`, under a key of their own.
struct SeerrStore: Sendable {
    static let key = "seerr"

    let storage: any SecureStorage

    /// What's saved. What's saved in a format this version can't read is discarded, which leaves none.
    func load() -> (servers: [MediaServer.ID: SeerrServer], sessions: [ProfileID: SeerrSession]) {
        guard let data = try? storage.data(forKey: Self.key) else { return ([:], [:]) }
        guard let stored = try? JSONDecoder().decode(Stored.self, from: data), stored.version == Stored.currentVersion else {
            try? storage.removeData(forKey: Self.key)
            return ([:], [:])
        }
        return (
            Dictionary(stored.servers.map { ($0.mediaServerID, $0.server) }) { $1 },
            Dictionary(stored.sessions.map { ($0.profile, $0.session) }) { $1 }
        )
    }

    func save(servers: [MediaServer.ID: SeerrServer], sessions: [ProfileID: SeerrSession]) throws {
        let stored = Stored(
            servers: servers.map { Stored.Server(mediaServerID: $0.key, server: $0.value) }.sorted { $0.mediaServerID < $1.mediaServerID },
            sessions: sessions.map { Stored.Session(profile: $0.key, session: $0.value) }
        )
        try storage.set(try JSONEncoder().encode(stored), forKey: Self.key)
    }

    func removeAll() throws {
        try storage.removeData(forKey: Self.key)
    }

    /// The format saved. Versioned so a later format can migrate instead of failing to decode.
    private struct Stored: Codable {
        static let currentVersion = 1

        var version = currentVersion
        var servers: [Server]
        var sessions: [Session]

        struct Server: Codable {
            let mediaServerID: MediaServer.ID
            let server: SeerrServer
        }

        struct Session: Codable {
            let profile: ProfileID
            let session: SeerrSession

            init(profile: ProfileID, session: SeerrSession) {
                self.profile = profile
                self.session = session
            }

            /// A session saved before sessions said which account they are is the profile's own Jellyfin
            /// account, the only one that could sign in then.
            init(from decoder: any Decoder) throws {
                let container = try decoder.container(keyedBy: CodingKeys.self)
                profile = try container.decode(ProfileID.self, forKey: .profile)
                let saved = try container.decode(Saved.self, forKey: .session)
                session = SeerrSession(
                    server: saved.server,
                    user: saved.user,
                    account: saved.account ?? .jellyfin(userID: profile.userID),
                    cookie: saved.cookie
                )
            }

            /// A session as saved, with or without its account.
            private struct Saved: Decodable {
                let server: SeerrServer
                let user: SeerrUser
                let account: SeerrSession.Account?
                let cookie: String
            }
        }
    }
}
