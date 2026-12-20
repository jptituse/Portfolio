import Foundation
import PortfolioShared
import PortfolioSharedJellyfinClient
import PortfolioSharedSeerrClient
import PortfolioSharedTestSupport
import Testing

@testable import PortfolioSharedUI

/// A collection's page suggests what's like its titles as Related: the server's, then with Seerr, its
/// movies beyond the server.
@MainActor
struct CollectionSuggestionsTests {
    let client = JellyfinServerClient.mocked
    let sessionManager = SessionManager(store: MediaServerStore(storage: InMemorySecureStorage()), authority: JellyfinServerClient.mocked)
    let seerr = SeerrAccounts.mocked()

    let nolan = MockJellyfinServer.Item(name: "Nolan Films", type: "BoxSet")
    /// The Dark Knight and Inception, in the collection, and The Prestige, which isn't, on the server.
    let jellyfin: MockJellyfinServer

    init() {
        var prestige = MockJellyfinServer.Item(name: "The Prestige")
        prestige.tmdbID = 1124
        var inception = Self.released("Inception", tmdbID: 27205, year: 2010, in: nolan)
        inception.similar = [prestige.id]
        var darkKnight = Self.released("The Dark Knight", tmdbID: 155, year: 2008, in: nolan)
        darkKnight.similar = [prestige.id, inception.id]
        jellyfin = MockJellyfinServer(name: "Living Room", items: [nolan, darkKnight, inception, prestige])
    }

    static func released(_ name: String, tmdbID: Int, year: Int, in collection: MockJellyfinServer.Item) -> MockJellyfinServer.Item {
        var item = MockJellyfinServer.Item(name: name)
        item.tmdbID = tmdbID
        item.collectionIDs = [collection.id]
        item.premiereDate = DateComponents(calendar: .current, timeZone: .gmt, year: year, month: 6, day: 1).date
        item.productionYear = year
        return item
    }

    /// Seerr's suggestions like The Dark Knight and Inception: The Prestige, which is on the server, Memento
    /// for both, and Interstellar.
    func makeSeerr() -> MockSeerrServer {
        var darkKnight = MockSeerrServer.Movie(id: 155, title: "The Dark Knight")
        darkKnight.recommendations = [1124, 77]
        var inception = MockSeerrServer.Movie(id: 27205, title: "Inception")
        inception.recommendations = [157_336, 77]
        return MockSeerrServer(jellyfin: jellyfin, movies: [
            darkKnight, inception, .init(id: 1124, title: "The Prestige"), .init(id: 77, title: "Memento"), .init(id: 157_336, title: "Interstellar"),
        ])
    }

    func profile(on server: MockSeerrServer?) async throws -> CurrentProfileViewModel {
        let info = try await client.validateServer(at: jellyfin.url)
        let session = try await client.signIn(to: info, username: "alex", password: "hunter2")
        try sessionManager.signIn(session)
        if let server {
            try seerr.connect(try await seerr.client.validateServer(at: server.url), to: info.id)
            try await seerr.signIn(as: session, jellyfin: client)
        }
        return CurrentProfileViewModel(client: client, sessionManager: sessionManager, seerr: seerr, devicePreferences: DevicePreferences(defaults: .forTesting()), defaults: .forTesting())
    }

    func collectionPage(of profile: CurrentProfileViewModel) async -> MediaDetailViewModel {
        let page = profile.makeDetail(for: MediaCardViewModel(item: MediaItem(id: nolan.id, name: "Nolan Films", kind: .boxSet)))
        await page.load()
        return page
    }

    @Test func suggestsWhatsLikeItsTitlesOnTheServerLeavingOutItsOwn() async throws {
        let profile = try await profile(on: nil)

        let page = await collectionPage(of: profile)

        #expect(page.collectionItems.map(\.item.name) == ["The Dark Knight", "Inception"])
        #expect(page.similar.map(\.item.name) == ["The Prestige"])
    }

    @Test func goesOnWithSeerrsMoviesBeyondTheServer() async throws {
        let server = makeSeerr()
        let profile = try await profile(on: server)

        let page = await collectionPage(of: profile)

        // Seerr's in turn, like each of its movies, each once, without The Prestige, which is on the server.
        #expect(page.similar.map(\.item.name) == ["The Prestige", "Memento", "Interstellar"])
        #expect(page.similar.map(\.item.isOnServer) == [true, false, false])
        // Beyond the server, they can be requested.
        #expect(page.similar[1].requestLabel == "Request Movie")
    }

    @Test func takesTurnsAndLeavesOutTheCollectionsOwn() {
        func movie(_ name: String, tmdbID: Int) -> MediaItem {
            MediaItem(id: name, name: name, kind: .movie, tmdbID: tmdbID)
        }
        let own = movie("Inception", tmdbID: 1)
        // Beyond the server, by TMDb ID: Seerr's copy of a movie on it is the same movie.
        let ownBeyond = MediaItem(id: "seerr-movie-1", name: "Inception", kind: .movie, tmdbID: 1, isOnServer: false)
        let lists = [[movie("A", tmdbID: 2), movie("B", tmdbID: 3)], [ownBeyond, movie("A", tmdbID: 2), movie("C", tmdbID: 4)]]

        #expect(MovieRequests.inTurn(lists, leavingOut: [own], limit: 10).map(\.name) == ["A", "B", "C"])
        #expect(MovieRequests.inTurn(lists, leavingOut: [own], limit: 2).map(\.name) == ["A", "B"])
    }
}
