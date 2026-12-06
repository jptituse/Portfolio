import Foundation
import PortfolioShared
import PortfolioSharedUI

/// A top-level section of the app: Search, Home, a library, Discover, Requests, or Settings.
enum MainSection: Hashable {
    case search
    case home
    case library(LibraryScope)
    /// Movies beyond the server to find and request, from Seerr, laid out as a library.
    case discover
    /// Everyone's requests in Seerr, to approve and decline, for a profile who can manage them there.
    case requests
    case settings

    var title: String {
        switch self {
        case .search: String(localized: "Search")
        case .home: String(localized: "Home")
        case .library(let scope): scope.title
        case .discover: String(localized: "Discover")
        case .requests: String(localized: "Requests")
        case .settings: String(localized: "Settings")
        }
    }

    var systemImage: String {
        switch self {
        case .search: "magnifyingglass"
        case .home: "house"
        case .library(let scope): scope.systemImage
        case .discover: "sparkles"
        case .requests: "tray.full"
        case .settings: "gearshape"
        }
    }
}
