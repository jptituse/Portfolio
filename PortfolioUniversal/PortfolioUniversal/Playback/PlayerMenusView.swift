#if os(macOS)
import AppKit
#endif
import PortfolioSharedUI
import SwiftUI

/// The player's menu buttons at the end of the title's line, as the system player's: Subtitles while
/// there are any, Audio and More (`PlayerViewModel.menus`), each opening a system menu of its choices
/// (`PlayerMenuContentView`): on iPhone and iPad each a glass button, and on a Mac all three in one
/// glass capsule, as the system's player groups them (`PlayerControlsView.GlassCapsule`). The info
/// panel opens from its tabs under the bar (`PlayerInfoTabsView`), as on the TV.
///
/// The controls stay up while a menu is open (`PlayerControlsViewModel.menuOpened(_:)`), and SwiftUI's
/// `Menu` says nothing of opening: on iPhone and iPad each button is UIKit's own with its menu
/// (`PlayerMenuButton`), in the frame of the SwiftUI button it stands in for, unseen; on a Mac, AppKit
/// says as a menu starts and stops tracking, any of the app's menus.
struct PlayerMenusView: View {
    let controls: PlayerControlsViewModel

    var body: some View {
        let player = controls.player
        HStack(spacing: Metrics.spacing) {
            ForEach(player.menus) { menu in
                #if os(iOS)
                Button(menu.title, systemImage: Self.symbol(for: menu.id)) {}
                    .hidden()
                    .overlay {
                        PlayerMenuButton(menu: menu, symbol: Self.symbol(for: menu.id), choose: player.chooseFromSystemMenu(_:), isOpen: controls.menuOpened(_:))
                    }
                #else
                Menu {
                    PlayerMenuContentView(menu: menu, choose: player.chooseFromSystemMenu(_:))
                } label: {
                    Label(menu.title, systemImage: Self.symbol(for: menu.id))
                }
                .menuStyle(.button)
                .menuIndicator(.hidden)
                .accessibilityIdentifier("player.menu.\(menu.id)")
                #endif
            }
        }
        .labelStyle(PlayerControlsView.PlayerButtonLabelStyle())
        #if os(macOS)
        .modifier(PlayerControlsView.GlassCapsule())
        #else
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        #endif
        #if os(macOS)
        .onReceive(NotificationCenter.default.publisher(for: NSMenu.didBeginTrackingNotification)) { _ in
            controls.menuOpened(true)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSMenu.didEndTrackingNotification)) { _ in
            controls.menuOpened(false)
        }
        #endif
    }

    /// The symbol on a menu's button, as the TV's player has them.
    static func symbol(for menu: PlayerMenu.ID) -> String {
        switch menu {
        case "subtitles": "captions.bubble"
        case "audio": "waveform"
        default: "ellipsis"
        }
    }
}

extension PlayerMenusView {
    struct Metrics {
        /// Between the glass buttons, or none between those in a Mac's capsule.
        static var spacing: CGFloat {
            #if os(macOS)
            0
            #else
            12
            #endif
        }
    }
}
