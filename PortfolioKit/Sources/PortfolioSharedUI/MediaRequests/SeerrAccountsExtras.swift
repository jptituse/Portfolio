import PortfolioShared
import PortfolioSharedJellyfinClient
import PortfolioSharedSeerrClient

extension SeerrAccounts {
    /// Signs `session`'s profile in to its server's Seerr as them, with their Jellyfin account and no
    /// password: Seerr starts a Quick Connect sign-in and shows its code, and the app enters the code on
    /// Jellyfin with the profile's own sign-in there, as someone would in a Jellyfin app.
    ///
    /// - Throws: as `signIn(_:authorizingWith:)`.
    @discardableResult
    func signIn(as session: UserSession, jellyfin: JellyfinServerClient) async throws -> SeerrSession {
        try await signIn(ProfileID(serverID: session.server.id, userID: session.user.id)) { code in
            try await jellyfin.authorizeQuickConnect(code: code, session: session)
        }
    }
}
