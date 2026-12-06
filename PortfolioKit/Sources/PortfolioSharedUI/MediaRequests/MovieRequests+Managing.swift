import PortfolioShared
import PortfolioSharedSeerrClient

/// Everyone's requests, for a profile who runs Seerr: listing them, approving and declining them, through
/// the profile's own sign-in, signed in again once if Seerr has let it go, as everything asked of Seerr
/// is (`signedIn`). Seerr allows it only to an admin or someone with Manage Requests
/// (`canManageRequests()`).
extension MovieRequests {
    /// The profile's sign-in to Seerr while Seerr is available for them (`isAvailable`), else nil: what
    /// the Requests section follows, to ask again whether they can manage requests as it changes.
    var availableSession: SeerrSession? {
        guard isAvailable, let profile else { return nil }
        return accounts.session(for: profile)
    }

    /// Whether the profile can approve and decline requests in Seerr, as Seerr has them now.
    ///
    /// - Throws: a `SeerrError`, or `CancellationError` if the task is cancelled.
    func canManageRequests() async throws -> Bool {
        try await signedIn { [accounts] session in try await accounts.client.canManageRequests(session: session) }
    }

    /// Everyone's requests with `status`, or all of them for nil, newest first, a page at a time from
    /// `start`, each with what it asks for.
    ///
    /// - Returns: the page's requests, and where the next starts, nil after the last.
    /// - Throws: a `SeerrError`, or `CancellationError` if the task is cancelled.
    func requests(withStatus status: MediaRequest.Status?, startingAt start: Int, limit: Int) async throws -> (requests: [MediaRequest], next: Int?) {
        try await signedIn { [accounts] session in
            try await accounts.client.requests(withStatus: status, startingAt: start, limit: limit, session: session)
        }
    }

    /// Where `request` has got to in Seerr now.
    ///
    /// - Throws: a `SeerrError`, or `CancellationError` if the task is cancelled.
    func status(of request: MediaRequest) async throws -> MediaRequest.Status {
        try await signedIn { [accounts] session in try await accounts.client.requestStatus(request.id, session: session) }
    }

    /// Approves `request`, as the profile.
    ///
    /// - Returns: where it has got to: approved, unless someone approved or declined it first.
    /// - Throws: a `SeerrError`, or `CancellationError` if the task is cancelled.
    func approve(_ request: MediaRequest) async throws -> MediaRequest.Status {
        try await signedIn { [accounts] session in try await accounts.client.approveRequest(request.id, session: session) }
    }

    /// Declines `request`, as the profile.
    ///
    /// - Returns: where it has got to: declined, unless someone approved or declined it first.
    /// - Throws: a `SeerrError`, or `CancellationError` if the task is cancelled.
    func decline(_ request: MediaRequest) async throws -> MediaRequest.Status {
        try await signedIn { [accounts] session in try await accounts.client.declineRequest(request.id, session: session) }
    }
}
