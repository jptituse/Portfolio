import PortfolioSharedUI
import SwiftUI

/// The menu bar's Playback menu, and on iPad the keyboard's: Play or Pause (Space), Skip Back (←) and
/// Skip Forward (→) by Settings' amounts, and the player's Subtitles and Audio menus, acting on the player
/// that's up in the key window (`FocusedValues.player`). They're disabled while no player is up, and
/// while its info panel is open, so the arrows and Space work in it.
struct PlaybackCommands: Commands {
    @FocusedValue(\.player) private var player

    var body: some Commands {
        CommandMenu("Playback") {
            Group {
                Button(player?.isPaused == true ? "Play" : "Pause") { player?.togglePlayPause() }
                    .keyboardShortcut(.space, modifiers: [])
                Button("Skip Back") { player?.skip(.back) }
                    .keyboardShortcut(.leftArrow, modifiers: [])
                Button("Skip Forward") { player?.skip(.forward) }
                    .keyboardShortcut(.rightArrow, modifiers: [])
                Divider()
                ForEach(["subtitles", "audio"], id: \.self) { id in
                    if let player, let menu = player.menu(id) {
                        Menu(menu.title) {
                            PlayerMenuContentView(menu: menu, choose: player.chooseFromSystemMenu(_:))
                        }
                    }
                }
            }
            .disabled(player == nil || player?.showsInfo == true)
        }
    }
}
