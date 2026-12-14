import PortfolioShared
import PortfolioSharedUI
import SwiftUI

/// Settings: the shared menus (`SettingsViewModel`) as the system's own settings lists, each menu
/// pushed as it opens.
struct SettingsView: View {
    @Bindable var viewModel: SettingsViewModel

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack(path: $viewModel.path) {
            menu(.root)
                .navigationDestination(for: SettingsMenu.ID.self) { id in
                    menu(id)
                }
                #if os(iOS)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                }
                #endif
        }
        // FIXME: Confirmations, text edits, adding a server or account, and Seerr's sign-in (#105).
    }

    private func menu(_ id: SettingsMenu.ID) -> some View {
        let menu = viewModel.menu(id)
        return Form {
            ForEach(menu.sections) { section in
                Section {
                    ForEach(section.rows) { row in
                        SettingsRowView(row: row)
                    }
                } header: {
                    if let header = section.header { Text(header) }
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle(menu.title)
    }
}
