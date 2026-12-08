import Foundation
import PortfolioShared
import PortfolioSharedJellyfinClient
import PortfolioSharedSeerrClient
import PortfolioSharedTestSupport
import Testing

@testable import PortfolioSharedUI

/// Search ordering what Seerr finds beyond the server by how well it matches, then by its rating weighed
/// by how many gave it, and showing, in every filter, only what's rated by enough people, and of that,
/// what's rated well enough, what's typed and what isn't out yet; and leaving out those without posters.
extension SearchViewModelRequestsTests {
    static func rated(
        _ id: Int,
        _ title: String,
        _ rating: Double,
        votes: Int = 1000,
        popularity: Double = 0,
        genres: [String] = []
    ) -> MockSeerrServer.Movie {
        var movie = tmdb(id, title, popularity: popularity, genres: genres)
        movie.voteAverage = rating
        movie.voteCount = votes
        return movie
    }

    @Test func ranksWhatSeerrFindsByHowWellItMatchesThenByItsRating() async throws {
        let jellyfin = makeJellyfin()
        // Seerr's order, the most popular first.
        let server = MockSeerrServer(jellyfin: jellyfin, movies: [
            Self.rated(1, "Dune", 7.8, popularity: 9),
            Self.rated(5, "Jodorowsky's Dune", 7.9, popularity: 8),
            Self.rated(2, "Dune: Part Two", 8.2, popularity: 7),
            Self.rated(6, "Dune Drifter", 6.1, popularity: 6),
            Self.rated(3, "Dune", 6.3, popularity: 2),
        ])
        let (_, search) = try await search(jellyfin: jellyfin, seerr: server)

        await type("dune", into: search, seerr: server)

        // The 1984 Dune, its title what's typed, then those that start with it, the best rated first.
        #expect(search.titlesBeyondServer.map(\.tmdbID) == [3, 2, 6, 5])
    }

    @Test func leavesOutThosePoorlyRatedOrRatedByFewInEveryFilter() async throws {
        let jellyfin = makeJellyfin()
        let server = MockSeerrServer(jellyfin: jellyfin, movies: [
            Self.rated(2, "Dune: Part Two", 8.2, popularity: 9),
            Self.rated(6, "Dune Drifter", 4.1, popularity: 8),
            Self.rated(7, "Dune Short", 9.5, votes: 3, popularity: 7),
            Self.rated(8, "Dune Fan Film", 0, votes: 0, popularity: 6),
        ])
        let (_, search) = try await search(jellyfin: jellyfin, seerr: server)

        await type("dune", into: search, seerr: server)

        #expect(search.titlesBeyondServer.map(\.name) == ["Dune: Part Two"])
        #expect(search.suggestions == ["Dune", "Dune: Part Two"])
        #expect(search.filters.contains(.beyondServer))

        search.filterSelected(.beyondServer)
        await waitUntil { search.resultsFilter == .beyondServer }
        #expect(search.items.map(\.name) == ["Dune: Part Two"])
    }

    @Test func showsWhatsTypedWhateverItsRated() async throws {
        let jellyfin = makeJellyfin()
        let server = MockSeerrServer(jellyfin: jellyfin, movies: [
            Self.rated(7, "Dune Drifter II", 7, popularity: 9),
            Self.rated(8, "Dune Drifter: The Return", 3.5, popularity: 8),
            Self.rated(6, "Dune Drifter", 3.2, popularity: 7),
        ])
        let (_, search) = try await search(jellyfin: jellyfin, seerr: server)

        await type("dune drifter", into: search, seerr: server)

        // Only what's typed: a sequel rated as poorly doesn't show.
        #expect(search.titlesBeyondServer.map(\.name) == ["Dune Drifter", "Dune Drifter II"])
        search.filterSelected(.beyondServer)
        await waitUntil { search.resultsFilter == .beyondServer }
        #expect(search.items.map(\.name) == ["Dune Drifter", "Dune Drifter II"])
    }

    @Test func showsWhatsNotOutYetWhateverItsRatedByEnough() async throws {
        let jellyfin = makeJellyfin()
        var partThree = Self.rated(3, "Dune: Part Three", 3, votes: 25, popularity: 7)
        partThree.releaseDate = "2099-12-18"
        // Nobody has rated it, as is so of most that aren't out yet.
        var partFour = Self.rated(4, "Dune: Part Four", 0, votes: 0, popularity: 8)
        partFour.releaseDate = "2099-12-18"
        let server = MockSeerrServer(jellyfin: jellyfin, movies: [Self.rated(2, "Dune: Part Two", 8.2, popularity: 9), partFour, partThree])
        let (_, search) = try await search(jellyfin: jellyfin, seerr: server)

        await type("dune", into: search, seerr: server)

        // After those better rated, in its match.
        #expect(search.titlesBeyondServer.map(\.name) == ["Dune: Part Two", "Dune: Part Three"])
        search.filterSelected(.beyondServer)
        await waitUntil { search.resultsFilter == .beyondServer }
        #expect(search.items.map(\.name) == ["Dune: Part Two", "Dune: Part Three"])
    }

    @Test func showsNothingRatedByTooFewEvenTyped() async throws {
        let jellyfin = makeJellyfin()
        let server = MockSeerrServer(jellyfin: jellyfin, movies: [
            Self.rated(7, "Dune Drifter II", 7, popularity: 9),
            Self.rated(6, "Dune Drifter", 8, votes: 19, popularity: 7),
        ])
        let (_, search) = try await search(jellyfin: jellyfin, seerr: server)

        await type("dune drifter", into: search, seerr: server)

        #expect(search.titlesBeyondServer.map(\.name) == ["Dune Drifter II"])
    }

    @Test func aGenreShowsOnlyThoseRatedWellEnoughAndIsntListedForTheRest() async throws {
        let jellyfin = makeJellyfin()
        let server = MockSeerrServer(jellyfin: jellyfin, movies: [
            Self.rated(2, "Dune: Part Two", 8.2, popularity: 9, genres: ["Science Fiction"]),
            Self.rated(6, "Dune Drifter", 4.1, popularity: 8, genres: ["Science Fiction"]),
            Self.rated(3, "Dune (1984)", 6.3, votes: 4, popularity: 2, genres: ["Drama"]),
        ])
        let (_, search) = try await search(jellyfin: jellyfin, seerr: server)
        search.loadGenres()
        await waitUntil { search.genres.count == 2 }

        await type("dune", into: search, seerr: server)

        // Drama has nothing on the server for "dune", and beyond it only Dune (1984), rated by few.
        #expect(!search.filters.contains(.genre(drama)))
        search.filterSelected(.genre(scienceFiction))
        await waitUntil { search.resultsFilter == .genre(scienceFiction) }
        #expect(search.items.map(\.name) == ["Dune"])
        #expect(search.titlesBeyondServer.map(\.name) == ["Dune: Part Two"])
    }

    @Test func showsNothingBelowTheCutoffEvenWithNothingElseToShow() async throws {
        let jellyfin = makeJellyfin()
        let server = MockSeerrServer(jellyfin: jellyfin, movies: [
            Self.rated(6, "Dune Drifter", 4.1, popularity: 8),
            Self.rated(7, "Drifter Short", 9.5, votes: 3, popularity: 7),
        ])
        let (_, search) = try await search(jellyfin: jellyfin, seerr: server)

        await type("drifter", into: search, seerr: server)

        #expect(search.items.isEmpty)
        #expect(search.titlesBeyondServer.isEmpty)
        #expect(!search.filters.contains(.beyondServer))
        #expect(search.message == "Nothing matches “drifter”.")
    }

    // MARK: Reading on

    /// `count` movies called "Zork …" from `id` on, rated `rating` by `votes`, each less popular than the
    /// last from `popularity`, so Seerr lists them in order.
    static func zorks(_ count: Int, from id: Int, rating: Double, votes: Int, popularity: Double) -> [MockSeerrServer.Movie] {
        (0..<count).map { offset in
            Self.rated(id + offset, "Zork \(id + offset)", rating, votes: votes, popularity: popularity - Double(offset) / 1000)
        }
    }

    @Test func readsOnThroughSeerrsPagesUntilEnoughMakeTheCut() async throws {
        let jellyfin = makeJellyfin()
        // Seerr's first three pages are all rated by few, the next three none, then three more.
        let server = MockSeerrServer(
            jellyfin: jellyfin,
            movies: Self.zorks(60, from: 1000, rating: 9, votes: 3, popularity: 90)
                + Self.zorks(60, from: 2000, rating: 7, votes: 1000, popularity: 80)
                + Self.zorks(60, from: 3000, rating: 7, votes: 1000, popularity: 70)
        )
        let (_, search) = try await search(jellyfin: jellyfin, seerr: server)

        await type("zork", into: search, seerr: server)

        // Three more pages, which have enough, and no more.
        #expect(searches(to: server) == 6)
        #expect(search.titlesBeyondServer.count == 60)
        #expect(search.titlesBeyondServer.allSatisfy { (2000..<2060).contains($0.tmdbID ?? 0) })
    }

    @Test func readsOnNoFurtherThanSeerrHas() async throws {
        let jellyfin = makeJellyfin()
        // Four pages, the last with the only ones that make the cut.
        let server = MockSeerrServer(
            jellyfin: jellyfin,
            movies: Self.zorks(60, from: 1000, rating: 9, votes: 3, popularity: 90)
                + Self.zorks(5, from: 2000, rating: 7, votes: 1000, popularity: 80)
        )
        let (_, search) = try await search(jellyfin: jellyfin, seerr: server)

        await type("zork", into: search, seerr: server)

        #expect(searches(to: server) == 4)
        #expect(search.titlesBeyondServer.map(\.tmdbID) == (2000..<2005).map(Optional.some))
    }

    @Test func readsOnNoFurtherThanItsLimit() async throws {
        let jellyfin = makeJellyfin()
        // The one that makes the cut is past the 15th page.
        let server = MockSeerrServer(
            jellyfin: jellyfin,
            movies: Self.zorks(MovieRequests.searchPageLimit * 20, from: 1000, rating: 9, votes: 3, popularity: 90)
                + Self.zorks(1, from: 5000, rating: 7, votes: 1000, popularity: 80)
        )
        let (_, search) = try await search(jellyfin: jellyfin, seerr: server)

        await type("zork", into: search, seerr: server)

        #expect(searches(to: server) == MovieRequests.searchPageLimit)
        #expect(search.titlesBeyondServer.isEmpty)
    }

    @Test func readsOnPastWhatItHidesAsAdultContent() async throws {
        let jellyfin = makeJellyfin()
        // The first three pages' are all erotica by their overviews, which the profile hides: rated well
        // enough, by too few to be trusted.
        let erotica = Self.zorks(60, from: 1000, rating: 7, votes: 100, popularity: 90).map { movie in
            var movie = movie
            movie.overview = "An erotic tale."
            return movie
        }
        let server = MockSeerrServer(jellyfin: jellyfin, movies: erotica + Self.zorks(20, from: 2000, rating: 7, votes: 100, popularity: 80))
        let (_, search) = try await search(jellyfin: jellyfin, seerr: server)

        await type("zork", into: search, seerr: server)

        // On to the fourth and last page: counting what it hides, it would have stopped at the third.
        #expect(searches(to: server) == 4)
        #expect(search.titlesBeyondServer.map(\.tmdbID) == (2000..<2020).map(Optional.some))
    }

    @Test func showsACollectionWhichTMDbDoesntRateInTopResults() async throws {
        let jellyfin = makeJellyfin()
        let server = MockSeerrServer(jellyfin: jellyfin, movies: [
            Self.rated(1, "Dune", 7.8, popularity: 5),
            Self.rated(2, "Dune: Part Two", 8.2, popularity: 9),
            Self.rated(3, "Dune: Part Three", 0, votes: 0, popularity: 2),
        ])
        server.collections = [MockSeerrServer.Collection(id: 726_871, name: "Dune Collection", movieIDs: [1, 2, 3])]
        let (_, search) = try await search(jellyfin: jellyfin, seerr: server)

        await type("dune", into: search, seerr: server)

        // After what's rated, in its match, as a title nobody has rated is; Part Three, which nobody has
        // rated, doesn't show.
        #expect(search.titlesBeyondServer.map(\.name) == ["Dune: Part Two", "Dune Collection"])
    }

    @Test func leavesOutWhatHasNoPosterBeyondTheServerButFindsTheServersOwn() async throws {
        let jellyfin = makeJellyfin()
        var partTwo = Self.rated(2, "Dune: Part Two", 8.2, popularity: 9)
        partTwo.posterPath = nil
        // On the server, by a title its search doesn't know.
        var arrival = Self.rated(10, "Arrival", 7.6, popularity: 8)
        arrival.alternativeTitles = ["Dune Arrival"]
        arrival.posterPath = nil
        let server = MockSeerrServer(jellyfin: jellyfin, movies: [partTwo, arrival, Self.rated(3, "Dune (1984)", 6.3, popularity: 2)])
        let (_, search) = try await search(jellyfin: jellyfin, seerr: server)

        await type("dune", into: search, seerr: server)

        #expect(search.titlesBeyondServer.map(\.name) == ["Dune (1984)"])
        #expect(search.items.map(\.name) == ["Dune", "Arrival"])
        search.filterSelected(.beyondServer)
        await waitUntil { search.resultsFilter == .beyondServer }
        #expect(search.items.map(\.name) == ["Dune (1984)"])
    }
}
