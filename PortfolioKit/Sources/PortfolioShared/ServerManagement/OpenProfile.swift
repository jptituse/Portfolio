/// The profile that's open: its accounts signed in on this device, each with its session.
public struct OpenProfile: Hashable, Sendable {
    /// The profile (`CombinedProfile.id`), which keys its preferences.
    public let id: ProfileID
    /// Each of its accounts' sessions, its primary's first, at least one, at most one on each server.
    public let sessions: [UserSession]

    public init(id: ProfileID, sessions: [UserSession]) {
        precondition(!sessions.isEmpty, "An open profile has a session")
        self.id = id
        self.sessions = sessions
    }

    /// A profile of one account.
    public init(_ session: UserSession) {
        self.init(id: ProfileID(session), sessions: [session])
    }

    /// The session that leads: its primary's, else its first account signed in. What isn't on one of
    /// its servers in particular is asked of this one, as a profile of one account asks everything of its
    /// only server.
    public var session: UserSession { sessions[0] }

    /// Its accounts signed in, each as a `ProfileID`, its lead first.
    public var accounts: [ProfileID] { sessions.map(ProfileID.init) }

    /// Its session on a server, if it has an account signed in there.
    public func session(on serverID: MediaServer.ID) -> UserSession? {
        sessions.first { $0.server.id == serverID }
    }

    /// The session what came from the server `serverID` is asked about with: that server's, or the
    /// lead's for what doesn't say which server it's from, or nil for a server it has no account signed
    /// in on. With one account, everything is its.
    public func session(onServerOf serverID: MediaServer.ID?) -> UserSession? {
        guard let serverID, sessions.count > 1 else { return session }
        return sessions.first { $0.server.hasID(serverID) }
    }

    /// The session an item is asked about with (`session(onServerOf:)`).
    public func session(for item: MediaItem) -> UserSession? { session(onServerOf: item.serverID) }

    /// The session someone is asked about with (`session(onServerOf:)`).
    public func session(for person: Person) -> UserSession? { session(onServerOf: person.serverID) }

    /// The session a library is asked about with (`session(onServerOf:)`).
    public func session(for library: Library) -> UserSession? { session(onServerOf: library.serverID) }

    /// The same profile with its sessions changed, its lead first; nil if that leaves none.
    func with(_ sessions: [UserSession]) -> OpenProfile? {
        sessions.isEmpty ? nil : OpenProfile(id: id, sessions: sessions)
    }
}
