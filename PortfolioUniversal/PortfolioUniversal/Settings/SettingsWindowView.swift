import PortfolioSharedUI
import SwiftUI

/// The Mac's Settings window (⌘,): the open profile's Settings, or a note that none is open.
struct SettingsWindowView: View {
    let app: AppViewModel

    var body: some View {
        Group {
            if let navigation = app.mainNavigation {
                SettingsView(viewModel: navigation.settings)
            } else {
                ContentUnavailableView("No Profile Open", systemImage: "person.crop.circle", description: Text("Choose who's watching to change Settings."))
            }
        }
        .frame(minWidth: Metrics.minimumSize.width, minHeight: Metrics.minimumSize.height)
    }
}

extension SettingsWindowView {
    struct Metrics {
        static let minimumSize = CGSize(width: 560, height: 520)
    }
}
