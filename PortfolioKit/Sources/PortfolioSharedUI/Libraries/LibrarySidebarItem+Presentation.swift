import PortfolioShared

extension LibrarySidebarItem {
    /// Its name in the sidebar of a library of `kind`'s items: "All Movies" for every movie in one.
    func title(in kind: Library.Kind) -> String {
        switch self {
        case .recentlyAdded: String(localized: "Recently Added")
        case .all: String(localized: "All \(kind.pluralName)")
        case .genre(let genre): genre.name
        case .discover(let list): list.title
        }
    }
}

extension DiscoverList {
    /// Its name in Discover's sidebar.
    var title: String {
        switch self {
        case .recommended: String(localized: "Recommended for You")
        case .trending: String(localized: "Trending")
        case .popular: String(localized: "Popular")
        }
    }
}
