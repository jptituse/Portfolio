/// Part of a long list of items, from `startIndex`, and how many there are in all.
public struct MediaItemPage: Hashable, Sendable {
    public let items: [MediaItem]
    public let startIndex: Int
    public let totalCount: Int
    /// Where the next part starts: just past `items`, unless some of the list were left out of them, such
    /// as the movies a request service lists that are on the server already. Those left out still count
    /// toward `totalCount`.
    public let nextIndex: Int

    public init(items: [MediaItem], startIndex: Int, totalCount: Int, nextIndex: Int? = nil) {
        self.items = items
        self.startIndex = startIndex
        self.totalCount = totalCount
        self.nextIndex = nextIndex ?? startIndex + items.count
    }
}
