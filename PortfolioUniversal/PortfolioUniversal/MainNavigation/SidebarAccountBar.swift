import PortfolioSharedUI
import SwiftUI

/// The bottom of the sidebar (the owner's asks, a Mac's first, then iPhone's and iPad's while theirs
/// shows as a sidebar): the open profile, which switches profile as the TV's sidebar's does, its
/// server's name reading "Switch Profile" while the pointer is over it, and Settings beside it, which
/// opens the Settings window on a Mac, as ⌘, does, and its sheet on iPhone and iPad.
struct SidebarAccountBar: View {
    let navigation: MainNavigationViewModel

    @State private var isHovering = false

    var body: some View {
        HStack(spacing: Metrics.spacing) {
            profile
            Spacer(minLength: 0)
            settings
                .buttonStyle(.borderless)
                .help("Settings")
                .accessibilityIdentifier("main.settings")
        }
        .padding(.leading, Metrics.leadingPadding)
        .padding(.trailing, Metrics.trailingPadding)
        .padding(.vertical, Metrics.verticalPadding)
    }

    @ViewBuilder private var settings: some View {
        #if os(macOS)
        SettingsLink { settingsLabel }
        #else
        Button { navigation.isShowingSettings = true } label: { settingsLabel }
        #endif
    }

    private var settingsLabel: some View {
        Label("Settings", systemImage: "gearshape")
            .labelStyle(.iconOnly)
            .font(Metrics.settingsFont)
            .frame(width: Metrics.settingsSize, height: Metrics.settingsSize)
            .contentShape(.rect)
    }

    private var profile: some View {
        Button(action: navigation.currentProfile.switchProfile) {
            HStack(spacing: Metrics.spacing) {
                if let tile = navigation.currentProfile.tile {
                    AvatarView(pictureURL: tile.pictureURL, initials: tile.initials)
                        .frame(width: Metrics.avatarSize, height: Metrics.avatarSize)
                        .clipShape(.circle)
                    VStack(alignment: .leading, spacing: Metrics.lineSpacing) {
                        Text(tile.name)
                            .font(Metrics.nameFont)
                        Text(isHovering ? String(localized: "Switch Profile") : tile.detail ?? String(localized: "Switch Profile"))
                            .font(Metrics.detailFont)
                            .foregroundStyle(.secondary)
                    }
                    .lineLimit(1)
                } else {
                    Label("Switch Profile", systemImage: "person.crop.circle")
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .help("Switch Profile")
        .accessibilityLabel(navigation.currentProfile.tile?.name ?? String(localized: "Switch Profile"))
        .accessibilityHint("Switch Profile")
        .accessibilityIdentifier("main.profile")
    }
}

extension SidebarAccountBar {
    struct Metrics {
        /// The owner asked for a bigger profile button; the sizes are mine.
        static let avatarSize: CGFloat = 44
        static let settingsSize: CGFloat = 36
        /// The profile's name and server, and Settings' gear, a size or two down from the title 3, the
        /// subheadline and the title 2 they were (the owner's ask: "make the font in the profile button in
        /// the sidebar smaller as well as the settings wheel"): on a Mac 15, 13 and 19 points, the name as
        /// large as the sidebar's rows (`MainSectionLabel.Metrics.rowFont`). The sizes mine.
        static var nameFont: Font { .app(.subheadline).weight(.semibold) }
        static var detailFont: Font { .app(.caption2) }
        static var settingsFont: Font { .app(.title3) }
        static let spacing: CGFloat = 10
        static let lineSpacing: CGFloat = 2
        #if os(iOS)
        /// Where iPad's sidebar starts its rows' icons, so the profile lines up with them (the owner's
        /// ask), and its own button at its top, which Settings lines up under: measured in the simulator.
        static let leadingPadding: CGFloat = 35
        static let trailingPadding: CGFloat = 19
        #else
        static let leadingPadding: CGFloat = 10
        static let trailingPadding: CGFloat = 10
        #endif
        static let verticalPadding: CGFloat = 10
    }
}
