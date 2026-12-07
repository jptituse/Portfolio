import Foundation
import PortfolioShared
import PortfolioSharedJellyfinClient
import PortfolioSharedSeerrClient
import PortfolioSharedTestSupport
import Testing

@testable import PortfolioSharedUI

/// Collections of movies beyond the server through Seerr: their movies, the server's where the profile can
/// see them, where asking for a collection has got to, leaving out one the profile has all of, its page, and
/// asking for its movies, one request apiece, as Seerr's own app does.
@MainActor
struct MovieRequestsCollectionsTests {
    let client = JellyfinServerClient.mocked
    let sessionManager = SessionManager(store: MediaServerStore(storage: InMemorySecureStorage()), authority: JellyfinServerClient.mocked)
    let seerr = SeerrAccounts.mocked()

    /// The Dark Knight (TMDb 155) and Inception (27205) are on the Jellyfin server.
    let jellyfin: MockJellyfinServer = {
        var darkKnight = MockJellyfinServer.Item(name: "The Dark Knight", imageTags: ["Primary": "poster"])
        darkKnight.tmdbID = 155
        var inception = MockJellyfinServer.Item(name: "Inception")
        inception.tmdbID = 27205
        return MockJellyfinServer(name: "Living Room", items: [darkKnight, inception])
    }()

    /// The Dark Knight Collection (TMDb 263): Batman Begins, The Dark Knight, which Seerr doesn't know is
    /// on the server, and The Dark Knight Rises; and the Inception Collection (1000), all on the server.
    func makeSeerr() -> MockSeerrServer {
        var begins = MockSeerrServer.Movie(id: 272, title: "Batman Begins", posterPath: "/272.jpg", releaseDate: "2005-06-10")
        begins.genres = ["Action", "Crime"]
        var darkKnight = MockSeerrServer.Movie(id: 155, title: "The Dark Knight", releaseDate: "2008-07-16")
        darkKnight.genres = ["Drama", "Action"]
        let rises = MockSeerrServer.Movie(id: 49026, title: "The Dark Knight Rises", releaseDate: "2012-07-17")
        let server = MockSeerrServer(jellyfin: jellyfin, movies: [
            begins, darkKnight, rises, .init(id: 27205, title: "Inception", releaseDate: "2010-07-15"),
        ])
        var darkKnights = MockSeerrServer.Collection(id: 263, name: "The Dark Knight Collection", movieIDs: [155, 272, 49026], posterPath: "/collection.jpg")
        darkKnights.overview = "Batman's war on crime in Gotham."
        server.collections = [darkKnights, MockSeerrServer.Collection(id: 1000, name: "Inception Collection", movieIDs: [27205])]
        return server
    }

    /// The open profile, signed in to `server`.
    func profile(on server: MockSeerrServer) async throws -> CurrentProfileViewModel {
        let info = try await client.validateServer(at: jellyfin.url)
        let session = try await client.signIn(to: info, username: "alex", password: "hunter2")
        try sessionManager.signIn(session)
        try seerr.connect(try await seerr.client.validateServer(at: server.url), to: info.id)
        try await seerr.signIn(as: session, jellyfin: client)
        return CurrentProfileViewModel(client: client, sessionManager: sessionManager, seerr: seerr, devicePreferences: DevicePreferences(defaults: .forTesting()), defaults: .forTesting())
    }

    /// The Dark Knight Collection, as a search lists it: nothing known of its movies.
    let darkKnights = MediaItem(id: "seerr-collection-263", name: "The Dark Knight Collection", kind: .boxSet, tmdbID: 263, isOnServer: false)

    @Test func listsTheServersOwnMovieWhereTheProfileCanSeeItAndSeerrsElsewhere() async throws {
        let server = makeSeerr()
        let profile = try await profile(on: server)

        let (collection, movies) = try await profile.movieRequests.collection(darkKnights)

        #expect(collection.genres == ["Action", "Crime", "Drama"])
        #expect(movies.map(\.name) == ["Batman Begins", "The Dark Knight", "The Dark Knight Rises"])
        #expect(movies.map(\.isOnServer) == [false, true, false])
        // The server's own, by its identifier there, which plays.
        #expect(movies[1].id != "seerr-movie-155")
        #expect(movies[1].kind == .movie)
        // The rest can be requested on their own.
        let cards = movies.map { MediaCardViewModel(item: $0, requestUpdates: profile.movieRequests.updates) }
        #expect(cards.map(\.requestLabel) == ["Request Movie", nil, "Request Movie"])
    }

    @Test func sumsWhereAskingForItsMoviesHasGotToCountingTheServersAsThere() async throws {
        let server = makeSeerr()
        let profile = try await profile(on: server)
        let updates = profile.movieRequests.updates
        let card = MediaCardViewModel(item: darkKnights, requestUpdates: updates)
        // Nothing known of its movies yet.
        #expect(card.requestLabel == "Request Collection")
        #expect(card.requestIndicator == .requestable)

        _ = try await profile.movieRequests.collection(darkKnights)

        // Seerr doesn't know The Dark Knight is there, but the profile can see it.
        #expect(card.requestStatus == .partiallyAvailable)
        #expect(card.requestLabel == "Request Movies")
        #expect(card.requestIndicator == .requestable)
        #expect(profile.movieRequests.requestableMovies(of: darkKnights)?.map(\.name) == ["Batman Begins", "The Dark Knight Rises"])

        // Both of the rest asked for elsewhere, and one approved: as far along as the one waiting.
        updates.update(.requested, for: "seerr-movie-272")
        updates.update(.approved, for: "seerr-movie-49026")
        #expect(card.requestStatus == .requested)
        #expect(card.requestLabel == "Requested")
        #expect(profile.movieRequests.requestableMovies(of: darkKnights) == [])
        updates.update(.downloading(progress: 0.5), for: "seerr-movie-272")
        #expect(card.requestStatus == .downloading(progress: 0.25))
        updates.update(.available, for: "seerr-movie-272")
        updates.update(.available, for: "seerr-movie-49026")
        #expect(card.requestStatus == .available)
        #expect(card.requestIndicator == nil)
    }

    @Test func leavesOutACollectionTheProfileHasEveryMovieOf() async throws {
        let server = makeSeerr()
        let profile = try await profile(on: server)
        let inception = MediaItem(id: "seerr-collection-1000", name: "Inception Collection", kind: .boxSet, tmdbID: 1000, isOnServer: false)
        // One Seerr can't describe is kept as found.
        let unknown = MediaItem(id: "seerr-collection-5", name: "Unknown Collection", kind: .boxSet, tmdbID: 5, isOnServer: false)

        let beyond = await profile.movieRequests.collectionsBeyondServer([inception, darkKnights, unknown])

        #expect(beyond.map(\.name) == ["The Dark Knight Collection", "Unknown Collection"])
        // As Seerr describes it, with its genres.
        #expect(beyond.first?.genres == ["Action", "Crime", "Drama"])
    }

    @Test func leavesOutItsAdultMoviesBeyondTheServerButNeverTheServersOwn() async throws {
        let server = makeSeerr()
        // Seerr's The Dark Knight Rises is adult content by its overview, and the server names The Dark
        // Knight as adult content would be named.
        let rises = try #require(server.movies.firstIndex { $0.id == 49026 })
        server.movies[rises].overview = "Bane's seduction of Gotham."
        let darkKnight = try #require(jellyfin.items.firstIndex { $0.name == "The Dark Knight" })
        jellyfin.items[darkKnight].name = "The Dark Knight Affair"
        let profile = try await profile(on: server)
        let card = MediaCardViewModel(item: darkKnights, requestUpdates: profile.movieRequests.updates)

        let (_, movies) = try await profile.movieRequests.collection(darkKnights)

        #expect(movies.map(\.name) == ["Batman Begins", "The Dark Knight Affair"])
        #expect(profile.movieRequests.requestableMovies(of: darkKnights)?.map(\.name) == ["Batman Begins"])
        #expect(card.requestStatus == .partiallyAvailable)

        // Turned off, as the collection is next asked for.
        profile.preferences?.hidesAdultContent = false
        let (_, all) = try await profile.movieRequests.collection(darkKnights)
        #expect(all.map(\.name) == ["Batman Begins", "The Dark Knight Affair", "The Dark Knight Rises"])
        #expect(profile.movieRequests.requestableMovies(of: darkKnights)?.map(\.name) == ["Batman Begins", "The Dark Knight Rises"])
        // Turned on again, what's recorded is left out at once.
        profile.preferences?.hidesAdultContent = true
        #expect(profile.movieRequests.requestableMovies(of: darkKnights)?.map(\.name) == ["Batman Begins"])
    }

    @Test func ownsACollectionByItsMoviesTMDbIDsAgainstTheServers() {
        let movie = { (id: Int) in MediaItem(id: "seerr-movie-\(id)", name: "", kind: .movie, tmdbID: id, isOnServer: false) }

        #expect(MovieRequests.isOwned([movie(1), movie(2)], onServer: [1, 2, 3]))
        #expect(!MovieRequests.isOwned([movie(1), movie(4)], onServer: [1, 2, 3]))
        #expect(!MovieRequests.isOwned([], onServer: [1]))
    }

    @Test func asksForEachMovieAtOnceOneRequestApiece() async throws {
        let server = makeSeerr()
        server.permissions = ["alex": MockSeerrServer.requestPermission | MockSeerrServer.requestAdvancedPermission]
        server.radarrServers = [MockSeerrServer.RadarrServer(id: 0, name: "Radarr", isDefault: true, activeProfileId: 1, activeDirectory: "/movies")]
        let profile = try await profile(on: server)
        let (_, movies) = try await profile.movieRequests.collection(darkKnights)
        let card = MediaCardViewModel(item: darkKnights, requestUpdates: profile.movieRequests.updates)
        let picked = try #require(profile.movieRequests.requestableMovies(of: darkKnights))

        let outcome = await profile.movieRequests.request(picked, options: MovieRequestOptions(is4K: false, serverID: 0, profileID: 4))

        #expect(outcome.requested.map(\.name) == ["Batman Begins", "The Dark Knight Rises"])
        #expect(!outcome.hasFailures)
        #expect(outcome.failureTitle == nil)
        #expect(outcome.failureMessage == nil)
        // One request per movie, each with the same choices, as Seerr's own app sends them.
        let bodies = server.requestBodies.sorted { ($0["mediaId"] as? Int ?? 0) < ($1["mediaId"] as? Int ?? 0) }
        #expect(bodies.map { $0["mediaId"] as? Int } == [272, 49026])
        #expect(bodies.allSatisfy { $0["mediaType"] as? String == "movie" })
        #expect(bodies.allSatisfy { $0["is4k"] as? Bool == false && $0["serverId"] as? Int == 0 && $0["profileId"] as? Int == 4 })
        #expect(Set(server.movieRequests.map(\.tmdbID)) == [272, 49026])
        // Every poster of them turns to "Requested", and the collection's with them.
        let posters = movies.map { MediaCardViewModel(item: $0, requestUpdates: profile.movieRequests.updates) }
        #expect(posters.map(\.requestLabel) == ["Requested", nil, "Requested"])
        #expect(card.requestLabel == "Requested")
    }

    @Test func saysWhichMoviesSeerrDidntTakeAndWhy() async throws {
        let server = makeSeerr()
        let profile = try await profile(on: server)
        _ = try await profile.movieRequests.collection(darkKnights)
        let picked = try #require(profile.movieRequests.requestableMovies(of: darkKnights))
        let card = MediaCardViewModel(item: darkKnights, requestUpdates: profile.movieRequests.updates)
        // Blocklisted since it was listed.
        server.movies[2].mediaStatus = 6

        let outcome = await profile.movieRequests.request(picked)

        #expect(outcome.requested.map(\.name) == ["Batman Begins"])
        #expect(outcome.failures.map(\.movie.name) == ["The Dark Knight Rises"])
        #expect(outcome.failureTitle == "Couldn't Request 1 of 2 Movies")
        #expect(outcome.failureMessage == "The Dark Knight Rises wasn't requested. This media is blocklisted.")
        // Only the one Seerr took is asked for, so the rest can still be.
        #expect(profile.movieRequests.requestableMovies(of: darkKnights)?.map(\.name) == ["The Dark Knight Rises"])
        #expect(card.requestLabel == "Request Movies")
    }

    @Test func namesTheMovieForOneAlone() async throws {
        let server = makeSeerr()
        let profile = try await profile(on: server)
        _ = try await profile.movieRequests.collection(darkKnights)
        let rises = try #require(profile.movieRequests.requestableMovies(of: darkKnights)?.last)
        server.movies[2].mediaStatus = 6

        let outcome = await profile.movieRequests.request([rises])

        #expect(outcome.failureTitle == "Couldn't Request The Dark Knight Rises")
        #expect(outcome.failureMessage == "This media is blocklisted.")
    }

    @Test func countsAMovieAskedForMeanwhileAsRequested() async throws {
        let server = makeSeerr()
        let profile = try await profile(on: server)
        _ = try await profile.movieRequests.collection(darkKnights)
        let picked = try #require(profile.movieRequests.requestableMovies(of: darkKnights))
        // Someone asked for The Dark Knight Rises in Seerr's own app since.
        server.movies[2].mediaStatus = 2

        let outcome = await profile.movieRequests.request(picked)

        #expect(outcome.requested.count == 2)
        #expect(!outcome.hasFailures)
        #expect(profile.movieRequests.updates.status(for: picked[1]) == .requested)
    }

    @Test func showsItsMoviesAboutItAndItsFactsOnItsPage() async throws {
        let server = makeSeerr()
        let profile = try await profile(on: server)
        let card = MediaCardViewModel(item: darkKnights, requestUpdates: profile.movieRequests.updates)

        let page = profile.movieRequests.collectionPage(for: card, userDataUpdates: profile.userDataUpdates)
        await page.load()

        #expect(page.failure == nil)
        // The card takes on the collection as Seerr describes it.
        #expect(card.item.overview == "Batman's war on crime in Gotham.")
        #expect(card.item.genres == ["Action", "Crime", "Drama"])
        #expect(page.overview == "Batman's war on crime in Gotham.")
        #expect(page.collectionItems.map(\.item.name) == ["Batman Begins", "The Dark Knight", "The Dark Knight Rises"])
        #expect(page.collectionItems.map(\.requestLabel) == ["Request Movie", nil, "Request Movie"])
        #expect(page.similar.isEmpty)
        #expect(page.people.isEmpty)
        let facts = Dictionary(page.columns.flatMap(\.facts).map { ($0.label, $0.value) }) { first, _ in first }
        #expect(facts["Movies"] == "3")
        #expect(facts["Released"] == "2005–2012")
        #expect(facts["Genres"] == "Action, Crime, Drama")
        // A movie's art from TMDb, the server's from the server.
        let begins = page.collectionItems[0]
        begins.posterArtworkSize = CGSize(width: 300, height: 450)
        #expect(begins.posterArtworkURL?.host() == "image.tmdb.org")
        let darkKnight = page.collectionItems[1]
        darkKnight.posterArtworkSize = CGSize(width: 300, height: 450)
        #expect(darkKnight.posterArtworkURL?.host() == jellyfin.url.host())
    }

    @Test func saysWhyItsPageCouldntBeFound() async throws {
        let server = makeSeerr()
        let profile = try await profile(on: server)
        let missing = MediaItem(id: "seerr-collection-5", name: "Unknown Collection", kind: .boxSet, tmdbID: 5, isOnServer: false)

        let page = profile.movieRequests.collectionPage(for: MediaCardViewModel(item: missing))
        await page.load()

        #expect(page.failure == "Seerr ran into a problem finding this collection. Try again in a moment.")
        #expect(page.collectionItems.isEmpty)
    }
}
