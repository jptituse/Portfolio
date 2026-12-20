import Foundation
import PortfolioShared
import PortfolioSharedJellyfinClient
import PortfolioSharedSeerrClient
import PortfolioSharedTestSupport
import Testing

@testable import PortfolioSharedUI

@MainActor
struct CurrentProfileViewModelTests {
    let sessionManager = SessionManager(store: MediaServerStore(storage: InMemorySecureStorage()), authority: JellyfinServerClient.mocked)
    let viewModel: CurrentProfileViewModel

    init() {
        viewModel = CurrentProfileViewModel(client: .mocked, sessionManager: sessionManager, seerr: .mocked(), devicePreferences: DevicePreferences(defaults: .forTesting()))
    }

    @Test func showsWhoIsSignedInAndOnWhichServer() throws {
        let alex = User(id: "alex", name: "Alex Rivera", serverID: "server-1", primaryImageTag: "avatar")
        let session = UserSession(server: .sample(), user: alex, accessToken: "token")
        try sessionManager.signIn(session)

        let tile = try #require(viewModel.tile)

        #expect(tile.name == "Alex Rivera")
        #expect(tile.detail == "Living Room")
        #expect(tile.initials == "AR")
        #expect(tile.pictureURL == JellyfinServerClient.mocked.pictureURL(for: alex, on: .sample()))
    }

    @Test func showsNobodyWithoutAnOpenProfile() {
        #expect(viewModel.tile == nil)
    }

    @Test func switchingGoesBackToThePickerAndStaysSignedIn() throws {
        try sessionManager.signIn(.sample())

        viewModel.switchProfile()

        #expect(sessionManager.state == .choosingProfile)
        #expect(sessionManager.servers.first?.isSignedIn("user-1") == true)
        #expect(viewModel.tile == nil)
    }

    @Test func makesAHomeWithArtworkFromTheProfilesServerAndSeerrsFromTMDb() throws {
        try sessionManager.signIn(.sample())
        let size = CGSize(width: 500, height: 750)
        let onServer = MediaItem(id: "arrival", name: "Arrival", kind: .movie, images: [.primary: "tag"])
        let suggested = MediaItem(id: "seerr-movie-3", name: "Contact", kind: .movie, images: [.primary: "/contact.jpg"], tmdbID: 3, isOnServer: false)

        let images = try #require(viewModel.makeHomeViewModel().images)

        #expect(images.url(for: onServer, .primary, pixelSize: size) == JellyfinImageResolver(server: .sample()).url(for: onServer, .primary, pixelSize: size))
        #expect(images.url(for: suggested, .primary, pixelSize: size) == SeerrImageResolver().url(for: suggested, .primary, pixelSize: size))
    }

    // MARK: Item pages

    func signedIn(to mock: MockJellyfinServer) async throws -> CurrentProfileViewModel {
        let client = JellyfinServerClient.mocked
        let sessionManager = SessionManager(store: MediaServerStore(storage: InMemorySecureStorage()), authority: client)
        let server = try await client.validateServer(at: mock.url)
        try sessionManager.signIn(try await client.signIn(to: server, username: "alex", password: "hunter2"))
        return CurrentProfileViewModel(client: client, sessionManager: sessionManager, seerr: .mocked(), devicePreferences: DevicePreferences(defaults: .forTesting()), defaults: .forTesting())
    }

    @Test func preparesAFullScreenCardsBadgesAndOpensItsPageOnThemWithoutAskingAgain() async throws {
        let dune = MockJellyfinServer.Item(name: "Dune")
        var arrival = MockJellyfinServer.Item(name: "Arrival")
        arrival.people = [.init(name: "Amy Adams", role: "Louise Banks")]
        arrival.similar = [dune.id]
        let mock = MockJellyfinServer(items: [arrival, dune])
        let profile = try await signedIn(to: mock)
        let card = MediaCardViewModel(item: MediaItem(id: arrival.id, name: "Arrival", kind: .movie))

        profile.prepareDetails(for: card)
        await waitUntil { !card.detailInfo.credits.isEmpty }
        let asked = mock.requests.count { $0.url?.path.hasPrefix("/Items/\(arrival.id)") == true }

        // The test server's file says nothing of its picture's size or its audio's channels, only that it
        // has subtitles.
        #expect(card.detailInfo.badges == ["CC"])
        #expect(card.detailInfo.credits == [.init(label: "Starring", names: "Amy Adams")])
        let page = profile.makeDetail(for: card)
        #expect(page.people.map(\.name) == ["Amy Adams"])
        await waitUntil { !page.similar.isEmpty }
        await page.load()
        #expect(page.similar.map(\.item.name) == ["Dune"])
        #expect(mock.requests.count { $0.url?.path.hasPrefix("/Items/\(arrival.id)") == true } == asked)
    }

    @Test func asksTheServerNothingAboutAMovieBeyondIt() async throws {
        let mock = MockJellyfinServer(items: [MockJellyfinServer.Item(name: "Arrival")])
        let profile = try await signedIn(to: mock)
        let asked = mock.requests.count
        let suggested = MediaItem(id: "seerr-movie-3", name: "Contact", kind: .movie, tmdbID: 3, isOnServer: false)

        profile.prepareDetails(for: MediaCardViewModel(item: suggested))
        profile.preparePlayback(of: suggested)
        try await Task.sleep(for: .milliseconds(200))

        #expect(mock.requests.count == asked)
    }

    func released(_ name: String, in collection: MockJellyfinServer.Item, year: Int, type: String = "Movie") -> MockJellyfinServer.Item {
        var item = MockJellyfinServer.Item(name: name, type: type)
        item.collectionIDs = [collection.id]
        item.premiereDate = DateComponents(calendar: .current, timeZone: .gmt, year: year, month: 6, day: 1).date
        item.productionYear = year
        return item
    }

    @Test func aCollectionsPageListsItsMoviesInTheOrderTheyCameOut() async throws {
        let trilogy = MockJellyfinServer.Item(name: "The Dark Knight Trilogy", type: "BoxSet")
        let mock = MockJellyfinServer(items: [
            trilogy,
            released("The Dark Knight Rises", in: trilogy, year: 2012),
            released("Batman Begins", in: trilogy, year: 2005),
            released("The Dark Knight", in: trilogy, year: 2008),
            MockJellyfinServer.Item(name: "Arrival"),
        ])
        let profile = try await signedIn(to: mock)

        let page = profile.makeDetail(for: MediaCardViewModel(item: MediaItem(id: trilogy.id, name: "The Dark Knight Trilogy", kind: .boxSet)))
        await page.load()

        #expect(page.collectionItems.map(\.item.name) == ["Batman Begins", "The Dark Knight", "The Dark Knight Rises"])
        #expect(page.collectionItemsTitle == "Movies in the Collection")
        let information = try #require(page.columns.first)
        #expect(information.facts.prefix(2).map(\.value) == ["3", "2005–2012"])
    }

    @Test func aCollectionHoldingShowsTooIsTitledForAll() async throws {
        let marvel = MockJellyfinServer.Item(name: "Marvel", type: "BoxSet")
        let mock = MockJellyfinServer(items: [
            marvel,
            released("Iron Man", in: marvel, year: 2008),
            released("Loki", in: marvel, year: 2021, type: "Series"),
        ])
        let profile = try await signedIn(to: mock)

        let page = profile.makeDetail(for: MediaCardViewModel(item: MediaItem(id: marvel.id, name: "Marvel", kind: .boxSet)))
        await page.load()

        #expect(page.collectionItems.map(\.item.name) == ["Iron Man", "Loki"])
        #expect(page.collectionItemsTitle == "In the Collection")
        #expect(page.columns.first?.facts.first?.label == "Titles")
    }

    @Test func anItemsPageAsksForNoCollection() async throws {
        let arrival = MockJellyfinServer.Item(name: "Arrival")
        let mock = MockJellyfinServer(items: [arrival])
        let profile = try await signedIn(to: mock)

        let page = profile.makeDetail(for: MediaCardViewModel(item: MediaItem(id: arrival.id, name: "Arrival", kind: .movie)))
        await page.load()

        #expect(page.collectionItems.isEmpty)
        #expect(!mock.requests.contains { $0.url?.query?.contains("ParentId") == true })
    }

    // MARK: Shows

    func episode(_ number: Int, of show: MockJellyfinServer.Item, watched: Int = 0, played: Bool = false, lastPlayed: TimeInterval? = nil) -> MockJellyfinServer.Item {
        var episode = MockJellyfinServer.Item(name: "Episode \(number)", type: "Episode")
        episode.seriesID = show.id
        episode.seasonNumber = 1
        episode.episodeNumber = number
        episode.runtimeMinutes = 45
        episode.watchedMinutes = watched
        episode.isPlayed = played
        episode.lastPlayed = lastPlayed.map(Date.init(timeIntervalSince1970:))
        return episode
    }

    @Test func playsAShowFromWhereTheUserIsInIt() async throws {
        let stick = MockJellyfinServer.Item(name: "Stick", type: "Series")
        let mock = MockJellyfinServer(items: [
            stick,
            episode(1, of: stick, played: true, lastPlayed: 100),
            episode(2, of: stick, watched: 20, lastPlayed: 200),
            episode(3, of: stick),
        ])
        let profile = try await signedIn(to: mock)
        let show = MediaItem(id: stick.id, name: "Stick", kind: .series)

        // Partway through the second: resumed.
        let next = try #require(await profile.nextEpisode(ofShow: show))
        #expect(next.episode.name == "Episode 2")
        #expect(next.start == .resuming)

        // Played to the end here since: the third, from the beginning.
        profile.userDataUpdates.update(UserData(isPlayed: true, lastPlayed: Date(timeIntervalSince1970: 300)), for: next.episode.id)
        let after = try #require(await profile.nextEpisode(ofShow: show))
        #expect(after.episode.name == "Episode 3")
        #expect(after.start == .beginning)
    }

    @Test func describesAShowsNextEpisodeOnItsCard() async throws {
        let stick = MockJellyfinServer.Item(name: "Stick", type: "Series")
        let mock = MockJellyfinServer(items: [
            stick,
            episode(1, of: stick, played: true, lastPlayed: 100),
            episode(2, of: stick),
        ])
        let profile = try await signedIn(to: mock)
        let card = MediaCardViewModel(item: MediaItem(id: stick.id, name: "Stick", kind: .series))

        profile.prepareDetails(for: card)

        await waitUntil { card.detailInfo.episodeLead != nil }
        #expect(card.detailInfo.episodeLead == "S1, E2 · Episode 2")
    }

    @Test func aShowsCardSaysItsFindingItsNextEpisodeUntilItsDescribed() async throws {
        let stick = MockJellyfinServer.Item(name: "Stick", type: "Series")
        let mock = MockJellyfinServer(items: [
            stick,
            episode(1, of: stick, played: true, lastPlayed: 100),
            episode(2, of: stick),
        ])
        let profile = try await signedIn(to: mock)
        let card = MediaCardViewModel(item: MediaItem(id: stick.id, name: "Stick", kind: .series))
        let episodes = "/Shows/\(stick.id)/Episodes"
        mock.hold(episodes)

        profile.prepareDetails(for: card)

        // While the server is asked, what describes the card can wait.
        #expect(card.isFindingNextEpisode)
        await waitUntil { mock.heldRequests(for: episodes) == 1 }
        #expect(card.isFindingNextEpisode)
        #expect(card.detailInfo.episodeLead == nil)
        mock.release(episodes)
        await waitUntil { !card.isFindingNextEpisode }
        // Described in the same update as it stops finding it, so nothing shows the show's own first.
        #expect(card.detailInfo.episodeLead == "S1, E2 · Episode 2")

        // Known already, asking again doesn't wait.
        profile.prepareDetails(for: card)
        #expect(!card.isFindingNextEpisode)
    }

    @Test func aShowsCardStopsFindingItsNextEpisodeWhereItHasNone() async throws {
        let stick = MockJellyfinServer.Item(name: "Stick", type: "Series")
        let mock = MockJellyfinServer(items: [stick])
        let profile = try await signedIn(to: mock)
        let card = MediaCardViewModel(item: MediaItem(id: stick.id, name: "Stick", kind: .series))

        profile.prepareDetails(for: card)

        #expect(card.isFindingNextEpisode)
        await waitUntil { !card.isFindingNextEpisode }
        #expect(card.nextEpisode == nil)
        #expect(card.detailInfo.episodeLead == nil)
    }

    @Test func aShowsCardFollowsAnEpisodePlayedAtOnceAsThePlayerStops() async throws {
        let stick = MockJellyfinServer.Item(name: "Stick", type: "Series")
        let second = episode(2, of: stick)
        let mock = MockJellyfinServer(items: [
            stick,
            episode(1, of: stick, played: true, lastPlayed: 100),
            second,
            episode(3, of: stick),
        ])
        let profile = try await signedIn(to: mock)
        let card = MediaCardViewModel(item: MediaItem(id: stick.id, name: "Stick", kind: .series), userDataUpdates: profile.userDataUpdates)
        profile.prepareDetails(for: card)
        await waitUntil { card.detailInfo.episodeLead != nil }
        #expect(card.detailInfo.episodeLead == "S1, E2 · Episode 2")
        #expect(!card.canResume)

        // The second, played partway: the card says how much of it is left as the player stops, before
        // the server has heard.
        mock.hold("/Sessions/Playing/Stopped")
        let engine = FakePlaybackEngine()
        let item = MediaItem(
            id: second.id,
            name: "Episode 2",
            kind: .episode,
            runtime: .seconds(2_700),
            episode: EpisodeInfo(seriesName: "Stick", seriesID: stick.id, seasonNumber: 1, episodeNumber: 2)
        )
        let player = profile.makePlayer(for: item) { engine }
        player.start()
        await waitUntil { engine.isPlaying }
        engine.currentTime = .seconds(900)
        player.close()
        await waitUntil { card.canResume }

        #expect(card.detailInfo.episodeLead == "S1, E2 · Episode 2")
        #expect(card.timeRemainingLabel == "30m")
        mock.release("/Sessions/Playing/Stopped")
    }

    @Test func aShowsCardMovesOnToTheNextEpisodeOnceOneIsWatched() async throws {
        let stick = MockJellyfinServer.Item(name: "Stick", type: "Series")
        let second = episode(2, of: stick)
        let mock = MockJellyfinServer(items: [stick, episode(1, of: stick, played: true, lastPlayed: 100), second, episode(3, of: stick)])
        let profile = try await signedIn(to: mock)
        let card = MediaCardViewModel(item: MediaItem(id: stick.id, name: "Stick", kind: .series), userDataUpdates: profile.userDataUpdates)
        profile.prepareDetails(for: card)
        await waitUntil { card.detailInfo.episodeLead != nil }

        mock.hold("/Sessions/Playing/Stopped")
        let engine = FakePlaybackEngine()
        let item = MediaItem(
            id: second.id,
            name: "Episode 2",
            kind: .episode,
            runtime: .seconds(2_700),
            episode: EpisodeInfo(seriesName: "Stick", seriesID: stick.id, seasonNumber: 1, episodeNumber: 2)
        )
        let player = profile.makePlayer(for: item) { engine }
        player.start()
        await waitUntil { engine.isPlaying }
        // Past 90%: watched.
        engine.currentTime = .seconds(2_600)
        player.close()
        await waitUntil { card.detailInfo.episodeLead == "S1, E3 · Episode 3" }

        #expect(card.detailInfo.episodeLead == "S1, E3 · Episode 3")
        #expect(card.nextEpisode?.name == "Episode 3")
        #expect(!card.canResume)
        mock.release("/Sessions/Playing/Stopped")
    }

    @Test func asksAShowsEpisodesAsPlayIsPressedUnlessAskedJustBefore() async throws {
        let stick = MockJellyfinServer.Item(name: "Stick", type: "Series")
        let mock = MockJellyfinServer(items: [stick, episode(1, of: stick)])
        let profile = try await signedIn(to: mock)
        let show = MediaItem(id: stick.id, name: "Stick", kind: .series)
        func asked() -> Int { mock.requests.count { $0.url?.path == "/Shows/\(stick.id)/Episodes" } }

        _ = await profile.nextEpisode(ofShow: show)
        _ = await profile.nextEpisode(ofShow: show)
        #expect(asked() == 2)

        // Prepared ahead, the answer is used once.
        profile.preparePlayback(of: show)
        await waitUntil { asked() == 3 }
        _ = await profile.nextEpisode(ofShow: show)
        #expect(asked() == 3)
        _ = await profile.nextEpisode(ofShow: show)
        #expect(asked() == 4)
    }

    func waitUntil(_ condition: () -> Bool) async {
        for _ in 0..<200 where !condition() {
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    // MARK: Where playback stopped

    @Test(arguments: [
        // Stopped in its first 5%: nothing to resume, as the server saves it.
        (Duration.seconds(200), Duration.zero, false),
        // Partway: where it stopped.
        (.seconds(3_000), .seconds(3_000), false),
        // Past 90%: watched, with nothing to resume.
        (.seconds(5_500), .zero, true),
    ])
    func showsWhereItStoppedAtOnce(stoppedAt position: Duration, resumesFrom resume: Duration, isWatched: Bool) {
        let movie = MediaItem(id: "dune", name: "Dune", kind: .movie, runtime: .seconds(6_000))
        let before = UserData(isFavorite: true, playCount: 1, lastPlayed: .distantPast)

        let after = CurrentProfileViewModel.userData(of: movie, stoppedAt: position, after: before)

        #expect(after.playbackPosition == resume)
        #expect(after.isPlayed == isWatched)
        #expect(after.playCount == (isWatched ? 2 : 1))
        #expect(after.isFavorite)
        #expect(after.lastPlayed.map { $0 > .distantPast } == true)
    }

    // MARK: Marking watched

    @Test func marksAMovieWatchedAtOnceThenOnTheServer() async throws {
        var arrival = MockJellyfinServer.Item(name: "Arrival")
        arrival.runtimeMinutes = 116
        arrival.watchedMinutes = 30
        let mock = MockJellyfinServer(items: [arrival])
        let profile = try await signedIn(to: mock)
        let card = MediaCardViewModel(item: MediaItem(id: arrival.id, name: "Arrival", kind: .movie, runtime: .seconds(116 * 60), userData: UserData(playbackPosition: .seconds(30 * 60))), userDataUpdates: profile.userDataUpdates)
        #expect(card.canMarkWatched)
        #expect(!card.isWatched)
        #expect(card.canResume)
        mock.hold("/UserPlayedItems/\(arrival.id)")

        let marking = Task { await profile.setWatched(true, card.item) }

        // Shown at once, before the server has said.
        await waitUntil { mock.heldRequests(for: "/UserPlayedItems/\(arrival.id)") == 1 }
        #expect(card.isWatched)
        #expect(!card.canResume)
        mock.release("/UserPlayedItems/\(arrival.id)")
        await marking.value
        #expect(mock.items.first?.isPlayed == true)
        #expect(card.isWatched)
        #expect(profile.watchedMarks == 1)

        await profile.setWatched(false, card.item)

        #expect(mock.items.first?.isPlayed == false)
        #expect(!card.isWatched)
        #expect(!card.canResume)
        #expect(mock.marksWatched.map(\.isWatched) == [true, false])
        #expect(profile.watchedMarks == 2)
    }

    @Test func goesBackAsItWasIfTheServerCantMarkIt() async throws {
        let mock = MockJellyfinServer(items: [MockJellyfinServer.Item(name: "Arrival")])
        let profile = try await signedIn(to: mock)
        // Not on the server: it answers 404.
        let card = MediaCardViewModel(item: MediaItem(id: "gone", name: "Gone", kind: .movie), userDataUpdates: profile.userDataUpdates)

        await profile.setWatched(true, card.item)

        #expect(!card.isWatched)
        #expect(profile.watchedMarks == 0)
    }

    @Test func markingAShowWatchedMarksItsEpisodesAndItsCardFollows() async throws {
        let stick = MockJellyfinServer.Item(name: "Stick", type: "Series")
        let mock = MockJellyfinServer(items: [
            stick,
            episode(1, of: stick, played: true, lastPlayed: 100),
            episode(2, of: stick),
            episode(3, of: stick),
        ])
        let profile = try await signedIn(to: mock)
        let card = MediaCardViewModel(item: MediaItem(id: stick.id, name: "Stick", kind: .series), userDataUpdates: profile.userDataUpdates)
        profile.prepareDetails(for: card)
        await waitUntil { card.detailInfo.episodeLead != nil }
        #expect(card.detailInfo.episodeLead == "S1, E2 · Episode 2")

        await profile.setWatched(true, card.item)

        #expect(card.isWatched)
        let watched = mock.items.filter { $0.type == "Episode" }.map(\.isPlayed)
        #expect(watched == [true, true, true])
        // Every episode watched: Play starts the show over from its first.
        let next = try #require(await profile.nextEpisode(ofShow: card.item))
        #expect(next.episode.name == "Episode 1")

        await profile.setWatched(false, card.item)

        #expect(!card.isWatched)
        let unwatched = mock.items.filter { $0.type == "Episode" }.map(\.isPlayed)
        #expect(unwatched == [false, false, false])
    }

    @Test func nothingBeyondTheServerCanBeMarked() async throws {
        let mock = MockJellyfinServer(items: [])
        let profile = try await signedIn(to: mock)
        let suggestion = MediaItem(id: "seerr-movie-3", name: "Contact", kind: .movie, tmdbID: 3, isOnServer: false)
        let card = MediaCardViewModel(item: suggestion)

        await profile.setWatched(true, suggestion)

        #expect(!card.canMarkWatched)
        #expect(mock.marksWatched.isEmpty)
        #expect(!MediaCardViewModel(item: MediaItem(id: "c", name: "Collection", kind: .boxSet)).canMarkWatched)
    }
}
