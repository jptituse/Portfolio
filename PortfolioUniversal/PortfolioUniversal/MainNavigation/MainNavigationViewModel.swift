import Observation
import PortfolioShared
import PortfolioSharedPlaybackEngine
import PortfolioSharedUI
import SwiftUI

/// The open profile's main UI: which section shows, the pages pushed onto each, the sections' own view
/// models, and the player.
@MainActor
@Observable
final class MainNavigationViewModel {
    var selection: MainSection = .home {
        didSet {
            if selection != oldValue { currentProfile.trailers.stop() }
        }
    }

    /// The pages pushed onto each section, by section.
    var paths: [MainSection: [Page]] = [:]
    /// Whether Settings shows over the main UI, as iPhone and iPad open it from the profile's menu.
    var isShowingSettings = false
    /// Whether the system offers a sidebar on iPhone or iPad (iOS 27's `isTabViewSidebarAvailable`, as
    /// a section's page reads it), which outlines an iPhone's tabs' symbols (`MainSectionLabel`).
    var isSidebarAvailable = false
    /// The player that's up.
    var player: PlayerPresentation?
    /// Whether the player is up, from the moment Play is pressed until it has gone.
    private(set) var isPlayerUp = false
    /// How many times Search's field has been asked to take focus: each time Search is gone to, as ⌘F
    /// does (`show(_:)`).
    private(set) var searchFieldRequests = 0

    let currentProfile: CurrentProfileViewModel
    let libraries: LibrariesViewModel
    let requests: MediaRequestsViewModel?
    let home: HomeViewModel
    let search: SearchViewModel
    /// What Search shows before anything's typed.
    let searchBrowse: SearchBrowseViewModel
    let discover: LibraryViewModel
    let settings: SettingsViewModel

    @ObservationIgnored private let makePlaybackEngine: () throws -> any PlaybackEngine
    @ObservationIgnored private let seerrIsAvailable: () -> Bool
    @ObservationIgnored private var showDetailsOnClose: (() -> Void)?
    @ObservationIgnored private var isFindingEpisode = false

    init(
        currentProfile: CurrentProfileViewModel,
        playbackEngine: (name: String, version: String),
        makePlaybackEngine: @escaping () throws -> any PlaybackEngine
    ) {
        self.currentProfile = currentProfile
        self.makePlaybackEngine = makePlaybackEngine
        #if DEBUG
        // UI tests of the sample row of recommendations ask for a Seerr made believe, as on the TV.
        if ProcessInfo.processInfo.environment["PORTFOLIO_SAMPLE_REQUESTS"] != nil { currentProfile.movieRequests.useSampleRequests() }
        #endif
        libraries = currentProfile.makeLibrariesViewModel()
        requests = Self.makeRequests(for: currentProfile)
        home = currentProfile.makeHomeViewModel()
        search = Self.makeSearch(for: currentProfile)
        searchBrowse = currentProfile.makeSearchBrowseViewModel()
        discover = Self.makeDiscover(for: currentProfile)
        settings = currentProfile.makeSettingsViewModel(engine: playbackEngine)
        seerrIsAvailable = Self.seerrIsAvailable(to: currentProfile)
    }

    // MARK: Sections

    /// The libraries, standard kinds first, then those on their own.
    var librarySections: [MainSection] {
        (libraries.standard + libraries.special).map(MainSection.library)
    }

    /// Whether Discover is listed: while Seerr is available to the profile.
    var listsDiscover: Bool {
        seerrIsAvailable()
    }

    /// Whether Requests is listed: for a profile who manages requests in Seerr.
    var listsRequests: Bool {
        requests?.isListed ?? false
    }

    /// The sections the Go menu numbers ⌘1 onward, in the sidebar's order: Home, the libraries, then
    /// Discover and Requests while they're listed. Search has ⌘F.
    var numberedSections: [MainSection] {
        [.home] + librarySections + (listsDiscover ? [.discover] : []) + (listsRequests ? [.requests] : [])
    }

    /// Whether the section showing has a page to go back from.
    var canGoBack: Bool {
        !paths[selection, default: []].isEmpty
    }

    /// Goes back a page in the section showing, as its back button does.
    func goBack() {
        guard canGoBack else { return }
        paths[selection]?.removeLast()
    }

    /// Called as Discover's or Requests' listing changes: a section that has gone gives way to Home.
    func listingChanged() {
        if selection == .discover, !listsDiscover { selection = .home }
        if selection == .requests, !listsRequests { selection = .home }
    }

    /// The pages pushed onto `section`.
    func path(for section: MainSection) -> Binding<[Page]> {
        Binding { [self] in
            paths[section, default: []]
        } set: { [self] path in
            paths[section] = path
        }
    }

    /// Goes to `section`, back to its top if it's showing already, as tapping a tab does. Going to Search
    /// puts focus in its field.
    func show(_ section: MainSection) {
        if selection == section {
            paths[section] = []
        } else {
            selection = section
        }
        if section == .search { searchFieldRequests += 1 }
    }

    // MARK: Pages

    /// Opens the page of the item `card` shows, in `section`: an item on the server's own, else a title
    /// beyond it's, from Seerr, with its Request.
    func open(_ card: MediaCardViewModel, in section: MainSection) {
        currentProfile.trailers.stop()
        currentProfile.prepareDetails(for: card)
        let page: Page = if card.item.isOnServer {
            .item(currentProfile.makeDetail(for: card, listsEpisodes: card.item.kind != .episode))
        } else {
            .request(currentProfile.makeMovieRequest(for: card))
        }
        paths[section, default: []].append(page)
    }

    /// Opens someone's page in `section`.
    func open(_ person: Person, in section: MainSection) {
        currentProfile.trailers.stop()
        paths[section, default: []].append(.person(currentProfile.makePersonDetail(for: person)))
    }

    /// Opens the movies and shows in `genre`, from Search's browsing.
    func open(_ genre: Genre) {
        paths[.search, default: []].append(.genre(searchBrowse.makeGenreViewModel(for: genre)))
    }

    /// Opens a request's card and page to review, in Requests.
    func openReview(of request: MediaRequest) {
        guard let requests else { return }
        paths[.requests, default: []].append(.review(requests.openReview(of: request)))
    }

    // MARK: Playing

    /// Plays `item` from `start`: a show's next episode, as on the TV. `showDetails` runs as the player
    /// closes.
    func play(_ item: MediaItem, from start: PlaybackStart, showDetails: (() -> Void)? = nil) {
        guard item.isOnServer else { return }
        guard item.kind == .series else {
            present(item, from: start, showDetails: showDetails)
            return
        }
        guard !isFindingEpisode else { return }
        isFindingEpisode = true
        Task {
            let next = await currentProfile.nextEpisode(ofShow: item)
            isFindingEpisode = false
            if let next { present(next.episode, from: start == .beginning ? .beginning : next.start, showDetails: showDetails) }
        }
    }

    private func present(_ item: MediaItem, from start: PlaybackStart, showDetails: (() -> Void)?) {
        showDetailsOnClose = showDetails
        currentProfile.trailers.stop()
        currentProfile.trailers.isHeld = true
        isPlayerUp = true
        let player = currentProfile.makePlayer(for: item, from: start, makeEngine: makePlaybackEngine)
        currentProfile.remoteControl.follow(player, playing: item)
        self.player = PlayerPresentation(player: player)
    }

    /// Up Next's successor takes the player's place, in the same presentation.
    func playNext(_ successor: PlayerViewModel.Successor) {
        guard let presentation = player, presentation.player !== successor.player else { return }
        currentProfile.remoteControl.follow(successor.player, playing: successor.episode)
        player = PlayerPresentation(id: presentation.id, player: successor.player, fadesIn: true)
    }

    /// Plays what remote control asks for, as on the TV.
    func play(asked request: RemoteControlViewModel.PlayRequest) {
        switch currentProfile.remoteControl.handling(of: request, isPlayerUp: isPlayerUp, isCovered: isShowingSettings) {
        case .play:
            play(request.item, from: request.start)
        case .playOnceThePlayerHasGone:
            if let presentation = player {
                presentation.player.close()
                closePlayer()
            }
        case .ignore:
            break
        }
    }

    /// Takes the player down, once it has stopped.
    func closePlayer() {
        player = nil
        let showDetails = showDetailsOnClose
        showDetailsOnClose = nil
        showDetails?()
    }

    /// Called once the player has gone from the screen.
    func playerDidClose() {
        isPlayerUp = false
        currentProfile.trailers.isHeld = false
        home.somethingPlayed()
        if let asked = currentProfile.remoteControl.takeWaitingPlay() {
            play(asked.item, from: asked.start)
        }
    }

    // MARK: Refreshing

    /// Loads what shows again, as ⌘R asks.
    func refresh() async {
        switch selection {
        case .home: await home.load()
        case .search: search.refresh()
        case .library(let scope): await libraries.viewModel(for: scope).load()
        case .discover: await discover.load()
        case .requests: await requests?.load()
        default: break
        }
    }

    // MARK: Making

    private static func seerrIsAvailable(to currentProfile: CurrentProfileViewModel) -> () -> Bool {
        #if DEBUG
        if showsSampleDiscover { return { true } }
        #endif
        return { [movieRequests = currentProfile.movieRequests] in movieRequests.isAvailable }
    }

    private static func makeDiscover(for currentProfile: CurrentProfileViewModel) -> LibraryViewModel {
        #if DEBUG
        if showsSampleDiscover { return .sampleDiscover() }
        #endif
        return currentProfile.makeDiscoverViewModel()
    }

    private static func makeSearch(for currentProfile: CurrentProfileViewModel) -> SearchViewModel {
        #if DEBUG
        if ProcessInfo.processInfo.environment["PORTFOLIO_SAMPLE_SEERR_SEARCH"] != nil { return currentProfile.makeSampleSeerrSearchViewModel() }
        #endif
        return currentProfile.makeSearchViewModel()
    }

    private static func makeRequests(for currentProfile: CurrentProfileViewModel) -> MediaRequestsViewModel {
        #if DEBUG
        if ProcessInfo.processInfo.environment["PORTFOLIO_SAMPLE_MEDIA_REQUESTS"] != nil { return .sample() }
        #endif
        return currentProfile.makeMediaRequestsViewModel()
    }

    #if DEBUG
    private static let showsSampleDiscover = ProcessInfo.processInfo.environment["PORTFOLIO_SAMPLE_DISCOVER"] != nil
    #endif
}
