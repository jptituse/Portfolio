import PortfolioSharedUI
import SwiftUI

/// One of Settings' menus as a grouped list, as the system's settings lists are: headed by its icon and
/// what it's for, then its rows under their headers, each with its icon and description where it has
/// them, and who it credits, if anyone, at its end. Seerr's, while none is connected and the server reaches
/// none for them (`showsSeerrMenu`), and the page of its address are a form to type it in
/// (`SeerrAddressForm`).
struct SettingsMenuView: View {
    let viewModel: SettingsViewModel
    let id: SettingsMenu.ID

    var body: some View {
        // Once: each menu is built afresh from the preferences whenever it's asked for.
        let menu = viewModel.menu(id)
        Group {
            switch id {
            case .seerr where !viewModel.showsSeerrMenu:
                SeerrAddressForm(viewModel: viewModel, header: viewModel.header(of: menu))
            case .seerrAddress:
                SeerrAddressForm(viewModel: viewModel, header: nil)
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
                    if let header = section.header {
                        Text(header)
                    }
                } footer: {
                    if let footer = viewModel.footer(of: section, in: menu) {
                        Text(footer)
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
        .formStyle(.grouped)
    }
}
