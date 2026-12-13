/// Why a request to Seerr failed, in terms the UI can explain.
///
/// Cancellation is never reported as a `SeerrError`: a cancelled request throws `CancellationError`.
public enum SeerrError: Error, Hashable, Sendable {
    /// No Seerr is connected for the profile's server.
    case notConnected
    /// Nothing answered at that address (wrong host or port, Seerr down, no network, TLS failure).
    case unreachable
    /// Something answered, but it isn't Seerr.
    case notSeerr
    /// Seerr can't sign in with Jellyfin's Quick Connect: it's older than 3.4, it isn't set up with
    /// Jellyfin, its Jellyfin server has Quick Connect turned off, or the code went unauthorized.
    case quickConnectUnavailable
    /// Seerr turned down the username or email address and password.
    case wrongPassword
    /// Seerr takes no Jellyfin passwords: someone who runs it turned Jellyfin sign-in off. Quick Connect
    /// still works.
    case jellyfinSignInOff
    /// Seerr takes no email addresses and passwords: someone who runs it turned its own accounts'
    /// sign-in off.
    case localSignInOff
    /// Seerr doesn't let the account sign in: it hasn't been imported from Jellyfin, and Seerr takes no
    /// new sign-ins.
    case accessDenied
    /// Seerr no longer accepts the session: it ran out, or it was signed out elsewhere.
    case signedOut
    /// Seerr doesn't allow it, and says why if it says: such as an account that can't request movies,
    /// or that has used up its requests for now.
    case notAllowed(String?)
    /// Someone has asked for it already.
    case alreadyRequested
    /// Seerr failed the request. `statusCode` is nil when the response itself was unusable.
    case serverError(statusCode: Int?)
}
