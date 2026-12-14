import PortfolioShared
import PortfolioSharedUI
import SwiftUI

extension View {
    /// Plays over everything: a full-screen cover on iPhone and iPad, and over the window's whole
    /// content on a Mac, its toolbar hidden meanwhile. The next episode's player takes the player's place
    /// as Up Next moves on, its picture fading in. The player that's up is the menu bar's Playback
    /// commands' (`FocusedValues.player`).
    func playerPresentation(_ navigation: MainNavigationViewModel) -> some View {
        modifier(PlayerPresentationModifier(navigation: navigation))
    }
}

private struct PlayerPresentationModifier: ViewModifier {
    @Bindable var navigation: MainNavigationViewModel

    func body(content: Content) -> some View {
        #if os(iOS)
        content
            .fullScreenCover(item: $navigation.player, onDismiss: navigation.playerDidClose) { presentation in
                player(presentation)
            }
            .focusedSceneValue(\.player, navigation.player?.player)
        #else
        content
            .toolbar(navigation.player == nil ? .automatic : .hidden, for: .windowToolbar)
            .overlay {
                if let presentation = navigation.player {
                    player(presentation)
                        .ignoresSafeArea()
                        .transition(.opacity)
                }
            }
            .animation(Metrics.fade, value: navigation.player == nil)
            .onChange(of: navigation.player?.id) { old, new in
                if old != nil, new == nil { navigation.playerDidClose() }
            }
            .focusedSceneValue(\.player, navigation.player?.player)
        #endif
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
