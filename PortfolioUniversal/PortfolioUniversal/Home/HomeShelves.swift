import PortfolioShared
import PortfolioSharedUI

/// Home's rows as shelves, one kept per row as Home loads again, so each keeps its cards.
@MainActor
final class HomeShelves {
    private let home: HomeViewModel
    private var shelves: [RelatedMediaGroup.ID: ShelfViewModel] = [:]

    init(home: HomeViewModel) {
        self.home = home
    }

    /// The shelves of `groups`, in their order.
    func shelves(for groups: [RelatedMediaGroup]) -> [ShelfViewModel] {
        var kept: [RelatedMediaGroup.ID: ShelfViewModel] = [:]
        let shelves = groups.map { group in
            let shelf = self.shelves[group.id] ?? ShelfViewModel(group: group) { [home] item in
                MediaCardViewModel(item: item, images: home.images, userDataUpdates: home.userDataUpdates, requestUpdates: home.requestUpdates)
            }
            if shelf.group != group { shelf.update(to: group) }
            kept[group.id] = shelf
            return shelf
        }
        self.shelves = kept
        return shelves
    }
}
