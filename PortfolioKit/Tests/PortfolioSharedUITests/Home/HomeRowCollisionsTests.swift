import PortfolioShared
@testable import PortfolioSharedUI
import Testing

/// Home placing its rows in groups, in the order they loaded, and keeping rows that share titles apart: a
/// row never has a title one of the two rows before it has, one that can't go anywhere else leaves out
/// the titles it shares if it still has enough, and else goes at the end of its group
/// (`HomeViewModel.placing(_:cutDownTo:after:candidates:endsGroup:)`).
@MainActor
struct HomeRowCollisionsTests {
    private func row(_ id: String, _ titles: [String], _ style: RelatedMediaGroup.Style = .posters) -> RelatedMediaGroup {
        RelatedMediaGroup(id: id, title: id, items: titles.map { MediaItem(id: $0, name: $0, kind: .movie) }, style: style)
    }

    /// Each source's rows placed in turn, as Home adds them while they load: a group ending with each of
    /// `groupEnds`, else with the last source, as every source has loaded. Rows can be cut down to
    /// `fewestToShow` titles, if given.
    private func placedRows(
        _ sources: [[RelatedMediaGroup]],
        cutDownTo fewestToShow: Int? = nil,
        groupEnds: Set<Int>? = nil
    ) -> (placed: [RelatedMediaGroup], candidates: [String]) {
        var placed: [RelatedMediaGroup] = []
        var candidates: [HomeViewModel.CandidateRow] = []
        for (index, rows) in sources.enumerated() {
            (placed, candidates) = HomeViewModel.placing(
                rows,
                cutDownTo: fewestToShow,
                after: placed,
                candidates: candidates,
                endsGroup: groupEnds?.contains(index) ?? (index == sources.count - 1)
            )
        }
        return (placed, candidates.map(\.row.id))
    }

    private func placed(_ sources: [[RelatedMediaGroup]], groupEnds: Set<Int>? = nil) -> (placed: [String], candidates: [String]) {
        let home = placedRows(sources, groupEnds: groupEnds)
        return (home.placed.map(\.id), home.candidates)
    }

    /// Each placed row's titles, by its identifier.
    private func titles(_ rows: [RelatedMediaGroup]) -> [String: [String]] {
        Dictionary(uniqueKeysWithValues: rows.map { ($0.id, $0.items.map(\.id)) })
    }

    /// `count` rows of one title each, none shared, each its own source.
    private func others(_ count: Int, from start: Int = 100) -> [[RelatedMediaGroup]] {
        (start..<start + count).map { [row("row-\($0)", ["\($0)"])] }
    }

    // MARK: Titles shared

    @Test func aRowSharingATitleWithTheRowBeforeItWaitsUntilTwoRowsAreBetweenThem() {
        let home = placed([[row("a", ["1", "2"])], [row("b", ["2", "3"])], [row("c", ["4"])], [row("d", ["5"])]])

        #expect(home.placed == ["a", "c", "d", "b"])
        #expect(home.candidates.isEmpty)
    }

    @Test func aRowSharingATitleWithTheRowTwoBeforeItWaitsToo() {
        let home = placed([[row("a", ["1", "a"])], [row("b", ["2", "b"])], [row("c", ["3", "1"])], [row("d", ["4", "d"])]])

        #expect(home.placed == ["a", "b", "d", "c"])
    }

    @Test func rowsSharingNothingStayInOrder() {
        let home = placed([[row("a", ["1"])], [row("b", ["2"]), row("c", ["3"])], [row("d", ["1"])]])

        // The last shares a title with the first, three rows before it.
        #expect(home.placed == ["a", "b", "c", "d"])
    }

    @Test func aRowThatCanGoNowhereElseGoesAtTheEndOfItsGroup() {
        let group = [[row("a", ["1", "2"])], [row("b", ["1", "2"])], [row("c", ["1"])], [row("d", ["3"])]]
        let home = placed(group)

        // B and C share with A, and with each other: D goes between, then C, sharing fewer, then B.
        #expect(home.placed == ["a", "d", "c", "b"])
        #expect(home.candidates.isEmpty)

        // Before the next group's rows, though they share nothing.
        let next = placed(group + [[row("e", ["4"])], [row("f", ["5"])]], groupEnds: [3, 5])
        #expect(next.placed == ["a", "d", "c", "b", "e", "f"])
    }

    // MARK: Titles left out

    @Test func aRowThatCanGoNowhereElseLeavesOutTheTitlesItSharesIfItStillHasEnough() {
        let home = placedRows([[row("a", ["1", "2", "3"])], [row("b", ["1", "4", "5"])]], cutDownTo: 2)

        #expect(home.placed.map(\.id) == ["a", "b"])
        #expect(titles(home.placed)["b"] == ["4", "5"])
    }

    @Test func aRowWaitsForAPlaceClearOfWhatItSharesBeforeItLeavesAnythingOut() {
        let home = placedRows(
            [[row("a", ["1", "2", "3"])], [row("b", ["1", "4", "5"])], [row("c", ["6", "7", "8"])], [row("d", ["9", "10", "11"])]],
            cutDownTo: 2
        )

        #expect(home.placed.map(\.id) == ["a", "c", "d", "b"])
        #expect(titles(home.placed)["b"] == ["1", "4", "5"])
    }

    @Test func aRowThatWouldBeLeftWithTooFewGoesAtTheEndOfItsGroupAsItIs() {
        // B would be left with one title, too few; C with two.
        let home = placedRows([[row("a", ["1", "2", "3"])], [row("b", ["1", "2", "4"])], [row("c", ["1", "5", "6"])]], cutDownTo: 2)

        #expect(home.placed.map(\.id) == ["a", "c", "b"])
        #expect(titles(home.placed)["c"] == ["5", "6"])
        #expect(titles(home.placed)["b"] == ["1", "2", "4"])
    }

    @Test func leavesTheTitlesOfBothRowsBeforeOut() {
        let home = placedRows(
            [[row("a", ["1", "2", "7", "8"])], [row("b", ["3", "4", "9", "10"])], [row("c", ["1", "3", "5", "6"])]],
            cutDownTo: 2
        )

        #expect(home.placed.map(\.id) == ["a", "b", "c"])
        #expect(titles(home.placed)["c"] == ["5", "6"])
    }

    @Test(arguments: [RelatedMediaGroup.Style.ranked, .collection(MediaItem(id: "collection", name: "Collection", kind: .boxSet))])
    func neverCutsDownASpecialSection(_ style: RelatedMediaGroup.Style) {
        let home = placedRows([[row("a", ["1", "2", "3"])], [row("special", ["1", "7", "8"], style)]], cutDownTo: 1)

        // A Top 10's places and a collection's movies are what they are.
        #expect(home.placed.map(\.id) == ["a", "special"])
        #expect(titles(home.placed)["special"] == ["1", "7", "8"])
    }

    @Test func cutsDownOnlyTheRowsOfSourcesThatShowWithFewer() {
        #expect(HomeViewModel.RowSource.topMovies.fewestToShow == nil)
        #expect(HomeViewModel.RowSource.topShows.fewestToShow == nil)
        #expect(HomeViewModel.RowSource.collection(rank: 0).fewestToShow == nil)
        #expect(HomeViewModel.RowSource.favorites.fewestToShow == HomeViewModel.favoritesMinimumCount)
        #expect(HomeViewModel.RowSource.recommendations(chunk: 1).fewestToShow == HomeViewModel.minimumRowCount)
        #expect(HomeViewModel.RowSource.genreMovies(rank: 0).fewestToShow == HomeViewModel.minimumRowCount)
        #expect(HomeViewModel.RowSource.person(rank: 0).fewestToShow == HomeViewModel.minimumRowCount)
        #expect(HomeViewModel.RowSource.popularMoviesToRequest.fewestToShow == HomeViewModel.minimumRowCount)
    }

    @Test func anEpisodeCountsAsItsShow() {
        let show = MediaItem(id: "show", name: "Show", kind: .series)
        let episode = MediaItem(id: "episode", name: "Episode", kind: .episode, episode: EpisodeInfo(seriesID: "show"))
        let home = placed([
            [RelatedMediaGroup(id: "continue", title: "Continue", items: [episode], style: .inProgress)],
            [RelatedMediaGroup(id: "latest-shows", title: "Latest", items: [show], style: .posters)],
            [row("b", ["2"])],
            [row("c", ["3"])],
        ])

        #expect(home.placed == ["continue", "b", "c", "latest-shows"])
    }

    @Test func aSpecialSectionKeepsItsDistanceAsItWaits() {
        let collection = MediaItem(id: "collection", name: "Collection", kind: .boxSet)
        let home = placed([
            [row("top-movies", ["1"], .ranked)],
            [row("tailored", ["1"])],
            [row("collection", ["2"], .collection(collection))],
            [row("latest", ["3"])],
            [row("favorites", ["4"])],
            [row("because", ["5"])],
        ])

        // Tailored for You waits for two rows that share nothing with the Top 10, and the collection, too
        // soon after the Top 10, waits for four.
        #expect(home.placed == ["top-movies", "latest", "favorites", "tailored", "because", "collection"])
    }

    @Test func keepsTheRowsOfAWatchedMovieAndItsDirectorApart() {
        // As the owner saw: a movie's recommendations and its director's sharing two movies, and the Top 10
        // the movie itself.
        let home = placed([
            [row("top-movies", ["matrix", "dune"], .ranked)],
            [row("because-reloaded", ["matrix", "revolutions", "speed-racer", "dark-city"])],
            [row("directed-by-wachowski", ["revolutions", "speed-racer", "bound", "cloud-atlas"])],
            [row("latest", ["arrival"])],
            [row("favorites", ["heat"])],
        ])

        // Because You Watched shares the Matrix with the Top 10 and two movies with the director's row, so
        // it waits for two rows that share nothing with it.
        #expect(home.placed == ["top-movies", "directed-by-wachowski", "latest", "favorites", "because-reloaded"])
    }

    // MARK: Groups

    @Test func placesRowsInTheOrderTheyLoaded() {
        let home = placed([[row("b", ["1"])], [row("a", ["2"]), row("c", ["3"])], [row("d", ["4"])]])

        #expect(home.placed == ["b", "a", "c", "d"])
    }

    @Test func placesRowsOnceAGroupOfTwentyHasGathered() {
        let fewer = placed(others(HomeViewModel.rankingGroupSize - 1), groupEnds: [])

        // One short of a group, nothing goes in yet.
        #expect(fewer.placed.isEmpty)
        #expect(fewer.candidates.count == HomeViewModel.rankingGroupSize - 1)

        let enough = placed(others(HomeViewModel.rankingGroupSize), groupEnds: [])

        // The whole group goes in, in order.
        #expect(enough.placed == (100..<100 + HomeViewModel.rankingGroupSize).map { "row-\($0)" })
        #expect(enough.candidates.isEmpty)
    }

    @Test func placesEachGroupAfterThoseBefore() {
        let size = HomeViewModel.rankingGroupSize
        // The next group's first row shares a title with the first group's last, which it can't move
        // before.
        let home = placed(others(size) + [[row("shares", ["\(100 + size - 1)"])]] + others(size - 1, from: 200), groupEnds: [])

        #expect(home.placed.count == 2 * size)
        #expect(Array(home.placed.prefix(size)) == (100..<100 + size).map { "row-\($0)" })
        #expect(home.placed[size] == "row-200")
        #expect(home.placed[size + 2] == "shares")
    }
}
