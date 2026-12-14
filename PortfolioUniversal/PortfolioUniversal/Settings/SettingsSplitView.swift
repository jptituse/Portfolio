import PortfolioSharedUI
import SwiftUI

/// Settings in a Mac's Settings window, as its System Settings: the top-level menus in a sidebar, each
/// with its icon, and the one chosen beside it as a grouped list, the menus it opens pushed over it with
/// a back button (mine). It always shows a menu, the first until another is chosen, and keeps the one
/// showing while the window is closed.
struct SettingsSplitView: View {
    @Bindable var viewModel: SettingsViewModel

    var body: some View {
        NavigationSplitView {
            let root = viewModel.menu(.root)
            List(selection: $viewModel.shownTopLevelMenu) {
                // Each row tagged with the menu it opens, at the top of what the list is given: a tag
                // inside an `if` never reached a Mac's list, which wrote nil as each was clicked, and
                // Settings went blank.
                ForEach(root.rows.compactMap(TopLevelMenu.init)) { menu in
                    Label {
                        Text(menu.row.title)
                    } icon: {
                        if let icon = viewModel.icon(of: menu.row, in: root) {
                            SettingsIconView(icon: icon, size: SettingsIconView.Metrics.rowSize)
                        }
                    }
                    .tag(menu.id)
                    .accessibilityIdentifier("settings.\(menu.row.id)")
                }
            }
            .navigationSplitViewColumnWidth(min: Metrics.sidebarWidth.min, ideal: Metrics.sidebarWidth.ideal)
            .toolbar(removing: .sidebarToggle)
        } detail: {
            NavigationStack(path: $viewModel.menusOverTopLevel) {
                if let shown = viewModel.shownTopLevelMenu {
                    SettingsMenuView(viewModel: viewModel, id: shown)
                        .id(shown)
                        .navigationDestination(for: SettingsMenu.ID.self) { id in
                            SettingsMenuView(viewModel: viewModel, id: id)
                        }
                }
            }
        }
        .settingsPresentations(viewModel)
        .onAppear(perform: viewModel.showFirstTopLevelMenu)
    }
}

extension SettingsSplitView {
    /// A row of the first menu that opens a top-level menu, which the sidebar lists by that menu.
    struct TopLevelMenu: Identifiable {
        let row: SettingsMenu.Row
        let id: SettingsMenu.ID

        init?(_ row: SettingsMenu.Row) {
            guard let opens = row.opens else { return nil }
            self.row = row
            id = opens
        }
    }

    struct Metrics {
        static let sidebarWidth = (min: CGFloat(180), ideal: CGFloat(215))
    }
}
