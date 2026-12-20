import PortfolioShared
import PortfolioSharedUI
import SwiftUI

extension EnvironmentValues {
    /// Builds, opens and lets go of full-screen cards' pages and people's, over the section.
    @Entry var detailPages = DetailPagesAction()
    /// Asks for a card's details, so it shows its format badges and credits, and its page opens on them.
    @Entry var prepareDetails = PrepareDetailsAction()
    /// The open profile's own settings, such as its ratings.
    @Entry var profilePreferences: ProfilePreferences?
    /// Marks an item watched or not on the open profile's server.
    @Entry var markWatched = MarkWatchedAction()
    /// Finds subtitles for what's on the open profile's server, or reports them through Seerr (#75).
    @Entry var subtitleFinding: SubtitleFinding?
}

/// Marks an item watched or not on the open profile's server (#84), showing it everywhere at once. It's
/// equal for the same profile, so the views that read it don't update each time it's set.
struct MarkWatchedAction: Equatable {
    private let profile: CurrentProfileViewModel?

    init(_ profile: CurrentProfileViewModel? = nil) {
        self.profile = profile
    }

    /// Whether it can mark anything: not without a profile, as in previews and the sample rows.
    var isAvailable: Bool { profile != nil }

    @MainActor func callAsFunction(_ isWatched: Bool, _ item: MediaItem) {
        guard let profile else { return }
        Task { await profile.setWatched(isWatched, item) }
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.profile === rhs.profile
    }
}

/// Builds, opens and lets go of full-screen cards' pages and people's, over the section, from the open
/// profile's server. It's equal for the same profile, so the views that read it don't update each time
/// it's set.
struct DetailPagesAction: Equatable {
    private let navigation: MainNavigationViewModel?
    private let profile: CurrentProfileViewModel?

    init(navigation: MainNavigationViewModel? = nil, profile: CurrentProfileViewModel? = nil) {
        self.navigation = navigation
        self.profile = profile
    }

    /// Builds `card`'s page ahead, hidden, to open at `destination`: while it's full screen, or while
    /// focus rests on an episode in its show's row. A movie beyond the server's is its `request`'s, and a
    /// request's, in Requests, its `review`'s.
    @MainActor func prepare(
        _ card: MediaCardViewModel,
        opensAt destination: MediaDetailDestination = .sections,
        request: MovieRequestViewModel? = nil,
        review: MediaRequestReviewViewModel? = nil
    ) {
        guard let navigation, let profile else { return }
        navigation.prepareDetails(of: card, opensAt: destination, request: request, review: review) {
            profile.makeDetail(for: card, listsEpisodes: destination != .card)
        }
    }

    /// The full-screen card of a movie beyond the server, which Seerr suggested: its Request, and its
    /// page from Seerr. Nil where there's no profile, as in previews.
    @MainActor func makeRequest(for card: MediaCardViewModel) -> MovieRequestViewModel? {
        profile?.makeMovieRequest(for: card)
    }

    /// Lets go of `card`'s page, built ahead, once it's no longer full screen or focus has left it in
    /// its show's row.
    @MainActor func discard(_ card: MediaCardViewModel) {
        navigation?.discardDetails(of: card)
    }

    /// Shows `card`'s page, at `destination`.
    ///
    /// - Parameters:
    ///   - action: the card's action that has focus, which the page's starts on.
    ///   - request: for a movie beyond the server, its card's Request, whose page it shows.
    ///   - review: for a request in Requests, its review, whose page it shows.
    ///   - returnFocus: gives focus back to the card's actions once the page has gone, to the action the
    ///     page's had, if any.
    @MainActor func open(
        _ card: MediaCardViewModel,
        at destination: MediaDetailDestination,
        from action: MediaDetailAction?,
        request: MovieRequestViewModel? = nil,
        review: MediaRequestReviewViewModel? = nil,
        returnFocus: @escaping (MediaDetailAction?) -> Void
    ) {
        guard let navigation, let profile else { return }
        // An episode's own page, opened from its show's list of episodes, doesn't list them again.
        navigation.openDetails(
            of: card,
            at: destination,
            from: action,
            request: request,
            review: review,
            making: { profile.makeDetail(for: card, listsEpisodes: destination != .card) },
            returnFocus: returnFocus
        )
    }

    /// Builds `person`'s page ahead, hidden, once focus has rested on them: in an item page's Cast &
    /// Crew, or among the people Search finds.
    @MainActor func prepare(_ person: Person) {
        guard let navigation, let profile else { return }
        navigation.preparePage(of: person) { profile.makePersonDetail(for: person) }
    }

    /// Lets go of `person`'s page, built ahead, once focus has left them.
    @MainActor func discard(_ person: Person) {
        navigation?.discardPage(of: person)
    }

    /// Shows `person`'s page over what's showing, fading in over it.
    ///
    /// - Parameter returnFocus: puts focus back on them once their page has gone.
    @MainActor func open(_ person: Person, returnFocus: @escaping () -> Void) {
        guard let navigation, let profile else { return }
        navigation.openPage(of: person, making: { profile.makePersonDetail(for: person) }, returnFocus: returnFocus)
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.navigation === rhs.navigation && lhs.profile === rhs.profile
    }
}

/// Asks the open profile's server for a card's details. It's equal for the same profile.
struct PrepareDetailsAction: Equatable {
    private let profile: CurrentProfileViewModel?

    init(_ profile: CurrentProfileViewModel? = nil) {
        self.profile = profile
    }

    @MainActor func callAsFunction(_ card: MediaCardViewModel) {
        profile?.prepareDetails(for: card)
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.profile === rhs.profile
    }
}
