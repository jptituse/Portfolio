import PortfolioShared
import PortfolioSharedUI
import SwiftUI

extension View {
    /// Plays over everything: a full-screen cover on iPhone and iPad, and over the window's whole
    /// content on a Mac, under its title bar too, its toolbar hidden meanwhile. The next episode's
    /// player takes the player's place as Up Next moves on, its picture fading in. The player that's up
    /// is the menu bar's Playback commands' (`FocusedValues.player`). Gone into Picture in Picture's
    /// window, its picture's view stays, unseen (`pictureInPictureHost`).
    func playerPresentation(_ navigation: MainNavigationViewModel) -> some View {
        modifier(PlayerPresentationModifier(navigation: navigation))
    }
}

private struct PlayerPresentationModifier: ViewModifier {
    @Bindable var navigation: MainNavigationViewModel
    #if os(macOS)
    /// The window's title bar's height, which the player's controls stay below.
    @State private var titleBarHeight: CGFloat = 0
    #endif

    func body(content: Content) -> some View {
        #if os(iOS)
        content
            .background { pictureInPictureHost }
            .fullScreenCover(item: $navigation.player, onDismiss: navigation.playerDidClose) { presentation in
                player(presentation)
            }
            .focusedSceneValue(\.player, navigation.player?.player)
        #else
        content
            .background { pictureInPictureHost }
            .toolbar(navigation.player == nil ? .automatic : .hidden, for: .windowToolbar)
            .overlay {
                if let presentation = navigation.player {
                    player(presentation)
                        .environment(\.playerTitleBarHeight, titleBarHeight)
                        .ignoresSafeArea()
                        .transition(.opacity)
                }
            }
            // Read outside the player, which ignores it.
            .onGeometryChange(for: CGFloat.self, of: { $0.safeAreaInsets.top }) { titleBarHeight = $0 }
            .animation(Metrics.fade, value: navigation.player == nil)
            .onChange(of: navigation.player?.id) { old, new in
                if old != nil, new == nil { navigation.playerDidClose() }
            }
            .focusedSceneValue(\.player, navigation.player?.player)
        #endif
    }

    /// The picture's view while it plays in Picture in Picture's window, unseen, so the layer the window
    /// shows it from stays in the window as the player goes, rather than in no window at all (mine:
    /// whether AVKit needs it is unchecked). Gone as the player shows again, whose own view then has the
    /// layer: AetherEngine hands it to whichever of its views was last bound or updated.
    @ViewBuilder private var pictureInPictureHost: some View {
        if let player = navigation.pictureInPicturePlayer, navigation.player == nil {
            player.surface
                .opacity(0)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    private func player(_ presentation: PlayerPresentation) -> some View {
        PlayerView(player: presentation.player, fadesIn: presentation.fadesIn) {
            presentation.player.close()
            navigation.closePlayer()
        }
        .id(presentation.player.id)
        // The main UI's environment is its sections', so the player is told what it needs of it.
        .environment(\.hidesSpoilers, navigation.currentProfile.preferences?.hidesSpoilers ?? false)
        .overlay(alignment: .topTrailing) {
            // A full-screen cover hides what's overlaid beneath it.
            RemoteControlMessageView(viewModel: navigation.currentProfile.remoteControl)
                .padding()
                #if os(macOS)
                .padding(.top, titleBarHeight)
                #endif
        }
        .onChange(of: presentation.player.successor?.player.id) {
            if let successor = presentation.player.successor { navigation.playNext(successor) }
        }
    }
}

extension PlayerPresentationModifier {
    struct Metrics {
        static let fade = Animation.easeInOut(duration: 0.3)
    }
}
