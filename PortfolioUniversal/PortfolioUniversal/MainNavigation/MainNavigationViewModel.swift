import Observation
import os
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
            guard selection != oldValue else { return }
            if let held = heldSelection {
                guard selection == held else {
                    putBack(held, over: selection)
                    return
                }
            } else {
                lastSelectionChange = (from: oldValue, at: .now)
            }
            currentProfile.trailers.stop()
        }
    }

    /// The section showing as the window started changing size, which stays while it changes
    /// (`windowSizeChanging()`).
    @ObservationIgnored private var heldSelection: MainSection?
    @ObservationIgnored private var selectionHold: Task<Void, Never>?
    /// The section showing before the last change, and when it changed.
    @ObservationIgnored private var lastSelectionChange: (from: MainSection, at: ContinuousClock.Instant)?

    /// The pages pushed onto each section, by section.
    var paths: [MainSection: [Page]] = [:] {
        didSet {
            let pushed = Set(paths.values.joined())
            arrivals = arrivals.filter { pushed.contains($0.key) }
            zoomSources = zoomSources.filter { pushed.contains($0.key) }
        }
    }
    /// The posters the pages opened from them grow out of (`zoomSource(of:)`).
    @ObservationIgnored private var zoomSources: [Page: ObjectIdentifier] = [:]
    /// The pages that came in over the art they were opened from, without the slide, and how
    /// (`arrival(of:)`).
    @ObservationIgnored private var arrivals: [Page: PageArrival] = [:]
    /// The pages going back to the art they came in over, until each has gone (`goBack(from:in:)`).
    private(set) var leavingPages: Set<Page> = []
    /// Whether Settings shows over the main UI, as iPhone and iPad open it from the profile's menu.
    var isShowingSettings = false
    /// Whether the system offers a sidebar on iPhone or iPad (iOS 27's `isTabViewSidebarAvailable`, as
    /// a section's page reads it), which outlines an iPhone's tabs' symbols (`MainSectionLabel`).
    var isSidebarAvailable = false
    /// The player that's up.
    var player: PlayerPresentation?
    /// Whether the player is up, from the moment Play is pressed until it has gone.
    private(set) var isPlayerUp = false
    /// The player playing on in Picture in Picture's window, its view gone, from the moment the window
    /// has opened until it has closed.
    private(set) var pictureInPicturePlayer: PlayerViewModel?
    /// Whether Search's field has been asked to take focus and hasn't yet: each time Search is gone to, as
    /// ⌘F does (`show(_:)`). Its view answers it and clears it, here rather than in the view's state, so
    /// a view built again, as the tab view may build its tabs as the window changes size, doesn't answer
    /// it again: a search tab's field taking focus selects the search tab.
    var isSearchFieldRequested = false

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
    /// Follows the player in Picture in Picture's window to its end, or another app stopping it.
    @ObservationIgnored private var followingPictureInPicture: Task<Void, Never>?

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

    /// The window is changing size, as an iPhone Duo opens or closes or a device turns: the section
    /// showing stays until a moment after the last change (`Metrics.selectionHoldSpan`), and one the
    /// system chooses meanwhile, which nobody pressed, is put back (the owner's ask: an iPhone Duo opened
    /// "from any tab it always takes me to the search tab"). One chosen moments before the change began
    /// (`Metrics.selectionLead`) is put back too, as the window's own change may be heard after the
    /// system's choice. What chose Search wasn't seen: the simulator can't open a Duo from the command
    /// line, and neither turning an iPhone nor widening a window did it.
    func windowSizeChanging() {
        if heldSelection == nil {
            if let change = lastSelectionChange, .now - change.at < Metrics.selectionLead {
                heldSelection = change.from
                putBack(change.from, over: selection)
            } else {
                heldSelection = selection
            }
        }
        selectionHold?.cancel()
        selectionHold = Task { @MainActor [weak self] in
            try? await Task.sleep(for: Metrics.selectionHoldSpan)
            guard !Task.isCancelled else { return }
            self?.heldSelection = nil
        }
    }

    /// Shows `held` again in place of `chosen`, once the tab view has drawn `chosen`, so it hears of
    /// the change back.
    private func putBack(_ held: MainSection, over chosen: MainSection) {
        guard held != chosen else { return }
        Self.logger.debug("Put back \(String(describing: held), privacy: .public) over \(String(describing: chosen), privacy: .public), chosen as the window changed size")
        Task { @MainActor [weak self] in
            guard let self, selection != held else { return }
            selection = held
        }
    }

    private static let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Portfolio", category: "MainNavigation")

    /// Goes back a page in the section showing, as its back button does.
    func goBack() {
        goBack(in: selection)
    }

    /// Goes back a page in `section`: one come in over the art it was opened from goes back to it as it
    /// came (`goBack(from:in:)`), so ⌘[ and a Mac's back button go back as an iPhone's back button does.
    func goBack(in section: MainSection) {
        guard let page = paths[section]?.last else { return }
        if arrivals[page] != nil {
            goBack(from: page, in: section)
        } else {
            paths[section]?.removeLast()
        }
    }

    /// Called as Discover's or Requests' listing changes: a section that has gone gives way to Home.
    func listingChanged() {
        if selection == .discover, !listsDiscover { selection = .home }
        if selection == .requests, !listsRequests { selection = .home }
    }

    /// Goes to `section`, back to its top if it's showing already, as tapping a tab does. Going to Search
    /// puts focus in its field.
    func show(_ section: MainSection) {
        if selection == section {
            paths[section] = []
        } else {
            selection = section
        }
        if section == .search { isSearchFieldRequested = true }
    }

    // MARK: Pages

    /// Opens the page of the item `card` shows, in `section`: an item on the server's own, else a title
    /// beyond it's, from Seerr, with its Request. Opened `fromTop`, it's the section's only page; one
    /// with an `arrival` comes in over what opened it rather than sliding in (`arrival(of:)`), and one
    /// opened from `card`'s poster, `growsOutOfPoster`, grows out of it (`zoomSource(of:)`).
    func open(_ card: MediaCardViewModel, in section: MainSection, fromTop: Bool = false, arrival: PageArrival? = nil, growsOutOfPoster: Bool = false) {
        currentProfile.trailers.stop()
        currentProfile.prepareDetails(for: card)
        let page: Page = if card.item.isOnServer {
            .item(currentProfile.makeDetail(for: card, listsEpisodes: card.item.kind != .episode))
        } else {
            .request(currentProfile.makeMovieRequest(for: card))
        }
        // Without the slide (`SectionStack`, `PageStack`): the page's art lands where the banner's is,
        // and the rest fades in.
        if let arrival {
            arrivals[page] = arrival
        } else if growsOutOfPoster {
            #if os(iOS)
            zoomSources[page] = ObjectIdentifier(card)
            #endif
        }
        show(page, in: section, fromTop: fromTop)
    }

    /// The poster `page` grows out of, opened from it, as its card's (`View.pageZoomSource(_:cornerRadius:)`),
    /// if it was: on iPhone and iPad.
    func zoomSource(of page: Page) -> ObjectIdentifier? {
        zoomSources[page]
    }

    /// How `page` came in over the page under it without sliding, if it did: an item's page opened from
    /// Home's banner, whose backdrop is the very art the banner shows, at its very place
    /// (`PageSpace.backdropHeight`), so the art stays where it is as the page comes in, its details
    /// moving down from where the banner's were and the rest of the page fading in over it
    /// (`View.pageTransition(_:)`; the owner's asks: "persist the backdrop when opening a detail view
    /// from the banner in iOS? it's a bit weird that we push in the same image", then "animate the
    /// description block moving down instead of fading the same block in/out"). Its back button, and ⌘[,
    /// go back as it came (`goBack(in:)`); swiped back on iPhone and iPad, it slides out as any page.
    func arrival(of page: Page) -> PageArrival? {
        arrivals[page]
    }

    /// Goes back from `page`, come in over the art it was opened from, as it came (the owner's ask: "we
    /// should also crossfade if we are dismissing from a detail view to the hero banner and match them
    /// backwards"): all but its art fades out over it, its details moving back up to where the banner's
    /// are (`pageIsLeaving`), and once they're there (`PageArrival.departure`), it goes without the slide
    /// (`SectionStack`, `PageStack`), showing the banner, the very art at the very place. From its back
    /// button and ⌘[ (`goBack(in:)`); swiped back, it slides out as any page.
    func goBack(from page: Page, in section: MainSection) {
        guard arrivals[page] != nil, !leavingPages.contains(page) else { return }
        leavingPages.insert(page)
        Task { [weak self] in
            try? await Task.sleep(for: PageArrival.departure)
            guard let self, leavingPages.contains(page) else { return }
            guard paths[section]?.last == page else {
                leavingPages.remove(page)
                return
            }
            paths[section]?.removeLast()
        }
    }

    /// `page` has gone back to the art it came in over.
    func left(_ page: Page) {
        leavingPages.remove(page)
    }

    /// Opens someone's page in `section`.
    func open(_ person: Person, in section: MainSection, fromTop: Bool = false) {
        currentProfile.trailers.stop()
        show(.person(currentProfile.makePersonDetail(for: person)), in: section, fromTop: fromTop)
    }

    /// Opens the movies and shows in `genre`, from Search's browsing, at its top.
    func open(_ genre: Genre) {
        show(.genre(searchBrowse.makeGenreViewModel(for: genre)), in: .search, fromTop: true)
    }

    /// Opens a request's card and page to review, in Requests.
    func openReview(of request: MediaRequest, fromTop: Bool = false) {
        guard let requests else { return }
        show(.review(requests.openReview(of: request)), in: .requests, fromTop: fromTop)
    }

    /// Shows `page` over the page it was opened from, so Back goes back there, or, opened from the section's
    /// top, as its only page, so Back goes back to the top. Whatever the section had is stale then: its
    /// top shows, so nothing's over it. Pages opened one after another from Search, each from its top,
    /// piled up, so Back went through every one opened before getting back to Search (the owner saw it):
    /// something had shown Search's top again without its pages being taken off, which wasn't found.
    private func show(_ page: Page, in section: MainSection, fromTop: Bool) {
        if fromTop {
            paths[section] = [page]
        } else {
            paths[section, default: []].append(page)
        }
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

    /// Plays `item` in a player of its own, in place of one playing in Picture in Picture's window.
    private func present(_ item: MediaItem, from start: PlaybackStart, showDetails: (() -> Void)?) {
        closePictureInPicture()
        showDetailsOnClose = showDetails
        currentProfile.trailers.stop()
        currentProfile.trailers.isHeld = true
        isPlayerUp = true
        let player = currentProfile.makePlayer(for: item, from: start, makeEngine: makePlaybackEngine)
        currentProfile.remoteControl.follow(player, playing: item)
        followPictureInPicture(of: player)
        self.player = PlayerPresentation(player: player)
    }

    /// Up Next's successor takes the player's place, in the same presentation.
    func playNext(_ successor: PlayerViewModel.Successor) {
        guard let presentation = player, presentation.player !== successor.player else { return }
        currentProfile.remoteControl.follow(successor.player, playing: successor.episode)
        followPictureInPicture(of: successor.player)
        player = PlayerPresentation(id: presentation.id, player: successor.player, fadesIn: true)
    }

    /// Whether trailers wait: while the player is up, or plays on in Picture in Picture's window.
    var holdsTrailers: Bool {
        isPlayerUp || pictureInPicturePlayer != nil
    }

    // MARK: Picture in Picture

    /// Has `player` go into Picture in Picture's window, and back: as the window opens, the player
    /// goes from the screen without closing, as the system's player goes, so the app can be browsed
    /// while it plays on (`pictureInPicturePlayer`), its detail view showing as it would as the player
    /// closes; the window asking for it back shows it again; and the window closing otherwise closes
    /// it, as does playback ending there, or another app stopping it. Up Next doesn't move on in the
    /// window, whose thumbnail isn't there to show: the episode plays to its end (mine). Up Next's
    /// successor shares its engine, and the window with it, so it takes this over too (`playNext(_:)`).
    private func followPictureInPicture(of player: PlayerViewModel) {
        guard let pictureInPicture = player.pictureInPicture else { return }
        pictureInPicture.onStart = { [weak self, weak player] in
            guard let self, let player, self.player?.player === player else { return }
            pictureInPicturePlayer = player
            followEnd(inPictureInPicture: player)
            closePlayer()
        }
        pictureInPicture.onRestore = { [weak self, weak player] in
            guard let self, let player, pictureInPicturePlayer === player, self.player == nil else { return }
            isPlayerUp = true
            self.player = PlayerPresentation(player: player)
        }
        pictureInPicture.onStop = { [weak self, weak player] restored in
            guard let self, let player, pictureInPicturePlayer === player else { return }
            if restored {
                followingPictureInPicture?.cancel()
                pictureInPicturePlayer = nil
            } else {
                endPictureInPicture()
            }
        }
    }

    /// Ends Picture in Picture as playback ends in its window, or another app stops it, as the player's
    /// own view closes it then.
    private func followEnd(inPictureInPicture player: PlayerViewModel) {
        followingPictureInPicture?.cancel()
        let endings = Observations { @MainActor [weak player] in
            player.map { $0.hasEnded || $0.isStopRequested } ?? false
        }
        followingPictureInPicture = Task { [weak self] in
            for await ends in endings where ends {
                self?.endPictureInPicture()
                return
            }
        }
    }

    /// Closes the player in Picture in Picture's window, the window with it, then goes on as the player
    /// closing does. Not while it's on its way back to the screen.
    private func endPictureInPicture() {
        guard let player = pictureInPicturePlayer, self.player?.player !== player else { return }
        closePictureInPicture()
        playerDidClose()
    }

    /// Closes the player in Picture in Picture's window, if any: it stops, closing the window.
    private func closePictureInPicture() {
        guard let player = pictureInPicturePlayer else { return }
        followingPictureInPicture?.cancel()
        pictureInPicturePlayer = nil
        player.close()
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

    /// Called once the player has gone from the screen. Gone into Picture in Picture's window, it plays
    /// on there, and has yet to close.
    func playerDidClose() {
        isPlayerUp = false
        guard pictureInPicturePlayer == nil else { return }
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

extension MainNavigationViewModel {
    /// Mine.
    enum Metrics {
        /// How long after the window last changed size the section showing stays, as a turn takes about
        /// half a second.
        static let selectionHoldSpan = Duration.seconds(1)
        /// How long before the window starts changing size a section chosen counts as the system's.
        static let selectionLead = Duration.milliseconds(300)
    }
}
