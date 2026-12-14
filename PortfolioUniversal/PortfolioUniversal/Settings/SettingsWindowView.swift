import PortfolioSharedUI
import SwiftUI

/// The Mac's Settings window (⌘,): the open profile's Settings, or a note that none is open, under a
/// toolbar like System Settings' (`UnifiedWindowToolbar`).
struct SettingsWindowView: View {
    let app: AppViewModel

    var body: some View {
        Group {
            if let navigation = app.mainNavigation {
                SettingsSplitView(viewModel: navigation.settings)
            } else {
                ContentUnavailableView("No Profile Open", systemImage: "person.crop.circle", description: Text("Choose who's watching to change Settings."))
            }
        }
        #if os(macOS)
        .background(UnifiedWindowToolbar())
        #endif
        .frame(
            minWidth: Metrics.minimumSize.width,
            idealWidth: Metrics.idealSize.width,
            minHeight: Metrics.minimumSize.height,
            idealHeight: Metrics.idealSize.height
        )
    }
}

extension SettingsWindowView {
    /// About System Settings' own window.
    struct Metrics {
        static let minimumSize = CGSize(width: 680, height: 460)
        static let idealSize = CGSize(width: 760, height: 600)
    }
}
