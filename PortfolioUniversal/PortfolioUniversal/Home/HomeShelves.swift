import PortfolioShared
import PortfolioSharedUI

/// Home's banner's items as cards and its rows as shelves, each kept by its item or row as Home loads
/// again, so each keeps its cards: the banner's items featured at the top in turn (`HomeFeatureView`,
/// `HomeFeatureViewModel`), then each row.
@MainActor
final class HomeShelves {
    private let home: HomeViewModel
    private var shelves: [RelatedMediaGroup.ID: ShelfViewModel] = [:]
    private var bannerCards: [MediaItem.ID: MediaCardViewModel] = [:]

    init(home: HomeViewModel) {
        self.home = home
    }

    /// A card for each of the banner's items, in their order, each kept while its item stays among them
    /// and given the item as loaded again.
    func bannerCards(for bannerItems: [MediaItem]) -> [MediaCardViewModel] {
        var kept: [MediaItem.ID: MediaCardViewModel] = [:]
        let cards = bannerItems.map { item in
            let card = kept[item.id] ?? bannerCards[item.id] ?? Self.card(for: home)(item)
            if card.item != item { card.item = item }
            kept[item.id] = card
            return card
        }
        bannerCards = kept
        return cards
    }

    /// The shelves of `groups`, in their order.
    func shelves(for groups: [RelatedMediaGroup]) -> [ShelfViewModel] {
        var kept: [RelatedMediaGroup.ID: ShelfViewModel] = [:]
        let shelves = groups.map { group in
            let shelf = self.shelves[group.id] ?? ShelfViewModel(group: group, images: home.images, makeCard: Self.card(for: home))
            if shelf.group != group { shelf.update(to: group) }
            kept[group.id] = shelf
            return shelf
        }
        self.shelves = kept
        return shelves
    }

    /// Makes a card of Home's, its art found as Home finds it and following what's played and
    /// requested.
    private static func card(for home: HomeViewModel) -> (MediaItem) -> MediaCardViewModel {
        { [home] item in
            MediaCardViewModel(item: item, images: home.images, userDataUpdates: home.userDataUpdates, requestUpdates: home.requestUpdates)
        }
    }
}
