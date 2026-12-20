import PortfolioShared
import PortfolioSharedPlaybackEngine
import PortfolioSharedUI
import SwiftUI

/// The player, laid out as the TV's on iPhone and iPad, and with glass as the system's on a Mac: the
/// picture and its subtitles, with the controls over them (`PlayerControlsView`), the info panel's tabs
/// under them, and the skip button or the next episode's thumbnail at the bottom trailing corner.
///
/// The controls show on a tap, or on a Mac as the pointer moves, and hide after a few seconds while it
/// plays (the shared player's `controlsTimeout`), the pointer hiding with them on a Mac. A double tap
/// skips on iPhone and iPad, and a double click toggles the window's full screen on a Mac
/// (`PlayerControlsViewModel`).
///
/// The keyboard: Space plays and pauses, ← and → skip (the menu bar's Playback commands,
/// `PlaybackCommands`), K, J and L do the same, Esc puts away a spot being picked or the info panel,
/// then leaves full screen on a Mac, then closes the player, and on a Mac F and ⌘↩ toggle full screen.
///
/// Going to the background pauses it, unless Picture in Picture's window opens as it goes, as it does by
/// itself on iPhone and iPad while it plays: then it plays on there. It plays on there, too, as the
/// window takes it from the player's button, the player going but not closing (`MainNavigationViewModel`).
/// As Up Next moves on, the picture fades away and the next episode's player takes this one's place, its
/// picture fading in (`fadesIn`).
struct PlayerView: View {
    let player: PlayerViewModel
    let close: () -> Void

    @State private var controls: PlayerControlsViewModel
    /// Whether the picture shows: it fades away as the next episode is chosen, and the next one's in.
    @State private var showsPicture: Bool
    /// How wide the player is, for which side a double tap is on.
    @State private var width: CGFloat = 0
    @FocusState private var hasKeyFocus: Bool
    @Environment(\.scenePhase) private var scenePhase
    #if os(macOS)
    @State private var window = PlayerWindow()
    #endif

    /// - Parameter fadesIn: whether the picture fades in, as the next episode's does once Up Next has
    ///   moved on.
    init(player: PlayerViewModel, fadesIn: Bool = false, close: @escaping () -> Void) {
        self.player = player
        self.close = close
        _controls = State(initialValue: PlayerControlsViewModel(player: player))
        _showsPicture = State(initialValue: !fadesIn)
    }

    var body: some View {
        ZStack {
            Color.black
                .ignoresSafeArea()
            Group {
                player.surface
                    .opacity(showsPicture ? 1 : 0)
                if player.isWaiting {
                    ProgressView()
                        .controlSize(.large)
                        .tint(.white)
                }
                if let message = player.message {
                    Text(message)
                        .foregroundStyle(.white.opacity(Metrics.messageOpacity))
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: Metrics.messageWidth)
                        .padding()
                }
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)
            touchSurface
            LinearGradient(colors: [.black.opacity(Metrics.topScrimOpacity), .clear, .clear, .black.opacity(Metrics.scrimOpacity)], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
                .opacity(player.showsControls ? 1 : 0)
                .allowsHitTesting(false)
            // Above the darkened bottom, and rising above the controls as they show.
            player.subtitles
                .opacity(showsPicture ? 1 : 0)
                .environment(\.subtitlesBottomInset, player.showsControls ? Metrics.subtitlesAboveControls + (player.info == nil ? 0 : Metrics.tabsHeight) : 0)
                .environment(\.drawsOriginalSubtitles, player.showsOriginalSubtitles)
                .ignoresSafeArea()
                .allowsHitTesting(false)
            controlsView
                .opacity(player.showsControls ? 1 : 0)
                .allowsHitTesting(player.showsControls)
            corner
        }
        .animation(Metrics.controlsFade, value: player.showsControls)
        .animation(Metrics.controlsFade, value: controls.corner)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("player")
        .accessibilityValue(player.statusName)
        .accessibilityAction(.escape, close)
        #if os(iOS)
        .accessibilityAction(.magicTap, player.togglePlayPause)
        #endif
        .focusable()
        .focusEffectDisabled()
        .focused($hasKeyFocus)
        .onKeyPress(phases: .down) { press in
            guard let command = PlayerControlsViewModel.command(for: press.key, modifiers: press.modifiers) else { return .ignored }
            perform(command)
            return .handled
        }
        #if os(iOS)
        .statusBarHidden()
        .persistentSystemOverlays(player.showsControls ? .automatic : .hidden)
        #else
        .pointerVisibility(controls.hidesPointer ? .hidden : .automatic)
        .background { PlayerWindowReader(window: window) }
        #endif
        .onContinuousHover { phase in
            switch phase {
            case .active(let location): controls.pointerMoved(to: location)
            case .ended: controls.pointerLeft()
            }
        }
        .onAppear(perform: appeared)
        // Gone into Picture in Picture's window, it plays on there.
        .onDisappear { if player.pictureInPicture?.isActive != true { player.close() } }
        .onChange(of: player.hasEnded) { _, ended in
            if ended { close() }
        }
        // Another app, or the server's dashboard, stopped it.
        .onChange(of: player.isStopRequested) { _, stops in
            if stops { close() }
        }
        .onChange(of: player.upNext?.stage) { _, stage in
            if stage == .leaving { leaveForNextEpisode() }
        }
        // Keys come back to it once the info panel has closed.
        .onChange(of: player.showsInfo) { _, shows in
            if !shows { hasKeyFocus = true }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { enteredBackground() }
        }
        // Find Subtitles, from Subtitles › Language: a sheet, as the system's menus can't fill in as the
        // server answers. Playback plays on under it.
        .sheet(isPresented: Binding(get: { player.showsSubtitleSearch }, set: { player.showSubtitleSearch($0) })) {
            if let search = player.subtitleSearch {
                FindSubtitlesView(search: search, isOverPlayer: true)
            }
        }
        // And keys once it has gone.
        .onChange(of: player.showsSubtitleSearch) { _, shows in
            if !shows { hasKeyFocus = true }
        }
    }

    private var controlsView: some View {
        #if os(macOS)
        PlayerControlsView(controls: controls, close: close, window: window)
        #else
        PlayerControlsView(controls: controls, close: close)
        #endif
    }

    /// Under the controls, the picture takes taps and clicks: on iPhone and iPad a tap shows or hides
    /// the controls and a double tap skips on the side it lands; on a Mac a click plays or pauses and a
    /// double click toggles full screen.
    private var touchSurface: some View {
        Color.clear
            .contentShape(.rect)
            .ignoresSafeArea()
            .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { width = $0 }
            #if os(iOS)
            .onTapGesture(count: 2, coordinateSpace: .local) { location in
                controls.skip(atFraction: width > 0 ? location.x / width : 0.5)
            }
            .onTapGesture(perform: controls.toggleControls)
            #else
            .onTapGesture(count: 2, perform: toggleFullScreen)
            .onTapGesture(perform: controls.playOrPause)
            #endif
            .accessibilityHidden(true)
    }

    /// The skip button or the next episode's thumbnail, at the bottom trailing corner: above the
    /// controls while they show.
    @ViewBuilder private var corner: some View {
        Group {
            switch controls.corner {
            case .upNext(let upNext):
                PlayerUpNextView(viewModel: upNext, onPlay: player.playUpNextNow)
                    .transition(.opacity)
            case .skip(let title):
                PlayerSkipButtonView(title: title, action: player.skipSegment)
                    .transition(.opacity)
            case nil:
                EmptyView()
            }
        }
        .onHover(perform: controls.pointerOverControls(_:))
        // Out of the way of the open panel's card, which says what's next itself.
        .opacity(player.showsInfo ? 0 : 1)
        .allowsHitTesting(!player.showsInfo)
        .padding(.bottom, player.showsControls ? cornerAboveControls : 0)
        .padding(Metrics.cornerInset)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
    }

    /// Above the controls' bottom stack while it shows, and its tabs.
    private var cornerAboveControls: CGFloat {
        Metrics.cornerAboveControls + (player.info == nil ? 0 : Metrics.tabsHeight)
    }

    private var isFullScreen: Bool {
        #if os(macOS)
        window.isFullScreen
        #else
        false
        #endif
    }

    private func toggleFullScreen() {
        #if os(macOS)
        window.toggleFullScreen()
        #endif
    }

    private func perform(_ command: PlayerControlsViewModel.Command) {
        switch controls.perform(command, isFullScreen: isFullScreen) {
        case .toggleFullScreen, .leaveFullScreen: toggleFullScreen()
        case .close: close()
        case nil: break
        }
    }

    /// Starts playing, the picture fading in if it follows another episode, with keys going to it. Back
    /// from Picture in Picture's window, as it asked, the window closes into it.
    private func appeared() {
        player.start()
        player.pictureInPicture?.playerRestored()
        hasKeyFocus = true
        if !showsPicture {
            withAnimation(PlayerUpNextView.Metrics.pictureArrives) { showsPicture = true }
        }
    }

    /// The app has gone to the background: it pauses, unless Picture in Picture's window opens, which
    /// the system may do a moment after (`pictureInPictureWait`, mine), as the app goes.
    private func enteredBackground() {
        guard let pictureInPicture = player.pictureInPicture, pictureInPicture.isPossible else {
            player.enteredBackground()
            return
        }
        Task {
            if !pictureInPicture.isActive { try? await Task.sleep(for: Metrics.pictureInPictureWait) }
            if !pictureInPicture.isActive { player.enteredBackground() }
        }
    }

    /// Moving on to the next episode: the thumbnail and the picture fade away, and once they've gone,
    /// the next episode's player takes over.
    private func leaveForNextEpisode() {
        withAnimation(PlayerUpNextView.Metrics.pictureLeaves) { showsPicture = false }
        Task {
            try? await Task.sleep(for: PlayerUpNextView.Metrics.pictureGone)
            player.playNextEpisode()
        }
    }
}

extension PlayerView {
    struct Metrics {
        static let messageWidth: CGFloat = 480
        static let messageOpacity = 0.7
        static let scrimOpacity = 0.6
        static let topScrimOpacity = 0.4
        /// The controls fading in and out, as the system player's, on UIKit's ease-in-out.
        static var controlsFade: Animation { .easeInOut(duration: 0.25) }
        /// Subtitles above the controls' bottom bar while it shows: about its height, with room.
        static let subtitlesAboveControls: CGFloat = 150
        /// The corner above the controls' bottom bar while it shows.
        static let cornerAboveControls: CGFloat = 130
        /// The info panel's tabs under the bar, and the room above them.
        static let tabsHeight: CGFloat = 56
        static let cornerInset: CGFloat = 20
        /// How long going to the background waits for Picture in Picture's window to open before pausing.
        static let pictureInPictureWait = Duration.seconds(1)
    }
}
