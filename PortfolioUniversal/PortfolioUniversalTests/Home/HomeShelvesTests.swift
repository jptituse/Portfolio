import PortfolioShared
import PortfolioSharedUI
@testable import PortfolioUniversal
import Testing

/// Home's featured item and shelves.
@MainActor
struct HomeShelvesTests {
    let shelves = HomeShelves(home: .preview())
    let items = Array(MediaItem.samples.prefix(4))

    @Test func featuresTheFirstOfTheBannersItems() {
        let card = shelves.featuredCard(for: items)

        #expect(card?.item.id == items[0].id)
    }

    @Test func keepsTheFeaturedCardWhileItsItemStaysFirst() {
        let card = shelves.featuredCard(for: items)

        #expect(shelves.featuredCard(for: [items[0], items[2]]) === card)
        #expect(shelves.featuredCard(for: [items[1], items[0]]) !== card)
        #expect(shelves.featuredCard(for: []) == nil)
    }

    @Test func showsTheRestOfTheBannersItemsAsAShelfOfWideCards() throws {
        let shelf = try #require(shelves.bannerShelf(for: items, title: "Recently Added"))

        #expect(shelf.group.title == "Recently Added")
        #expect(shelf.cards.map(\.item.id) == items.dropFirst().map(\.id))
        #expect(shelf.showsWideCards)
        #expect(!shelf.playsOnSelect)
    }

    @Test func keepsTheBannersShelfAndItsCardsAsItLoadsAgain() throws {
        let shelf = try #require(shelves.bannerShelf(for: items, title: "Recently Added"))
        let kept = shelf.cards[1]

        let again = try #require(shelves.bannerShelf(for: [items[0], items[2], items[3]], title: "Date Night"))

        #expect(again === shelf)
        #expect(again.group.title == "Date Night")
        #expect(again.cards[0] === kept)
    }

    @Test func hasNoBannerShelfWithOnlyTheFeaturedItem() {
        #expect(shelves.bannerShelf(for: [items[0]], title: "Recently Added") == nil)
    }

    @Test func keepsEachRowsShelfByItsIdentifier() {
        let row = RelatedMediaGroup(id: "row", title: "Row", items: items)
        let shelf = shelves.shelves(for: [row])[0]

        let again = shelves.shelves(for: [RelatedMediaGroup(id: "other", title: "Other", items: items), row])

        #expect(again[1] === shelf)
        #expect(again.map(\.id) == ["other", "row"])
    }
}
