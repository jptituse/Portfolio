/// What a search looks for: its best matches of every kind (`topResults`), one kind, what's in a genre,
/// or movies beyond the server that can be requested.
public enum SearchFilter: Hashable, Sendable {
    /// Movies, shows, music videos and collections together, the best first, with the episodes and
    /// people found besides.
    case topResults
    case movies
    case shows
    case musicVideos
    case collections
    case episodes
    case people
    /// Movies that aren't on the server, which a request service such as Seerr finds and can be asked to
    /// add (`MediaItem.isOnServer` false). The server has none of them.
    case beyondServer
    /// Movies, shows, music videos and collections in a genre.
    case genre(Genre)

    /// Every filter of a kind on the server, in order, before any genre's. The titles beyond the server
    /// (`beyondServer`) come last, after the genres.
    public static let kinds: [SearchFilter] = [.topResults, .movies, .shows, .musicVideos, .collections, .episodes, .people]
}
