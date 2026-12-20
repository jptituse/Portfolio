/// Media that belongs together, such as Continue Watching or a library's recently added items.
public struct RelatedMediaGroup: Hashable, Sendable, Identifiable {
    /// How the group's items are shown.
    public enum Style: Hashable, Sendable {
        /// Each in its own shape: a movie's poster, an episode's still.
        case posters
        /// Items someone is partway through, or up to next: each wide, with its landscape art and
        /// logo, and how far along it is.
        case inProgress
        /// A ranking, such as today's Top 10, in its order: each a bigger poster, with its place in the
        /// ranking.
        case ranked
        /// A collection's items, as big as a ranking's, under the collection itself: its backdrop
        /// behind the whole row, and what it is before its posters (the owner's ask, #107).
        case collection(MediaItem)

        /// Whether its posters are a ranking's size, bigger than a row's.
        public var hasLargePosters: Bool {
            switch self {
            case .ranked, .collection: true
            case .posters, .inProgress: false
            }
        }

        /// Whether it's one of Home's special sections, a ranking or a collection's, which Home keeps
        /// apart from each other (the owner's word, and ask: "Top 10 rows and collection rows are
        /// 'special' sections").
        public var isSpecialSection: Bool { hasLargePosters }
    }

    public let id: String
    public let title: String
    public let items: [MediaItem]
    public let style: Style

    public init(id: String, title: String, items: [MediaItem], style: Style = .posters) {
        self.id = id
        self.title = title
        self.items = items
        self.style = style
    }

    /// The collection whose items it holds, for a collection's row.
    public var collection: MediaItem? {
        if case .collection(let collection) = style { collection } else { nil }
    }
}
