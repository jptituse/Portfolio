import Observation
import PortfolioSharedUI

/// What the app's scenes share: the main UI of the profile that's open, which the Mac's Settings window
/// and the menu bar reach, since they're outside the main window.
@MainActor
@Observable
final class AppViewModel {
    static let mainWindowID = "main"

    /// The open profile's main UI, while one is open.
    private(set) var mainNavigation: MainNavigationViewModel?

    /// Called as a profile's main UI shows.
    func opened(_ navigation: MainNavigationViewModel) {
        mainNavigation = navigation
    }

    /// Called as it goes, such as when the profile is closed: unless another has taken its place.
    func closed(_ navigation: MainNavigationViewModel) {
        if mainNavigation === navigation { mainNavigation = nil }
    }
}
