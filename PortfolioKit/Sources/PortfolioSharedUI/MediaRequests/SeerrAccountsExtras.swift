import PortfolioShared
import PortfolioSharedJellyfinClient
import PortfolioSharedSeerrClient

extension SeerrAccounts {
    /// Signs `session`'s profile in to its server's Seerr as them, with their Jellyfin account and no
    /// password.
    ///
    /// - Throws: as `signIn(_:authorizingWith:)`.
    @discardableResult
    func signIn(as session: UserSession, jellyfin: JellyfinServerClient) async throws -> SeerrSession {
        try await signIn(ProfileID(serverID: session.server.id, userID: session.user.id), as: session, jellyfin: jellyfin)
    }

    /// Signs a profile in to its server's Seerr as `account`, a Jellyfin account signed in on this device
    /// (the profile's own or another on the same server), with no password: Seerr starts a Quick Connect
    /// sign-in and shows its code, and the app enters the code on Jellyfin with that account's sign-in
    /// there, as someone would in a Jellyfin app.
    ///
    /// - Throws: as `signIn(_:authorizingWith:)`.
    @discardableResult
    func signIn(_ profile: ProfileID, as account: UserSession, jellyfin: JellyfinServerClient) async throws -> SeerrSession {
        try await signIn(profile) { code in
            try await jellyfin.authorizeQuickConnect(code: code, session: account)
        }
    }
}
