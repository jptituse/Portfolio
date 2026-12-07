import Foundation
import PortfolioShared
import PortfolioSharedJellyfinClient
import PortfolioSharedSeerrClient
import PortfolioSharedTestSupport
import Testing

@testable import PortfolioSharedUI

/// Search finding shows through Seerr, by the same rules as movies: those beyond the server join Seerr's
/// row among the movies, in the order Seerr finds them, and a show on the server Seerr finds, matched by
/// its TMDb ID among the shows there, is the server's, shown only where the server's search put it, else
/// after its grid.
extension SearchViewModelRequestsTests {
    static func showOnServer(_ name: String, tmdbID: Int, genres: [String] = []) -> MockJellyfinServer.Item {
        var item = MockJellyfinServer.Item(name: name, type: "Series", imageTags: ["Primary": "poster-tv-\(tmdbID)"], genres: genres)
        item.tmdbID = tmdbID
        return item
    }

    static func tmdbShow(_ id: Int, _ name: String, popularity: Double, genres: [String] = []) -> MockSeerrServer.Show {
        var show = MockSeerrServer.Show(id: id, name: name, posterPath: "/tv-\(id).jpg")
        show.popularity = popularity
        show.genres = genres
        return show
    }

    @Test func findsShowsBeyondTheServerAmongTheMoviesInSeerrsRow() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin)
        // TMDb numbers shows apart from movies: this show's ID is the movie Dune's, on the server.
        server.shows = [Self.tmdbShow(1, "Dune: Prophecy", popularity: 7)]
        let (_, search) = try await search(jellyfin: jellyfin, seerr: server)

        await type("dune", into: search, seerr: server)

        #expect(search.items.map(\.name) == ["Dune"])
        // In the order Seerr found them, the most popular first.
        #expect(search.titlesBeyondServer.map(\.name) == ["Dune: Part Two", "Dune: Prophecy", "Dune (1984)"])
        let show = try #require(search.titlesBeyondServer.first { $0.name == "Dune: Prophecy" })
        #expect(show.kind == .series)
        #expect(show.id == "seerr-tv-1")
        #expect(!show.isOnServer)
        let poster = search.card(for: show)
        #expect(poster.requestLabel == "Request Show")
        #expect(poster.requestIndicator != nil)

        search.filterSelected(.beyondServer)
        await waitUntil { search.resultsFilter == .beyondServer }
        #expect(search.items.map(\.name) == ["Dune: Part Two", "Dune: Prophecy", "Dune (1984)"])
    }

    @Test func addsAShowOnTheServerItsSearchMissedToTopResultsAndTVShows() async throws {
        let jellyfin = makeJellyfin()
        // On the server by its original title, which its search for the English one misses.
        jellyfin.items.append(Self.showOnServer("La Casa de Papel", tmdbID: 71446, genres: ["Drama"]))
        let server = makeSeerr(jellyfin: jellyfin)
        server.shows = [
            Self.tmdbShow(71446, "Money Heist", popularity: 8, genres: ["Crime", "Drama"]),
            Self.tmdbShow(5, "Money Heist: Korea", popularity: 3),
        ]
        let (_, search) = try await search(jellyfin: jellyfin, seerr: server)

        await type("money heist", into: search, seerr: server)

        // As the server's item, and not in Seerr's row.
        #expect(search.items.map(\.name) == ["La Casa de Papel"])
        let show = try #require(search.items.first)
        #expect(show.isOnServer)
        #expect(show.kind == .series)
        #expect(show.id == jellyfin.items.first { $0.name == "La Casa de Papel" }?.id)
        #expect(search.card(for: show).requestLabel == nil)
        #expect(search.titlesBeyondServer.map(\.name) == ["Money Heist: Korea"])
        #expect(search.filters.contains(.shows))
        #expect(!search.filters.contains(.movies), "Movies has none of them")
        #expect(search.message == nil)

        search.filterSelected(.shows)
        await waitUntil { search.resultsFilter == .shows }
        #expect(search.items.map(\.name) == ["La Casa de Papel"])
        #expect(search.message == nil)
    }

    @Test func showsAShowTheServerFoundOnlyWhereTheServerPutIt() async throws {
        let jellyfin = makeJellyfin()
        jellyfin.items.append(Self.showOnServer("Severance", tmdbID: 95396))
        let server = makeSeerr(jellyfin: jellyfin)
        server.shows = [Self.tmdbShow(95396, "Severance", popularity: 9)]
        let (_, search) = try await search(jellyfin: jellyfin, seerr: server)

        await type("severance", into: search, seerr: server)

        #expect(search.items.map(\.name) == ["Severance"], "Seerr's Severance shouldn't be added again")
        #expect(search.titlesBeyondServer.isEmpty)

        search.filterSelected(.shows)
        await waitUntil { search.resultsFilter == .shows }
        #expect(search.items.map(\.name) == ["Severance"])
    }

    @Test func leavesOutAShowTheServerFoundTooThoughItWasAddedSince() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin)
        server.shows = [Self.tmdbShow(900, "Dune: Prophecy", popularity: 7)]
        let (_, search) = try await search(jellyfin: jellyfin, seerr: server)
        await type("dune", into: search, seerr: server)
        // Added to the server before what's on it is asked again: Seerr's isn't matched against it yet.
        jellyfin.items.append(Self.showOnServer("Dune: Prophecy", tmdbID: 900))

        await type("dune:", into: search, seerr: server)

        #expect(search.items.map(\.name) == ["Dune: Prophecy"])
        #expect(search.titlesBeyondServer.map(\.name) == ["Dune: Part Two"])
    }

    @Test func aGenresRowHasTheShowsInItByTMDbsTVGenreNames() async throws {
        let jellyfin = makeJellyfin()
        let server = makeSeerr(jellyfin: jellyfin)
        // TMDb's TV genres aren't its movie genres: Sci-Fi & Fantasy isn't Science Fiction.
        server.shows = [Self.tmdbShow(900, "Dune: Prophecy", popularity: 7, genres: ["Sci-Fi & Fantasy", "Drama"])]
        let (_, search) = try await search(jellyfin: jellyfin, seerr: server)
        search.loadGenres()
        await waitUntil { search.genres.count == 2 }
        await type("dune", into: search, seerr: server)

        search.filterSelected(.genre(drama))
        await waitUntil { search.resultsFilter == .genre(drama) }
        #expect(search.titlesBeyondServer.map(\.name) == ["Dune: Prophecy", "Dune (1984)"])

        search.filterSelected(.genre(scienceFiction))
        await waitUntil { search.resultsFilter == .genre(scienceFiction) }
        #expect(search.titlesBeyondServer.map(\.name) == ["Dune: Part Two"])

        // Seerr's TV genres are asked once, alongside the first search, and kept.
        await type("dune:", into: search, seerr: server)
        #expect(server.requests.count { $0.url?.path == "/api/v1/genres/tv" } == 1)
    }
}
