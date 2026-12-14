import PortfolioSharedUI
import SwiftUI

/// The menu bar's commands, and on iPad the keyboard's: going between sections and back, refreshing,
/// finding, Settings on iPad, and switching profile. They act on the key window's main UI
/// (`FocusedValues.mainNavigation`).
struct PortfolioCommands: Commands {
    @FocusedValue(\.mainNavigation) private var navigation

    var body: some Commands {
        #if os(iOS)
        // The Mac's Settings scene has ⌘, already.
        CommandGroup(replacing: .appSettings) {
            Button("Settings…") { navigation?.isShowingSettings = true }
                .keyboardShortcut(",")
                .disabled(navigation == nil)
        }
        #endif
        CommandGroup(after: .sidebar) {
            Button("Refresh") {
                Task { await navigation?.refresh() }
            }
            .keyboardShortcut("r")
            .disabled(navigation == nil)
        }
        CommandMenu("Go") {
            Button("Back") { navigation?.goBack() }
                .keyboardShortcut("[")
                .disabled(!(navigation?.canGoBack ?? false))
            Divider()
            Group {
                ForEach(Array((navigation?.numberedSections ?? [.home]).enumerated()), id: \.element) { index, section in
                    Button(section.title) { navigation?.show(section) }
                        .keyboardShortcut(Metrics.shortcut(at: index))
                }
                Button("Search") { navigation?.show(.search) }
                    .keyboardShortcut("f")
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

extension PortfolioCommands {
    struct Metrics {
        /// ⌘1 to ⌘9 for the first nine sections, as Mail and Music number their sidebars; none past them.
        static func shortcut(at index: Int) -> KeyboardShortcut? {
            guard index < 9 else { return nil }
            return KeyboardShortcut(KeyEquivalent(Character(String(index + 1))))
        }
    }
}
