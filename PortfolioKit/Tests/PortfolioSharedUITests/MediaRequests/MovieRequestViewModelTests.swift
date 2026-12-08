import Foundation
import PortfolioShared
import PortfolioSharedJellyfinClient
import PortfolioSharedSeerrClient
import PortfolioSharedTestSupport
import Testing

@testable import PortfolioSharedUI

/// A movie beyond the server that Seerr suggested, on a page laid out as an item's: its details, cast,
/// movies like it, facts, Request, and where asking for it has got to.
@MainActor
struct MovieRequestViewModelTests {
    let client = JellyfinServerClient.mocked
    let sessionManager = SessionManager(store: MediaServerStore(storage: InMemorySecureStorage()), authority: JellyfinServerClient.mocked)
    let seerr = SeerrAccounts.mocked()
    let jellyfin: MockJellyfinServer

    init() {
        // Arrival (TMDb 1) is on the server.
        let movies = MockJellyfinServer.Library(name: "Movies", collectionType: "movies")
        var arrival = MockJellyfinServer.Item(name: "Arrival", libraryID: movies.id)
        arrival.tmdbID = 1
        jellyfin = MockJellyfinServer(name: "Living Room", libraries: [movies], items: [arrival])
    }

    /// Dune (TMDb 2), whom TMDb finds Arrival, Contact and Interstellar like.
    func makeSeerr(canRequest: Bool = true, autoApproves: Bool = false) -> MockSeerrServer {
        var dune = MockSeerrServer.Movie(id: 2, title: "Dune", backdropPath: "/backdrop.jpg", releaseDate: "2021-09-15")
        dune.runtime = 155
        dune.genres = ["Science Fiction"]
        dune.cast = ["Zendaya"]
        dune.director = "Denis Villeneuve"
        dune.criticsScore = 83
        dune.budget = 165_000_000
        dune.revenue = 402_027_830
        dune.spokenLanguages = ["en", "zh"]
        dune.recommendations = [1, 3]
        dune.similar = [4]
        return MockSeerrServer(jellyfin: jellyfin, canRequest: canRequest, autoApproves: autoApproves, movies: [
            dune,
            .init(id: 1, title: "Arrival"), .init(id: 3, title: "Contact"), .init(id: 4, title: "Interstellar"),
        ])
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

    /// Dune as a row suggests it, not asked for.
    let dune = MediaItem(id: "seerr-movie-2", name: "Dune", kind: .movie, tmdbID: 2, isOnServer: false, requestStatus: .notRequested)

    /// Dune's page, as a row's suggestion of it opens it, for someone signed in to `server`, once it has
    /// loaded.
    func page(on server: MockSeerrServer, of movie: MediaItem? = nil) async throws -> MovieRequestViewModel {
        let page = try await profile(on: server).makeMovieRequest(forMovie: movie ?? dune)
        await page.page.load()
        return page
    }

    func waitUntil(_ condition: () -> Bool) async {
        for _ in 0..<200 where !condition() {
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    @Test func showsTheMovieAsAnItemsPageShowsOne() async throws {
        let server = makeSeerr()
        let page = try await page(on: server)
        // As the row it grew out of fetches its art, for the screen.
        page.card.landscapeArtworkSize = RemoteImageViewModel.requestSize(for: CGSize(width: 1920, height: 1080), scale: 2)

        // The card at the top.
        #expect(page.card.item.runtime == .seconds(155 * 60))
        #expect(page.card.item.genres == ["Science Fiction"])
        #expect(page.card.landscapeArtworkURL?.absoluteString == "https://image.tmdb.org/t/p/original/backdrop.jpg")
        #expect(page.card.detailInfo.criticScore == 83)
        #expect(page.card.detailInfo.credits.map(\.names) == ["Zendaya", "Denis Villeneuve"])
        // Cast & Crew, with TMDb's pictures, who open nothing.
        #expect(page.page.people.map(\.name) == ["Zendaya", "Denis Villeneuve"])
        let zendaya = try #require(page.page.people.first)
        #expect(page.page.pictureURL(of: zendaya, pixelSize: CGSize(width: 260, height: 260))?.absoluteString == "https://image.tmdb.org/t/p/h632/person0.jpg")
        #expect(!page.page.opensPeople)
        // Related: what TMDb finds like it that isn't on the server, each to be requested.
        #expect(page.page.similar.map(\.item.name) == ["Contact", "Interstellar"])
        #expect(page.page.similar.map(\.isRequestable) == [true, true])
        #expect(page.page.similar.map(\.requestLabel) == ["Request Movie", "Request Movie"])
        // About and the facts.
        #expect(page.page.ratings.map(\.label) == ["Community Rating", "Critics"])
        let facts = Dictionary(page.page.columns.flatMap(\.facts).map { ($0.label, $0.value) }) { first, _ in first }
        #expect(facts["Released"] == "September 15, 2021")
        #expect(facts["Studio"] == "Studio")
        #expect(facts["Budget"] == "$165M")
        #expect(facts["Box Office"] == "$402M")
        #expect(facts["Original Language"] == "English")
        #expect(facts["Spoken Languages"] == "English, Chinese")
        // Request.
        #expect(page.status == .notRequested)
        #expect(page.canRequest)
        #expect(page.requestTitle == "Request for Living Room")
        #expect(page.requestIndicator == .requestable)
        #expect(page.actions.isEnabled)
    }

    // MARK: Following

    /// Dune's page, approved and downloading on `server`, asking Seerr again every few milliseconds.
    func followingPage(on server: MockSeerrServer, profile: CurrentProfileViewModel) async -> MovieRequestViewModel {
        let card = MediaCardViewModel(item: dune, images: profile.movieRequests.images, requestUpdates: profile.movieRequests.updates)
        let page = MovieRequestViewModel(card: card, requests: profile.movieRequests, serverName: "Living Room", followInterval: .milliseconds(20))
        await page.page.load()
        return page
    }

    func asks(_ server: MockSeerrServer) -> Int {
        server.requests.filter { $0.url?.path == "/api/v1/movie/2" }.count
    }

    @Test func showsHowMuchHasDownloaded() async throws {
        let server = makeSeerr()
        server.movies[0].mediaStatus = 3
        server.movies[0].downloads = [.init(size: 8_000, sizeLeft: 6_000)]
        let page = try await page(on: server)

        #expect(page.status == .downloading(progress: 0.25))
        // Requested, with nothing to press, its ring saying how far it has got.
        #expect(page.requestTitle == "Requested")
        #expect(page.requestIndicator == .approved(progress: 0.25))
        #expect(!page.canRequest)
        #expect(!page.actions.isEnabled)
    }

    @Test func followsTheDownloadOnThePageAndEveryPosterOfIt() async throws {
        let server = makeSeerr()
        server.movies[0].mediaStatus = 3
        let profile = try await profile(on: server)
        let poster = MediaCardViewModel(item: dune, requestUpdates: profile.movieRequests.updates)
        let page = await followingPage(on: server, profile: profile)
        #expect(page.status == .approved)
        #expect(page.requestIndicator == .approved(progress: 0))

        server.movies[0].downloads = [.init(size: 1_000, sizeLeft: 600)]
        await waitUntil { page.status == .downloading(progress: 0.4) }
        #expect(page.status == .downloading(progress: 0.4))
        #expect(poster.requestLabel == "Downloading")
        #expect(poster.requestIndicator == .approved(progress: 0.4))

        server.movies[0].downloads = [.init(size: 1_000, sizeLeft: 100)]
        await waitUntil { page.status == .downloading(progress: 0.9) }
        #expect(page.requestIndicator == .approved(progress: 0.9))

        server.movies[0].downloads = []
        server.movies[0].mediaStatus = 5
        await waitUntil { page.status == .available }
        #expect(page.status == .available)
        #expect(page.requestIndicator == nil)
        #expect(poster.requestLabel == "Available")

        // On the server now, there's nothing more to follow.
        let asked = asks(server)
        try await Task.sleep(for: .milliseconds(150))
        #expect(asks(server) == asked)
    }

    @Test func asksNothingWhileTheresNothingToFollow() async throws {
        let server = makeSeerr()
        let profile = try await profile(on: server)
        let page = await followingPage(on: server, profile: profile)
        #expect(page.status == .notRequested)
        let asked = asks(server)

        try await Task.sleep(for: .milliseconds(150))

        #expect(asks(server) == asked)
    }

    @Test func followsARequestMadeOnThePage() async throws {
        let server = makeSeerr(autoApproves: true)
        let profile = try await profile(on: server)
        let page = await followingPage(on: server, profile: profile)

        page.request()
        await waitUntil { page.status == .approved }
        server.movies[0].downloads = [.init(size: 1_000, sizeLeft: 500)]

        await waitUntil { page.status == .downloading(progress: 0.5) }
        #expect(page.status == .downloading(progress: 0.5))
    }

    @Test func stopsFollowingOnceThePageHasGone() async throws {
        let server = makeSeerr()
        server.movies[0].mediaStatus = 3
        let profile = try await profile(on: server)
        var page: MovieRequestViewModel? = await followingPage(on: server, profile: profile)
        await waitUntil { asks(server) >= 3 }
        #expect(page?.status == .approved)

        page = nil
        try await Task.sleep(for: .milliseconds(50))
        let asked = asks(server)
        try await Task.sleep(for: .milliseconds(150))

        #expect(asks(server) == asked)
    }

    @Test func asksTheServerNothingAboutIt() async throws {
        let server = makeSeerr()
        _ = try await page(on: server)

        // Only which movies are on it, to leave them out of Related.
        let asked = jellyfin.requests.compactMap { $0.url?.absoluteString }
        #expect(!asked.contains { $0.contains("seerr-movie") })
        #expect(!asked.contains { $0.contains("PlaybackInfo") || $0.contains("Similar") })
    }

    @Test func requestsItAndShowsItsWaitingForApproval() async throws {
        let server = makeSeerr()
        let page = try await page(on: server)

        page.request()
        #expect(page.isRequesting)
        #expect(page.requestTitle == "Requesting…")
        #expect(!page.canRequest)
        // It keeps focus meanwhile.
        #expect(page.actions.isEnabled)
        await waitUntil { !page.isRequesting }

        #expect(server.movieRequests.map(\.requestedBy) == ["alex"])
        #expect(page.status == .requested)
        #expect(page.requestTitle == "Requested")
        #expect(page.requestIndicator == .requested)
        #expect(!page.canRequest)
        #expect(!page.actions.isEnabled)
    }

    @Test func turnsTheMoviesPostersToRequestedWithoutLoadingThemAgain() async throws {
        let server = makeSeerr()
        let profile = try await profile(on: server)
        // Its poster in one of Home's rows, and in another.
        let poster = MediaCardViewModel(item: dune, requestUpdates: profile.movieRequests.updates)
        let another = MediaCardViewModel(item: dune, requestUpdates: profile.movieRequests.updates)
        #expect(poster.requestLabel == "Request Movie")
        let page = profile.makeMovieRequest(forMovie: dune)
        await page.page.load()

        page.request()
        await waitUntil { !page.isRequesting }

        #expect(poster.requestLabel == "Requested")
        #expect(another.requestLabel == "Requested")
    }

    @Test func showsARequestApprovedAtOnce() async throws {
        let server = makeSeerr(autoApproves: true)
        let page = try await page(on: server)

        page.request()
        await waitUntil { !page.isRequesting }

        #expect(page.status == .approved)
        #expect(page.requestTitle == "Requested")
        #expect(!page.actions.isEnabled)
    }

    @Test func showsWhereARequestHasGotToEachTimeItShows() async throws {
        let server = makeSeerr()
        let profile = try await profile(on: server)
        let page = profile.makeMovieRequest(forMovie: dune)
        await page.page.load()
        page.request()
        await waitUntil { !page.isRequesting }

        server.setStatus(2, ofRequest: 1)
        server.movies[0].mediaStatus = 5
        // Shown again.
        let again = profile.makeMovieRequest(forMovie: dune)
        await again.page.load()

        #expect(again.status == .available)
        #expect(again.requestTitle == "Available")
        #expect(again.actions.isEnabled)
    }

    @Test func showsWhereItsGotToWhenSomeoneElseAskedFirst() async throws {
        let server = makeSeerr()
        let page = try await page(on: server)
        // Requested meanwhile, by someone else.
        server.movies[0].mediaStatus = 3

        page.request()
        await waitUntil { !page.isRequesting }

        #expect(page.status == .approved)
        #expect(page.failure == nil)
    }

    @Test func saysWhySeerrWontTakeTheRequest() async throws {
        let server = makeSeerr(canRequest: false)
        let page = try await page(on: server)

        page.request()
        await waitUntil { !page.isRequesting }

        // Said in an alert, in Seerr's words; Request can ask again once it's dismissed.
        #expect(page.status == .notRequested)
        #expect(page.requestTitle == "Request for Living Room")
        #expect(page.failureTitle == "Couldn't Request Dune")
        #expect(page.failure == "You do not have permission to request movies.")
        #expect(page.canRequest)
        page.dismissFailure()
        #expect(page.failure == nil)
    }

    @Test func saysWhenSeerrCantFindTheMovie() async throws {
        let server = MockSeerrServer(jellyfin: jellyfin)
        // Opened with nothing known of where asking for it has got to.
        let page = try await page(on: server, of: MediaItem(id: "seerr-movie-2", name: "Dune", kind: .movie, tmdbID: 2, isOnServer: false))

        #expect(page.status == nil)
        #expect(page.requestTitle == "Request")
        #expect(!page.canRequest)
        #expect(page.failure == nil)
        // Request says why there's nothing it can ask, in an alert.
        page.request()
        #expect(!page.isRequesting)
        #expect(page.failure == "Seerr ran into a problem finding this movie. Try again in a moment.")
    }

    @Test func aMovieInRelatedIsRequestedFromItsOwnCard() async throws {
        let server = makeSeerr()
        let profile = try await profile(on: server)
        let page = profile.makeMovieRequest(forMovie: dune)
        await page.page.load()
        let contact = try #require(page.page.similar.first)

        // Grown to full screen out of its poster, its card makes its own Request.
        let related = profile.makeMovieRequest(for: contact)
        await related.page.load()

        #expect(related.card === contact)
        #expect(related.card.item.name == "Contact")
        #expect(related.status == .notRequested)
        #expect(related.requestTitle == "Request for Living Room")
    }

    @Test func leavesAdultContentOutOfRelatedUnlessTheProfileTurnsItOff() async throws {
        let server = makeSeerr()
        let contact = try #require(server.movies.firstIndex { $0.id == 3 })
        server.movies[contact].overview = "An astronomer's erotic obsession."
        let profile = try await profile(on: server)

        let page = profile.makeMovieRequest(forMovie: dune)
        await page.page.load()
        #expect(page.page.similar.map(\.item.name) == ["Interstellar"])

        // As its page next opens.
        profile.preferences?.hidesAdultContent = false
        let again = profile.makeMovieRequest(forMovie: dune)
        await again.page.load()
        #expect(again.page.similar.map(\.item.name) == ["Contact", "Interstellar"])
    }

    // MARK: Its platter

    @Test func itsPlatterShowsSeerrsDetailsAskedOnceAndNothingOfTheServer() async throws {
        let server = makeSeerr()
        let profile = try await profile(on: server)
        let card = MediaCardViewModel(item: dune, requestUpdates: profile.movieRequests.updates)

        // As the platter is highlighted.
        profile.prepareDetails(for: card)
        await waitUntil { card.item.runtime != nil }

        #expect(card.item.runtime == .seconds(155 * 60))
        #expect(card.item.genres == ["Science Fiction"])
        #expect(card.detailInfo.criticScore == 83)

        // Highlighted again, as going back and forth along the row does, it asks Seerr nothing more.
        let again = MediaCardViewModel(item: dune, requestUpdates: profile.movieRequests.updates)
        profile.prepareDetails(for: again)
        await waitUntil { again.item.runtime != nil }
        #expect(again.item.genres == ["Science Fiction"])
        #expect(asks(server) == 1)
        let asked = jellyfin.requests.compactMap { $0.url?.absoluteString }
        #expect(!asked.contains { $0.contains("seerr-movie") })
    }

    @Test func itsPlatterSaysWhatItsPageSays() async throws {
        let server = makeSeerr()
        let profile = try await profile(on: server)
        let page = profile.makeMovieRequest(forMovie: dune)
        await page.page.load()
        let card = MediaCardViewModel(item: dune, requestUpdates: profile.movieRequests.updates)

        #expect(card.requestActions(serverName: profile.serverName) == page.actions)
        page.request()
        await waitUntil { !page.isRequesting }
        #expect(card.requestActions(serverName: profile.serverName) == page.actions)
        #expect(page.actions.title == "Requested")
        #expect(!card.requestActions(serverName: profile.serverName).isEnabled)
    }
}

extension CurrentProfileViewModel {
    /// `movie`'s Request, as its card makes it once it has grown to full screen out of a poster.
    func makeMovieRequest(forMovie movie: MediaItem) -> MovieRequestViewModel {
        makeMovieRequest(for: MediaCardViewModel(item: movie, images: movieRequests.images, requestUpdates: movieRequests.updates))
    }
}
