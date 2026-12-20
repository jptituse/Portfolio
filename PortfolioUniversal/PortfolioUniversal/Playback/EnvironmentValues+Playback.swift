import SwiftUI

extension EnvironmentValues {
    /// How far below the top of a Mac's window the player's controls start: its title bar's height,
    /// read where the player is presented, since the player itself fills the window, under the title bar
    /// too, and so sees no safe area of its own.
    @Entry var playerTitleBarHeight: CGFloat = 0
}
