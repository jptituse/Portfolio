/// One of the lists of movies beyond the server that a request service, such as Seerr, offers someone to
/// discover and ask for, each a sidebar item of its own (`LibrarySidebarItem.discover`), as a library's
/// genres are.
public enum DiscoverList: Hashable, Sendable, CaseIterable {
    /// Movies like the ones the profile watched most recently.
    case recommended
    /// The movies people are watching most today.
    case trending
    /// The most popular movies.
    case popular
}
