import PortfolioSharedUI
import SwiftUI

/// The player's controls over the picture. On iPhone and iPad they're laid out as the TV's (the owner's
/// ask: "The player layout should be the same on all platforms and it should be the same as the tvOS
/// version with the tabs bellow the playback bar and all"): a close button at the top leading corner,
/// and at the bottom, what's playing (what it belongs to over its title) with the menu buttons at the
/// other end of its line, the scrubber, the elapsed and remaining times under it, and under them the info
/// panel's tabs (`PlayerInfoTabsView`). Choosing a tab opens the panel: the whole stack rises, the tab's
/// card under the tabs (`PlayerInfoPanelView`), as the TV's does.
///
/// On a Mac they're glass as QuickTime's are, with the tabs still under the bar (the owner's ask, from a
/// picture of the system's player: "needs more glass and look like this but with the info etc tabs
/// bellow the bar"): Close and Full Screen in a glass capsule at the top leading corner
/// (`WindowButtonsView`), the volume and a speaker that mutes in one at the top trailing corner
/// (`VolumeView`), the title at the bottom leading corner with the menus in one capsule at the other end
/// of its line (`PlayerMenusView`), and the scrubber in a glass bar as wide as the controls, between the
/// elapsed and remaining times (`transportBar`). The system's picture has Picture in Picture, AirPlay and
/// Share where Close and Full Screen are, which the player doesn't do.
///
/// The TV's line has only the menus, since its remote plays, pauses and skips; here there are skip back,
/// play or pause and skip forward too, which a touch screen needs (mine), in the middle of the picture,
/// as the system's player centers them (the owner's ask), in glass circles of AVKit's sizes
/// (`CenterTransportView`, measured from iOS 27.2's `AVPlayerViewController`), rising out of the way of
/// what's below where they'd come too near it. Every other button's icon has the same square frame, so
/// their circles are one size, whatever the symbol's shape (`PlayerButtonLabelStyle`).
///
/// Only the scrubber and the times follow the time (`PlayerScrubberView`, `TimesView`, `TimeLabel`), so
/// nothing else is drawn again as the media plays, as on the TV.
struct PlayerControlsView: View {
    let controls: PlayerControlsViewModel
    let close: () -> Void
    #if os(macOS)
    /// The window it's in, whose full screen its button toggles.
    let window: PlayerWindow
    #endif

    /// Where what the transport keeps clear of is, in the controls' own space, and how big the
    /// transport and the controls are (`transportLift`).
    @State private var obstacles: [Obstacle: CGRect] = [:]
    @State private var area: CGSize = .zero
    @State private var transportSize: CGSize = .zero

    var body: some View {
        let player = controls.player
        ZStack {
            VStack(spacing: 0) {
                topBar
                Spacer(minLength: 0)
                bottomStack
            }
            // Out of the way of the info panel as it rises over the middle, fading alone, so it rises
            // with the stack rather than on the fade's curve.
            CenterTransportView(controls: controls)
                .onGeometryChange(for: CGSize.self, of: \.size) { transportSize = $0 }
                .onHover(perform: controls.pointerOverControls(_:))
                .offset(y: -transportLift)
                .animation(Metrics.scrubbingFade) { $0.opacity(controls.showsInfo ? 0 : 1) }
        }
        .onGeometryChange(for: CGSize.self, of: \.size) { area = $0 }
        .coordinateSpace(.named(Self.space))
        .labelStyle(PlayerButtonLabelStyle())
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .controlSize(.large)
        .foregroundStyle(.white)
        .padding(Metrics.padding)
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .contain)
        .accessibilityHidden(!player.showsControls)
    }

    /// Close at the leading end, and on a Mac, Full Screen beside it and the volume at the other end.
    private var topBar: some View {
        HStack(alignment: .top) {
            #if os(macOS)
            WindowButtonsView(close: close, window: window)
                .onHover(perform: controls.pointerOverControls(_:))
            Spacer()
            VolumeView(controls: controls)
                .onHover(perform: controls.pointerOverControls(_:))
            #else
            Button("Close", systemImage: "xmark", action: close)
                .accessibilityIdentifier("player.close")
                .onHover(perform: controls.pointerOverControls(_:))
            Spacer()
            #endif
        }
        .modifier(ObstacleFrame(obstacle: .close, frames: $obstacles))
    }

    private var bottomStack: some View {
        let player = controls.player
        return VStack(alignment: .leading, spacing: Metrics.barSpacing) {
            // The buttons beside the title where it fits whole, else under it, as on an iPhone held upright.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .bottom, spacing: Metrics.titleSpacing) {
                    titleBlock
                        .modifier(ObstacleFrame(obstacle: .title, frames: $obstacles))
                    Spacer(minLength: 0)
                    PlayerMenusView(controls: controls)
                        .modifier(ObstacleFrame(obstacle: .menus, frames: $obstacles))
                }
                VStack(alignment: .leading, spacing: Metrics.barSpacing) {
                    titleBlock
                        .modifier(ObstacleFrame(obstacle: .title, frames: $obstacles))
                    HStack {
                        Spacer(minLength: 0)
                        PlayerMenusView(controls: controls)
                            .modifier(ObstacleFrame(obstacle: .menus, frames: $obstacles))
                    }
                }
            }
            // The server's picture of the spot takes its place while scrubbing, as on the TV.
            .animation(Metrics.scrubbingFade) { $0.opacity(player.isScrubbing ? 0 : 1) }
            transportBar
            if let info = player.info {
                PlayerInfoTabsView(viewModel: info, controls: controls)
                    .padding(.top, Metrics.tabsTop)
                    .animation(Metrics.scrubbingFade) { $0.opacity(player.isScrubbing ? 0 : 1) }
                if controls.showsInfo {
                    PlayerInfoPanelView(viewModel: info, player: player)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
        }
        .frame(maxWidth: Metrics.barMaxWidth)
        .animation(Metrics.panelRise, value: controls.showsInfo)
        .onHover(perform: controls.pointerOverControls(_:))
    }

    /// The scrubber and the times: on a Mac in a glass bar, the times at its ends, and elsewhere the
    /// times under the scrubber, as the TV has them.
    @ViewBuilder private var transportBar: some View {
        #if os(macOS)
        HStack(spacing: Metrics.barTimeSpacing) {
            TimeLabel(controls: controls, isRemaining: false)
            PlayerScrubberView(controls: controls)
            TimeLabel(controls: controls, isRemaining: true)
        }
        .padding(.horizontal, Metrics.barInset)
        .frame(height: Metrics.barHeight)
        .glassEffect(.regular, in: .capsule)
        #else
        PlayerScrubberView(controls: controls)
        TimesView(controls: controls)
        #endif
    }

    nonisolated private static let space = "playerControls"

    /// What the transport in the middle keeps clear of.
    enum Obstacle {
        case close, title, menus
    }

    /// How far the transport rises from the middle of the picture to keep `transportClearance` from the
    /// title and the menus where it would come nearer, as on an iPhone Duo on its side, where it all
    /// but touched the menus (seen in the simulator; mine), or a small window on a Mac: elsewhere it's
    /// in the middle, as AVKit has it. It never rises nearer the buttons at the top than that.
    private var transportLift: CGFloat {
        guard transportSize != .zero else { return 0 }
        let frame = CGRect(
            x: (area.width - transportSize.width) / 2, y: (area.height - transportSize.height) / 2,
            width: transportSize.width, height: transportSize.height
        )
        let reach = frame.insetBy(dx: -Metrics.transportClearance, dy: -Metrics.transportClearance)
        let lift = [Obstacle.title, .menus].compactMap { obstacles[$0] }
            .filter { $0.minX < reach.maxX && $0.maxX > reach.minX }
            .map { reach.maxY - $0.minY }
            .max() ?? 0
        let ceiling = reach.minY - (obstacles[.close]?.maxY ?? 0)
        return max(0, min(lift, ceiling))
    }

    /// Reports a view's frame in the controls' space as an obstacle for the transport.
    struct ObstacleFrame: ViewModifier {
        let obstacle: Obstacle
        let frames: Binding<[Obstacle: CGRect]>

        func body(content: Content) -> some View {
            content.onGeometryChange(for: CGRect.self) { $0.frame(in: .named(PlayerControlsView.space)) } action: {
                frames.wrappedValue[obstacle] = $0
            }
        }
    }

    /// What it belongs to over its title.
    private var titleBlock: some View {
        let player = controls.player
        return VStack(alignment: .leading, spacing: Metrics.titleLineSpacing) {
            if let subtitle = player.subtitle {
                Text(subtitle)
                    .font(.app(.subheadline))
                    .foregroundStyle(.white.opacity(Metrics.subtitleOpacity))
            }
            Text(player.title)
                .font(.app(.title3).bold())
        }
        .lineLimit(1)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

extension PlayerControlsView {
    #if os(macOS)
    /// Close and Full Screen, in a glass capsule at the top leading corner, as the system's player has
    /// its window's buttons.
    struct WindowButtonsView: View {
        let close: () -> Void
        let window: PlayerWindow

        var body: some View {
            HStack(spacing: 0) {
                Button("Close", systemImage: "xmark", action: close)
                    .accessibilityIdentifier("player.close")
                Button(
                    window.isFullScreen ? "Exit Full Screen" : "Enter Full Screen",
                    systemImage: window.isFullScreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                    action: window.toggleFullScreen
                )
                .contentTransition(.symbolEffect(.replace))
                .accessibilityIdentifier("player.fullScreen")
            }
            .modifier(GlassCapsule())
        }
    }

    /// How loud it plays, and a speaker that mutes and unmutes (`PlayerControlsViewModel.toggleMute()`),
    /// in a glass capsule at the top trailing corner, as the system's player has them. It's remembered
    /// for the next player (`PlayerViewModel.volume`).
    struct VolumeView: View {
        let controls: PlayerControlsViewModel

        var body: some View {
            @Bindable var player = controls.player
            HStack(spacing: Metrics.volumeSpacing) {
                Slider(value: $player.volume, in: 0...1)
                    .controlSize(.small)
                    .tint(.white)
                    .frame(width: Metrics.volumeWidth)
                    .accessibilityLabel("Volume")
                    .accessibilityIdentifier("player.volume")
                Button(player.volume > 0 ? "Mute" : "Unmute", systemImage: controls.volumeSymbol, action: controls.toggleMute)
                    .contentTransition(.symbolEffect(.replace))
                    .accessibilityIdentifier("player.mute")
            }
            .padding(.leading, Metrics.volumeLeading)
            .modifier(GlassCapsule())
        }
    }

    /// Buttons side by side in one glass capsule, as the system's player groups them: each a square
    /// around its symbol, dimming while it's pressed.
    struct GlassCapsule: ViewModifier {
        func body(content: Content) -> some View {
            content
                .buttonStyle(CapsuleItemButtonStyle())
                .padding(.horizontal, Metrics.capsuleInset)
                .glassEffect(.regular, in: .capsule)
        }
    }

    struct CapsuleItemButtonStyle: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .font(Metrics.capsuleSymbolFont)
                .frame(width: Metrics.capsuleItemSide, height: Metrics.capsuleItemSide)
                .contentShape(.rect)
                .opacity(configuration.isPressed ? Metrics.pressedOpacity : 1)
        }
    }

    /// The elapsed time at the bar's start, or what's left at its end, following the time.
    struct TimeLabel: View {
        let controls: PlayerControlsViewModel
        let isRemaining: Bool

        var body: some View {
            Text(isRemaining ? controls.player.remainingLabel : controls.player.elapsedLabel)
                .font(Metrics.barTimeFont)
                .monospacedDigit()
                .foregroundStyle(.white.opacity(Metrics.timesOpacity))
                .accessibilityHidden(true)
        }
    }
    #endif

    /// Skip back by Settings' amount, play or pause, and skip forward, each named for the amount
    /// (`gobackward.10`, `goforward.30`), in the middle of the picture as iOS's own player has them:
    /// glass circles of 52 points around 24-point bold symbols, and 72 around a 27-point one, 35 points
    /// apart on an iPhone held upright and 68 on its side, on iPad and on a Mac (measured from iOS
    /// 27.2's `AVPlayerViewController` in the simulator, its symbols fitted to their ink; a Mac's the
    /// same, mine).
    struct CenterTransportView: View {
        let controls: PlayerControlsViewModel

        #if os(iOS)
        @Environment(\.horizontalSizeClass) private var horizontalSizeClass
        @Environment(\.verticalSizeClass) private var verticalSizeClass
        #endif

        var body: some View {
            let player = controls.player
            HStack(spacing: spacing) {
                button("Skip Back", symbol: player.skipSymbol(.back), identifier: "player.skipBack") { player.skip(.back) }
                button(player.isPaused ? "Play" : "Pause", symbol: player.isPaused ? "play.fill" : "pause.fill",
                       isMain: true, identifier: "player.playPause", action: player.togglePlayPause)
                button("Skip Forward", symbol: player.skipSymbol(.forward), identifier: "player.skipForward") { player.skip(.forward) }
            }
        }

        private var spacing: CGFloat {
            #if os(iOS)
            horizontalSizeClass == .regular || verticalSizeClass == .compact ? Metrics.wideSpacing : Metrics.spacing
            #else
            Metrics.wideSpacing
            #endif
        }

        private func button(_ title: String, symbol: String, isMain: Bool = false, identifier: String, action: @escaping () -> Void) -> some View {
            Button(action: action) {
                Image(systemName: symbol)
                    .font(.system(size: isMain ? Metrics.mainSymbolSize : Metrics.symbolSize, weight: .bold))
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: isMain ? Metrics.mainDiameter : Metrics.diameter, height: isMain ? Metrics.mainDiameter : Metrics.diameter)
                    .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .glassEffect(.regular.interactive(), in: .circle)
            .accessibilityLabel(title)
            .accessibilityIdentifier(identifier)
        }

        struct Metrics {
            static let diameter: CGFloat = 52
            static let mainDiameter: CGFloat = 72
            static let symbolSize: CGFloat = 24
            static let mainSymbolSize: CGFloat = 27
            static let spacing: CGFloat = 35
            static let wideSpacing: CGFloat = 68
        }
    }

    /// A button's symbol alone, in a square frame, so every glass circle is one size: left to its symbol,
    /// a circle hugs it, and the ellipsis's, short as it is, came out smaller than the others.
    struct PlayerButtonLabelStyle: LabelStyle {
        @ScaledMetric(relativeTo: .body) private var side = Metrics.iconSide

        func makeBody(configuration: Configuration) -> some View {
            Label {
                configuration.title
            } icon: {
                configuration.icon
                    .frame(width: side, height: side)
            }
            .labelStyle(.iconOnly)
        }
    }

    /// The elapsed time at the bar's start and what's left at its end, following the time.
    struct TimesView: View {
        let controls: PlayerControlsViewModel

        var body: some View {
            let player = controls.player
            HStack {
                Text(player.elapsedLabel)
                Spacer()
                Text(player.remainingLabel)
            }
            .font(.app(.caption).bold())
            .monospacedDigit()
            .foregroundStyle(.white.opacity(Metrics.timesOpacity))
            .accessibilityHidden(true)
        }
    }

    struct Metrics {
        /// How big every button's symbol's frame is (`PlayerButtonLabelStyle`): about the tallest symbol's
        /// size at the controls' size, so none grows (mine).
        static var iconSide: CGFloat {
            #if os(macOS)
            18
            #else
            24
            #endif
        }
        static let padding: CGFloat = 20
        static let barSpacing: CGFloat = 10
        static let titleSpacing: CGFloat = 16
        static let titleLineSpacing: CGFloat = 2
        static let subtitleOpacity = 0.7
        static let timesOpacity = 0.8
        /// Room above the tabs, as the TV leaves under its times.
        static let tabsTop: CGFloat = 6
        #if os(macOS)
        /// A Mac's glass bar, as tall as the system player's looks, the times inside its ends (mine).
        static let barHeight: CGFloat = 44
        static let barInset: CGFloat = 18
        static let barTimeSpacing: CGFloat = 14
        static let barTimeFont = Font.app(.callout).weight(.medium)
        /// The buttons grouped in a glass capsule: squares as tall as the bar, symbols a little larger
        /// than the text (mine).
        static let capsuleItemSide: CGFloat = 40
        static let capsuleInset: CGFloat = 4
        static let capsuleSymbolFont = Font.system(size: 16, weight: .medium)
        static let pressedOpacity = 0.5
        /// The volume's slider, as wide as the system player's.
        static let volumeWidth: CGFloat = 100
        static let volumeSpacing: CGFloat = 4
        static let volumeLeading: CGFloat = 14
        #endif
        /// On a wide window the controls stop short of the edges, as the system player's do.
        static let barMaxWidth: CGFloat = 1100
        /// The least room between the transport in the middle and the title, the menus and the close
        /// button (mine).
        static let transportClearance: CGFloat = 20
        static var scrubbingFade: Animation { .easeInOut(duration: 0.15) }
        /// The stack rising as the panel opens, and falling as it closes: the TV's tabs' spring (mass 1,
        /// stiffness 320, damping 100, so without bounce).
        static var panelRise: Animation { .interpolatingSpring(mass: 1, stiffness: 320, damping: 100) }
    }
}
