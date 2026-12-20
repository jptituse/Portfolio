import PortfolioShared
@testable import PortfolioSharedUI
import Testing

/// Home keeping four rows between its special sections, the Top 10s and the collections' rows
/// (`HomeViewModel.placing(_:cutDownTo:after:candidates:endsGroup:)`).
@MainActor
struct HomeSpecialSectionsTests {
    private let collection = MediaItem(id: "c", name: "Space Collection", kind: .boxSet)

    private func row(_ id: String, _ style: RelatedMediaGroup.Style = .posters) -> RelatedMediaGroup {
        RelatedMediaGroup(id: id, title: id, items: [], style: style)
    }

    /// Each source's rows placed in turn, as Home adds them while they load: a group ending with each of `groupEnds`, else with the last source, as every source has
    /// loaded.
    private func placed(_ sources: [[RelatedMediaGroup]], groupEnds: Set<Int>? = nil) -> (placed: [String], waiting: [String]) {
        var placed: [RelatedMediaGroup] = []
        var candidates: [HomeViewModel.CandidateRow] = []
        for (index, rows) in sources.enumerated() {
            (placed, candidates) = HomeViewModel.placing(
                rows,
                after: placed,
                candidates: candidates,
                endsGroup: groupEnds?.contains(index) ?? (index == sources.count - 1)
            )
        }
        return (placed.map(\.id), candidates.map(\.row.id))
    }

    @Test func keepsFourRowsBetweenSpecialSections() {
        // In the order Home's sources give them, with two libraries.
        let home = placed([
            [row("continue", .inProgress)],
            [row("tailored")],
            [row("top-movies", .ranked)],
            [row("because-1"), row("because-2"), row("because-3"), row("because-4")],
            [row("collection-1", .collection(collection))],
            [row("latest-movies")],
            [row("top-shows", .ranked)],
            [row("collection-2", .collection(collection))],
            [row("latest-shows")],
            [row("favorites")],
            [row("science-fiction-movies")],
            [row("because-5"), row("because-6")],
        ])

        // The first collection comes four rows after the Top 10 Movies, the Top 10 Shows waits for three
        // rows more, and the second collection, with too few rows left to come after it, doesn't go in.
        #expect(home.placed == [
            "continue", "tailored", "top-movies", "because-1", "because-2", "because-3", "because-4", "collection-1",
            "latest-movies", "latest-shows", "favorites", "science-fiction-movies", "top-shows", "because-5", "because-6",
        ])
        #expect(home.waiting == ["collection-2"])
    }

    @Test func placesASpecialSectionAtOnceWithNoneBeforeIt() {
        let home = placed([[row("top-movies", .ranked)], [row("latest-movies")]])

        #expect(home.placed == ["top-movies", "latest-movies"])
    }

    @Test func holdsASpecialSectionUntilFourRowsHaveComeAfterTheLast() {
        // With nothing between the two Top 10s, as when the server has no recommendations and one library.
        let home = placed([
            [row("top-movies", .ranked)],
            [row("collection-1", .collection(collection))],
            [row("latest-movies")],
            [row("top-shows", .ranked)],
        ])

        #expect(home.placed == ["top-movies", "latest-movies"])
        #expect(home.waiting == ["collection-1", "top-shows"])

        // Three rows more let the first in; the second waits for four after it.
        let later = placed([
            [row("top-movies", .ranked)],
            [row("collection-1", .collection(collection))],
            [row("latest-movies")],
            [row("top-shows", .ranked)],
            [row("favorites"), row("science-fiction-movies"), row("drama-shows")],
        ])
        #expect(later.placed == ["top-movies", "latest-movies", "favorites", "science-fiction-movies", "drama-shows", "collection-1"])
        #expect(later.waiting == ["top-shows"])
    }

    @Test func carriesASpecialSectionThatCantKeepItsDistanceOverToTheNextGroup() {
        let sources = [
            [row("top-movies", .ranked)],
            [row("collection-1", .collection(collection))],
            [row("latest-movies")],
            [row("favorites")],
            [row("science-fiction-movies")],
            [row("drama-shows")],
            [row("because-1")],
        ]

        // The first group, the first three, has room for one special section only; the collection goes in
        // the next, once four rows are between it and the Top 10.
        let home = placed(sources, groupEnds: [2, 6])
        #expect(home.placed == [
            "top-movies", "latest-movies", "favorites", "science-fiction-movies", "drama-shows", "collection-1", "because-1",
        ])
        #expect(home.waiting.isEmpty)

        // While the next is gathering, it waits.
        #expect(placed(Array(sources.prefix(4)), groupEnds: [2]).waiting == ["collection-1", "favorites"])
    }

    @Test func placesTheTopTensByTheFifteenthRowAtTheLatest() {
        // The Top 10s load after two collections and the rows between them, so in the order they load, the
        // second collection would take the 11th place, and the Top 10s the 16th and the 21st.
        let rows = (1...15).map { row("row-\($0)") }
        let home = placed([
            [row("continue", .inProgress)],
            [row("collection-1", .collection(collection))],
            Array(rows[0..<8]),
            [row("collection-2", .collection(collection))],
            [row("top-movies", .ranked)],
            [row("top-shows", .ranked)],
            Array(rows[8...]),
        ])

        // The first by the 10th, so the second, five rows on, can still be by the 15th (the owner's ask), and
        // the second collection waits until after them, as it would have kept the Top 10 Shows from its place.
        #expect(home.placed == [
            "continue", "collection-1", "row-1", "row-2", "row-3", "row-4", "row-5", "row-6", "row-7", "top-movies",
            "row-8", "row-9", "row-10", "row-11", "top-shows", "row-12", "row-13", "row-14", "row-15", "collection-2",
        ])
        #expect(HomeViewModel.latestPlaceForTopTen(of: 2) == 10)
        #expect(HomeViewModel.latestPlaceForTopTen(of: 1) == HomeViewModel.topTenLatestPlace)
    }

    @Test func noTwoSpecialSectionsAreWithinFourRowsOfEachOther() {
        // Specials and other rows mixed every which way, one source at a time.
        let styles: [RelatedMediaGroup.Style] = [.ranked, .posters, .collection(collection), .collection(collection), .posters, .ranked,
                                                 .posters, .posters, .posters, .collection(collection), .posters, .posters, .posters]
        let home = placed(styles.enumerated().map { [row("\($0.offset)", $0.element)] })
        let special = Set(styles.enumerated().filter(\.element.isSpecialSection).map { "\($0.offset)" })

        let positions = home.placed.enumerated().filter { special.contains($0.element) }.map(\.offset)
        for (earlier, later) in zip(positions, positions.dropFirst()) {
            #expect(later - earlier > HomeViewModel.specialSectionSpacing)
        }
        // Every row shows once, but the special sections that can't keep their distance.
        #expect(home.placed.count + home.waiting.count == styles.count)
    }
}
