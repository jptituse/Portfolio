import Foundation
import PortfolioShared
import PortfolioSharedJellyfinClient
import PortfolioSharedTestSupport
import Testing

@testable import PortfolioSharedUI

/// Home's head for a profile with accounts on two servers (#29), against two mock Jellyfin servers.
@MainActor
struct HomeViewModelServersTests {
    let client = JellyfinServerClient.mocked
    let livingMovies = MockJellyfinServer.Library(name: "Movies", collectionType: "movies")
    let officeMovies = MockJellyfinServer.Library(name: "Movies", collectionType: "movies")
    let officeShows = MockJellyfinServer.Library(name: "Shows", collectionType: "tvshows")

    func signIn(to mock: MockJellyfinServer) async throws -> UserSession {
        let server = try await client.validateServer(at: mock.url)
        return try await client.signIn(to: server, username: "alex", password: "hunter2")
    }

    func day(_ day: Int) -> Date {
        Date(timeIntervalSince1970: 1_800_000_000 + Double(day) * 86_400)
    }

    func movie(_ name: String, in library: MockJellyfinServer.Library, added: Int, tmdb: Int? = nil) -> MockJellyfinServer.Item {
        var item = MockJellyfinServer.Item(name: name, libraryID: library.id)
        item.runtimeMinutes = 120
        item.dateAdded = day(added)
        item.tmdbID = tmdb
        return item
    }

    func nextEpisode(of show: String, number: Int, in library: MockJellyfinServer.Library) -> MockJellyfinServer.Item {
        var item = MockJellyfinServer.Item(name: "Episode \(number)", type: "Episode", libraryID: library.id)
        item.seriesName = show
        item.seriesID = "show-\(show)-\(library.id)"
        item.seasonNumber = 1
        item.episodeNumber = number
        item.runtimeMinutes = 50
        item.isNextUp = true
        return item
    }

    @Test func goesThroughEveryServersNewestInTheOrderTheyWereAdded() async throws {
        let living = MockJellyfinServer(name: "Living Room", libraries: [livingMovies], items: [
            movie("Arrival", in: livingMovies, added: 5), movie("Dune", in: livingMovies, added: 1),
        ])
        var sicario = movie("Sicario", in: officeMovies, added: 3)
        sicario.imageTags = ["Primary": "poster"]
        let office = MockJellyfinServer(name: "Office", libraries: [officeMovies], items: [sicario])
        let home = HomeViewModel(client: client, session: try await signIn(to: living), otherSessions: [try await signIn(to: office)])

        await home.load()

        #expect(home.bannerItems.map(\.name) == ["Arrival", "Sicario", "Dune"])
        #expect(home.bannerItems.map(\.serverID) == [living.id, office.id, living.id])
        // Each picture from the server its item is on.
        let images = try #require(home.images)
        let poster = try #require(images.url(for: home.bannerItems[1], .primary, pixelSize: CGSize(width: 100, height: 150)))
        #expect(poster.host() == office.url.host())
    }

    @Test func showsATitleOnBothServersOnceAsTheCopyPlayedLast() async throws {
        var played = movie("Dune", in: officeMovies, added: 2, tmdb: 438631)
        played.watchedMinutes = 30
        played.lastPlayed = day(6)
        let living = MockJellyfinServer(name: "Living Room", libraries: [livingMovies], items: [movie("Dune", in: livingMovies, added: 4, tmdb: 438631)])
        let office = MockJellyfinServer(name: "Office", libraries: [officeMovies], items: [played])
        let home = HomeViewModel(client: client, session: try await signIn(to: living), otherSessions: [try await signIn(to: office)])

        await home.load()

        #expect(home.bannerItems.map(\.name) == ["Dune"])
        #expect(home.bannerItems.first?.serverID == office.id)
        let continueWatching = try #require(home.groups.first { $0.id == HomeViewModel.continueWatchingID })
        #expect(continueWatching.items.map(\.serverID) == [office.id])
    }

    @Test func takesEachServersNextEpisodesInTurnEachShowOnce() async throws {
        let livingShows = MockJellyfinServer.Library(name: "Shows", collectionType: "tvshows")
        let living = MockJellyfinServer(name: "Living Room", libraries: [livingShows], items: [nextEpisode(of: "Severance", number: 2, in: livingShows)])
        let office = MockJellyfinServer(name: "Office", libraries: [officeShows], items: [
            nextEpisode(of: "Severance", number: 3, in: officeShows), nextEpisode(of: "Andor", number: 1, in: officeShows),
        ])
        let home = HomeViewModel(client: client, session: try await signIn(to: living), otherSessions: [try await signIn(to: office)])

        await home.load()

        let continueWatching = try #require(home.groups.first { $0.id == HomeViewModel.continueWatchingID })
        #expect(continueWatching.items.map { "\($0.episode?.seriesName ?? "") \($0.name)" } == ["Severance Episode 2", "Andor Episode 1"])
    }

    @Test func eachServersLatestRowsFollowTheLeadsSayingWhichServer() async throws {
        let living = MockJellyfinServer(name: "Living Room", libraries: [livingMovies], items: [movie("Arrival", in: livingMovies, added: 5)])
        let office = MockJellyfinServer(name: "Office", libraries: [officeMovies], items: [movie("Sicario", in: officeMovies, added: 3)])
        let home = HomeViewModel(client: client, session: try await signIn(to: living), otherSessions: [try await signIn(to: office)])

        await home.load()
        await home.goDownToTheLastRow()

        let latest = home.groups.filter { $0.id.hasPrefix("latest-") }
        #expect(latest.map(\.id) == ["latest-\(livingMovies.id)", "latest-\(office.id)-\(officeMovies.id)"])
        #expect(latest.map(\.title) == ["Latest Movies", "Latest Movies on Office"])
        #expect(latest.map { $0.items.map(\.name) } == [["Arrival"], ["Sicario"]])
    }

    @Test func aServerThatCantBeReachedAddsNothing() async throws {
        let living = MockJellyfinServer(name: "Living Room", libraries: [livingMovies], items: [movie("Arrival", in: livingMovies, added: 5)])
        let officeSession: UserSession
        do {
            // Office stops answering once the mock is let go of.
            let office = MockJellyfinServer(name: "Office", libraries: [officeMovies], items: [movie("Sicario", in: officeMovies, added: 3)])
            officeSession = try await signIn(to: office)
        }
        let home = HomeViewModel(client: client, session: try await signIn(to: living), otherSessions: [officeSession])

        await home.load()

        #expect(home.bannerItems.map(\.name) == ["Arrival"])
        #expect(home.message == nil)
    }

    @Test func itsLeadServerThatCantBeReachedLeavesTheOthers() async throws {
        let livingSession: UserSession
        do {
            let living = MockJellyfinServer(name: "Living Room", libraries: [livingMovies], items: [movie("Arrival", in: livingMovies, added: 5)])
            livingSession = try await signIn(to: living)
        }
        let office = MockJellyfinServer(name: "Office", libraries: [officeMovies], items: [movie("Sicario", in: officeMovies, added: 3)])
        let home = HomeViewModel(client: client, session: livingSession, otherSessions: [try await signIn(to: office)])

        await home.load()

        #expect(home.bannerItems.map(\.name) == ["Sicario"])
    }
}
