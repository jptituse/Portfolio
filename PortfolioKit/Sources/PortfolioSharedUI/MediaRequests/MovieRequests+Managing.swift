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
        let status = try await signedIn { [accounts] session in try await accounts.client.approveRequest(request.id, session: session) }
        followDecision(on: request)
        return status
    }

    /// Declines `request`, as the profile.
    ///
    /// - Returns: where it has got to: declined, unless someone approved or declined it first.
    /// - Throws: a `SeerrError`, or `CancellationError` if the task is cancelled.
    func decline(_ request: MediaRequest) async throws -> MediaRequest.Status {
        let status = try await signedIn { [accounts] session in try await accounts.client.declineRequest(request.id, session: session) }
        followDecision(on: request)
        return status
    }

    /// Asks where asking for what `request` is for has got to, now it's decided, so every poster of it,
    /// on Home, in Discover or in Search, says so without loading again: what `updates` last said of it
    /// wins over what a list loads with.
    private func followDecision(on request: MediaRequest) {
        guard let item = request.item else { return }
        Task { try? await refreshRequestStatus(of: item) }
    }

    /// What approving `request` offers to choose: Seerr's Radarr servers for a movie, or Sonarr's for a
    /// show, as the profile's own requests are offered them (`requestOffer()`, `showRequestOffer()`, kept
    /// for their sign-in), and whether it's a show TMDb marks anime, whose defaults are a Sonarr's own.
    /// Nil if Seerr can't say what its servers are.
    func approvalChoices(for request: MediaRequest) async -> MediaRequestChoices? {
        let isShow = request.isShow
        guard let offer = isShow ? await showRequestOffer() : await requestOffer() else { return nil }
        return MediaRequestChoices(offer: offer, isAnime: isShow && request.item.map(isAnime) == true)
    }

    /// Changes where `request`, pending, goes once it's approved: `options`' server, quality profile, root
    /// folder and a show's language profile, as the profile.
    ///
    /// - Returns: whether Seerr changed it: not once it isn't pending any more.
    /// - Throws: a `SeerrError`, or `CancellationError` if the task is cancelled.
    func edit(_ request: MediaRequest, options: MovieRequestOptions) async throws -> Bool {
        try await signedIn { [accounts] session in
            try await accounts.client.editRequest(request, isShow: request.isShow, options: options, session: session)
        }
    }
}

/// What approving a request offers to choose (`MovieRequestOptionsViewModel.init(approving:…)`): the
/// downloader's servers, and whether it's for a show TMDb marks anime.
struct MediaRequestChoices: Sendable {
    let offer: MovieRequestOffer
    let isAnime: Bool

    /// Where `request` goes once approved, by name, among these servers.
    func destination(of request: MediaRequest) -> MediaRequestDestination? {
        MediaRequestDestination(request, among: offer.servers, isAnime: isAnime)
    }
}

/// Where a request goes once it's approved, by name, for its card: the downloader's server, the quality
/// profile and root folder there, and a show's language profile.
public struct MediaRequestDestination: Hashable, Sendable {
    public let server: String
    public let qualityProfile: String?
    public let rootFolder: String?
    public let languageProfile: String?

    public init(server: String, qualityProfile: String? = nil, rootFolder: String? = nil, languageProfile: String? = nil) {
        self.server = server
        self.qualityProfile = qualityProfile
        self.rootFolder = rootFolder
        self.languageProfile = languageProfile
    }

    /// Where `request` goes among `servers`: the one it named, else the default for its version, with
    /// what it named there, else that server's defaults (its anime defaults for an anime show). Nil
    /// without such a server.
    init?(_ request: MediaRequest, among servers: [ServarrServer], isAnime: Bool) {
        let destination = request.destination
        let forVersion = servers.filter { $0.is4K == request.is4K }
        guard let server = destination.serverID.flatMap({ id in servers.first { $0.id == id } })
            ?? forVersion.first(where: \.isDefault) ?? forVersion.first else { return nil }
        let profile = destination.qualityProfileID ?? server.defaultProfileID(isAnime: isAnime)
        let language = destination.languageProfileID ?? server.defaultLanguageProfileID(isAnime: isAnime)
        self.init(
            server: server.name,
            qualityProfile: profile.flatMap { id in server.profiles.first { $0.id == id }?.name },
            rootFolder: destination.rootFolder ?? server.defaultRootFolder(isAnime: isAnime),
            languageProfile: language.flatMap { id in server.languageProfiles.first { $0.id == id }?.name }
        )
    }
}
