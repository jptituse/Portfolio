import Foundation
import PortfolioShared

/// What a collection's row on Home says of the collection before its posters (#107), as Home's banner
/// describes an item: its logo, else its name, its overview, and what it holds, with its backdrop behind
/// the whole row. Never focused: focus goes straight to the posters.
public struct CollectionRowDescription: Equatable, Sendable {
    public let collection: MediaItem
    /// The items its row shows, in the order they came out.
    public let items: [MediaItem]

    /// The description of `group`'s collection, for a collection's row; nil for any other.
    public init?(_ group: RelatedMediaGroup) {
        guard let collection = group.collection else { return nil }
        self.init(collection: collection, items: group.items)
    }

    public init(collection: MediaItem, items: [MediaItem]) {
        self.collection = collection
        self.items = items
    }

    public var name: String { collection.name }

    /// Its overview, if it has one with anything in it.
    public var overview: String? {
        collection.overview.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
    }

    /// What it holds and when they came out: "3 Movies · 2005–2012", "12 Titles · 1999–2024" where it
    /// holds more than one kind, "1 Show · 2019". The count is the row's, which shows at most
    /// `HomeViewModel.collectionItemCount` of it.
    public var summary: String {
        let count = items.count
        let kinds = Set(items.map(\.kind))
        let noun: String = switch kinds {
        case [.movie]: count == 1 ? String(localized: "Movie") : String(localized: "Movies")
        case [.series]: count == 1 ? String(localized: "Show") : String(localized: "Shows")
        default: count == 1 ? String(localized: "Title") : String(localized: "Titles")
        }
        var parts = ["\(count.formatted()) \(noun)"]
        let years = items.compactMap(\.productionYear)
        if let first = years.min(), let last = years.max() {
            parts.append(first == last ? String(first) : "\(first)–\(last)")
        }
        return parts.joined(separator: " · ")
    }

    /// Where its logo is, fitting inside `pixelSize`, if it has one.
    public func logoURL(from images: (any MediaImageResolver)?, pixelSize: CGSize) -> URL? {
        images?.url(for: collection, .logo, pixelSize: pixelSize)
    }

    /// Where its backdrop is, covering `pixelSize`: its own, else that of its first item with one, so a
    /// collection Jellyfin made without art still has its colors.
    public func backdropURL(from images: (any MediaImageResolver)?, pixelSize: CGSize) -> URL? {
        guard let images else { return nil }
        if let url = images.url(for: collection, .backdrop(), pixelSize: pixelSize) { return url }
        return items.lazy.compactMap { images.url(for: $0, .backdrop(), pixelSize: pixelSize) }.first
    }
}
