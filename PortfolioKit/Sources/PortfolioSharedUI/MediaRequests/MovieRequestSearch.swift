import Foundation
import PortfolioShared

/// What Search asks of the request service, as the open profile: whether it's available to them, and what
/// it finds for what's typed: titles beyond the server, which they can request, and titles on the server
/// it found too. The profile's own is Seerr's, through their sign-in (`MovieRequests.searching`).
struct MovieRequestSearch: Sendable {
    /// What the service found for a term.
    struct Found: Equatable, Sendable {
        /// The titles beyond the server whose titles match, the best matches first, then the best rated
        /// (`SearchRanking`), marked as not on the server (`MediaItem.isOnServer`): only those that make
        /// Search's cut (`SearchRanking.makesTheCut(_:for:now:)`).
        var beyondServer: [MediaItem] = []
        /// The titles on the server it found, as the server has them, in the same order: those the
        /// server's own search may have missed, such as one TMDb knows by another title. None of them is
        /// among `beyondServer`.
        var onServer: [MediaItem] = []
    }

    /// Whether it finds anything for the profile: Seerr connected for their server, signed in, and on.
    /// Read while it's observed, so what it found goes once it isn't.
    var isAvailable: @MainActor @Sendable () -> Bool
    /// Starts finding what a search needs besides, such as what's on the server, without waiting for it.
    var prepare: @MainActor @Sendable () -> Void
    /// What it finds for a term.
    var find: @MainActor @Sendable (_ term: String) async throws -> Found
    /// Where the titles beyond the server have their images.
    var images: any MediaImageResolver
    /// Where asking for each title it finds has got to, as the service last said, which their posters show
    /// over what they were found with: requesting one from its card turns its poster to "Requested" in
    /// place. Without it, they show what they were found with.
    var updates: MediaRequestUpdates? = nil
    /// Of the titles beyond the server it found, those to show the profile now, such as without adult
    /// content while they hide it: read as they're shown, since what's found is kept, so changing that
    /// shows at once. Without it, all of them show.
    var shown: @MainActor @Sendable (_ titles: [MediaItem]) -> [MediaItem] = { $0 }
}

extension MovieRequests {
    /// The profile's titles beyond the server in Seerr, as Search asks for them.
    var searching: MovieRequestSearch {
        MovieRequestSearch(
            isAvailable: { [self] in isAvailable },
            prepare: { [self] in prepareSearch() },
            find: { [self] in try await titles(matching: $0) },
            images: images,
            updates: updates,
            shown: { [self] in withoutAdultContent($0) }
        )
    }
}
