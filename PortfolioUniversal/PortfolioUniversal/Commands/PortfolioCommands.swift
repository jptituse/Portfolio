import PortfolioSharedUI
import SwiftUI

/// The menu bar's commands, and on iPad the keyboard's: going between sections, refreshing, finding,
/// and switching profile. They act on the key window's main UI (`FocusedValues.mainNavigation`).
struct PortfolioCommands: Commands {
    @FocusedValue(\.mainNavigation) private var navigation

    var body: some Commands {
        CommandGroup(after: .sidebar) {
            Button("Refresh") {
                Task { await navigation?.refresh() }
            }
            .keyboardShortcut("r")
            .disabled(navigation == nil)
        }
        CommandMenu("Go") {
            Group {
                Button("Home") { navigation?.show(.home) }
                    .keyboardShortcut("1")
                Button("Search") { navigation?.show(.search) }
                    .keyboardShortcut("f")
                // FIXME: Each library, Discover and Requests, and Back (#106).
            }
            .disabled(navigation == nil)
        }
        CommandMenu("Profile") {
            Button("Switch Profile") { navigation?.currentProfile.switchProfile() }
                .keyboardShortcut("p", modifiers: [.command, .shift])
                .disabled(navigation == nil)
        }
        BrowsingCommands()
        PlaybackCommands()
    }
}
