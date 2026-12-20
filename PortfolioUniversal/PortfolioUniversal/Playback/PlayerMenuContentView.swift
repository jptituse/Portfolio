import PortfolioSharedUI
import SwiftUI

/// What's in one of the player's menus (`PlayerMenu`), as a system menu's items: each section under its
/// header, a choice or a toggle checked while it's chosen or on, and a submenu as a menu of its own, what's
/// chosen in it under its name. It's the player's Subtitles, Audio and More buttons' menus, and the menu
/// bar's Playback menu's Subtitles and Audio (`PlaybackCommands`).
///
/// Choosing goes through the player (`PlayerViewModel.chooseFromSystemMenu(_:)`), which makes a choice
/// or flips a toggle, or opens Find Subtitles' sheet. Submenus open as the system's do, so the player
/// never hears of them opening.
struct PlayerMenuContentView: View {
    let menu: PlayerMenu
    /// Whether it's a submenu, whose name its button says already: a header naming it again is left out.
    var isSubmenu = false
    let choose: (PlayerMenu.Item) -> Void

    var body: some View {
        ForEach(menu.sections) { section in
            Section {
                ForEach(section.items) { item in
                    itemView(item)
                        .disabled(!item.isEnabled)
                }
            } header: {
                if let header = section.header, !(isSubmenu && header == menu.title) {
                    Text(header)
                }
            }
        }
    }

    @ViewBuilder private func itemView(_ item: PlayerMenu.Item) -> some View {
        switch item.kind {
        case .choice, .toggle:
            // Checked as the system's menus check a choice made or a setting on.
            Toggle(isOn: Binding(get: { item.isChecked }, set: { _ in choose(item) })) {
                label(of: item)
            }
        case .submenu where item.isSearch:
            // Opens its sheet.
            Button {
                choose(item)
            } label: {
                label(of: item)
            }
        case .submenu(let submenu):
            Menu {
                // A view can't hold itself but through a type-erased one.
                AnyView(PlayerMenuContentView(menu: submenu, isSubmenu: true, choose: choose))
            } label: {
                label(of: item)
            }
        case .button:
            Button {
                choose(item)
            } label: {
                label(of: item)
            }
        }
    }

    /// Its name, and under it what's chosen in a submenu, or why a setting can't change what's playing.
    @ViewBuilder private func label(of item: PlayerMenu.Item) -> some View {
        Text(item.title)
        if let detail = item.detail {
            Text(detail)
        }
    }
}
