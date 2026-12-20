/// An account: one user on one of the servers added to this device, a profile of its own unless it's one
/// of a `CombinedProfile`'s.
public struct ProfileID: Hashable, Sendable, Codable {
    public let serverID: MediaServer.ID
    public let userID: User.ID

    public init(serverID: MediaServer.ID, userID: User.ID) {
        self.serverID = serverID
        self.userID = userID
    }

    /// The account a session is signed in as.
    public init(_ session: UserSession) {
        self.init(serverID: session.server.id, userID: session.user.id)
    }
}
