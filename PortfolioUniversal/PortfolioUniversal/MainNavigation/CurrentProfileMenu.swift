#if os(iOS)
import PortfolioSharedUI
import SwiftUI

/// The open profile's picture in the toolbar on an iPhone, or an iPad window as narrow, as Apple's apps
/// put the account there: its menu switches profile and opens Settings. Wherever a sidebar can show, as a
/// Mac's always can, the sidebar has them at its bottom instead (`SidebarAccountBar`).
///
/// The picture is its own circle, filling the toolbar button's height, with no glass behind it, as the App
/// Store's account is: a toolbar gives a view of its own, unlike a symbol, a capsule of glass, wider than
/// it is tall (the owner saw toolbar buttons that weren't round; that this is the one is unchecked on a
/// device).
struct CurrentProfileMenu: View {
    let navigation: MainNavigationViewModel

    var body: some View {
        Menu {
            if let tile = navigation.currentProfile.tile {
                Section(tile.detail ?? "") {
                    Text(tile.name)
                }
            }
            Button("Switch Profile", systemImage: "person.2", action: navigation.currentProfile.switchProfile)
            Button("Settings", systemImage: "gearshape") { navigation.isShowingSettings = true }
        } label: {
            if let tile = navigation.currentProfile.tile {
                AvatarView(pictureURL: tile.pictureURL, initials: tile.initials)
                    .frame(width: Metrics.size, height: Metrics.size)
                    .clipShape(.circle)
                    .accessibilityLabel(tile.name)
            } else {
                Image(systemName: "person.crop.circle.fill")
                    .resizable()
                    .scaledToFit()
                    .frame(width: Metrics.size, height: Metrics.size)
            }
        }
        .menuIndicator(.hidden)
        .accessibilityIdentifier("main.profile")
    }
}

extension CurrentProfileMenu {
    struct Metrics {
        /// As tall as a toolbar's buttons, near enough. Mine.
        static let size: CGFloat = 36
    }
}
#endif
