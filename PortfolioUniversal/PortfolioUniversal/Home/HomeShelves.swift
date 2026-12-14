import PortfolioShared
import PortfolioSharedUI

/// Home's featured item and rows as shelves, one kept per row as Home loads again, so each keeps its
/// cards: the banner's first item, featured at the top (`HomeFeatureView`), then the rest of the banner's
/// items as a shelf of wide cards, then each row.
@MainActor
final class HomeShelves {
    private let home: HomeViewModel
    private var shelves: [RelatedMediaGroup.ID: ShelfViewModel] = [:]
    private var featured: MediaCardViewModel?
    private var banner: ShelfViewModel?

    /// The banner's shelf's identifier, apart from any row's.
    static let bannerID = "home.banner"

    init(home: HomeViewModel) {
        self.home = home
    }

    /// The card of the item featured at Home's top: the first of the banner's items, kept while it stays
    /// first.
    func featuredCard(for bannerItems: [MediaItem]) -> MediaCardViewModel? {
        guard let item = bannerItems.first else {
            featured = nil
            return nil
        }
        if let featured, featured.item.id == item.id {
            if featured.item != item { featured.item = item }
            return featured
        }
        let card = Self.card(for: home)(item)
        featured = card
        return card
    }

    /// The rest of the banner's items, as a shelf of wide cards titled `title`, or nil if there are none.
    func bannerShelf(for bannerItems: [MediaItem], title: String) -> ShelfViewModel? {
        guard bannerItems.count > 1 else {
            banner = nil
            return nil
        }
        let group = RelatedMediaGroup(id: Self.bannerID, title: title, items: Array(bannerItems.dropFirst()))
        if let banner {
            if banner.group != group { banner.update(to: group) }
            return banner
        }
        let shelf = ShelfViewModel(group: group, isWide: true, makeCard: Self.card(for: home))
        banner = shelf
        return shelf
    }

    /// The shelves of `groups`, in their order.
    func shelves(for groups: [RelatedMediaGroup]) -> [ShelfViewModel] {
        var kept: [RelatedMediaGroup.ID: ShelfViewModel] = [:]
        let shelves = groups.map { group in
            let shelf = self.shelves[group.id] ?? ShelfViewModel(group: group, makeCard: Self.card(for: home))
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
