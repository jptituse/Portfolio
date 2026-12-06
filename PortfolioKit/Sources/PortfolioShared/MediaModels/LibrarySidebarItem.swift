/// An entry in a library's own sidebar: which of its items the grid beside it lists, and in what order.
public enum LibrarySidebarItem: Hashable, Sendable {
    /// Newest first: for shows, the ones with the newest episodes.
    case recentlyAdded
    /// Everything, by name.
    case all
    /// The items in a genre: by name in a library, and the most popular first among a request service's
    /// movies beyond the server.
    case genre(Genre)
    /// One of a request service's lists of movies beyond the server, which it orders itself: Discover's,
    /// laid out as a library is.
    case discover(DiscoverList)
}
