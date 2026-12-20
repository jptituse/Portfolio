import PortfolioShared
import PortfolioSharedUI
@testable import PortfolioUniversal
import Testing

/// Home's banner's cards and shelves.
@MainActor
struct HomeShelvesTests {
    let shelves = HomeShelves(home: .preview())
    let items = Array(MediaItem.samples.prefix(4))

    @Test func makesACardForEachOfTheBannersItemsInTheirOrder() {
        let cards = shelves.bannerCards(for: items)

        #expect(cards.map(\.item.id) == items.map(\.id))
    }

    @Test func keepsEachBannerCardWhileItsItemStaysAmongThem() {
        let cards = shelves.bannerCards(for: items)
        let played = items[2].with(.backdrop(), image: "new")

        let again = shelves.bannerCards(for: [items[3], played])

        #expect(again[0] === cards[3])
        #expect(again[1] === cards[2])
        #expect(again[1].item == played)
        #expect(shelves.bannerCards(for: [items[0]])[0] !== cards[0])
    }

    @Test func keepsEachRowsShelfByItsIdentifier() {
        let row = RelatedMediaGroup(id: "row", title: "Row", items: items)
        let shelf = shelves.shelves(for: [row])[0]

        let again = shelves.shelves(for: [RelatedMediaGroup(id: "other", title: "Other", items: items), row])

        #expect(again[1] === shelf)
        #expect(again.map(\.id) == ["other", "row"])
    }
}
