import PortfolioSharedUI
import SwiftUI

/// One of Settings' menus: its rows under their headers, as the system's Settings app lists them. A
/// row that opens a menu has a chevron, a choice made is checked, and a row's value sits at its
/// trailing end. Who the menu credits, if anyone, follows its rows. It scrolls where it's taller than
/// fits. A section headed by someone drawn large draws its rows in place under them, centered and without
/// platters (`SettingsRowView`'s `isInProfile`), and a header can end in a borderless button.
struct SettingsMenuView: View {
    let menu: SettingsMenu
    var focus: FocusState<SettingsView.Focus?>.Binding

    var body: some View {
        // Once, not per row: it looks through every row, and a language menu has about 200.
        let isFocusableInfo = !menu.hasSelectableRows
        List {
            ForEach(menu.sections) { section in
                let isProfile = section.isProfile
                Section {
                    ForEach(section.rows) { row in
                        SettingsRowView(row: row, isFocusableInfo: isFocusableInfo, isInProfile: isProfile,
                                        showsName: !section.rows.contains { $0.isName })
                            .focused(focus, equals: SettingsView.Focus(menu: menu.id, row: row.id))
                            .accessibilityIdentifier("settings.\(row.id)")
                    }
                } header: {
                    if section.header != nil || section.accessory != nil {
                        header(of: section)
                    }
                }
            }
            if let credit = menu.credit {
                Section {
                    EmptyView()
                } footer: {
                    SettingsCreditView(credit: credit)
                }
            }
        }
        .scrollClipDisabled()
    }

    /// Its title, in small gray capitals, and the button at its trailing end, if it has one, such as
    /// Servers' Add Server.
    private func header(of section: SettingsMenu.Section) -> some View {
        HStack(alignment: .lastTextBaseline) {
            if let header = section.header {
                Text(header)
                    .font(Metrics.headerFont)
                    .textCase(.uppercase)
                    .foregroundStyle(.secondary)
                    .padding(.leading, SettingsRowView.Metrics.inset)
            }
            Spacer(minLength: 0)
            if let accessory = section.accessory {
                SettingsBorderlessButton(row: accessory, systemImage: Metrics.accessorySymbol, font: Metrics.accessoryFont)
                    .focused(focus, equals: SettingsView.Focus(menu: menu.id, row: accessory.id))
                    .accessibilityIdentifier("settings.\(accessory.id)")
                    .padding(.trailing, SettingsRowView.Metrics.inset)
            }
        }
        .padding(.top, Metrics.headerTopPadding)
        .padding(.bottom, Metrics.headerBottomPadding)
    }
}

private extension SettingsMenu.Section {
    /// Someone drawn large, with their name and what to do about them, rather than rows.
    var isProfile: Bool {
        guard case .profile = rows.first?.kind else { return false }
        return true
    }
}

extension SettingsMenu.Row {
    /// Someone's name, typed in place.
    var isName: Bool {
        guard case .name = kind else { return false }
        return true
    }
}

extension SettingsMenuView {
    struct Metrics {
        /// As the system's Settings app heads its sections: small, gray capitals, well below the
        /// section before.
        static let headerFont = Font.caption.weight(.bold)
        static let headerTopPadding: CGFloat = 30
        static let headerBottomPadding: CGFloat = 10
        /// A header's button: a little larger than the header, as it must be read and chosen (mine).
        static let accessoryFont = Font.callout.weight(.semibold)
        static let accessorySymbol = "plus"
    }
}
