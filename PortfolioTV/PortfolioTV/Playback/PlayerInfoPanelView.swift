import PortfolioSharedPlaybackEngine
import PortfolioSharedUI
import SwiftUI

/// The player's info panel, as the system player's: a row of tabs (Info, Up Next once there's a next
/// episode, Cast and Stats) under the transport bar, and what the chosen one shows under them. While the controls show, the tabs sit
/// under the times, faint glass capsules that can't take focus; Down opens the panel, which
/// `PlayerView` slides up with the transport bar, the bar fading away, and the chosen tab's content
/// fades in under the tabs. Focus lands on the chosen tab once it has slid open.
///
/// Focus resting on a tab chooses it (`PlayerInfoViewModel.tabFocused(_:)`): the content showing fades
/// out where it is, and the tab's slides in from the side focus moved toward. Down from a tab goes to
/// its content, Up from the content back to the chosen tab, and Up from the tabs closes it.
///
/// While playback is in a segment to skip, the skip button, such as "Skip Intro", waits at the trailing
/// end of the tabs' row, drawn as a tab, with the controls up or the panel open (the owner's call: the
/// system player shows its contextual actions only while its controls are hidden). In the open panel,
/// Right from the last tab reaches it; with only the controls up, `PlayerView` moves focus to it, and Up
/// from it goes back to the transport bar and Down opens the panel.
struct PlayerInfoPanelView: View {
    let viewModel: PlayerInfoViewModel
    /// Whether it's open: the tabs show which is chosen, and the content shows.
    let isOpen: Bool
    /// Whether the tabs show: while it's open, and under the times while the controls show.
    let showsTabs: Bool
    /// How the tabs come and go, or nil for at once.
    let tabsFade: Animation?
    /// Whether the tabs and content can take focus: once it has slid open, until it has slid closed.
    let takesFocus: Bool
    var focus: FocusState<PlayerView.Focus?>.Binding
    /// Up from the tabs.
    let onClose: () -> Void
    /// Down on the tabs as the panel falls closed, which opens it again.
    let onReopen: () -> Void
    let onStartOver: () -> Void
    /// Play on the Up Next tab: the next episode plays now.
    let onPlayNext: () -> Void
    /// Select on an overview, to read all of it.
    let onShowOverview: (String) -> Void
    /// The TV's mode, for the Stats tab.
    let display: DisplayModeObserver
    /// Select on a Stats column, by its title, to read all of it.
    let onOpenStatsColumn: (String) -> Void
    /// Something was pressed in it, so it stays open.
    let onInput: () -> Void
    /// A tab's content laid out at a height, as it would show: the panel rises as far as the chosen
    /// tab's needs.
    let onContentHeightChange: (PlayerInfoViewModel.Tab, CGFloat) -> Void
    /// What the skip button says, such as "Skip Intro", while it waits at the end of the tabs' row.
    let skipTitle: String?
    /// Whether the skip button can take focus: in the open panel, as the tabs can, and with only the
    /// controls up once focus has been moved to it.
    let skipTakesFocus: Bool
    let onSkip: () -> Void
    /// Up from the skip button with only the controls up, back to the transport bar.
    let onLeaveSkip: () -> Void

    /// When focus last came onto the tabs from elsewhere in the panel. SwiftUI hands a move command to
    /// where focus is once it has moved, so Up from the content into the tabs reached the tabs' Up too,
    /// and closed the panel as focus arrived.
    @State private var arrivedOnTabs: ContinuousClock.Instant?
    @Environment(\.hidesSpoilers) private var hidesSpoilers

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            tabs
            content
        }
        .frame(width: Metrics.width, height: Metrics.height, alignment: .topLeading)
        .onChange(of: focus.wrappedValue) { previous, focused in
            guard takesFocus else { return }
            if case .tab(let tab) = focused {
                viewModel.tabFocused(tab)
                if !Self.isTab(previous) { arrivedOnTabs = .now }
            } else {
                viewModel.tabFocused(nil)
            }
            onInput()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("player.info")
    }

    private var tabs: some View {
        HStack(spacing: Metrics.tabSpacing) {
            ForEach(viewModel.tabs) { tab in
                Button {
                    viewModel.select(tab)
                    onInput()
                } label: {
                    Text(tab.title)
                }
                .buttonStyle(TabButtonStyle(isSelected: isOpen && viewModel.selectedTab == tab, isShown: showsTabs, fade: tabsFade))
                .focused(focus, equals: .tab(tab))
                .disabled(!takesFocus)
                .accessibilityIdentifier("player.info.\(tab.rawValue)")
                .accessibilityAddTraits(viewModel.selectedTab == tab ? .isSelected : [])
            }
            if let skipTitle {
                Spacer(minLength: 0)
                Button {
                    onSkip()
                    onInput()
                } label: {
                    Text(skipTitle)
                }
                .buttonStyle(TabButtonStyle(isSelected: false, isShown: showsTabs, fade: tabsFade))
                .focused(focus, equals: .skipInControls)
                .disabled(!skipTakesFocus)
                .accessibilityIdentifier("player.info.skip")
                .transition(.opacity.animation(PlayerSkipButtonView.Metrics.fade))
            }
        }
        .padding(.top, Metrics.tabTop)
        .frame(width: Metrics.width, height: Metrics.tabRowHeight, alignment: .topLeading)
        .focusSection()
        // Up from the content lands on the chosen tab, wherever it is.
        .defaultFocus(focus, .tab(viewModel.selectedTab), priority: .userInitiated)
        .onMoveCommand { direction in
            // Focus stays on the tab as the panel falls closed: Down then opens it again, rather than
            // being lost on content going away. So does Down from the skip button with only the
            // controls up.
            if direction == .down, !isOpen {
                onReopen()
                return
            }
            // Left from the skip button with only the controls up opens the panel onto the tab beside
            // it (the owner's ask): the tabs can't take focus until the panel is open, so focus had
            // nowhere to go.
            if direction == .left, !isOpen, focus.wrappedValue == .skipInControls {
                if let beside = viewModel.tabs.last { viewModel.select(beside) }
                onReopen()
                return
            }
            guard direction == .up else { return }
            // Up from the skip button with only the controls up goes back to the transport bar.
            if !isOpen, focus.wrappedValue == .skipInControls {
                onLeaveSkip()
                return
            }
            // Not the Up that brought focus here.
            if let arrivedOnTabs, ContinuousClock.now - arrivedOnTabs < Metrics.arrivalPressWindow { return }
            onClose()
        }
    }

    private static func isTab(_ focus: PlayerView.Focus?) -> Bool {
        if case .tab = focus { true } else { false }
    }

    /// The chosen tab's content, the one leaving fading where it is as the next slides in. Each is as tall
    /// as it needs (`fixedSize`), which it says as it lays out, for the panel to rise only so far.
    private var content: some View {
        let tab = viewModel.selectedTab
        return ZStack(alignment: .topLeading) {
            Group {
                switch tab {
                case .info:
                    PlayerInfoDescriptionView(
                        description: viewModel.itemDescription,
                        artworkURL: viewModel.artworkURL(pixelSize:),
                        action: .startOver(onStartOver),
                        focus: focus,
                        onShowOverview: onShowOverview
                    )
                case .upNext:
                    if let next = viewModel.nextEpisodeDescription(hidingSpoilers: hidesSpoilers) {
                        PlayerInfoDescriptionView(
                            description: next,
                            artworkURL: viewModel.nextEpisodeStillURL(pixelSize:),
                            blursArtwork: viewModel.nextEpisodeIsSpoiler(hidingSpoilers: hidesSpoilers),
                            action: .playNext(onPlayNext),
                            focus: focus,
                            onShowOverview: onShowOverview
                        )
                    }
                case .cast:
                    PlayerInfoCastView(viewModel: viewModel, focus: focus)
                case .stats:
                    PlayerInfoStatsView(viewModel: viewModel, display: display, focus: focus, onOpen: onOpenStatsColumn)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self, of: \.size.height) { onContentHeightChange(tab, $0) }
            .id(tab)
            .transition(.asymmetric(
                insertion: AnyTransition.offset(x: Metrics.arrivalOffset * CGFloat(viewModel.tabDirection))
                    .combined(with: .opacity)
                    .animation(Metrics.arriving),
                removal: AnyTransition.opacity.animation(Metrics.leaving)
            ))
        }
        .frame(width: Metrics.width, height: Metrics.contentHeight, alignment: .topLeading)
        .animation(Metrics.arriving, value: viewModel.selectedTab)
        // Over the whole rise, as it opens, and the whole fall, as it closes. Gone entirely while closed:
        // its glass card's top sits at the screen's bottom then, and glass shows at even 2%.
        .opacity(isOpen ? 1 : 0)
        .animation(PlayerView.PanelMetrics.slide, value: isOpen)
        // Not as it falls closed, focus still on a tab.
        .disabled(!takesFocus || !isOpen)
    }
}

extension PlayerInfoPanelView {
    /// A tab, as the system player's (`AVInfoMenuCell`): its name on a glass capsule, lighter while it's
    /// the one chosen in the open panel, and white with dark text, a little larger, with focus.
    ///
    /// A tab hidden is drawn at nothing inside its button, never the button faded out: the tabs are
    /// glass, which showed over a bright picture at even 2%, and a button faded out entirely never takes
    /// focus, even once it shows again.
    struct TabButtonStyle: ButtonStyle {
        let isSelected: Bool
        let isShown: Bool
        let fade: Animation?

        func makeBody(configuration: Configuration) -> some View {
            TabLabel(label: configuration.label, isSelected: isSelected, isPressed: configuration.isPressed, isShown: isShown, fade: fade)
        }
    }

    struct TabLabel<Label: View>: View {
        let label: Label
        let isSelected: Bool
        let isPressed: Bool
        let isShown: Bool
        let fade: Animation?
        @Environment(\.isFocused) private var isFocused
        /// How wide it is, for its capsule to grow the same few points on every side.
        @State private var width: CGFloat = 0

        // Its own looks change on the lift's curve, scoped to them (`animation(_:body:)`): as
        // `animation(_:value:)` on the tab, the chosen tab losing its look as the panel closed took the
        // tab's move down onto the lift's curve too, and it dropped to the bottom ahead of the others.
        var body: some View {
            label
                .foregroundStyle(.white)
                // Dark over the white, with focus, fading as the white does.
                .overlay {
                    label
                        .foregroundStyle(Metrics.focusedTextColor)
                        .animation(Metrics.focusMotion) { $0.opacity(isFocused ? 1 : 0) }
                }
                .font(Metrics.tabFont)
                .padding(.horizontal, Metrics.tabPadding)
                .frame(height: Metrics.tabHeight)
                .onGeometryChange(for: CGFloat.self, of: \.size.width) { width = $0 }
                .background {
                    ZStack {
                        Color.clear
                            .glassEffect(.regular, in: .capsule)
                        Capsule()
                            .fill(.white.opacity(Metrics.selectedOverlayOpacity))
                            .animation(Metrics.focusMotion) { $0.opacity(isSelected && !isFocused ? 1 : 0) }
                        Capsule()
                            .fill(.white)
                            .shadow(color: .black.opacity(Metrics.focusShadowOpacity), radius: Metrics.focusShadowRadius, y: Metrics.focusShadowOffset)
                            .animation(Metrics.focusMotion) { $0.opacity(isFocused ? 1 : 0) }
                    }
                    // A focused tab grows the same few points on every side, whatever its width.
                    .animation(Metrics.focusMotion) { $0.scaleEffect(x: grownScale(isFocused).width, y: grownScale(isFocused).height) }
                }
                .animation(Metrics.focusMotion) { $0.scaleEffect(isPressed ? Metrics.pressedScale : 1) }
                .animation(fade) { $0.opacity(isShown ? 1 : 0) }
        }

        /// How much a focused tab's capsule grows to reach `Metrics.focusGrowth` past it on every side.
        private func grownScale(_ focused: Bool) -> CGSize {
            guard focused, width > 0 else { return CGSize(width: 1, height: 1) }
            return CGSize(width: 1 + 2 * Metrics.focusGrowth / width, height: 1 + 2 * Metrics.focusGrowth / Metrics.tabHeight)
        }
    }

    /// Measured from tvOS 27.2's AVKit player in the simulator, at 1080p points.
    struct Metrics {
        /// The panel, 80 points in from either side of the screen, as the transport bar.
        static let width: CGFloat = 1760
        static let height: CGFloat = 560
        static let tabRowHeight: CGFloat = 128
        /// From the panel's top to the tabs'.
        static let tabTop: CGFloat = 34
        static let tabHeight: CGFloat = 64
        static let tabSpacing: CGFloat = 24
        /// From a tab's ends to its name.
        static let tabPadding: CGFloat = 30
        static var tabFont: Font { .body }
        static let focusGrowth: CGFloat = 4
        static let focusedTextColor = Color(white: 0.1)
        /// The chosen tab's capsule is gray 124 over a dark picture, against 57 for the others' glass.
        static let selectedOverlayOpacity = 0.34
        static let focusShadowOpacity = 0.3
        static let focusShadowRadius: CGFloat = 10
        static let focusShadowOffset: CGFloat = 6
        static let pressedScale: CGFloat = 0.96
        /// The system's lift, 0.12 s.
        static var focusMotion: Animation { .easeOut(duration: 0.12) }
        static let contentHeight: CGFloat = 432
        /// How far the arriving tab's content slides in from, on the spring AVKit's does (mass 1,
        /// stiffness 320, damping 100), settled in about 0.6 s; the leaving one fades over 0.2 s.
        static let arrivalOffset: CGFloat = 100
        static var arriving: Animation { .interpolatingSpring(mass: 1, stiffness: 320, damping: 100) }
        static var leaving: Animation { .easeInOut(duration: 0.2) }
        /// How soon after focus comes onto the tabs an Up is still the one that brought it.
        static let arrivalPressWindow = Duration.milliseconds(250)
    }
}
