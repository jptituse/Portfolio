import PortfolioSharedUI
import SwiftUI

/// The info panel's tabs under the player's times, as the TV's (the owner's ask): Info, Up Next once the
/// player has found the next episode, Cast and Stats, each a glass capsule. Choosing one opens the panel
/// on it (`PlayerInfoPanelView`), the controls rising over it; choosing another moves the panel to it,
/// and choosing the one open closes it. The one open is white with dark text, as the TV draws the
/// chosen tab with focus: a fill over its glass, which stays as it is, open or not, changing on a
/// fade of its own scoped to its colors (`animation(_:body:)`), as the TV's tabs' fades are.
///
/// The tab pressed is the one that opens or closes the panel, so it's let go of just as the stack starts
/// to rise or fall, and nothing of the press may move it on a curve of its own: its glass is plain, not
/// interactive, around the button rather than in its label, and the press only dims the label, on a fade
/// scoped to its opacity (`TabButtonStyle`). Interactive glass grows under a finger or the pointer and
/// springs back as it's let go, on a spring of its own: the tab pressed moved on that as well as on the
/// stack's, so it jumped on a Mac and trailed the others on iOS (the owner saw both, and again once its
/// glass no longer changed as it opened). That cause is read from what each does, not seen.
struct PlayerInfoTabsView: View {
    let viewModel: PlayerInfoViewModel
    let controls: PlayerControlsViewModel

    var body: some View {
        HStack(spacing: Metrics.spacing) {
            ForEach(viewModel.tabs) { tab in
                let isOpen = controls.showsInfo && viewModel.selectedTab == tab
                Button {
                    choose(tab)
                } label: {
                    Text(tab.title)
                        .font(.app(.callout).weight(.semibold))
                        .animation(Metrics.change) { $0.foregroundStyle(isOpen ? .black : .white) }
                        .padding(.horizontal, Metrics.horizontalPadding)
                        .padding(.vertical, Metrics.verticalPadding)
                        .background {
                            Capsule()
                                .fill(.white)
                                .animation(Metrics.change) { $0.opacity(isOpen ? Metrics.openOpacity : 0) }
                        }
                        .contentShape(.capsule)
                }
                .buttonStyle(TabButtonStyle())
                .glassEffect(.regular, in: .capsule)
                .accessibilityIdentifier("player.tab.\(tab.rawValue)")
                .accessibilityAddTraits(isOpen ? .isSelected : [])
            }
        }
    }

    private func choose(_ tab: PlayerInfoViewModel.Tab) {
        if controls.showsInfo, viewModel.selectedTab == tab {
            controls.setShowsInfo(false)
            return
        }
        viewModel.select(tab)
        if !controls.showsInfo { controls.setShowsInfo(true) }
    }

    /// Dims a tab's label while it's pressed, on a fade scoped to its opacity, so the press animates
    /// nothing else, its place least of all.
    struct TabButtonStyle: ButtonStyle {
        func makeBody(configuration: Configuration) -> some View {
            configuration.label
                .animation(Metrics.change) { $0.opacity(configuration.isPressed ? Metrics.pressedOpacity : 1) }
        }
    }
}

extension PlayerInfoTabsView {
    struct Metrics {
        static let spacing: CGFloat = 12
        static let horizontalPadding: CGFloat = 18
        static let verticalPadding: CGFloat = 9
        static let openOpacity = 0.92
        static let pressedOpacity = 0.6
        static var change: Animation { .easeInOut(duration: 0.2) }
    }
}

/// The open tab's card under the tabs, as the TV's: Info (what's playing, with Start Over), Up Next (the
/// next episode, with Play), Cast and Stats, each on glass, at most `maxHeight` tall, what's more
/// scrolling. Choosing another tab slides the next card in from the side it's on, as the TV's do. The
/// chosen tab is kept while the player is open, so it opens on it again
/// (`PlayerInfoViewModel.selectedTab`).
struct PlayerInfoPanelView: View {
    let viewModel: PlayerInfoViewModel
    let player: PlayerViewModel

    @Environment(\.hidesSpoilers) private var hidesSpoilers
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    var body: some View {
        ZStack(alignment: .topLeading) {
            content
                .id(viewModel.selectedTab)
                .transition(.push(from: viewModel.tabDirection > 0 ? .trailing : .leading))
        }
        .frame(maxWidth: .infinity, maxHeight: maxHeight, alignment: .topLeading)
        .fixedSize(horizontal: false, vertical: true)
        .clipShape(.rect(cornerRadius: Metrics.cornerRadius, style: .continuous))
        .glassEffect(.regular, in: .rect(cornerRadius: Metrics.cornerRadius, style: .continuous))
        .animation(PlayerControlsView.Metrics.panelRise, value: viewModel.selectedTab)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("player.infoPanel")
    }

    /// Less on a phone on its side, so the controls over it still fit.
    private var maxHeight: CGFloat {
        verticalSizeClass == .compact ? Metrics.compactMaxHeight : Metrics.maxHeight
    }

    @ViewBuilder private var content: some View {
        switch viewModel.selectedTab {
        case .info:
            PlayerInfoDescriptionView(
                description: viewModel.itemDescription,
                artworkURL: viewModel.artworkURL(pixelSize:),
                action: PlayerInfoDescriptionView.Action(title: "Start Over", systemImage: "arrow.counterclockwise", perform: player.startOver)
            )
        case .upNext:
            if let description = viewModel.nextEpisodeDescription(hidingSpoilers: hidesSpoilers) {
                PlayerInfoDescriptionView(
                    description: description,
                    artworkURL: viewModel.nextEpisodeStillURL(pixelSize:),
                    blursArtwork: viewModel.nextEpisodeIsSpoiler(hidingSpoilers: hidesSpoilers),
                    action: PlayerInfoDescriptionView.Action(title: "Play", systemImage: "play.fill", perform: player.playNextEpisodeNow)
                )
            }
        case .cast:
            PlayerInfoCastView(viewModel: viewModel)
        case .stats:
            PlayerInfoStatsView(viewModel: viewModel)
        }
    }
}

extension PlayerInfoPanelView {
    struct Metrics {
        static let cornerRadius: CGFloat = 28
        /// As tall as the TV's card reads, at these screens' sizes. Mine.
        static let maxHeight: CGFloat = 280
        static let compactMaxHeight: CGFloat = 150
    }
}
