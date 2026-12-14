import PortfolioSharedUI
import SwiftUI

extension View {
    /// Plays the main UI's player over everything: a full-screen cover on iPhone and iPad, and over the
    /// whole window on a Mac, which has no full-screen cover.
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
        #else
        content
            .overlay {
                if let presentation = navigation.player {
                    player(presentation)
                        .transition(.opacity)
                }
            }
            .animation(Metrics.fade, value: navigation.player?.id)
            .onChange(of: navigation.player?.id) { old, new in
                if old != nil, new == nil { navigation.playerDidClose() }
            }
        #endif
    }

    private func player(_ presentation: PlayerPresentation) -> some View {
        PlayerView(player: presentation.player) {
            presentation.player.close()
            navigation.closePlayer()
        }
        .id(presentation.player.id)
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
