import Foundation
import PortfolioShared
import PortfolioSharedJellyfinClient
import PortfolioSharedSeerrClient
import PortfolioSharedTestSupport
import Testing

@testable import PortfolioSharedUI

/// A collection of movies beyond the server at full screen, as a movie's card is: Request's panel of its
/// movies, with the version and Advanced for whoever may choose them; what's sent, one request apiece;
/// what Seerr didn't take, in the alert; following its movies along; its platter's details; and a movie's
/// page naming the collection it's in.
@MainActor
struct CollectionRequestTests {
    let client = JellyfinServerClient.mocked
    let sessionManager = SessionManager(store: MediaServerStore(storage: InMemorySecureStorage()), authority: JellyfinServerClient.mocked)
    let seerr = SeerrAccounts.mocked()

    /// The Dark Knight (TMDb 155) is on the Jellyfin server.
    let jellyfin: MockJellyfinServer = {
        var darkKnight = MockJellyfinServer.Item(name: "The Dark Knight")
        darkKnight.tmdbID = 155
        return MockJellyfinServer(name: "Living Room", items: [darkKnight])
    }()

    /// The Dark Knight Collection (TMDb 263): Batman Begins, The Dark Knight, which Seerr doesn't know is
    /// on the server, and The Dark Knight Rises, none asked for. Alex has `permissions`, on a standard
    /// Radarr and a 4K one.
    func makeSeerr(permissions: Int = MockSeerrServer.requestPermission) -> MockSeerrServer {
        let server = MockSeerrServer(jellyfin: jellyfin, movies: [
            .init(id: 272, title: "Batman Begins", releaseDate: "2005-06-10"),
            .init(id: 155, title: "The Dark Knight", releaseDate: "2008-07-16"),
            .init(id: 49026, title: "The Dark Knight Rises", releaseDate: "2012-07-17"),
        ])
        var collection = MockSeerrServer.Collection(id: 263, name: "The Dark Knight Collection", movieIDs: [155, 272, 49026], posterPath: "/collection.jpg")
        collection.overview = "Batman's war on crime in Gotham."
        server.collections = [collection]
        server.permissions = ["alex": permissions]
        var radarr = MockSeerrServer.RadarrServer(id: 0, name: "Radarr", isDefault: true, activeProfileId: 4, activeDirectory: "/movies")
        radarr.profiles = [(1, "Any"), (4, "HD-1080p")]
        radarr.rootFolders = [("/movies", 2_000_000_000_000)]
        var radarr4K = MockSeerrServer.RadarrServer(id: 2, name: "Radarr 4K", is4k: true, isDefault: true, activeProfileId: 5, activeDirectory: "/movies-4k")
        radarr4K.profiles = [(5, "Ultra-HD")]
        radarr4K.rootFolders = [("/movies-4k", 5_000_000_000_000)]
        server.radarrServers = [radarr, radarr4K]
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

    /// The Dark Knight Collection, as a search finds it: nothing known of its movies.
    let darkKnights = MediaItem(id: "seerr-collection-263", name: "The Dark Knight Collection", kind: .boxSet, tmdbID: 263, isOnServer: false)

    /// The collection at full screen, once its page has loaded.
    func card(on profile: CurrentProfileViewModel, followInterval: Duration = MovieRequestViewModel.followInterval) async -> MovieRequestViewModel {
        let requests = profile.movieRequests
        let card = MediaCardViewModel(item: darkKnights, images: requests.images, requestUpdates: requests.updates)
        let request = MovieRequestViewModel(card: card, requests: requests, serverName: profile.serverName, followInterval: followInterval)
        await request.page.load()
        return request
    }

    /// Request pressed, once it has opened its panel.
    func openPanel(on request: MovieRequestViewModel) async throws -> MovieRequestOptionsViewModel {
        request.request()
        await waitUntil { request.requestOptions != nil }
        return try #require(request.requestOptions)
    }

    func waitUntil(_ condition: () -> Bool) async {
        for _ in 0..<300 where !condition() {
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    func item(_ id: String, in menu: PlayerMenu) throws -> PlayerMenu.Item {
        try #require(menu.sections.flatMap(\.items).first { $0.id == id })
    }

    /// The movie titled `name` in the panel's Movies.
    func movie(_ name: String, in options: MovieRequestOptionsViewModel) throws -> PlayerMenu.Item {
        let movies = try #require(try item(MovieRequestOptionsViewModel.Row.movies, in: options.menu).submenu)
        return try #require(movies.sections.flatMap(\.items).first { $0.title == name })
    }

    /// Opens the panel's Movies, then picks or unpicks the movie titled `name`, in place.
    func toggle(_ name: String, in options: MovieRequestOptionsViewModel) throws {
        options.choose(try item(MovieRequestOptionsViewModel.Row.movies, in: options.menu))
        options.choose(try movie(name, in: options))
    }

    /// Request chosen in the panel, once Seerr has answered.
    func request(with options: MovieRequestOptionsViewModel, on request: MovieRequestViewModel) async throws {
        options.choose(options.requestButton)
        await waitUntil { !request.isRequesting }
    }

    // MARK: Its panel

    @Test func requestOpensItsMoviesWithThoseNotAskedForPicked() async throws {
        let server = makeSeerr()
        let profile = try await profile(on: server)
        let request = await card(on: profile)
        #expect(request.actions.title == "Request More")
        #expect(request.actions.indicator == .requestable)
        #expect(request.canRequest)

        let options = try await openPanel(on: request)

        #expect(options.requestButton.title == "Request 2 Movies")
        let movies = try item(MovieRequestOptionsViewModel.Row.movies, in: options.menu)
        #expect(movies.detail == "All Movies")
        // Each in release order: the one on the server checked, saying so, and not to be picked.
        let rows = try #require(movies.submenu).sections.flatMap(\.items)
        #expect(rows.map(\.title) == ["All Movies", "Batman Begins", "The Dark Knight", "The Dark Knight Rises"])
        #expect(rows.map(\.isEnabled) == [true, true, false, true])
        #expect(rows.map(\.detail) == [nil, "2005", "Available", "2012"])
        #expect(rows.allSatisfy { if case .toggle(isOn: true) = $0.kind { true } else { false } })
        // Someone who may only ask chooses nothing more.
        #expect(!options.menu.sections.contains { $0.id == "version" || $0.id == "advanced" })
    }

    @Test func offersTheVersionAndAdvancedAsForAMovie() async throws {
        let server = makeSeerr(permissions: MockSeerrServer.adminPermission)
        let profile = try await profile(on: server)
        let request = await card(on: profile)

        let options = try await openPanel(on: request)

        #expect(options.menu.sections.map(\.id) == ["movies", "version", "advanced"])
        #expect(try item(MovieRequestOptionsViewModel.Row.profile, in: options.menu).detail == "HD-1080p")
        options.choose(try item(MovieRequestOptionsViewModel.Row.fourK, in: options.menu))
        #expect(options.requestButton.title == "Request 2 Movies in 4K")
        #expect(try item(MovieRequestOptionsViewModel.Row.profile, in: options.menu).detail == "Ultra-HD")
    }

    @Test func asksForEachMoviePickedWithWhatsChosen() async throws {
        let server = makeSeerr(permissions: MockSeerrServer.adminPermission)
        let profile = try await profile(on: server)
        let request = await card(on: profile)
        let options = try await openPanel(on: request)

        try toggle("The Dark Knight Rises", in: options)
        #expect(options.requestButton.title == "Request 1 Movie")
        options.back()
        #expect(try item(MovieRequestOptionsViewModel.Row.movies, in: options.menu).detail == "Batman Begins")
        options.choose(try item(MovieRequestOptionsViewModel.Row.fourK, in: options.menu))
        // Choosing a version starts over on every movie not asked for.
        #expect(options.requestButton.title == "Request 2 Movies in 4K")
        try toggle("The Dark Knight Rises", in: options)
        options.back()
        try await self.request(with: options, on: request)

        #expect(request.requestOptions == nil)
        #expect(request.failure == nil)
        // One request, for the 4K version, on the 4K Radarr at its defaults.
        #expect(server.requestBodies.count == 1)
        let body = try #require(server.requestBodies.first)
        #expect(body["mediaId"] as? Int == 272)
        #expect(body["mediaType"] as? String == "movie")
        #expect(body["is4k"] as? Bool == true)
        #expect(body["serverId"] as? Int == 2)
        #expect(body["profileId"] == nil)
        // The Dark Knight Rises can still be asked for.
        #expect(request.actions.title == "Request More")
        #expect(request.page.collectionItems.map(\.requestLabel) == ["Requested", nil, "Request Movie"])
    }

    @Test func pickingNoneLeavesNothingToAsk() async throws {
        let server = makeSeerr()
        let profile = try await profile(on: server)
        let request = await card(on: profile)
        let options = try await openPanel(on: request)

        options.choose(try item(MovieRequestOptionsViewModel.Row.movies, in: options.menu))
        options.choose(try item(MovieRequestOptionsViewModel.Row.allMovies, in: options.openMenu))
        options.back()

        let ask = options.requestButton
        #expect(ask.title == "Select Movies")
        #expect(!ask.isEnabled)
        #expect(try item(MovieRequestOptionsViewModel.Row.movies, in: options.menu).detail == "None")
        options.choose(ask)
        #expect(server.requestBodies.isEmpty)
        // Menu closes it without asking.
        options.back()
        #expect(request.requestOptions == nil)
        #expect(server.requestBodies.isEmpty)
    }

    @Test func allMoviesPicksEveryMovieLeftUnlessTheyAreAllPicked() async throws {
        let server = makeSeerr()
        let profile = try await profile(on: server)
        let request = await card(on: profile)
        let options = try await openPanel(on: request)
        options.choose(try item(MovieRequestOptionsViewModel.Row.movies, in: options.menu))
        let ids = try ["All Movies", "Batman Begins", "The Dark Knight Rises"].map { name in
            try #require(options.openMenu.sections.flatMap(\.items).first { $0.title == name }?.id)
        }
        func checked() throws -> [Bool] {
            try ids.map { try item($0, in: options.openMenu).isChecked }
        }
        // Every movie left starts picked, so All Movies starts checked.
        #expect(try checked() == [true, true, true])

        // With every movie picked, it unpicks them all.
        options.choose(try item(ids[0], in: options.openMenu))
        #expect(options.pickedMovies.isEmpty)
        #expect(try checked() == [false, false, false])
        #expect(options.depth == 2)

        // With none picked, it picks them all.
        options.choose(try item(ids[0], in: options.openMenu))
        #expect(options.requestedMovies.map(\.name) == ["Batman Begins", "The Dark Knight Rises"])
        #expect(try checked() == [true, true, true])

        // From some picked, it picks them all.
        options.choose(try item(ids[2], in: options.openMenu))
        #expect(try checked() == [false, true, false])
        options.choose(try item(ids[0], in: options.openMenu))
        #expect(try checked() == [true, true, true])

        // Picked one by one, they check it too.
        options.choose(try item(ids[0], in: options.openMenu))
        options.choose(try item(ids[1], in: options.openMenu))
        #expect(try checked() == [false, true, false])
        options.choose(try item(ids[2], in: options.openMenu))
        #expect(try checked() == [true, true, true])
        options.back()
        #expect(try item(MovieRequestOptionsViewModel.Row.movies, in: options.menu).detail == "All Movies")
        #expect(options.requestButton.title == "Request 2 Movies")
    }

    @Test func startsOnTheFirstRowWhileRequestCantAsk() async throws {
        let server = makeSeerr(permissions: MockSeerrServer.adminPermission)
        let profile = try await profile(on: server)
        let request = await card(on: profile)
        let options = try await openPanel(on: request)
        let movies = try #require(options.movies)
        // Every movie of it there or asked for: nothing is left to pick.
        let taken = MovieRequestOptionsViewModel.Movies(all: movies.all, statuses: Dictionary(uniqueKeysWithValues: movies.all.map { ($0.id, .requested) }))
        let full = MovieRequestOptionsViewModel(offer: options.offer, movies: taken, onRequest: { _, _ in }, onClose: {})
        #expect(full.requestButton.title == "Already Requested")
        #expect(!full.requestButton.isEnabled)
        #expect(!(try item(MovieRequestOptionsViewModel.Row.movies, in: full.menu).isEnabled))
        // Request can't take focus, so the panel starts on its first row that can.
        #expect(full.focusTarget == MovieRequestOptionsViewModel.Row.standard)
        #expect(options.focusTarget == MovieRequestOptionsViewModel.Row.request)
    }

    @Test func saysWhatSeerrDidntTakeInTheAlert() async throws {
        let server = makeSeerr()
        let profile = try await profile(on: server)
        let request = await card(on: profile)
        let options = try await openPanel(on: request)
        // Blocklisted since its page loaded.
        server.movies[2].mediaStatus = 6

        try await self.request(with: options, on: request)

        #expect(request.failureTitle == "Couldn't Request 1 of 2 Movies")
        #expect(request.failure == "The Dark Knight Rises wasn't requested. This media is blocklisted.")
        #expect(request.page.collectionItems.map(\.requestLabel) == ["Requested", nil, "Request Movie"])
        request.dismissFailure()
        #expect(request.failure == nil)
        #expect(request.failureTitle == "Couldn't Request The Dark Knight Collection")
        // The one Seerr didn't take can be asked for again.
        #expect(request.actions.title == "Request More")
        #expect(request.actions.isEnabled)
    }

    @Test func saysRequestedWithNothingToPressOnceEveryMovieIsAskedFor() async throws {
        let server = makeSeerr()
        let profile = try await profile(on: server)
        let request = await card(on: profile)
        let options = try await openPanel(on: request)

        try await self.request(with: options, on: request)

        #expect(request.status == .requested)
        #expect(request.actions.title == "Requested")
        #expect(!request.actions.isEnabled)
        #expect(!request.canRequest)
        #expect(Set(server.movieRequests.map(\.tmdbID)) == [272, 49026])
    }

    @Test func followsItsMoviesAlongWhileTheyreOnTheirWay() async throws {
        let server = makeSeerr()
        let profile = try await profile(on: server)
        let request = await card(on: profile, followInterval: .milliseconds(20))
        let options = try await openPanel(on: request)
        try await self.request(with: options, on: request)
        #expect(request.status == .requested)

        // Both approved in Seerr's own app.
        server.movies[0].mediaStatus = 3
        server.movies[2].mediaStatus = 3
        await waitUntil { request.status == .approved }

        #expect(request.status == .approved)
        #expect(server.requests.contains { $0.url?.path == "/api/v1/collection/263" })
        #expect(!server.requests.contains { $0.url?.path == "/api/v1/movie/263" })
    }

    // MARK: Elsewhere

    @Test func itsPlatterAsksSeerrForTheCollectionNotAMovie() async throws {
        let server = makeSeerr()
        let profile = try await profile(on: server)
        let card = MediaCardViewModel(item: darkKnights, requestUpdates: profile.movieRequests.updates)

        profile.prepareDetails(for: card)
        await waitUntil { card.item.overview != nil }

        #expect(card.item.overview == "Batman's war on crime in Gotham.")
        #expect(card.requestLabel == "Request Movies")
        #expect(server.requests.contains { $0.url?.path == "/api/v1/collection/263" })
        #expect(!server.requests.contains { $0.url?.path == "/api/v1/movie/263" })
    }

    @Test func aMoviesPageNamesTheCollectionItsIn() async throws {
        let server = makeSeerr()
        let profile = try await profile(on: server)
        let begins = MediaItem(id: "seerr-movie-272", name: "Batman Begins", kind: .movie, tmdbID: 272, isOnServer: false, requestStatus: .notRequested)
        let request = profile.makeMovieRequest(for: MediaCardViewModel(item: begins, requestUpdates: profile.movieRequests.updates))

        await request.page.load()

        let collection = try #require(request.page.collection)
        #expect(collection.item.id == "seerr-collection-263")
        #expect(collection.item.name == "The Dark Knight Collection")
        #expect(collection.isRequestable)
        // Its poster says where asking for the collection has got to, once Seerr has said of its movies.
        await waitUntil { collection.requestLabel == "Request Movies" }
        #expect(collection.requestLabel == "Request Movies")
        #expect(collection.requestIndicator == .requestable)
    }

    // MARK: Adult content

    @Test func leavesItsAdultMoviesOutOfItsPageAndPanel() async throws {
        let server = makeSeerr()
        let rises = try #require(server.movies.firstIndex { $0.id == 49026 })
        server.movies[rises].overview = "Bane's seduction of Gotham."
        let profile = try await profile(on: server)
        let request = await card(on: profile)

        #expect(request.page.collectionItems.map(\.item.name) == ["Batman Begins", "The Dark Knight"])
        let options = try await openPanel(on: request)
        #expect(options.requestButton.title == "Request 1 Movie")
        let rows = try #require(try item(MovieRequestOptionsViewModel.Row.movies, in: options.menu).submenu).sections.flatMap(\.items)
        #expect(rows.map(\.title) == ["All Movies", "Batman Begins", "The Dark Knight"])
    }

    @Test func aMoviesPageLeavesOutACollectionThatsAdultContentByItsName() async throws {
        let server = makeSeerr()
        server.collections[0].name = "The Dark Knight Erotica"
        let profile = try await profile(on: server)
        let begins = MediaItem(id: "seerr-movie-272", name: "Batman Begins", kind: .movie, tmdbID: 272, isOnServer: false, requestStatus: .notRequested)
        let request = profile.makeMovieRequest(for: MediaCardViewModel(item: begins, requestUpdates: profile.movieRequests.updates))

        await request.page.load()

        #expect(request.page.collection == nil)
        #expect(request.page.details?.collection == nil)
        #expect(!server.requests.contains { $0.url?.path == "/api/v1/collection/263" })
    }
}
