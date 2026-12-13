import Observation
import PortfolioShared
import PortfolioSharedUI
import SwiftUI

/// The sidebar's sections, which one is on screen, whether the sidebar is showing, and the item pages
/// and people's pages open over the section.
///
/// The sidebar lists Search and Home, then an entry for each standard kind of library the profile
/// has (Movies, TV Shows and so on), then a separator, then libraries on their own, Discover while Seerr
/// is available to the profile, Requests for a profile who can manage them in Seerr, and Settings last.
@MainActor
@Observable
final class MainNavigationViewModel {
    /// Starts hidden, so the app opens with focus on the content rather than on the sidebar.
    var columnVisibility: NavigationSplitViewVisibility = .detailOnly

    /// The section chosen in the sidebar. Home to start, not the sidebar's first section, Search.
    var selection: MainSection? = .home {
        didSet {
            if let selection, !openedSections.contains(selection) { openedSections.append(selection) }
            // Pages show over whichever section is on screen: one left up stayed over the section chosen.
            if selection != oldValue { leavePages() }
        }
    }

    let libraries: LibrariesViewModel
    /// Everyone's requests in Seerr, listed while the profile can manage them there.
    let requests: MediaRequestsViewModel?

    /// The sections opened so far, in the order they were.
    private var openedSections: [MainSection] = [.home]
    /// Whether Seerr is available to the profile, signed in and on, for the sidebar to list Discover.
    /// Read as the sidebar is drawn, so it follows the sign-in and Settings as they change.
    @ObservationIgnored private let seerrIsAvailable: () -> Bool

    init(libraries: LibrariesViewModel, seerrIsAvailable: @escaping () -> Bool = { false }, requests: MediaRequestsViewModel? = nil) {
        self.libraries = libraries
        self.seerrIsAvailable = seerrIsAvailable
        self.requests = requests
    }

    /// The sections above the separator: Search, Home, and the standard kinds of library.
    var mainSections: [MainSection] {
        [.search, .home] + libraries.standard.map(MainSection.library)
    }

    /// The sections below the separator: libraries on their own, Discover while it's listed, Requests
    /// while the profile can manage them, and Settings.
    var otherSections: [MainSection] {
        libraries.special.map(MainSection.library)
            + (listsDiscover ? [.discover] : [])
            + (listsRequests ? [.requests] : [])
            + [.settings]
    }

    /// Whether the sidebar lists Discover: only while Seerr is available to the profile.
    var listsDiscover: Bool {
        seerrIsAvailable()
    }

    /// Discover was listed or stopped being, as Seerr was turned on or off for the profile, or the profile
    /// signed in to it or out. Gone, its view is let go of rather than kept alive hidden, and if it was
    /// showing, Home shows in its place.
    func discoverListingChanged() {
        guard !listsDiscover else { return }
        openedSections.removeAll { $0 == .discover }
        if selection == .discover { selection = .home }
    }

    /// Whether the sidebar lists Requests: while the profile can manage requests in Seerr.
    var listsRequests: Bool {
        requests?.isListed ?? false
    }

    /// Requests stopped being listed, such as once Seerr was turned off for the profile: showing, it gives
    /// way to Home, and it isn't kept, so it takes no focus and shows afresh if it's listed again.
    func requestsListingChanged() {
        guard !listsRequests else { return }
        openedSections.removeAll { $0 == .requests }
        if selection == .requests { selection = .home }
    }

    /// The sections to keep alive: each one opened so far, so moving between them keeps your place.
    var sectionsToKeep: [MainSection] {
        openedSections
    }

    /// The item pages over the section, the one showing last: one from a full-screen card, and one more
    /// for each similar item opened from a page, and a person's page for each person opened from a
    /// page's Cast & Crew or Search. The last may be built ahead and hidden, for the full-screen card
    /// showing, or the person focus rests on, so opening it only reveals it: built as it opened, it held
    /// up the scroll.
    private(set) var detailPages: [DetailPage] = []

    /// An item's page or a person's, and how to give focus back to what it opens from.
    struct DetailPage: Identifiable {
        let content: Content
        /// For a movie beyond the server, which Seerr suggested, its full-screen card's Request, which the
        /// page offers at its top too, and whose page it is.
        var request: MovieRequestViewModel?
        /// For a request in Requests, its review, whose Approve and Decline the page offers at its top,
        /// and whose page it is.
        var review: MediaRequestReviewViewModel?
        /// Whether it's showing, rather than built ahead, hidden.
        var isRevealed = false
        /// The card's action that had focus as it opened, which the page's starts on.
        var openedFrom: MediaDetailAction?
        /// Where it opened: on its first row, at its facts, or at its top, with no card under it.
        var destination = MediaDetailDestination.sections
        var returnFocus: ((MediaDetailAction?) -> Void)?
        /// How much it shows: a page with no card under it fades in and out over what's there, and stays
        /// in place as it fades out (`isLeaving`).
        var opacity = 1.0
        var isLeaving = false

        /// What a page shows: an item, below its full-screen card, or a person.
        enum Content {
            case item(MediaDetailViewModel)
            case person(PersonDetailViewModel)
        }

        init(viewModel: MediaDetailViewModel, destination: MediaDetailDestination, request: MovieRequestViewModel? = nil, review: MediaRequestReviewViewModel? = nil) {
            content = .item(viewModel)
            self.destination = destination
            self.request = request
            self.review = review
        }

        init(person: PersonDetailViewModel) {
            content = .person(person)
        }

        var id: UUID {
            switch content {
            case .item(let page): page.id
            case .person(let page): page.id
            }
        }

        /// An item's page, if it is one.
        var viewModel: MediaDetailViewModel? {
            if case .item(let page) = content { page } else { nil }
        }

        /// A person's page, if it is one.
        var person: PersonDetailViewModel? {
            if case .person(let page) = content { page } else { nil }
        }

        /// Whether it has no card under it, so it fades in and out over what's there: an episode's page,
        /// opened from its show's row, or a person's.
        var fadesOver: Bool {
            destination == .card || person != nil
        }
    }

    /// Whether a page shows over the section, which then takes no focus.
    var showsDetailPage: Bool {
        detailPages.contains(where: \.isRevealed)
    }

    /// Builds the page of `card`, hidden, to open at `destination`, unless it's built already: a
    /// full-screen card's, or an episode's in its show's row. One still fading out doesn't count: it's
    /// on its way out. A movie beyond the server, which Seerr suggested, has only the page its `request`
    /// has, from Seerr, and a request in Requests only its `review`'s: everything on an item's page comes
    /// from the server.
    func prepareDetails(
        of card: MediaCardViewModel,
        opensAt destination: MediaDetailDestination = .sections,
        request: MovieRequestViewModel? = nil,
        review: MediaRequestReviewViewModel? = nil,
        making makePage: () -> MediaDetailViewModel
    ) {
        let reviewPage = review?.card === card ? review?.page : nil
        guard card.item.isOnServer || request?.card === card || reviewPage != nil,
              !detailPages.contains(where: { $0.viewModel?.card === card && !$0.isLeaving }) else { return }
        // Pages built ahead for other cards; not one still fading out.
        if detailPages.contains(where: { !$0.isRevealed && !$0.isLeaving }) {
            detailPages.removeAll { !$0.isRevealed && !$0.isLeaving }
        }
        detailPages.append(DetailPage(viewModel: request?.page ?? reviewPage ?? makePage(), destination: destination, request: request, review: review))
    }

    /// Lets go of the page built ahead for `card`, which is no longer full screen. One fading out goes
    /// once it has: as another section is chosen, its card goes back onto its poster at once, under the
    /// page, and the page vanished.
    func discardDetails(of card: MediaCardViewModel) {
        let isBuilt = { (page: DetailPage) in page.viewModel?.card === card && !page.isRevealed && !page.isLeaving }
        // Only when there's one to let go of: removing nothing still tells everything that reads the
        // pages they've changed, and the whole of the main UI was built again as focus moved off each
        // person in Cast & Crew.
        guard detailPages.contains(where: isBuilt) else { return }
        detailPages.removeAll(where: isBuilt)
    }

    /// Shows the page of `card` over what's showing, building it if it isn't already, from the card
    /// whose actions `returnFocus` focuses: for a movie beyond the server, its `request`'s.
    func openDetails(
        of card: MediaCardViewModel,
        at destination: MediaDetailDestination,
        from action: MediaDetailAction?,
        request: MovieRequestViewModel? = nil,
        review: MediaRequestReviewViewModel? = nil,
        making makePage: () -> MediaDetailViewModel,
        returnFocus: @escaping (MediaDetailAction?) -> Void
    ) {
        prepareDetails(of: card, opensAt: destination, request: request, review: review, making: makePage)
        guard let index = detailPages.lastIndex(where: { $0.viewModel?.card === card && !$0.isLeaving }) else { return }
        detailPages[index].isRevealed = true
        detailPages[index].openedFrom = action
        detailPages[index].destination = destination
        detailPages[index].returnFocus = returnFocus
        if destination == .card { fadeIn(at: index) }
    }

    /// Builds `person`'s page, hidden, unless it's built already, while focus rests on them: in an item
    /// page's Cast & Crew, or among the people Search finds. A page of theirs showing further down
    /// doesn't count: one opened from a page over it is a page of its own.
    func preparePage(of person: Person, making makePage: () -> PersonDetailViewModel) {
        guard !detailPages.contains(where: { $0.isWaiting(for: person) }) else { return }
        // Pages built ahead for anything else; not one still fading out.
        if detailPages.contains(where: { !$0.isRevealed && !$0.isLeaving }) {
            detailPages.removeAll { !$0.isRevealed && !$0.isLeaving }
        }
        detailPages.append(DetailPage(person: makePage()))
    }

    /// Lets go of `person`'s page, built ahead, once focus has left them.
    func discardPage(of person: Person) {
        // Only when there's one to let go of, as with an item's page.
        guard detailPages.contains(where: { $0.isWaiting(for: person) }) else { return }
        detailPages.removeAll { $0.isWaiting(for: person) }
    }

    /// Shows `person`'s page over what's showing, building it if it isn't already. It fades in over
    /// what's there, and `returnFocus` puts focus back on them once it has gone.
    func openPage(of person: Person, making makePage: () -> PersonDetailViewModel, returnFocus: @escaping () -> Void) {
        preparePage(of: person, making: makePage)
        guard let index = detailPages.lastIndex(where: { $0.isWaiting(for: person) }) else { return }
        detailPages[index].isRevealed = true
        detailPages[index].returnFocus = { _ in returnFocus() }
        fadeIn(at: index)
    }

    /// With no card under it, a page fades in over what's there, from as faint as still takes focus.
    private func fadeIn(at index: Int) {
        detailPages[index].opacity = Self.faintest
        let page = detailPages[index].id
        Task { @MainActor in
            withAnimation(Self.fade) { setOpacity(1, of: page) }
        }
    }

    /// Hides `page`, back at its top, which its full-screen card looks just like, and gives that card's
    /// actions focus, on `action` if the page's had it. It stays built for the card's next Down. A page
    /// with no card under it, such as a person's, gives focus back to what opened it, and goes.
    func closeDetails(_ page: DetailPage.ID, focusing action: MediaDetailAction?) {
        guard let index = detailPages.firstIndex(where: { $0.id == page }) else { return }
        detailPages[index].isRevealed = false
        // In the same update, so tvOS doesn't pick something to focus itself first: it chose the card's
        // Play, which lit up for a moment on its way to the action that had focus.
        detailPages[index].returnFocus?(action)
        // With no card under it, it fades out over what's there, and goes: nothing reveals it again.
        if detailPages[index].fadesOver {
            detailPages[index].isLeaving = true
            withAnimation(Self.fade, completionCriteria: .removed) {
                setOpacity(0, of: page)
            } completion: { [weak self] in
                self?.detailPages.removeAll { $0.id == page && !$0.isRevealed }
            }
        }
    }

    /// Closes every page showing as another section is chosen in the sidebar, cross-fading from them to
    /// it: they take no focus from then on, so it goes into the section chosen, and fade out over it,
    /// then go. Nothing gets focus back: the section left puts what was open in it back at rest
    /// meanwhile, a full-screen card under a page included, so coming back shows it as it rests. Pages
    /// built ahead, hidden, stay for what they were built for.
    private func leavePages() {
        let leaving = detailPages.filter(\.isRevealed).map(\.id)
        guard !leaving.isEmpty else { return }
        for index in detailPages.indices where detailPages[index].isRevealed {
            detailPages[index].isRevealed = false
            detailPages[index].isLeaving = true
        }
        withAnimation(Self.fade, completionCriteria: .removed) {
            for page in leaving { setOpacity(0, of: page) }
        } completion: { [weak self] in
            self?.detailPages.removeAll { leaving.contains($0.id) && !$0.isRevealed }
        }
    }

    private func setOpacity(_ opacity: Double, of page: DetailPage.ID) {
        guard let index = detailPages.firstIndex(where: { $0.id == page }) else { return }
        detailPages[index].opacity = opacity
    }

    /// A page with no card under it fading in or out.
    private static var fade: Animation { .easeInOut(duration: 0.3) }
    /// The least a page shows as it fades in: one that starts out entirely transparent never takes
    /// focus.
    private static let faintest = 0.02
}

private extension MainNavigationViewModel.DetailPage {
    /// Whether it's `person`'s page, built ahead and waiting to open: neither showing nor fading out.
    func isWaiting(for person: Person) -> Bool {
        self.person?.person.id == person.id && !isRevealed && !isLeaving
    }
}
