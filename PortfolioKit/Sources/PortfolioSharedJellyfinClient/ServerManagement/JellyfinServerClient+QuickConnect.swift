import Foundation
import JellyfinAPI
import PortfolioShared

extension JellyfinServerClient {
    /// Lets whoever shows `code` sign in as the session's user, as entering a code another device shows
    /// in a Jellyfin app's Quick Connect does. It's how a profile signs in to Seerr with their Jellyfin
    /// account without their password: Seerr shows the code, and the app enters it for them.
    ///
    /// - Throws: `JellyfinError.unauthorized` if the server has Quick Connect turned off or no longer
    ///   accepts the session, `.serverError` if it doesn't know the code, such as one another server
    ///   made, or `.unreachable`; `CancellationError` if the task is cancelled.
    public func authorizeQuickConnect(code: String, session: UserSession) async throws {
        _ = try await perform(.request) {
            try await makeClient(url: session.server.url, accessToken: session.accessToken)
                .send(Paths.authorizeQuickConnect(code: code)).value
        }
    }
}
