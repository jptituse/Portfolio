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
    /// Finds subtitles for what's on the profile's server, or reports them through Seerr (#75).
    @Entry var subtitleFinding: SubtitleFinding?
}

/// Opens pages in the section showing (`MainNavigationViewModel.open`).
struct OpenPageAction {
    var openCard: @MainActor (MediaCardViewModel, _ arrival: PageArrival?, _ growsOutOfPoster: Bool) -> Void = { _, _, _ in }
    var openPerson: @MainActor (Person) -> Void = { _ in }
    /// Whether an item's page comes in over what opened it rather than sliding in, as from Home's
    /// banner, whose art the page's own backdrop is (`MainNavigationViewModel.arrival(of:)`).
    var crossFades = false

    @MainActor func callAsFunction(_ card: MediaCardViewModel) {
        openCard(card, crossFades ? PageArrival() : nil, false)
    }

    /// Opens `card`'s page from its poster, which the page grows out of (`View.pageZoomSource(_:cornerRadius:)`).
    @MainActor func callAsFunction(growingOutOf card: MediaCardViewModel) {
        openCard(card, crossFades ? PageArrival() : nil, !crossFades)
    }

    /// Opens `card`'s page, whose details, where it comes in over what opened it, move to their place
    /// from `detailsFrame`, where the same details were on the window.
    @MainActor func callAsFunction(_ card: MediaCardViewModel, detailsFrom detailsFrame: CGRect?) {
        openCard(card, crossFades ? PageArrival(detailsFrame: detailsFrame) : nil, false)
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
    /// Pages opened from here open in `section`, `fromTop` of it (as its only page) or over the page
    /// showing (`MainNavigationViewModel.show(_:in:fromTop:)`). Each section's top and each page it pushes
    /// have their own, rather than one handed down from around the stack, so neither depends on what a
    /// pushed page inherits.
    func opensPages(of navigation: MainNavigationViewModel, in section: MainSection, fromTop: Bool) -> some View {
        environment(\.openPage, OpenPageAction(
            openCard: { navigation.open($0, in: section, fromTop: fromTop, arrival: $1, growsOutOfPoster: $2) },
            openPerson: { navigation.open($0, in: section, fromTop: fromTop) }
        ))
        .environment(\.openReview, OpenReviewAction { navigation.openReview(of: $0, fromTop: fromTop) })
    }

    /// Hands a section's views what they act through: pages open in `section`, over the page showing,
    /// unless its top or a page says otherwise (`opensPages(of:in:fromTop:)`).
    func profileActions(of navigation: MainNavigationViewModel, in section: MainSection) -> some View {
        let profile = navigation.currentProfile
        return opensPages(of: navigation, in: section, fromTop: false)
        .environment(\.playItem, PlayItemAction { navigation.play($0, from: $1, showDetails: $2) })
        .environment(\.markWatched, MarkWatchedAction { await profile.setWatched($0, $1) })
        .environment(\.preparePlayback, PreparePlaybackAction { profile.preparePlayback(of: $0) })
        .environment(\.prepareDetails, PrepareDetailsAction { profile.prepareDetails(for: $0) })
        .environment(\.makeRequest, MakeRequestAction { profile.makeMovieRequest(for: $0) })
        .environment(\.requestsServerName, profile.serverName)
        .environment(\.subtitleFinding, profile.subtitles)
        .environment(\.trailerPreviews, profile.trailers)
        .environment(\.hidesSpoilers, profile.preferences?.hidesSpoilers ?? false)
        .environment(\.profilePreferences, profile.preferences)
    }
}
