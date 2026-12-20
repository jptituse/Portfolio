import PortfolioSharedSeerrClient

/// Why something to do with Seerr didn't work, in words.
enum SeerrFailure {
    /// - Parameters:
    ///   - user: who was signing in, for what Seerr says of them.
    ///   - activity: what was being done, such as "signing in".
    static func message(for error: any Error, user: String = "This account", activity: String) -> String {
        switch error as? SeerrError {
        case .notConnected:
            "Connect Seerr in Settings first."
        case .unreachable:
            "Couldn't reach Seerr. Check that it's still running, and try again."
        case .notSeerr:
            "Seerr isn't at that address. It listens on \(SeerrClient.defaultHTTPPort) unless it was set up otherwise."
        case .quickConnectUnavailable:
            "Seerr couldn't sign in with Jellyfin's Quick Connect. It needs Seerr 3.4 or later, set up with this Jellyfin server, which has Quick Connect on."
        case .wrongPassword:
            "Seerr didn't accept that password."
        case .jellyfinSignInOff:
            "Seerr doesn't take Jellyfin passwords: someone who runs it turned off Jellyfin Sign-In, in Seerr's Users settings."
        case .localSignInOff:
            "Seerr doesn't take email addresses and passwords: someone who runs it turned off Local Sign-In, in Seerr's Users settings."
        case .accessDenied:
            "Seerr doesn't let \(user) sign in. Someone who runs it can import them from Jellyfin, in Seerr's Users."
        case .signedOut:
            "Seerr signed you out. Sign in again in Settings › Accounts & Profiles, under your account’s Seerr."
        case .notAllowed(let reason):
            reason ?? "Seerr doesn't allow that for this account."
        case .alreadyRequested:
            "Someone has asked for it already."
        case .serverError, nil:
            "Seerr ran into a problem \(activity). Try again in a moment."
        }
    }
}
