import PortfolioShared
import PortfolioSharedUI
import SwiftUI

extension EnvironmentValues {
    /// Opens an item's, a title's or someone's page in the section showing.
    @Entry var openPage = OpenPageAction()
    /// Opens a request's card and page to review it, in Requests.
    @Entry var openReview = OpenReviewAction()
    /// Plays an item, a show's next episode for a show.
    @Entry var playItem = PlayItemAction()
    /// Marks an item watched or not, on the server, and wherever it shows.
    @Entry var markWatched = MarkWatchedAction()
    /// Asks ahead where an item plays from, so Play starts sooner.
    @Entry var preparePlayback = PreparePlaybackAction()
    /// Asks ahead for an item's details, people and items like it, as a card is about to show them.
    @Entry var prepareDetails = PrepareDetailsAction()
    /// Makes the Request of a title beyond the server, for its card's actions and its poster's plus.
    @Entry var makeRequest = MakeRequestAction()
    /// The profile's server's name, which Request names ("Request for Living Room").
    @Entry var requestsServerName = ""
}

/// Opens pages in the section showing (`MainNavigationViewModel.open`).
struct OpenPageAction {
    var openCard: @MainActor (MediaCardViewModel) -> Void = { _ in }
    var openPerson: @MainActor (Person) -> Void = { _ in }

    @MainActor func callAsFunction(_ card: MediaCardViewModel) {
        openCard(card)
    }

    @MainActor func callAsFunction(_ person: Person) {
        openPerson(person)
    }
}

/// Opens a request to review (`MainNavigationViewModel.openReview(of:)`).
struct OpenReviewAction {
    var open: @MainActor (MediaRequest) -> Void = { _ in }

    @MainActor func callAsFunction(_ request: MediaRequest) {
        open(request)
    }
}

/// Plays an item from where it should start (`MainNavigationViewModel.play`).
struct PlayItemAction {
    var play: @MainActor (MediaItem, PlaybackStart, (() -> Void)?) -> Void = { _, _, _ in }

    /// - Parameter showDetails: what to show as the player closes, such as the item's page.
    @MainActor func callAsFunction(_ item: MediaItem, from start: PlaybackStart, showDetails: (() -> Void)? = nil) {
        play(item, start, showDetails)
    }
}

/// `CurrentProfileViewModel.setWatched(_:_:)`.
struct MarkWatchedAction {
    var mark: @MainActor (Bool, MediaItem) async -> Void = { _, _ in }

    @MainActor func callAsFunction(_ isWatched: Bool, _ item: MediaItem) async {
        await mark(isWatched, item)
    }
}

/// `CurrentProfileViewModel.preparePlayback(of:)`.
struct PreparePlaybackAction {
    var prepare: @MainActor (MediaItem) -> Void = { _ in }

    @MainActor func callAsFunction(_ item: MediaItem) {
        prepare(item)
    }
}

/// `CurrentProfileViewModel.prepareDetails(for:)`.
struct PrepareDetailsAction {
    var prepare: @MainActor (MediaCardViewModel) -> Void = { _ in }

    @MainActor func callAsFunction(_ card: MediaCardViewModel) {
        prepare(card)
    }
}

/// `CurrentProfileViewModel.makeMovieRequest(for:)`.
struct MakeRequestAction {
    var make: (@MainActor (MediaCardViewModel) -> MovieRequestViewModel)?

    @MainActor func callAsFunction(_ card: MediaCardViewModel) -> MovieRequestViewModel? {
        make?(card)
    }
}

extension View {
    /// Hands a section's views what they act through: pages open in `section`.
    func profileActions(of navigation: MainNavigationViewModel, in section: MainSection) -> some View {
        let profile = navigation.currentProfile
        return environment(\.openPage, OpenPageAction(
            openCard: { navigation.open($0, in: section) },
            openPerson: { navigation.open($0, in: section) }
        ))
        .environment(\.openReview, OpenReviewAction { navigation.openReview(of: $0) })
        .environment(\.playItem, PlayItemAction { navigation.play($0, from: $1, showDetails: $2) })
        .environment(\.markWatched, MarkWatchedAction { await profile.setWatched($0, $1) })
        .environment(\.preparePlayback, PreparePlaybackAction { profile.preparePlayback(of: $0) })
        .environment(\.prepareDetails, PrepareDetailsAction { profile.prepareDetails(for: $0) })
        .environment(\.makeRequest, MakeRequestAction { profile.makeMovieRequest(for: $0) })
        .environment(\.requestsServerName, profile.serverName)
        .environment(\.trailerPreviews, profile.trailers)
        .environment(\.hidesSpoilers, profile.preferences?.hidesSpoilers ?? false)
        .environment(\.profilePreferences, profile.preferences)
    }
}
