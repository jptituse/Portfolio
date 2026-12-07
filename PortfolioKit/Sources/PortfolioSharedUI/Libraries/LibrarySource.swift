import PortfolioShared

/// Where a library view's items come from (`LibraryViewModel`): its name, its sidebar items and genres,
/// and each sidebar item's items, a page at a time. One of the server's libraries, or every library of a
/// kind, lists the server's items (`ServerLibrarySource`); Discover lists Seerr's movies beyond the server
/// (`DiscoverSource`), laid out the same way.
@MainActor
protocol LibrarySource {
    /// Its name, at the top of its sidebar.
    var title: String { get }
    /// The kind of items it lists, which names them and shapes their posters.
    var kind: Library.Kind { get }
    /// The sidebar items before the genres, the first showing to start with.
    var mainSidebarItems: [LibrarySidebarItem] { get }
    /// Where its items' artwork comes from.
    var images: (any MediaImageResolver)? { get }

    /// The genres there are sidebar items for, in order.
    func genres() async throws -> [Genre]

    /// Part of `sidebarItem`'s items: up to about `limit` from `startIndex`, how many there are in all,
    /// and where the next part starts. A list made all at once comes whole.
    func items(_ sidebarItem: LibrarySidebarItem, startIndex: Int, limit: Int) async throws -> MediaItemPage

    /// Why the grid couldn't be loaded, in words, for what `items(_:startIndex:limit:)` threw.
    func failureMessage(for error: any Error) -> String

    /// Of `items`, loaded already, those it shows now: all of them, unless which it lists can change
    /// without their loading again, as Discover's do with Hide Adult Content.
    func shown(_ items: [MediaItem]) -> [MediaItem]

    /// What decides which items it lists, besides what's asked, such as whether Discover hides adult
    /// content: once it has changed since they loaded, every sidebar item starts over as the library
    /// next loads, so items it left out before come back. Nil for one that lists the same whatever.
    var listingRule: AnyHashable? { get }
}

extension LibrarySource {
    func shown(_ items: [MediaItem]) -> [MediaItem] { items }
    var listingRule: AnyHashable? { nil }
}
