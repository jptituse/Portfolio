import Foundation
import PortfolioShared
import PortfolioSharedSeerrClient

/// What the Requests section asks of the request service, as the open profile: whether they can manage
/// requests, everyone's requests, and approving and declining them. The profile's own is Seerr's, through
/// their sign-in (`MovieRequests.managing`).
struct MediaRequestService: Sendable {
    /// Who the profile is signed in to the service as, and where, while it's available for them, else
    /// nil. Read while it's observed: whether they can manage requests is asked again as it changes.
    var signIn: @MainActor @Sendable () -> String?
    var canManageRequests: @MainActor @Sendable () async throws -> Bool
    /// Everyone's requests with a status, or all of them for nil, newest first, a page at a time from a
    /// start: the page's, and where the next starts, nil after the last.
    var requests: @MainActor @Sendable (_ status: MediaRequest.Status?, _ start: Int, _ limit: Int) async throws -> (requests: [MediaRequest], next: Int?)
    /// Where a request has got to now.
    var status: @MainActor @Sendable (MediaRequest) async throws -> MediaRequest.Status
    /// Approves or declines a request, and says where it has got to: approved or declined, unless
    /// someone else approved or declined it first.
    var approve: @MainActor @Sendable (MediaRequest) async throws -> MediaRequest.Status
    var decline: @MainActor @Sendable (MediaRequest) async throws -> MediaRequest.Status
    /// What approving a request offers to choose: the downloader's servers for what it asks for, with
    /// their quality profiles, folders and language profiles, from which where it goes is named too. Nil
    /// where the service can't say.
    var choices: @MainActor @Sendable (MediaRequest) async -> MediaRequestChoices? = { _ in nil }
    /// Changes where a pending request goes once it's approved, before it's approved, and says whether it
    /// did: not once someone else has approved or declined it.
    var edit: @MainActor @Sendable (MediaRequest, MovieRequestOptions) async throws -> Bool = { _, _ in false }
    /// The page below a request's card, as a title's beyond the server has below its card, its card
    /// keeping the request's identity. Nil where there's none, as without a service to describe it.
    var makePage: @MainActor @Sendable (MediaCardViewModel) -> MediaDetailViewModel? = { _ in nil }
    /// Where what the requests ask for has its images.
    var images: any MediaImageResolver
    /// What the service last said of what's asked for, and the logos its answers leave out, which a
    /// card finds on TMDb (`MediaRequestUpdates.logo(for:)`). Nil for a service with neither.
    var updates: MediaRequestUpdates? = nil
}

extension MovieRequests {
    /// The profile's requests in Seerr, as the Requests section asks for them.
    var managing: MediaRequestService {
        MediaRequestService(
            signIn: { [self] in availableSession.map { "\($0.user.id)@\($0.server.url.absoluteString)" } },
            canManageRequests: { [self] in try await canManageRequests() },
            requests: { [self] in try await requests(withStatus: $0, startingAt: $1, limit: $2) },
            status: { [self] in try await status(of: $0) },
            approve: { [self] in try await approve($0) },
            decline: { [self] in try await decline($0) },
            choices: { [self] in await approvalChoices(for: $0) },
            edit: { [self] in try await edit($0, options: $1) },
            makePage: { [self] in page(for: $0, userDataUpdates: nil, keepsCardIdentity: true) },
            images: images,
            updates: updates
        )
    }
}
