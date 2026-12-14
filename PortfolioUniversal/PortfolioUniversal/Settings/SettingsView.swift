import PortfolioSharedUI
import SwiftUI

/// Settings on iPhone and iPad, in a sheet from the profile's menu, as the system's Settings app: a
/// navigation stack of grouped lists, each menu pushed as it opens, and back to the first menu each time
/// the sheet opens.
struct SettingsView: View {
    @Bindable var viewModel: SettingsViewModel

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack(path: $viewModel.path) {
            SettingsMenuView(viewModel: viewModel, id: .root)
                .navigationDestination(for: SettingsMenu.ID.self) { id in
                    SettingsMenuView(viewModel: viewModel, id: id)
                }
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(role: .close) { dismiss() }
                            .accessibilityIdentifier("settings.close")
                    }
                }
        }
        .settingsPresentations(viewModel)
        .onDisappear(perform: viewModel.closed)
    }
}

#if DEBUG
#Preview {
    SettingsView(viewModel: .preview())
}
#endif
