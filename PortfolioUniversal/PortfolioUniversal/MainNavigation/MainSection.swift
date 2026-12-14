import Foundation
import PortfolioShared
import PortfolioSharedUI

/// A section of the main UI: a tab on iPhone, a row of the sidebar on iPad and Mac.
enum MainSection: Hashable {
    case home
    case search
    case library(LibraryScope)
    case discover
    case requests
    /// Settings, a section on iPad's sidebar only: iPhone opens it from the profile's menu, and a Mac
    /// in its own window (⌘,).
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
