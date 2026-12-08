import Foundation
import PortfolioShared
import Testing

@testable import PortfolioSharedUI

/// How Search orders the titles beyond the server that Seerr finds, the best match first, then the best
/// rated, weighing each rating by how many gave it, and which of them it shows.
struct SearchRankingTests {
    let now = Date(timeIntervalSince1970: 1_796_688_000)

    func title(
        _ name: String,
        id: String? = nil,
        originalTitle: String? = nil,
        kind: MediaItem.Kind = .movie,
        rating: Double? = 7,
        votes: Int? = 1000,
        released: Date? = nil
    ) -> MediaItem {
        MediaItem(
            id: id ?? name,
            name: name,
            originalTitle: originalTitle,
            kind: kind,
            communityRating: rating,
            communityRatingCount: votes,
            premiereDate: released,
            isOnServer: false
        )
    }

    func match(_ name: String, _ term: String, originalTitle: String? = nil) -> SearchRanking.Match {
        SearchRanking.match(of: title(name, originalTitle: originalTitle), to: term)
    }

    // MARK: Matching

    @Test func readsHowWellEachTitleMatches() {
        #expect(match("Dune", "dune") == .exact)
        #expect(match("Dune: Part Two", "dune") == .prefix)
        #expect(match("Jodorowsky's Dune", "dune") == .phrase)
        #expect(match("The Dark Knight Rises", "dark knight") == .phrase)
        #expect(match("The Knight Before Christmas", "christmas knight") == .words)
        #expect(match("Harry Potter and the Goblet of Fire", "harry poter") == .close)
        #expect(match("Se7en", "seven") == .close)
        // TMDb found it by another title it's known by.
        #expect(match("La Casa de Papel", "money heist") == .other)
    }

    @Test func takesTheLastWordTypedAsPartlyTyped() {
        #expect(match("Dune: Part Two", "dune pa") == .prefix)
        #expect(match("The Matrix Reloaded", "matrix relo") == .phrase)
        // Only the last: a word before it is whole.
        #expect(match("The Matrix Reloaded", "mat reloaded") == .other)
        // A typo in it, partly typed.
        #expect(match("The Matrix Reloaded", "matrix relp") == .close)
    }

    @Test func ignoresCaseAccentsAndWidth() {
        #expect(match("Amélie", "AMELIE") == .exact)
        #expect(match("Ａｍｅｌｉｅ", "amélie") == .exact)
    }

    @Test func readsWordsRunTogetherAndApostrophesAsTheyreTyped() {
        #expect(match("Spider-Man", "spiderman") == .exact)
        #expect(match("Spider-Man: Homecoming", "spiderman home") == .prefix)
        #expect(match("Ocean's Eleven", "oceans eleven") == .exact)
    }

    @Test func matchesItsOriginalTitleToo() {
        #expect(match("Asobi Asobase - workshop of fun -", "あそび", originalTitle: "あそびあそばせ") == .prefix)
        #expect(match("Asobi Asobase - workshop of fun -", "asobi asobase", originalTitle: "あそびあそばせ") == .prefix)
    }

    @Test func matchesAScriptThatDoesntSpaceItsWordsByItsCharactersInOrder() {
        #expect(match("あそびあそばせ", "あそばせ") == .phrase)
        #expect(match("君の名は。", "君の名は") == .exact)
        #expect(match("君の名は。", "名は君の") == .words)
    }

    @Test func takesOnlyLongerWordsAsTypos() {
        #expect(match("Dune", "dine") == .close)
        #expect(match("Cars", "cat") == .other)
        // A letter off in a word of 4 to 7, two in a longer one.
        #expect(match("Arrival", "arival") == .close)
        #expect(match("Arrival", "arivl") == .other)
        #expect(match("Interstellar", "intersteler") == .close)
    }

    @Test func matchesNothingTypedWithoutWords() {
        #expect(match("Dune", "…") == .other)
    }

    // MARK: Ranking

    @Test func ranksTheBestMatchesFirstThenTheBestRated() {
        let titles = [
            title("Jodorowsky's Dune", rating: 7.9),
            title("Dune: Part Two", rating: 8.2),
            title("Dune Short", rating: 9.5, votes: 3),
            title("Dune", id: "dune-1984", rating: 6.3),
            title("Dune: Prophecy", kind: .series, rating: 7.1),
            title("Dune", id: "dune-2021", rating: 7.8),
        ]

        let ranked = SearchRanking.ranked(titles, for: "dune")

        // Rated 9.5 by three, it weighs less than those rated by many, in its match.
        #expect(ranked.map(\.id) == ["dune-2021", "dune-1984", "Dune: Part Two", "Dune: Prophecy", "Dune Short", "Jodorowsky's Dune"])
    }

    @Test func weighsEachRatingByHowManyGaveIt() {
        let titles = [
            title("Dune Short", rating: 9.2, votes: 11),
            title("Dune: Part Two", rating: 8.4, votes: 30_000),
            title("Dune Drifter", rating: 7.5, votes: 40),
            title("Dune Warriors", rating: 6.3, votes: 2000),
        ]

        let ranked = SearchRanking.ranked(titles, for: "dune")

        #expect(ranked.map(\.name) == ["Dune: Part Two", "Dune Warriors", "Dune Drifter", "Dune Short"])
    }

    @Test func keepsTheOrderTheyCameInAmongEquals() {
        let titles = [
            title("Dune B", rating: 7), title("Dune A", rating: nil, votes: nil), title("Dune C", rating: 7),
            title("Dune D", rating: nil, votes: nil),
        ]

        let ranked = SearchRanking.ranked(titles, for: "dune")

        #expect(ranked.map(\.name) == ["Dune B", "Dune C", "Dune A", "Dune D"])
    }

    // MARK: The cutoff

    func makesTheCut(_ title: MediaItem, for term: String = "dune") -> Bool {
        SearchRanking.makesTheCut(title, for: term, now: now)
    }

    func days(_ count: Double) -> TimeInterval {
        count * 24 * 60 * 60
    }

    @Test func showsOnlyWhatsRatedWellEnoughWeighingHowManyGaveIt() {
        #expect(makesTheCut(title("Dune: Part Two", rating: 8.2, votes: 6000)))
        #expect(makesTheCut(title("Dune Warriors", rating: 5.1, votes: 5000)))
        #expect(!makesTheCut(title("Dune Drifter", rating: 4.9, votes: 5000)))
        // It takes votes to lift a title over it: 20 people giving it 7.5, but not 7.4.
        #expect(makesTheCut(title("Dune Short", rating: 7.5, votes: 20)))
        #expect(!makesTheCut(title("Dune Short", rating: 7.4, votes: 20)))
        #expect(!makesTheCut(title("Dune Fan Film", rating: nil, votes: nil)))
    }

    @Test func showsNothingRatedByFewerThanTheLeastVotesHoweverItsRated() {
        #expect(!makesTheCut(title("Dune Short", rating: 10, votes: 19)))
        #expect(!makesTheCut(title("Dune Short", rating: 10, votes: 0)))
    }

    @Test func showsWhatsTypedWhateverItsRatedByEnough() {
        let drifter = title("Dune Drifter", rating: 3.2, votes: 1100)

        #expect(makesTheCut(drifter, for: "dune drifter"))
        #expect(!makesTheCut(drifter, for: "dune"))
        #expect(makesTheCut(title("Spirited Away", originalTitle: "千と千尋の神隠し", rating: 2, votes: 20), for: "千と千尋の神隠し"))
        // Not with fewer than the least votes, even typed.
        #expect(!makesTheCut(title("Dune Drifter", rating: 3.2, votes: 19), for: "dune drifter"))
        #expect(!makesTheCut(title("Spirited Away", originalTitle: "千と千尋の神隠し", rating: nil, votes: nil), for: "千と千尋の神隠し"))
    }

    @Test func showsWhatsNotOutLongWhateverItsRatedByEnough() {
        #expect(makesTheCut(title("Dune: Part Three", rating: 3, votes: 20, released: now + days(365))))
        #expect(makesTheCut(title("Dune Drifter", rating: 3, votes: 25, released: now - days(30))))
        #expect(!makesTheCut(title("Dune Drifter", rating: 3, votes: 25, released: now - days(730))))
        // With no date at all, it's as good as an odd release.
        #expect(!makesTheCut(title("Dune Drifter", rating: 3, votes: 25)))
        // Not with fewer than the least votes, as what isn't out yet seldom has.
        #expect(!makesTheCut(title("Dune: Part Three", rating: nil, votes: nil, released: now + days(365))))
        #expect(!makesTheCut(title("Dune Drifter", rating: 9, votes: 2, released: now - days(30))))
    }

    @Test func showsACollectionWhichTMDbDoesntRate() {
        #expect(makesTheCut(title("Dune Collection", kind: .boxSet, rating: nil, votes: nil)))
    }
}
