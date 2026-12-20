import PortfolioSharedUI
import SwiftUI

/// A row of a Settings menu, drawn as the system's Settings app draws its own: on a gray platter, its
/// title, then its value at its trailing end, and a chevron if it opens a menu or asks for text, or a
/// checkmark if it's the choice made. A row that only shows a value has no platter, and can't take
/// focus, unless nothing in its menu can. One that can't be chosen for now, such as Seerr's Disconnect
/// while the server reaches Seerr, is dimmed, but still takes focus, so its description says why.
/// Someone drawn large atop a menu, the open profile atop Profile & Accounts, is their picture
/// (`SettingsProfileRowView`), their name typed in place under it (`SettingsNameRowView`), and what to do
/// about them, such as Switch Profile, as borderless buttons under that (`SettingsBorderlessButton`).
struct SettingsRowView: View {
    let row: SettingsMenu.Row
    /// Whether it takes focus though it only shows a value, because nothing else in its menu can.
    let isFocusableInfo: Bool
    /// Whether it's drawn under someone drawn large, centered, rather than as a row.
    var isInProfile = false
    /// Whether someone drawn large has their name drawn under their picture, having no row for it.
    var showsName = true

    var body: some View {
        if case .profile(let pictureURL, let initials) = row.kind {
            SettingsProfileRowView(row: row, pictureURL: pictureURL, initials: initials, showsName: showsName)
        } else if case .name(let save) = row.kind {
            SettingsNameRowView(row: row, save: save)
        } else if isInProfile {
            SettingsBorderlessButton(row: row, systemImage: nil, font: Metrics.profileActionFont)
                .frame(maxWidth: .infinity)
        } else if case .info = row.kind, !isFocusableInfo {
            label
        } else {
            Button(role: row.kind.isDestructive ? .destructive : nil) {
                row.select?()
            } label: {
                label
            }
            .listRowBackground(Capsule().fill(Metrics.platter))
        }
    }

    private var label: some View {
        HStack(spacing: Metrics.spacing) {
            Text(row.title)
                .lineLimit(1)
            Spacer(minLength: Metrics.spacing)
            if let value = row.value {
                Text(value)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            switch row.kind {
            case .submenu, .text:
                Image(systemName: "chevron.right")
                    .foregroundStyle(.secondary)
            case .choice(isChosen: true):
                Image(systemName: "checkmark")
            default:
                EmptyView()
            }
        }
        .font(Metrics.font)
        .padding(.horizontal, Metrics.inset)
        .opacity(row.isUnavailable ? Metrics.unavailableOpacity : 1)
    }
}

extension SettingsRowView {
    struct Metrics {
        static let spacing: CGFloat = 20
        /// Beyond a list's own inset, as far in from a row's ends as the system's text sits.
        static let inset: CGFloat = 12
        /// As the system's Settings app writes its rows: 38 points, between a list's 29 and `title3`'s 48,
        /// in medium.
        static let font = Font.headline.weight(.medium)
        /// A row at rest, as the system's: white at 10% over what's behind it.
        static let platter = Color.white.opacity(0.1)
        /// A row that can't be chosen for now (mine).
        static let unavailableOpacity: CGFloat = 0.45
        /// What to do about someone drawn large, under their name, as a line under a title reads (mine).
        static let profileActionFont = Font.callout.weight(.semibold)
    }
}

private extension SettingsMenu.Row {
    /// Something to do, with nothing it does for now.
    var isUnavailable: Bool {
        guard select == nil, opens == nil else { return false }
        switch kind {
        case .action, .destructive, .text: return true
        case .submenu, .setting, .choice, .info, .profile, .name: return false
        }
    }
}

private extension SettingsMenu.Row.Kind {
    var isDestructive: Bool {
        if case .destructive = self { true } else { false }
    }
}
