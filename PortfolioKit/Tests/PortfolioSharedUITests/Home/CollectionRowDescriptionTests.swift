import CoreGraphics
import Foundation
import PortfolioShared
import Testing

@testable import PortfolioSharedUI

/// What a collection's row on Home says of it (#107).
struct CollectionRowDescriptionTests {
    let collection = MediaItem(id: "saga", name: "Saga", kind: .boxSet, overview: "Every film of the saga.")

    func movie(_ number: Int, year: Int?, backdrop: Bool = false) -> MediaItem {
        MediaItem(
            id: "movie-\(number)", name: "Movie \(number)", kind: .movie, productionYear: year,
            images: backdrop ? [.backdrop(): "backdrop-\(number)"] : [:]
        )
    }

    @Test func describesOnlyACollectionsRow() {
        let items = [movie(1, year: 2001)]
        let row = RelatedMediaGroup(id: "collection-saga", title: "Saga", items: items, style: .collection(collection))
        #expect(CollectionRowDescription(row)?.collection == collection)
        #expect(CollectionRowDescription(row)?.items == items)
        #expect(CollectionRowDescription(RelatedMediaGroup(id: "other", title: "Other", items: items)) == nil)
    }

    @Test func saysHowManyOfWhatKindAndWhenTheyCameOut() {
        let movies = [movie(1, year: 2005), movie(2, year: 2012), movie(3, year: 2008)]
        #expect(CollectionRowDescription(collection: collection, items: movies).summary == "3 Movies · 2005–2012")

        let one = [movie(1, year: 2019)]
        #expect(CollectionRowDescription(collection: collection, items: one).summary == "1 Movie · 2019")

        let shows = [MediaItem(id: "s1", name: "S1", kind: .series, productionYear: 1999), MediaItem(id: "s2", name: "S2", kind: .series, productionYear: 1999)]
        #expect(CollectionRowDescription(collection: collection, items: shows).summary == "2 Shows · 1999")

        let mixed = movies + shows
        #expect(CollectionRowDescription(collection: collection, items: mixed).summary == "5 Titles · 1999–2012")
    }

    @Test func leavesOutTheYearsWhenNoneIsKnown() {
        let undated = [movie(1, year: nil), movie(2, year: nil)]
        #expect(CollectionRowDescription(collection: collection, items: undated).summary == "2 Movies")
    }

    @Test func leavesOutAnOverviewWithNothingInIt() {
        #expect(CollectionRowDescription(collection: collection, items: []).overview == "Every film of the saga.")
        let blank = MediaItem(id: "blank", name: "Blank", kind: .boxSet, overview: " \n ")
        #expect(CollectionRowDescription(collection: blank, items: []).overview == nil)
        let none = MediaItem(id: "none", name: "None", kind: .boxSet)
        #expect(CollectionRowDescription(collection: none, items: []).overview == nil)
    }

    @Test func usesTheCollectionsOwnBackdropElseItsFirstItemsWithOne() {
        let images = Images()
        let size = CGSize(width: 1920, height: 1080)
        let items = [movie(1, year: 2001), movie(2, year: 2002, backdrop: true), movie(3, year: 2003, backdrop: true)]

        let withOwn = MediaItem(id: "own", name: "Own", kind: .boxSet, images: [.backdrop(): "own"])
        #expect(CollectionRowDescription(collection: withOwn, items: items).backdropURL(from: images, pixelSize: size)?.path() == "/own/backdrop")
        #expect(CollectionRowDescription(collection: collection, items: items).backdropURL(from: images, pixelSize: size)?.path() == "/movie-2/backdrop")
        #expect(CollectionRowDescription(collection: collection, items: [movie(1, year: 2001)]).backdropURL(from: images, pixelSize: size) == nil)
        #expect(CollectionRowDescription(collection: withOwn, items: items).backdropURL(from: nil, pixelSize: size) == nil)
    }

    @Test func findsItsLogo() {
        let images = Images()
        let size = CGSize(width: 600, height: 200)
        let withLogo = MediaItem(id: "logo", name: "Logo", kind: .boxSet, images: [.logo: "logo"])
        #expect(CollectionRowDescription(collection: withLogo, items: []).logoURL(from: images, pixelSize: size)?.path() == "/logo/logo")
        #expect(CollectionRowDescription(collection: collection, items: []).logoURL(from: images, pixelSize: size) == nil)
    }

    struct Images: MediaImageResolver {
        func url(for item: MediaItem, _ kind: MediaImageKind, pixelSize: CGSize) -> URL? {
            guard item.hasImage(kind) else { return nil }
            let name = switch kind {
            case .logo: "logo"
            case .backdrop: "backdrop"
            default: "other"
            }
            return URL(string: "https://images.test/\(item.id)/\(name)")
        }

        func url(for person: Person, pixelSize: CGSize) -> URL? { nil }
    }
}
