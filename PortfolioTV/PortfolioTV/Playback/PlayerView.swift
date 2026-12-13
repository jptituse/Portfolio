import PortfolioSharedPlaybackEngine
import PortfolioSharedUI
import SwiftUI

/// A full-screen player: the picture and its subtitles, a spinner while it waits for media, why if it
/// can't play, and a transport bar like the system player's (`PlayerControlsView`), with its menus.
///
/// The Siri Remote drives it as it does the system player. Select and Play/Pause play and pause,
/// and any press shows the controls, which hide again while it plays. Clicking Left and Right skips
/// by Settings' skips, or, picking a spot, moves it; holding one pauses and sets the needle moving
/// that way (`PlayerViewModel.click(_:)` and `hold(_:)`). Swiping while paused picks a spot along
/// the bar (`ScrubNeedle`), and Select plays from it. Up, with the controls showing, moves to the
/// menu buttons beside the title (`PlayerMenusView`), which keep the controls up; Down comes back.
/// While scrubbing, Up and Down do nothing. Down otherwise, or a swipe down, opens the info panel
/// (`PlayerInfoPanelView`), with the controls up or not, as the system player's: the transport bar and
/// the panel's tabs rise together, the bar fading away, and focus lands on the chosen tab once they've
/// stopped. Up from its tabs, or Menu, closes it, back to the controls, and it closes by itself after
/// `PlayerViewModel.infoTimeout` without a press, the controls going with it. Menu goes back out of a
/// submenu, then closes a menu, focus going back to its button; scrubbing, it puts the spot back where
/// playback paused, the title and menu buttons coming back; just paused, with nothing done since, it
/// closes the player; paused otherwise, it plays from where playback paused; playing, it hides the
/// controls (leaving the menu buttons), then closes the player, as reaching the end does. Going to the
/// background, it pauses. While a caption style has focus in a menu, how subtitles would look with it
/// shows near the top, as in the system player. Closing stops playback at once, rather than once the
/// player has faded away, and lets go of the media.
///
/// While playback is in a segment the server marked, such as an intro, whose kind Settings has offer a
/// button, the skip button (`PlayerSkipButtonView`) shows while the controls are hidden, as the system
/// player's contextual actions do, with focus, and goes after `PlayerViewModel.skipButtonTimeout`
/// without a press, coming back for as long each time the controls hide: Select skips, Play/Pause
/// pauses and the controls come back over it, Menu puts it away until the controls next hide, Down
/// opens the info panel, and any other move brings up the controls, focus going to the transport bar. With the controls up, it waits at the trailing end of
/// the info panel's tabs for the whole segment (the owner's call: the system player hides it then):
/// Down from the transport bar moves to it, Up from it goes back, and Down from it opens the panel.
///
/// As an episode ends, the next episode's thumbnail (`PlayerUpNextView`) shows where the skip button
/// does, and as it does, with focus while the controls are hidden, counting down: Select plays the next
/// episode, and the rest of the remote does what it does on the skip button, but Menu, which leaves it
/// up and goes on to what Menu otherwise does (the owner's call). Moving on, the thumbnail and the
/// picture fade away, and the next episode's player takes this one's place, its picture fading in
/// (`fadesIn`).
struct PlayerView: View {
    let viewModel: PlayerViewModel
    /// Closes the player.
    let onClose: () -> Void

    /// Whether a finger is moving the scrubbing needle, or it's coasting.
    @State private var isScrubbingInteractively = false
    /// The end the bar stretches past, the needle pushed on there.
    @State private var rubberBand: HorizontalEdge?
    /// Whether focus is on the menus, or in one: the screen-sized button can't take it then, or tvOS
    /// moves focus there from them, since it's all around them.
    @State private var isOnMenus = false
    /// Whether focus is on the skip button among the tabs, with only the controls up. Neither the
    /// screen-sized button nor the menus can take it then, so Up reaches the skip button's own move
    /// command, which puts focus back on the transport bar: moved there by tvOS, the screen-sized
    /// button would have had the same Up, and gone on to the menus.
    @State private var isOnSkip = false
    /// How far up from the bottom of the screen the controls reach.
    @State private var controlsHeight: CGFloat = 0
    /// How subtitles would look with the caption style that has focus in a menu, if one has.
    @State private var previewStyle: CaptionStyle?
    /// Whether focus can be in the info panel: once it has risen, until it has gone back down. The
    /// screen-sized button can't take focus meanwhile, as with the menus.
    @State private var isInPanel = false
    /// How many times the panel has opened or closed, so only the last move's end moves focus.
    @State private var panelMoves = 0
    /// The overview showing whole, over everything, if one is: the Info tab's, or the Up Next tab's.
    @State private var overviewShown: String?
    /// How tall the chosen tab's content is, as the panel rises for it, and which tab that is.
    @State private var contentHeight = PanelMetrics.defaultContentHeight
    @State private var contentHeightTab: PlayerInfoViewModel.Tab?
    /// The Stats column open whole over everything, by its title, if one is.
    @State private var openStatsColumn: String?
    /// The TV's mode, read while the Stats tab or one of its columns shows.
    @State private var display = DisplayModeObserver()
    /// Whether the picture shows: it fades away as the next episode is chosen, and the next one's fades
    /// in.
    @State private var showsPicture: Bool
    @FocusState private var focus: Focus?
    @Environment(\.scenePhase) private var scenePhase

    /// - Parameter fadesIn: whether the picture fades in, as the next episode's does once Up Next has
    ///   moved on to it.
    init(viewModel: PlayerViewModel, fadesIn: Bool = false, onClose: @escaping () -> Void) {
        self.viewModel = viewModel
        self.onClose = onClose
        _showsPicture = State(initialValue: !fadesIn)
    }

    var body: some View {
        ZStack {
            // One button the size of the screen takes the remote's presses while focus isn't on the
            // menus or in the info panel. It's black, as clear views can't take focus.
            Button(action: viewModel.togglePlayPause) {
                Color.black
            }
            .buttonStyle(ScreenButtonStyle())
            // Nor while the skip button or the next episode's thumbnail has focus, which nothing else
            // can take then.
            .disabled(isOnMenus || isInPanel || viewModel.showsSkipButton || isOnSkip || viewModel.showsUpNext)
            .focused($focus, equals: .screen)
            .onMoveCommand(perform: moved)
            Group {
                fadingPicture(viewModel.surface)
                if viewModel.isWaiting {
                    ProgressView()
                }
                if let message = viewModel.message {
                    Text(message)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: Metrics.messageWidth)
                }
            }
            .allowsHitTesting(false)
            LinearGradient(colors: [.clear, .black.opacity(Metrics.scrimOpacity)], startPoint: .center, endPoint: .bottom)
                .animation(chromeFade) { $0.opacity(viewModel.showsControls ? 1 : 0) }
                .allowsHitTesting(false)
            // Above the darkened bottom, and rising above the controls as they show.
            fadingPicture(viewModel.subtitles)
                .environment(\.subtitlesBottomInset, subtitlesBottomInset)
                .environment(\.drawsOriginalSubtitles, viewModel.showsOriginalSubtitles)
                .animation(Metrics.controlsFade, value: viewModel.showsControls)
                .animation(PanelMetrics.slide, value: viewModel.showsInfo)
                .allowsHitTesting(false)
            if let previewStyle {
                CaptionTextView(lines: [Self.previewText], style: previewStyle, size: Metrics.previewSize)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .padding(.top, Metrics.previewTop)
                    .id(previewStyle)
                    .transition(.opacity)
                    .allowsHitTesting(false)
            }
            // The transport bar and the info panel rise and fall as one.
            ZStack(alignment: .topLeading) {
                PlayerControlsView(
                    viewModel: viewModel,
                    isInteracting: isScrubbingInteractively,
                    rubberBand: rubberBand,
                    isBarFocused: !isOnMenus,
                    keepsMenusOut: viewModel.showsInfo || isInPanel || isOnSkip,
                    focus: $focus,
                    previewStyle: $previewStyle,
                    onLeaveMenus: leaveMenus,
                    onHeightChange: { controlsHeight = $0 }
                )
                .animation(chromeFade) { $0.opacity(viewModel.showsControls && !viewModel.showsInfo ? 1 : 0) }
                if let info = viewModel.info {
                    infoPanel(info)
                }
            }
            .offset(y: viewModel.showsInfo ? -PanelMetrics.rise(forContentHeight: contentHeight) : 0)
            // Rising and falling on the slide; to another tab's height on the tab switch's spring.
            .animation(PanelMetrics.slide, value: viewModel.showsInfo)
            .animation(PlayerInfoPanelView.Metrics.arriving, value: contentHeight)
            // The times, kept out of animations, come along.
            .transaction(value: viewModel.showsInfo) { $0.movesInfoPanel = true }
            if let overview = overviewShown {
                PlayerInfoOverviewView(text: overview, focus: $focus, onClose: closeOverview)
                    .transition(.opacity.animation(PlayerInfoOverviewView.Metrics.fade))
                    .zIndex(1)
            }
            // As the item page opens a facts column, in the same panel and motion.
            ZStack {
                if let title = openStatsColumn, let info = viewModel.info {
                    PlayerInfoStatsColumnView(viewModel: info, display: display, title: title) { closeStatsColumn(title) }
                        .transition(MediaDetailPageView.Metrics.panelTransition)
                }
            }
            .animation(MediaDetailPageView.Metrics.panelMotion, value: openStatsColumn)
            .zIndex(1)
            skipButton
            if let upNext = viewModel.upNext {
                PlayerUpNextView(viewModel: upNext, isShown: viewModel.showsUpNext, focus: $focus, onPlay: viewModel.playUpNextNow)
                    .onMoveCommand(perform: cornerMoveCommand)
            }
        }
        .animation(Metrics.previewFade, value: previewStyle)
        .background {
            RemoteReader(
                // With focus on the skip button among the tabs, clicks and swipes are its moves. Moving on
                // to the next episode, they do nothing.
                reads: !isOnMenus && !isInPanel && !viewModel.showsInfo && !isOnSkip && viewModel.upNext?.stage != .leaving,
                scrubs: viewModel.isScrubbing,
                marker: { viewModel.playbackProgress },
                onBegan: swipeBegan,
                onMoved: viewModel.scrub(to:),
                onInteractingChanged: { isScrubbingInteractively = $0 },
                onRubberBand: { rubberBand = $0 },
                onClick: clicked(_:),
                onHold: held(_:),
                onSwipeDown: openInfo
            )
        }
        .onPlayPauseCommand(perform: viewModel.togglePlayPause)
        .onExitCommand(perform: back)
        .defaultFocus($focus, .screen)
        .ignoresSafeArea()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("player")
        .accessibilityValue(viewModel.statusName)
        .onAppear(perform: appeared)
        .onDisappear { viewModel.close() }
        .onChange(of: isOnMenus) { _, isOnMenus in
            viewModel.holdControls(isOnMenus)
        }
        .onChange(of: viewModel.showsInfo) { _, shows in
            panelMoved(open: shows)
        }
        // The panel stays open while focus is on a Stats column, or one is open.
        .onChange(of: holdsStats) { _, holds in
            viewModel.holdInfo(holds)
        }
        .onChange(of: viewModel.hasEnded) { _, ended in
            if ended { close() }
        }
        // Another app, or the server's dashboard, stopped it.
        .onChange(of: viewModel.isStopRequested) { _, stops in
            if stops { close() }
        }
        .onChange(of: viewModel.showsSkipButton) { _, shows in
            cornerMoved(shows: shows, focusing: .skipButton)
        }
        .onChange(of: viewModel.showsUpNext) { _, shows in
            cornerMoved(shows: shows, focusing: .upNext)
        }
        .onChange(of: viewModel.showsSkipInControls) { _, shows in
            if !shows { skipLeftControls() }
        }
        .onChange(of: viewModel.upNext?.stage) { _, stage in
            if stage == .leaving { leaveForNextEpisode() }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { viewModel.enteredBackground() }
        }
    }

    /// Starts playing, the picture fading in if it follows another episode.
    private func appeared() {
        viewModel.start()
        if !showsPicture {
            withAnimation(PlayerUpNextView.Metrics.pictureArrives) { showsPicture = true }
        }
    }

    /// `content`, the picture or its subtitles, faded away as the next episode is chosen.
    private func fadingPicture(_ content: some View) -> some View {
        content.opacity(showsPicture ? 1 : 0)
    }

    /// Moving on to the next episode: the thumbnail and the picture fade away, and once they've gone,
    /// the next episode's player takes over.
    private func leaveForNextEpisode() {
        withAnimation(PlayerUpNextView.Metrics.pictureLeaves) { showsPicture = false }
        Task {
            try? await Task.sleep(for: PlayerUpNextView.Metrics.pictureGone)
            viewModel.playNextEpisode()
        }
    }

    /// The info panel, its top under the times, its tabs showing with the controls.
    private func infoPanel(_ info: PlayerInfoViewModel) -> some View {
        let showsTabs = viewModel.showsInfo || viewModel.showsControls && !viewModel.isScrubbing
        return PlayerInfoPanelView(
            viewModel: info,
            isOpen: viewModel.showsInfo,
            showsTabs: showsTabs,
            // As the menus, gone at once as scrubbing starts, and back as it ends.
            tabsFade: viewModel.isScrubbing ? nil : chromeFade,
            takesFocus: isInPanel && openStatsColumn == nil,
            focus: $focus,
            onClose: viewModel.hideInfo,
            onReopen: viewModel.showInfo,
            onStartOver: viewModel.startOver,
            onPlayNext: viewModel.playNextEpisodeNow,
            onShowOverview: showOverview(_:),
            display: display,
            onOpenStatsColumn: showStatsColumn(_:),
            onInput: viewModel.touchInfo,
            onContentHeightChange: { tab, height in
                guard tab == info.selectedTab else { return }
                let next = PanelMetrics.contentHeight(showing: contentHeight, measured: height, isAnotherTab: tab != contentHeightTab)
                contentHeightTab = tab
                if next != contentHeight { contentHeight = next }
            },
            skipTitle: viewModel.showsSkipInControls ? viewModel.skipTitle : nil,
            skipTakesFocus: isInPanel && openStatsColumn == nil || isOnSkip,
            onSkip: viewModel.skipSegment,
            onLeaveSkip: leaveSkip
        )
        .offset(x: PlayerControlsView.Metrics.sideInset, y: PanelMetrics.closedTop)
    }

    /// The skip button, such as "Skip Intro", at the bottom trailing corner while playback is in a
    /// segment whose kind offers one, showing only while the controls are hidden. It arrives as it is,
    /// shown or not, and fades as it goes, as the system's contextual actions do.
    @ViewBuilder private var skipButton: some View {
        if let title = viewModel.skipTitle {
            PlayerSkipButtonView(title: title, isShown: viewModel.showsSkipButton, focus: $focus, action: viewModel.skipSegment)
                .padding(.trailing, PlayerSkipButtonView.Metrics.trailingInset)
                .padding(.bottom, PlayerSkipButtonView.Metrics.bottomInset)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                .transition(.asymmetric(insertion: .identity, removal: .opacity.animation(PlayerSkipButtonView.Metrics.fade)))
                .onMoveCommand(perform: cornerMoveCommand)
        }
    }

    /// A move on the skip button or the next episode's thumbnail at the corner: Down opens the info
    /// panel, as it does from anywhere, and any other move brings up the controls, focus going to the
    /// transport bar as the skip button goes to wait among the tabs, or the thumbnail until they've gone.
    private func cornerMoveCommand(_ direction: MoveCommandDirection) {
        if direction == .down, viewModel.info != nil {
            openInfo()
        } else {
            viewModel.showControls()
        }
    }

    /// Down from the transport bar, with a segment to skip: focus moves to the skip button among the
    /// tabs, once nothing else can take it.
    private func moveToSkip() {
        isOnSkip = true
        viewModel.showControls()
        Task { focus = .skipInControls }
    }

    /// Up from the skip button among the tabs, or Menu on it: back to the transport bar.
    private func leaveSkip() {
        isOnSkip = false
        viewModel.showControls()
        Task { focus = .screen }
    }

    /// The skip button among the tabs has gone: skipped, the segment over, or the controls hidden.
    /// Focus on it goes to the chosen tab in the open panel, else to the transport bar, unless the skip
    /// button at the corner is taking it, with the controls gone.
    private func skipLeftControls() {
        let hadFocus = focus == .skipInControls || isOnSkip
        isOnSkip = false
        guard hadFocus, !viewModel.showsSkipButton else { return }
        if isInPanel, let tab = viewModel.info?.selectedTab {
            focus = .tab(tab)
        } else {
            Task { focus = .screen }
        }
    }

    /// The skip button or the next episode's thumbnail, `corner`, has come or gone at the corner, with
    /// the controls or on its own. Focus goes to it as it comes, as the system's does, once it can take
    /// it, and back to the screen-sized button as it goes, once that can take it again.
    private func cornerMoved(shows: Bool, focusing corner: Focus) {
        if shows {
            Task { focus = corner }
        } else if focus == corner || focus == nil {
            Task { focus = .screen }
        }
    }

    /// How the darkened bottom, the transport bar and the info panel's tabs come and go: quickly as the
    /// panel rises or falls, else as the controls do. Each fades in an animation scoped to its opacity
    /// (`animation(_:body:)`): `animation(_:value:)` on any of them took their rise onto its curve too,
    /// and they shot up in a sixth of a second.
    private var chromeFade: Animation {
        viewModel.showsInfo || isInPanel ? PanelMetrics.transportFade : Metrics.controlsFade
    }

    /// Up, with the controls showing, moves to the menus, except while scrubbing, when Up and Down do
    /// nothing; Down opens the info panel. Any move shows the controls. While the panel rises or falls,
    /// it waits.
    private func moved(_ direction: MoveCommandDirection) {
        guard !viewModel.showsInfo, !isInPanel else { return }
        // With the controls up and a segment to skip, Down reaches the skip button among the tabs first.
        if direction == .down, viewModel.showsControls, viewModel.showsSkipInControls {
            moveToSkip()
            return
        }
        if direction == .down, !viewModel.isScrubbing, viewModel.info != nil {
            openInfo()
            return
        }
        if direction == .up, viewModel.showsControls, !viewModel.isScrubbing, let first = viewModel.menus.first {
            isOnMenus = true
            focus = .menu(first.id)
        }
        viewModel.showControls()
    }

    /// Down from the menus, or Menu on them: focus goes back to the screen-sized button, once it can take
    /// it again.
    private func leaveMenus() {
        isOnMenus = false
        Task { focus = .screen }
    }

    /// Down, or a swipe down: opens the info panel, unless focus is on the menus.
    private func openInfo() {
        guard !isOnMenus, !isInPanel else { return }
        viewModel.showInfo()
    }

    /// The panel has started rising or falling. Focus moves only once it has stopped, as the system's
    /// does, since a focus update stalls an animation's first frames: into it, onto the chosen tab, or
    /// back to the screen-sized button once that can take it again.
    private func panelMoved(open: Bool) {
        panelMoves += 1
        let move = panelMoves
        Task {
            try? await Task.sleep(for: PanelMetrics.focusDelay)
            guard move == panelMoves else { return }
            if open {
                isInPanel = true
                isOnSkip = false
                await settleFocus(on: .tab(viewModel.info?.selectedTab ?? .info), after: move)
            } else {
                overviewShown = nil
                openStatsColumn = nil
                isInPanel = false
                await settleFocus(on: .screen, after: move)
            }
        }
    }

    /// Asks for focus on `target` until it's there, unless the panel has moved again since `move`.
    private func settleFocus(on target: Focus, after move: Int) async {
        for _ in 0..<PanelMetrics.focusAttempts {
            guard move == panelMoves else { return }
            if focus == target { return }
            focus = target
            try? await Task.sleep(for: PanelMetrics.focusRetry)
        }
    }

    /// Whether focus is on a Stats column, or one is open whole, which keeps the panel open.
    private var holdsStats: Bool {
        if openStatsColumn != nil { return true }
        if case .statsColumn = focus { return true }
        return false
    }

    private func showStatsColumn(_ title: String) {
        viewModel.touchInfo()
        openStatsColumn = title
    }

    /// Focus goes back to the column the panel was opened from, once the panel under it can take focus
    /// again.
    private func closeStatsColumn(_ title: String) {
        openStatsColumn = nil
        focus = .statsColumn(title)
        let move = panelMoves
        Task { await settleFocus(on: .statsColumn(title), after: move) }
    }

    private func showOverview(_ text: String) {
        viewModel.touchInfo()
        overviewShown = text
        Task { focus = .overviewText }
    }

    /// Focus goes back to the overview before all of it goes: focus would be nowhere once it had, and
    /// the overview takes focus only from within its tab.
    private func closeOverview() {
        viewModel.touchInfo()
        focus = .overview
        Task {
            overviewShown = nil
            let move = panelMoves
            await settleFocus(on: .overview, after: move)
        }
    }

    /// How far up from the screen's bottom subtitles sit: above the controls while they show, and
    /// above the info panel while it's open.
    private var subtitlesBottomInset: CGFloat {
        if viewModel.showsInfo { return PanelMetrics.openBottomInset(forContentHeight: contentHeight) + Metrics.subtitlesClearance }
        return viewModel.showsControls ? controlsHeight + Metrics.subtitlesClearance : 0
    }

    /// A click skips, or moves the spot, as `PlayerViewModel.click(_:)` says, except on the skip button
    /// or the next episode's thumbnail at the corner, where it only brings up the controls: SwiftUI's
    /// move commands don't hear clicks on an Apple TV, so their own can't.
    private func clicked(_ direction: PlayerViewModel.Direction) {
        if viewModel.showsSkipButton || viewModel.showsUpNext {
            viewModel.showControls()
        } else {
            viewModel.click(direction)
        }
    }

    /// Holding a click drives the needle, except at the corner, as `clicked(_:)`.
    private func held(_ direction: PlayerViewModel.Direction) {
        if viewModel.showsSkipButton || viewModel.showsUpNext {
            viewModel.showControls()
        } else {
            viewModel.hold(direction)
        }
    }

    /// A swipe picks a spot while paused, and otherwise shows the controls, the skip button at the corner
    /// going to wait among the tabs, and the next episode's thumbnail until they've gone. Gives where
    /// the spot is, if it's picking one.
    private func swipeBegan() -> Double? {
        if viewModel.isPaused {
            viewModel.beginScrubbing()
        } else {
            viewModel.showControls()
        }
        return viewModel.isScrubbing ? viewModel.progress : nil
    }

    private func back() {
        if viewModel.upNext?.stage == .leaving {
            // Moving on to the next episode, Menu waits.
            return
        } else if viewModel.showsSkipButton {
            // It goes until the controls next hide, playback and the controls as they are. The next
            // episode's thumbnail stays (the owner's call), and Menu goes on as it would without it.
            viewModel.putAwaySkipButton()
        } else if let openStatsColumn {
            closeStatsColumn(openStatsColumn)
        } else if overviewShown != nil {
            closeOverview()
        } else if viewModel.showsInfo {
            viewModel.hideInfo()
        } else if viewModel.openMenuRoot != nil {
            viewModel.goBackInMenu()
        } else if isOnSkip {
            leaveSkip()
        } else if viewModel.isScrubbing {
            // The spot collapses back into where playback paused as the preview goes.
            var transaction = Transaction(animation: PlayerControlsView.Metrics.scrubbingEnds)
            transaction.endsScrubbing = true
            withTransaction(transaction) { viewModel.cancelScrubbing() }
        } else if viewModel.isPausedUntouched {
            close()
        } else if viewModel.isPaused {
            if isOnMenus { leaveMenus() }
            viewModel.resume()
        } else if isOnMenus {
            leaveMenus()
            viewModel.hideControls()
        } else if viewModel.showsControls {
            viewModel.hideControls()
        } else {
            close()
        }
    }

    private func close() {
        viewModel.close()
        onClose()
    }
}

extension PlayerView {
    /// Where focus is: the screen-sized button, a menu's button, or something in the info panel.
    enum Focus: Hashable {
        case screen
        case menu(PlayerMenu.ID)
        /// A tab of the info panel.
        case tab(PlayerInfoViewModel.Tab)
        /// An action on the info panel's Info tab.
        case infoAction(InfoAction)
        /// The Info or Up Next tab's overview, and all of it, shown over everything.
        case overview
        case overviewText
        /// Someone on the Cast tab, by their identifier.
        case person(String)
        /// A column of the Stats tab, by its title.
        case statsColumn(String)
        /// The skip button, such as "Skip Intro", at the corner with the controls hidden.
        case skipButton
        /// The skip button at the end of the info panel's tabs, with the controls.
        case skipInControls
        /// The next episode's thumbnail, at the corner with the controls hidden.
        case upNext
    }

    /// An action on the info panel's Info or Up Next tab.
    enum InfoAction: Hashable {
        case startOver
        case playNext
    }

    /// What the caption style preview says, as the system player's does.
    static let previewText = AttributedString("Subtitles will look like this.")

    /// The screen-sized button, drawn as its content, with no focus effect.
    struct ScreenButtonStyle: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
        }
    }

    struct Metrics {
        static let messageWidth: CGFloat = 1000
        static var controlsFade: Animation { .easeInOut(duration: 0.3) }
        /// The room between subtitles and the controls under them.
        static let subtitlesClearance: CGFloat = 40
        static let scrimOpacity = 0.6
        /// The caption style preview's text before the style scales it, and how far down its top is,
        /// measured from the system player at 1080p.
        static let previewSize: CGFloat = 36
        static let previewTop: CGFloat = 218
        static var previewFade: Animation { .easeInOut(duration: 0.25) }
    }

    /// The info panel's place and motion, measured from tvOS 27.2's AVKit player in the simulator, at
    /// 1080p points. The transport bar sits where it does without the panel, the panel's top 936 points
    /// down, its tabs under the times.
    struct PanelMetrics {
        static let closedTop: CGFloat = 936
        /// The screen's height, in points.
        static let screenHeight: CGFloat = 1080
        /// From the screen's bottom to the tabs' bottom while the controls show: 46 points. The open
        /// panel's content ends as far up, where the closed panel's tabs end, whatever it holds.
        static let bottomMargin: CGFloat = screenHeight - (closedTop + PlayerInfoPanelView.Metrics.tabTop + PlayerInfoPanelView.Metrics.tabHeight)

        /// How far the transport bar and the panel rise as it opens: just far enough that the chosen tab's
        /// content, `contentHeight` tall, ends `bottomMargin` above the screen's bottom, as the TV app's
        /// does. AVKit's sample, whose content was always 432 points, rose 466.
        static func rise(forContentHeight contentHeight: CGFloat) -> CGFloat {
            closedTop + PlayerInfoPanelView.Metrics.tabRowHeight + contentHeight - (screenHeight - bottomMargin)
        }

        /// From the screen's bottom to the open panel's top.
        static func openBottomInset(forContentHeight contentHeight: CGFloat) -> CGFloat {
            screenHeight - (closedTop - rise(forContentHeight: contentHeight))
        }

        /// The Info tab's content, 14 points above its 250-point card, until a tab's content has laid out.
        static let defaultContentHeight: CGFloat = 264

        /// The height the panel rises for, given the content's `measured` height: another tab's at once;
        /// the same tab's only once it has changed by a whole row of Stats, so values changing, or a line
        /// wrapping, don't move the panel each second.
        static func contentHeight(showing current: CGFloat, measured: CGFloat, isAnotherTab: Bool) -> CGFloat {
            guard !isAnotherTab else { return measured }
            return abs(measured - current) >= rowStep ? measured : current
        }

        /// A row of Stats, a line and the space under it.
        static let rowStep: CGFloat = 36
        /// The rise: Core Animation's default curve over 0.5 s, starting 80 ms after the press, as the
        /// system's does.
        static var slide: Animation { .timingCurve(0.25, 0.1, 0.25, 1, duration: 0.5).delay(0.08) }
        /// The title, bar, times and buttons fading as it opens, or coming back as it closes, and the
        /// tabs and the darkened bottom coming in with it from nothing.
        static var transportFade: Animation { .timingCurve(0.33, 0, 0.83, 0.83, duration: 0.167).delay(0.08) }
        /// Focus lands on the chosen tab once the rise has all but stopped, about 0.52 s after the press
        /// as the system's does, and goes back once the panel is all but back down.
        static let focusDelay = Duration.milliseconds(480)
        static let focusRetry = Duration.milliseconds(50)
        static let focusAttempts = 20
    }
}
