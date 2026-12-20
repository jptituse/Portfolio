import PortfolioSharedUI
import SwiftUI

/// One of Settings' menus as a grouped list, as the system's settings lists are: headed by its icon and
/// what it's for, then its rows under their headers, each with its icon and description where it has
/// them, and who it credits, if anyone, at its end. An account's Seerr, while it isn't signed in, here or by
/// its server (`showsSeerrMenu(for:)`), is the form to sign in to it (`SeerrSignInView`), and the page of
/// its address a form to type it in (`SeerrAddressForm`). Someone drawn large, the open profile atop
/// Profile & Accounts, heads the page as its icon would, with the rest of their section under them
/// (`SettingsProfileHeaderView`). A section's header can end in a borderless button, such as Servers'
/// Add Server (the owner's ask: "a trailing aligned button in the header section that's borderless").
/// On a Mac, a section of nothing but what can't be undone stands clearly apart (`standsApart(_:)`).
struct SettingsMenuView: View {
    let viewModel: SettingsViewModel
    let id: SettingsMenu.ID

    var body: some View {
        // Once: each menu is built afresh from the preferences whenever it's asked for.
        let menu = viewModel.menu(id)
        Group {
            switch id {
            case .seerr(let account) where !viewModel.showsSeerrMenu(for: account):
                SeerrSignInView(settings: viewModel, account: account, header: viewModel.header(of: menu))
            case .seerrAddress(let account):
                SeerrAddressForm(viewModel: viewModel, account: account)
            default:
                list(of: menu)
            }
        }
        .navigationTitle(menu.title)
        #if os(iOS)
        .toolbarTitleDisplayMode(id == .root ? .large : .inline)
        #endif
    }

    private func list(of menu: SettingsMenu) -> some View {
        Form {
            if let header = viewModel.header(of: menu) {
                Section {
                    EmptyView()
                } header: {
                    SettingsPageHeaderView(header: header)
                }
            }
            ForEach(menu.sections) { section in
                if let profile = Self.profile(in: section) {
                    Section {
                        EmptyView()
                    } header: {
                        SettingsProfileHeaderView(section: section, pictureURL: profile.pictureURL, initials: profile.initials)
                    }
                } else {
                    rows(of: section, in: menu)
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
        .formStyle(.grouped)
    }

    private func rows(of section: SettingsMenu.Section, in menu: SettingsMenu) -> some View {
        Section {
            ForEach(section.rows) { row in
                SettingsRowView(
                    row: row,
                    icon: viewModel.icon(of: row, in: menu),
                    subtitle: viewModel.subtitle(of: row, in: section, of: menu),
                    opens: viewModel.page(openedBy: row, in: menu)
                )
            }
        } header: {
            if section.header != nil || section.accessory != nil {
                HStack {
                    if let header = section.header {
                        Text(header)
                    }
                    Spacer(minLength: 0)
                    if let accessory = section.accessory {
                        Button(accessory.title, systemImage: "plus") { accessory.select?() }
                            .buttonStyle(.borderless)
                            .textCase(nil)
                            .disabled(accessory.select == nil)
                            .accessibilityIdentifier("settings.\(accessory.id)")
                    }
                }
            } else if Self.standsApart(section) {
                Color.clear
                    .frame(height: Metrics.destructiveGap)
                    .accessibilityHidden(true)
            }
        } footer: {
            if let footer = viewModel.footer(of: section, in: menu) {
                Text(footer)
            }
        }
    }

    /// A section headed by someone drawn large.
    private static func profile(in section: SettingsMenu.Section) -> (pictureURL: URL?, initials: String)? {
        guard let row = section.rows.first, case .profile(let pictureURL, let initials) = row.kind else { return nil }
        return (pictureURL, initials)
    }

    /// Whether a section is set clearly apart from the one above it: on a Mac, one of nothing but what
    /// can't be undone, with no header (the owner's ask: "Can we have more  padding between the servers
    /// table and the destructive actions in macOS. In general those should be clearly separated"), since a Mac's grouped
    /// form sits a section with no header just under the one above. An iPhone's and iPad's lists space
    /// their sections apart already.
    private static func standsApart(_ section: SettingsMenu.Section) -> Bool {
        #if os(macOS)
        !section.rows.isEmpty && section.rows.allSatisfy { row in
            if case .destructive = row.kind { true } else { false }
        }
        #else
        false
        #endif
    }
}

extension SettingsMenuView {
    /// Mine.
    struct Metrics {
        /// How far a Mac sets what can't be undone apart from the section above it, past the form's own
        /// spacing.
        static let destructiveGap: CGFloat = 24
    }
}
