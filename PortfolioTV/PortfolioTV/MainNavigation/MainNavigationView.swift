import PortfolioShared
import PortfolioSharedPlaybackEngine
import PortfolioSharedUI
import SwiftUI
import UIKit

/// The open profile's app: a full-height sidebar, with the profile at the top and the top-level
/// sections below, over the section on screen. The profile's libraries join the sidebar once they've
/// loaded: one entry per standard kind, then, below a separator, libraries on their own, Discover,
/// Requests and Settings. The app opens with the sidebar hidden and focus on the content. Discover,
/// movies beyond the server from Seerr, laid out as a library, is listed while Seerr is available to the
/// profile, and Requests, everyone's requests in Seerr to approve and decline, while the profile can
/// manage them there. Left or Menu brings the sidebar in over the content, and moving back into the
/// content dismisses it. Each section has its own navigation stack, so moving between sections keeps your
/// place in each. Play anywhere plays full screen over all of it.
///
/// Other apps and the server's dashboard can control it as well (`RemoteControlViewModel`), from when
/// it shows: what they ask to play plays the same way, in place of whatever's playing, and their
/// messages show over everything, the player included.
///
/// As an episode ends and Up Next moves on to the next, the next episode's player takes the place of the
/// one before in the same full-screen cover (`PlayerPresentation`), which stays up.
struct MainNavigationView: View {
    let currentProfile: CurrentProfileViewModel
    /// Makes the engine each player plays in, of the app's choosing.
    let makePlaybackEngine: () throws -> any PlaybackEngine

    @State private var viewModel: MainNavigationViewModel
    @State private var home: HomeViewModel
    @State private var search: SearchViewModel
    @State private var settings: SettingsViewModel
    /// Discover, kept while the profile is open, even while the sidebar doesn't list it.
    @State private var discover: LibraryViewModel
    /// What's playing, while something is.
    @State private var player: PlayerPresentation?
    /// Shows what's playing's detail view behind the player as it closes, when it didn't open from there.
    @State private var showDetailsOnClose: (() -> Void)?
    /// Whether Play on a show is waiting for the server to say which episode is next, so a second press
    /// doesn't play it twice.
    @State private var isFindingEpisode = false
    /// Whether the player is up, from Play until it has gone.
    @State private var isPlayerUp = false
    @FocusState private var focusedSection: MainSection?
    @Environment(\.scenePhase) private var scenePhase

    /// - Parameters:
    ///   - playbackEngine: the playback engine's name and version, for Settings' About.
    ///   - makePreviewEngine: makes the engine trailers play in while browsing, one that never changes the
    ///     TV's mode. Without one, no trailers play.
    init(
        currentProfile: CurrentProfileViewModel,
        playbackEngine: (name: String, version: String),
        makePreviewEngine: TrailerPreviews.MakeEngine? = nil,
        makePlaybackEngine: @escaping () throws -> any PlaybackEngine
    ) {
        self.currentProfile = currentProfile
        self.makePlaybackEngine = makePlaybackEngine
        currentProfile.trailers.makeEngine = makePreviewEngine
        _viewModel = State(initialValue: MainNavigationViewModel(
            libraries: currentProfile.makeLibrariesViewModel(),
            seerrIsAvailable: Self.seerrIsAvailable(to: currentProfile),
            requests: Self.makeRequestsViewModel(for: currentProfile)
        ))
        _home = State(initialValue: currentProfile.makeHomeViewModel())
        _search = State(initialValue: Self.makeSearch(for: currentProfile))
        _settings = State(initialValue: currentProfile.makeSettingsViewModel(engine: playbackEngine))
        _discover = State(initialValue: Self.makeDiscover(for: currentProfile))
    }

    /// Whether Seerr is available to the profile, signed in and on, for the sidebar to list Discover.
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
        // UI tests find sample movies beyond the server for anything typed, without a Seerr.
        if ProcessInfo.processInfo.environment["PORTFOLIO_SAMPLE_SEERR_SEARCH"] != nil { return currentProfile.makeSampleSeerrSearchViewModel() }
        #endif
        return currentProfile.makeSearchViewModel()
    }

    #if DEBUG
    /// UI tests ask for Discover with sample movies beyond the server, without a Seerr.
    private static let showsSampleDiscover = ProcessInfo.processInfo.environment["PORTFOLIO_SAMPLE_DISCOVER"] != nil
    #endif

    var body: some View {
        NavigationSplitView(columnVisibility: $viewModel.columnVisibility) {
            List(selection: $viewModel.selection) {
                Section {
                    rows(for: viewModel.mainSections)
                } header: {
                    // A header rather than a row of its own: rows of a sidebar with a selection only
                    // take focus as navigation links.
                    CurrentProfileView(viewModel: currentProfile)
                }
                Section {
                    rows(for: viewModel.otherSections)
                } header: {
                    // The separator between the standard kinds and everything else.
                    Rectangle()
                        .fill(.separator)
                        .frame(height: Metrics.separatorHeight)
                        .padding(.horizontal, Metrics.separatorInset)
                        .accessibilityHidden(true)
                }
            }
            .sidebarRowSpacing(Metrics.rowSpacing)
            // Coming into the sidebar lands on the current section, not its first row.
            .defaultFocus($focusedSection, viewModel.selection, priority: .userInitiated)
            .task { await viewModel.libraries.load() }
        } detail: {
            ZStack {
                ForEach(viewModel.sectionsToKeep, id: \.self) { section in
                    let isShowing = section == viewModel.selection
                    NavigationStack {
                        view(for: section, isShowing: isShowing)
                            // Fades as one image as a view is pushed over it or popped off. Faded layer
                            // by layer, what's covered showed through: a full-screen card's poster under
                            // its backdrop, and the rows behind the card. It costs nothing at rest.
                            .compositingGroup()
                    }
                        .opacity(isShowing ? 1 : 0)
                        // Under an item's page, too, which takes focus and Back.
                        .disabled(!isShowing || viewModel.showsDetailPage)
                        .accessibilityHidden(!isShowing || viewModel.showsDetailPage)
                }
                // Each opens over the full-screen card it grows out of, looking just like it. The last may
                // be built ahead, until the card's Information or Down reveals it: it waits off screen, not
                // faded out, as a view that starts out transparent never takes focus, even once it shows.
                let top = viewModel.detailPages.last(where: \.isRevealed)?.id
                // A person's page fades in over what's showing, as an episode's does.
                ForEach(viewModel.detailPages) { page in
                    Group {
                        switch page.content {
                        case .item(let item):
                            MediaDetailPageView(
                                viewModel: item,
                                isRevealed: page.isRevealed,
                                isLeaving: page.isLeaving,
                                destination: page.destination,
                                openedFrom: page.openedFrom,
                                request: page.request,
                                review: page.review,
                                onPlay: play
                            ) { action in
                                viewModel.closeDetails(page.id, focusing: action)
                            }
                        case .person(let person):
                            PersonDetailPageView(viewModel: person, isRevealed: page.isRevealed, onPlay: play) {
                                viewModel.closeDetails(page.id, focusing: nil)
                            }
                        }
                    }
                    .offset(x: page.isRevealed || page.isLeaving ? 0 : Metrics.offScreen)
                    .opacity(page.opacity)
                    .disabled(page.id != top)
                    .accessibilityHidden(page.id != top)
                    .transition(.identity)
                }
            }
        }
        .environment(\.isPlayerUp, isPlayerUp)
        .environment(\.requestsServerName, currentProfile.serverName)
        .environment(\.hidesSpoilers, currentProfile.preferences?.hidesSpoilers ?? false)
        .environment(\.preparePlayback, PreparePlaybackAction(currentProfile))
        .environment(\.detailPages, DetailPagesAction(navigation: viewModel, profile: currentProfile))
        .environment(\.prepareDetails, PrepareDetailsAction(currentProfile))
        .environment(\.profilePreferences, currentProfile.preferences)
        .environment(\.markWatched, MarkWatchedAction(currentProfile))
        .environment(\.subtitleFinding, currentProfile.subtitles)
        .environment(\.trailerPreviews, currentProfile.trailers)
        // No trailer plays under the player, nor while the app is away, and the trailers' engine is let go
        // of meanwhile.
        .onChange(of: holdsTrailers, initial: true) { _, holds in currentProfile.trailers.isHeld = holds }
        // Nor in a section left, or under a page opening over the card it played in, which shows its own
        // backdrop.
        .onChange(of: viewModel.selection) { currentProfile.trailers.stop() }
        .onChange(of: viewModel.detailPages.count(where: \.isRevealed)) { currentProfile.trailers.stop() }
        .fullScreenCover(item: $player, onDismiss: playerDidClose) { presentation in
            PlayerView(viewModel: presentation.player, fadesIn: presentation.fadesIn, onClose: closePlayer)
                // A player of its own for each episode, from the start.
                .id(ObjectIdentifier(presentation.player))
                .onChange(of: presentation.player.successor?.player.id) {
                    if let successor = presentation.player.successor { playNext(successor) }
                }
                // Messages from other apps show over the player too, which covers what's under it.
                .overlay { RemoteControlMessageView(viewModel: currentProfile.remoteControl) }
        }
        .overlay { RemoteControlMessageView(viewModel: currentProfile.remoteControl) }
        .onAppear(perform: currentProfile.remoteControl.start)
        // Reports of audio and subtitles are followed while the profile is open, a notice saying when
        // one's marked fixed.
        .onAppear(perform: currentProfile.trackReports.start)
        // The profile picker's Profile Settings opens the profile onto Settings › Profile & Accounts.
        .onAppear {
            guard currentProfile.takeOpensOnSettings() else { return }
            viewModel.selection = .settings
            settings.open(.accounts)
        }
        // Requests joins the sidebar while the profile can manage them in Seerr, and leaves it once they
        // can't.
        .onAppear { viewModel.requests?.start() }
        .onChange(of: viewModel.listsRequests) { viewModel.requestsListingChanged() }
        .onChange(of: scenePhase) { _, phase in
            currentProfile.remoteControl.scenePhaseChanged(to: phase)
            currentProfile.trackReports.scenePhaseChanged(to: phase)
        }
        .onChange(of: currentProfile.remoteControl.playRequest) { _, request in
            if let request { play(asked: request) }
        }
        // Seerr turned off or signed out takes Discover away, and Home shows if it was showing.
        .onChange(of: viewModel.listsDiscover) { viewModel.discoverListingChanged() }
        // Something marked watched or not: Home's Continue Watching and the rows that follow what's
        // watched change, so it loads again, showing it once the card over it closes (`holdsRows`), or
        // as it next shows.
        .onChange(of: currentProfile.watchedMarks) {
            home.somethingPlayed()
            if viewModel.selection == .home { Task { await home.load() } }
        }
        #if DEBUG
        .onAppear(perform: playTestVideoIfAsked)
        .onAppear(perform: useSampleRequestsIfAsked)
        #endif
    }

    #if DEBUG
    /// UI tests of the sample row of recommendations ask for a Seerr made believe, which offers an
    /// admin's choices as they request a movie and takes requests: the sample session has no Seerr.
    private func useSampleRequestsIfAsked() {
        if ProcessInfo.processInfo.environment["PORTFOLIO_SAMPLE_REQUESTS"] != nil {
            currentProfile.movieRequests.useSampleRequests()
        }
    }

    /// UI tests pass a test video's URL to play, so they can check playback without a server. The app
    /// itself only ever plays what its server sends.
    private func playTestVideoIfAsked() {
        guard player == nil,
            let address = ProcessInfo.processInfo.environment["PORTFOLIO_PLAYBACK_TEST_URL"],
            let url = URL(string: address) else {
            return
        }
        let title = url.deletingPathExtension().lastPathComponent
        isPlayerUp = true
        // UI tests can shorten how long the info panel stays open without a press.
        let infoTimeout = ProcessInfo.processInfo.environment["PORTFOLIO_INFO_TIMEOUT"].flatMap(Double.init).map(Duration.seconds) ?? PlayerViewModel.infoTimeout
        // And how long the skip button shows at the corner without a press.
        let skipButtonTimeout = ProcessInfo.processInfo.environment["PORTFOLIO_SKIP_BUTTON_TIMEOUT"].flatMap(Double.init).map(Duration.seconds) ?? PlayerViewModel.skipButtonTimeout
        let segments = Self.testSegments(ProcessInfo.processInfo.environment["PORTFOLIO_PLAYBACK_TEST_SEGMENTS"])
        // UI tests can name what Settings' Credits says, and media to play next, with Up Next.
        let credits = ProcessInfo.processInfo.environment["PORTFOLIO_PLAYBACK_TEST_CREDITS"].flatMap(CreditsSkipping.init(rawValue:)) ?? .upNext
        let next = ProcessInfo.processInfo.environment["PORTFOLIO_PLAYBACK_TEST_NEXT_URL"].flatMap(URL.init(string:))
        player = PlayerPresentation(player: PlayerViewModel(
            title: title,
            source: PlaybackSource(url: url),
            info: Self.testVideoInfo(title: title),
            infoTimeout: infoTimeout,
            skipButtonTimeout: skipButtonTimeout,
            playbackDefaults: PlaybackDefaults(
                segmentSkipping: Dictionary(segments.map { ($0.segment.kind, $0.skipping) }) { first, _ in first },
                credits: credits
            ),
            segments: segments.map(\.segment),
            upNext: next.map(Self.testUpNext(playing:)),
            makeEngine: makePlaybackEngine
        ))
    }

    /// Up Next for the test media, offering `url` as the next episode, played with nothing after it. UI
    /// tests can shorten its countdown.
    private static func testUpNext(playing url: URL) -> PlayerViewModel.UpNext {
        let countdown = ProcessInfo.processInfo.environment["PORTFOLIO_UP_NEXT_COUNTDOWN"].flatMap(Double.init).map(Duration.seconds) ?? UpNextViewModel.countdown
        let episode = MediaItem(
            id: "test-next-episode",
            name: url.deletingPathExtension().lastPathComponent,
            kind: .episode,
            overview: "The test media's next episode, which the Up Next tab describes.",
            runtime: .seconds(52 * 60),
            episode: EpisodeInfo(seriesName: "Test Show", seriesID: "test-show", seasonNumber: 1, episodeNumber: 2)
        )
        return PlayerViewModel.UpNext(countdown: countdown, images: nil, find: { (episode, .beginning) }) { episode, _, engine, _ in
            PlayerViewModel(
                title: episode.name,
                subtitle: "Test Show · S1E2",
                source: PlaybackSource(url: url),
                info: testVideoInfo(title: episode.name),
                makeEngine: { engine }
            )
        }
    }

    /// The segments UI tests give the test media, and what happens at each, from a list such as
    /// "intro:0-30:button,recap:40-50:automatic", in seconds.
    private static func testSegments(_ list: String?) -> [(segment: MediaSegment, skipping: SegmentSkipping)] {
        (list ?? "").split(separator: ",").compactMap { entry in
            let parts = entry.split(separator: ":")
            let bounds = parts.count == 3 ? parts[1].split(separator: "-").compactMap { Double($0) } : []
            guard bounds.count == 2, let kind = MediaSegmentKind(rawValue: String(parts[0])),
                let skipping = SegmentSkipping(rawValue: String(parts[2])) else {
                return nil
            }
            return (MediaSegment(kind: kind, start: .seconds(bounds[0]), end: .seconds(bounds[1])), skipping)
        }
    }

    /// What a test video's info panel shows: made up, with no artwork, so its tabs have something in
    /// them.
    private static func testVideoInfo(title: String) -> PlayerInfoViewModel {
        let item = MediaItem(
            id: "test-video",
            name: title,
            kind: .movie,
            overview: "One of Jellyfin's test videos, played without a server. "
                + String(repeating: "Its overview runs on past three lines, to show how the Info tab cuts it off and offers the rest. ", count: 3),
            productionYear: 2024,
            runtime: .seconds(30),
            officialRating: "PG-13",
            genres: ["Documentary"]
        )
        let cast = ["Ada Lovelace", "Alan Turing", "Grace Hopper", "Margaret Hamilton"].enumerated().map { index, name in
            Credit(personID: "test-person-\(index)", name: name, kind: .actor, role: "Themselves")
        }
        return PlayerInfoViewModel(item: item, images: nil, details: MediaItemDetails(credits: cast))
    }
    #endif

    private func rows(for sections: [MainSection]) -> some View {
        ForEach(sections, id: \.self) { section in
            NavigationLink(value: section) {
                Label(section.title, systemImage: section.systemImage)
            }
            .focused($focusedSection, equals: section)
        }
    }

    /// Plays `item` full screen, from the profile's server, from the beginning or resuming. A show plays
    /// its next episode (`CurrentProfileViewModel.nextEpisode(ofShow:)`), once the server has said which,
    /// resuming it if the user is partway through, unless it's to start from the beginning, as its card's
    /// Start from the Beginning does while that episode is partway through. `showDetails`, if given, shows its detail view behind
    /// the player as it closes. A movie beyond the server, which Seerr suggested, doesn't play from it,
    /// and nothing offers to play one.
    private func play(_ item: MediaItem, from start: PlaybackStart, showDetails: (() -> Void)?) {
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
        // The trailers' engine goes before the player's comes.
        currentProfile.trailers.isHeld = true
        isPlayerUp = true
        let player = currentProfile.makePlayer(for: item, from: start, makeEngine: makePlaybackEngine)
        // Other apps' playback commands go to it.
        currentProfile.remoteControl.follow(player, playing: item)
        self.player = PlayerPresentation(player: player)
    }

    /// Up Next has moved on to the next episode: its player takes the place of the one before, in the
    /// same cover, its picture fading in, and other apps' playback commands go to it. What played first
    /// still shows its detail view as the player closes.
    private func playNext(_ successor: PlayerViewModel.Successor) {
        guard let presentation = player, presentation.player !== successor.player else { return }
        currentProfile.remoteControl.follow(successor.player, playing: successor.episode)
        player = PlayerPresentation(id: presentation.id, player: successor.player, fadesIn: true)
    }

    /// Plays what another app asked for, in place of whatever's playing: that closes as Back closes it,
    /// and what was asked for plays once it has gone. Over anything else presented over the main UI, it
    /// doesn't play (`RemoteControlViewModel.handling(of:isPlayerUp:isCovered:)`).
    private func play(asked request: RemoteControlViewModel.PlayRequest) {
        switch currentProfile.remoteControl.handling(of: request, isPlayerUp: isPlayerUp, isCovered: isCoveredByAnotherPresentation) {
        case .play:
            play(request.item, from: request.start, showDetails: nil)
        case .playOnceThePlayerHasGone:
            // Through its fade, it's going already.
            if let presentation = player {
                presentation.player.close()
                closePlayer()
            }
        case .ignore:
            break
        }
    }

    /// Whether no trailer may play: while the player is up, and while the app isn't active.
    private var holdsTrailers: Bool {
        isPlayerUp || scenePhase != .active
    }

    /// Whether something other than the player is presented over the main UI, such as Settings' Add
    /// Server or one of its alerts. SwiftUI says nothing of presentations other views make, so it's read
    /// from the window: anything presented full screen or as an alert is presented from its root.
    private var isCoveredByAnotherPresentation: Bool {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .contains { $0.isKeyWindow && $0.rootViewController?.presentedViewController != nil }
    }

    /// Closes the player, and has what played show its detail view behind it as it goes, so it's there
    /// as the player fades away.
    private func closePlayer() {
        player = nil
        showDetailsOfWhatPlayed()
    }

    /// The player has gone: what's behind it can take focus again. Closed some other way than
    /// `closePlayer()`, what played still shows its detail view.
    private func playerDidClose() {
        showDetailsOfWhatPlayed()
        isPlayerUp = false
        if let asked = currentProfile.remoteControl.takeWaitingPlay() {
            play(asked.item, from: asked.start, showDetails: nil)
        }
    }

    /// Shows what played's detail view, once.
    private func showDetailsOfWhatPlayed() {
        let showDetails = showDetailsOnClose
        showDetailsOnClose = nil
        showDetails?()
    }

    /// A section's view. Sections that load from the server load again each time they're shown.
    @ViewBuilder private func view(for section: MainSection, isShowing: Bool) -> some View {
        switch section {
        case .home: HomeView(viewModel: home, isShowing: isShowing, onPlay: play)
        case .library(let scope): LibraryView(viewModel: viewModel.libraries.viewModel(for: scope), isShowing: isShowing, onPlay: play)
        case .discover: LibraryView(viewModel: discover, isShowing: isShowing, onPlay: play)
        case .search: SearchView(viewModel: search, isShowing: isShowing, onPlay: play)
        case .requests:
            if let requests = viewModel.requests { MediaRequestsView(viewModel: requests, isShowing: isShowing) }
        case .settings: SettingsView(viewModel: settings)
        }
    }

    /// Everyone's requests in Seerr, for the sidebar to list while the profile can manage them.
    private static func makeRequestsViewModel(for currentProfile: CurrentProfileViewModel) -> MediaRequestsViewModel {
        #if DEBUG
        // UI tests show sample requests, which approving and declining change here alone, since the sample
        // session has no Seerr.
        if ProcessInfo.processInfo.environment["PORTFOLIO_SAMPLE_MEDIA_REQUESTS"] != nil { return .sample() }
        #endif
        return currentProfile.makeMediaRequestsViewModel()
    }
}

extension MainNavigationView {
    /// The player on screen, as the full-screen cover presents it: one presentation for an episode and
    /// each one Up Next moves on to after it, so the cover stays up as the next one plays in it.
    struct PlayerPresentation: Identifiable {
        var id = UUID()
        let player: PlayerViewModel
        /// Whether its picture fades in, as the next episode's does once Up Next has moved on to it.
        var fadesIn = false
    }

    struct Metrics {
        /// Room between the rows' highlights, as in the Apple TV app's sidebar.
        static let rowSpacing: CGFloat = 10
        static let separatorHeight: CGFloat = 2
        static let separatorInset: CGFloat = 20
        /// Where an item's page waits, built ahead: past the right of any screen.
        static let offScreen: CGFloat = 10_000
    }
}

private extension View {
    /// Spaces the sidebar's rows apart. Lists can only do this from tvOS 27; earlier, the rows touch.
    @ViewBuilder func sidebarRowSpacing(_ spacing: CGFloat) -> some View {
        if #available(tvOS 27, *) {
            listRowSpacing(spacing)
        } else {
            self
        }
    }
}

#if DEBUG
#Preview {
    MainNavigationView(currentProfile: .preview(), playbackEngine: ("AetherEngine", "1.0")) { throw CancellationError() }
}
#endif
