import Foundation
import PortfolioShared
import PortfolioSharedJellyfinClient
import PortfolioSharedTestSupport
import SwiftUI
import Testing

@testable import PortfolioSharedUI

/// Home, against a mock Jellyfin server.
@MainActor
struct HomeViewModelTests {
    let client = JellyfinServerClient.mocked
    let movies = MockJellyfinServer.Library(name: "Movies", collectionType: "movies")
    let shows = MockJellyfinServer.Library(name: "Shows", collectionType: "tvshows")

    func signIn(to mock: MockJellyfinServer) async throws -> UserSession {
        let server = try await client.validateServer(at: mock.url)
        return try await client.signIn(to: server, username: "alex", password: "hunter2")
    }

    /// Requests for Recently Added's banner: each library's latest items, dated.
    func bannerRequests(to mock: MockJellyfinServer) -> Int {
        mock.requests.count { $0.url?.path == "/Items/Latest" && $0.url?.query()?.contains("DateLastMediaAdded") == true }
    }

    func movie(_ name: String, watched: Int = 0, added: Date? = nil) -> MockJellyfinServer.Item {
        var item = MockJellyfinServer.Item(name: name, libraryID: movies.id)
        item.runtimeMinutes = 120
        item.watchedMinutes = watched
        item.dateAdded = added
        return item
    }

    /// A show added long ago whose newest episode was added on `episodeAdded`.
    func show(_ name: String, episodeAdded: Date) -> MockJellyfinServer.Item {
        var item = MockJellyfinServer.Item(name: name, type: "Series", libraryID: shows.id)
        item.dateAdded = day(0)
        item.dateLastMediaAdded = episodeAdded
        return item
    }

    func day(_ day: Int) -> Date {
        Date(timeIntervalSince1970: 1_800_000_000 + Double(day) * 86_400)
    }

    func episode(_ name: String, of show: String, season: Int, number: Int, watched: Int = 0, isNextUp: Bool = false) -> MockJellyfinServer.Item {
        var item = MockJellyfinServer.Item(name: name, type: "Episode", libraryID: shows.id)
        item.seriesName = show
        item.seriesID = "show-\(show)"
        item.seasonNumber = season
        item.episodeNumber = number
        item.runtimeMinutes = 50
        item.watchedMinutes = watched
        item.isNextUp = isNextUp
        return item
    }

    // MARK: The banner

    @Test func goesThroughTheSixNewestMoviesAndTheSixNewestShowsInTheBanner() async throws {
        // Movie 1 is the newest movie, Show 1 the show with the newest episode, and they alternate.
        let movies = (1...8).map { movie("Movie \($0)", added: day(20 - 2 * $0)) }
        let shows = (1...8).map { show("Show \($0)", episodeAdded: day(19 - 2 * $0)) }
        let mock = MockJellyfinServer(libraries: [self.movies, self.shows], items: movies + shows)
        let home = HomeViewModel(client: client, session: try await signIn(to: mock))

        await home.load()

        #expect(home.bannerItems.map(\.name) == (1...6).flatMap { ["Movie \($0)", "Show \($0)"] })
        #expect(bannerRequests(to: mock) == 2)
        #expect(home.message == nil)
        #expect(!home.isLoading)
    }

    @Test func makesUpTheBannerWithMoreMoviesWhereThereAreFewerShows() async throws {
        let movies = (1...14).map { movie("Movie \($0)", added: day(30 - $0)) }
        let shows = [show("Andor", episodeAdded: day(1)), show("Severance", episodeAdded: day(0))]
        let mock = MockJellyfinServer(libraries: [self.movies, self.shows], items: movies + shows)
        let home = HomeViewModel(client: client, session: try await signIn(to: mock))

        await home.load()

        #expect(home.bannerItems.map(\.name) == (1...10).map { "Movie \($0)" } + ["Andor", "Severance"])
    }

    @Test func leavesWhatsNotAMovieOrShowAndLibrariesLeftOutOfLatestOutOfTheBanner() async throws {
        let kids = MockJellyfinServer.Library(name: "Kids", collectionType: "movies")
        let concerts = MockJellyfinServer.Library(name: "Concerts", collectionType: "musicvideos")
        var bluey = movie("Bluey: The Movie", added: day(9))
        bluey.libraryID = kids.id
        let live = MockJellyfinServer.Item(name: "Live at Wembley", type: "MusicVideo", libraryID: concerts.id)
        let mock = MockJellyfinServer(
            libraries: [movies, kids, concerts],
            items: [bluey, live, movie("Arrival", added: day(1))],
            librariesLeftOutOfLatest: [kids.id]
        )
        let home = HomeViewModel(client: client, session: try await signIn(to: mock))

        await home.load()

        #expect(home.bannerItems.map(\.name) == ["Arrival"])
        #expect(bannerRequests(to: mock) == 1)
    }

    @Test func goesThroughTheCollectionTheProfileChoseInTheBanner() async throws {
        let pixar = MockJellyfinServer.Item(name: "Pixar", type: "BoxSet")
        var up = movie("Up")
        up.libraryID = pixar.id
        var coco = movie("Coco")
        coco.libraryID = pixar.id
        let mock = MockJellyfinServer(libraries: [movies], items: [movie("Arrival"), up, coco, pixar])
        let session = try await signIn(to: mock)
        let preferences = ProfilePreferences(profile: ProfileID(serverID: session.server.id, userID: session.user.id), defaults: .forTesting())
        preferences.hero = .collection(id: pixar.id, name: "Pixar")
        let home = HomeViewModel(client: client, session: session, preferences: preferences)

        await home.load()

        #expect(home.bannerItems.map(\.name) == ["Up", "Coco"])
        #expect(bannerRequests(to: mock) == 0)
    }

    @Test func titlesTheBannerByWhatItsItemsAre() async throws {
        let date = MockJellyfinServer.Item(name: "Date Night", type: "Playlist")
        var arrival = movie("Arrival")
        arrival.libraryID = date.id
        let mock = MockJellyfinServer(libraries: [movies], items: [movie("Dune"), arrival, date])
        let session = try await signIn(to: mock)
        let preferences = ProfilePreferences(profile: ProfileID(serverID: session.server.id, userID: session.user.id), defaults: .forTesting())
        let home = HomeViewModel(client: client, session: session, preferences: preferences)
        await home.load()
        #expect(home.bannerTitle == "Recently Added")

        preferences.hero = .playlist(id: date.id, name: "Date Night")
        #expect(home.bannerTitle == "Recently Added")
        await home.load()

        #expect(home.bannerTitle == "Date Night")
    }

    @Test func followsAChangeOfHeroWhenItLoadsAgain() async throws {
        let date = MockJellyfinServer.Item(name: "Date Night", type: "Playlist")
        var arrival = movie("Arrival")
        arrival.libraryID = date.id
        let mock = MockJellyfinServer(libraries: [movies], items: [movie("Dune"), arrival, date])
        let session = try await signIn(to: mock)
        let preferences = ProfilePreferences(profile: ProfileID(serverID: session.server.id, userID: session.user.id), defaults: .forTesting())
        let home = HomeViewModel(client: client, session: session, preferences: preferences)
        await home.load()
        #expect(home.bannerItems.first?.name == "Dune")

        preferences.hero = .playlist(id: date.id, name: "Date Night")
        await home.load()

        #expect(home.bannerItems.map(\.name) == ["Arrival"])
    }

    // MARK: Continue Watching

    @Test func continuesWithWhatsPartlyWatchedThenTheNextEpisodes() async throws {
        let mock = MockJellyfinServer(libraries: [movies, shows], items: [
            movie("Arrival", watched: 30),
            episode("The Bridge", of: "Andor", season: 1, number: 5, isNextUp: true),
            movie("Dune"),
        ])
        let home = HomeViewModel(client: client, session: try await signIn(to: mock))

        await home.load()

        let continueWatching = try #require(home.groups.first)
        #expect(continueWatching.title == "Continue Watching")
        #expect(continueWatching.style == .inProgress)
        #expect(continueWatching.items.map(\.name) == ["Arrival", "The Bridge"])
    }

    @Test func listsAShowOnceWhenAnEpisodeOfItIsPartlyWatched() async throws {
        let resumed = [MediaItem(id: "e4", name: "Four", kind: .episode, episode: EpisodeInfo(seriesID: "andor"))]
        let nextUp = [
            MediaItem(id: "e5", name: "Five", kind: .episode, episode: EpisodeInfo(seriesID: "andor")),
            MediaItem(id: "s2", name: "Pilot", kind: .episode, episode: EpisodeInfo(seriesID: "severance")),
            MediaItem(id: "e4", name: "Four", kind: .episode, episode: EpisodeInfo(seriesID: "andor")),
        ]

        let group = HomeViewModel.continueWatching(resume: resumed, nextUp: nextUp)

        #expect(group?.items.map(\.id) == ["e4", "s2"])
    }

    @Test func hasNoContinueWatchingRowWithNothingToContinue() {
        #expect(HomeViewModel.continueWatching(resume: [], nextUp: []) == nil)
    }

    // MARK: Latest

    @Test func showsTheLatestOfEachLibraryInTheUsersOrder() async throws {
        let mock = MockJellyfinServer(libraries: [shows, movies], items: [
            movie("Dune"),
            MockJellyfinServer.Item(name: "Severance", type: "Series", libraryID: shows.id),
            movie("Arrival"),
        ])
        let home = HomeViewModel(client: client, session: try await signIn(to: mock))

        await home.load()

        #expect(home.groups.map(\.title) == ["Latest Shows", "Latest Movies"])
        #expect(home.groups.last?.items.map(\.name) == ["Dune", "Arrival"])
        #expect(home.groups.allSatisfy { $0.style == .posters })
    }

    @Test func leavesOutTheLibrariesTheUserLeftOutOfTheirLatest() async throws {
        let mock = MockJellyfinServer(
            libraries: [movies, shows],
            items: [movie("Dune"), MockJellyfinServer.Item(name: "Severance", type: "Series", libraryID: shows.id)],
            librariesLeftOutOfLatest: [shows.id]
        )
        let home = HomeViewModel(client: client, session: try await signIn(to: mock))

        await home.load()

        #expect(home.groups.map(\.title) == ["Latest Movies"])
    }

    @Test func leavesOutLibrariesWithNothingInThem() async throws {
        let mock = MockJellyfinServer(libraries: [movies, shows], items: [movie("Dune")])
        let home = HomeViewModel(client: client, session: try await signIn(to: mock))

        await home.load()

        #expect(home.groups.map(\.title) == ["Latest Movies"])
    }

    @Test(arguments: [Library.Kind.collections, .playlists, .liveTV])
    func hasNoLatestRowForLibrariesWhoseItemsArentAddedAsSuch(_ kind: Library.Kind) {
        #expect(!HomeViewModel.hasLatestItems(kind))
    }

    @Test func putsContinueWatchingFirst() async throws {
        let mock = MockJellyfinServer(libraries: [movies], items: [movie("Arrival", watched: 30), movie("Dune")])
        let home = HomeViewModel(client: client, session: try await signIn(to: mock))

        await home.load()

        #expect(home.groups.map(\.title) == ["Continue Watching", "Latest Movies"])
    }

    // MARK: Recommendations

    /// When the most recent of the movies watched below was played.
    let lastNight = Date(timeIntervalSince1970: 1_780_000_000)

    /// A movie the user watched to the end `daysBefore` last night.
    func watchedMovie(_ name: String, genres: [String] = [], daysBefore: Double = 0, people: [MockJellyfinServer.Person] = []) -> MockJellyfinServer.Item {
        var item = movie(name)
        item.genres = genres
        item.people = people
        item.isPlayed = true
        item.playCount = 1
        item.lastPlayed = lastNight.addingTimeInterval(-daysBefore * 24 * 60 * 60)
        return item
    }

    func unwatchedMovie(_ name: String, genres: [String] = [], people: [MockJellyfinServer.Person] = [], rating: Double? = nil) -> MockJellyfinServer.Item {
        var item = movie(name)
        item.genres = genres
        item.people = people
        item.communityRating = rating
        return item
    }

    /// `count` movies the user hasn't watched, named "`name` 1" and on, each rated a little less than the
    /// last, from 7.0.
    func unwatchedMovies(_ name: String, count: Int, genres: [String] = [], people: [MockJellyfinServer.Person] = []) -> [MockJellyfinServer.Item] {
        (1...count).map { unwatchedMovie("\(name) \($0)", genres: genres, people: people, rating: 7 - Double($0) / 10) }
    }

    func names(_ items: [MockJellyfinServer.Item]) -> [String] {
        items.map(\.name)
    }

    /// Requests for the movies Tailored for You picks from: those with the people or in the genres that
    /// count most with the profile.
    func tailoringRequests(to mock: MockJellyfinServer) -> Int {
        mock.requests.count { request in
            let names = request.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }?.queryItems?.map(\.name) ?? []
            return request.url?.path == "/Items" && !names.contains("personTypes") && (names.contains("personIds") || names.contains("genres"))
        }
    }

    @Test func showsRecommendationsAfterContinueWatchingAndBeforeTheLatest() async throws {
        let similar = unwatchedMovies("Space", count: 6, genres: ["Science Fiction"])
        var arrival = watchedMovie("Arrival", genres: ["Science Fiction"])
        arrival.similar = similar.map(\.id)
        let mock = MockJellyfinServer(libraries: [movies], items: [movie("Heat", watched: 30)] + similar + [arrival])
        let home = HomeViewModel(client: client, session: try await signIn(to: mock))

        await home.load()
        await home.goDownToTheLastRow()

        // Every row after Tailored for You has its six movies. The Latest row, which shows with one, goes
        // next without them; the others, which would be left with none, go in as they are once nothing
        // else can, sharing fewest first.
        #expect(home.groups.map(\.title) == [
            "Continue Watching", "We Think You'll Love These", "Latest Movies", "Because You Watched Arrival", "Science Fiction Movies",
        ])
        #expect(home.groups[1].id == HomeViewModel.tailoredForYouID)
        #expect(Set(home.groups[2].items.map(\.id)).isDisjoint(with: home.groups[1].items.map(\.id)))
        #expect(!home.groups[2].items.isEmpty)
        #expect(home.groups[3].items.map(\.name) == names(similar))
        #expect(home.groups[1...2].allSatisfy { $0.style == .posters })
    }

    @Test func showsARowForEachRecommendationInTheServersOrder() async throws {
        let director = MockJellyfinServer.Person(name: "Denis Villeneuve", type: "Director")
        let likeArrival = unwatchedMovies("Like Arrival", count: 6)
        let likeDune = unwatchedMovies("Like Dune", count: 6)
        let directed = unwatchedMovies("Directed", count: 6, people: [director])
        var arrival = watchedMovie("Arrival", people: [director])
        arrival.similar = likeArrival.map(\.id)
        var dune = movie("Dune")
        dune.isFavorite = true
        dune.similar = likeDune.map(\.id)
        let mock = MockJellyfinServer(libraries: [movies], items: [arrival, dune] + likeArrival + likeDune + directed)
        let home = HomeViewModel(client: client, session: try await signIn(to: mock))

        await home.load()

        let recommended = home.groups.filter { $0.id.hasPrefix("recommendation-") }
        #expect(recommended.map(\.title) == ["Because You Watched Arrival", "Because You Liked Dune", "Directed by Denis Villeneuve"])
        // Without Arrival, which they've watched.
        #expect(recommended.last?.items.map(\.name) == names(directed))
    }

    @Test func asksForFewRecommendationsOfMoreMoviesThanARowShows() async throws {
        let mock = MockJellyfinServer(libraries: [movies], items: [movie("Arrival")])
        let home = HomeViewModel(client: client, session: try await signIn(to: mock))

        await home.load()

        let requests = mock.requests.filter { $0.url?.path == "/Movies/Recommendations" }
        let queries = requests.compactMap { $0.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }?.queryItems }
        // The first few for the first rows, and all of them for the rest.
        #expect(Set(queries.compactMap { $0.first { $0.name == "categoryLimit" }?.value }) == [
            "\(HomeViewModel.leadingRecommendationCount)", "\(HomeViewModel.recommendationCount)",
        ])
        #expect(queries.allSatisfy { $0.contains(URLQueryItem(name: "itemLimit", value: "\(HomeViewModel.recommendedMoviesAsked)")) })
        #expect(HomeViewModel.recommendedMoviesAsked > HomeViewModel.recommendedMovieCount)
    }

    @Test func fillsARecommendationsRowPastTheMoviesWatched() async throws {
        var similar = unwatchedMovies("Like Arrival", count: 25)
        for index in 0..<3 {
            similar[index].isPlayed = true
        }
        var arrival = watchedMovie("Arrival")
        arrival.similar = similar.map(\.id)
        let mock = MockJellyfinServer(libraries: [movies], items: [arrival] + similar)
        let home = HomeViewModel(client: client, session: try await signIn(to: mock))

        await home.load()

        let watched = try #require(home.groups.first { $0.title == "Because You Watched Arrival" })
        #expect(watched.items.map(\.name) == names(Array(similar[3..<18])))
        #expect(watched.items.count == HomeViewModel.recommendedMovieCount)
    }

    @Test func leavesOutRecommendationsOfFewerThanSixMovies() async throws {
        let likeArrival = unwatchedMovies("Like Arrival", count: 5)
        let likeDune = unwatchedMovies("Like Dune", count: 6)
        var arrival = watchedMovie("Arrival")
        arrival.similar = likeArrival.map(\.id)
        var dune = movie("Dune")
        dune.isFavorite = true
        dune.similar = likeDune.map(\.id)
        let mock = MockJellyfinServer(libraries: [movies], items: [arrival, dune] + likeArrival + likeDune)
        let home = HomeViewModel(client: client, session: try await signIn(to: mock))

        await home.load()

        // Dune is a favorite, so Your Favorites follows the Latest rows, but Latest Movies has the movies
        // like Dune, and Dune, so it waits, and goes in once nothing more is to come.
        #expect(home.groups.map(\.title) == ["Because You Liked Dune", "Your Favorites", "Latest Movies"])
    }

    @Test func showsARecommendationOnlyWithSixMoviesTheProfileHasntWatched() {
        let movies = (1...7).map { MediaItem(id: "m\($0)", name: "Movie \($0)", kind: .movie) }
        let watched = MediaItem(id: "w", name: "Watched", kind: .movie, userData: UserData(isPlayed: true))
        let reason = Recommendation.Reason.watched(movieID: "arrival", name: "Arrival")

        #expect(HomeViewModel.minimumRowCount == 6)
        #expect(HomeViewModel.recommendationRow(Recommendation(reason: reason, items: Array(movies.prefix(5)))) == nil)
        #expect(HomeViewModel.recommendationRow(Recommendation(reason: reason, items: Array(movies.prefix(6))))?.items.count == 6)
        // Five left once the one watched is left out.
        #expect(HomeViewModel.recommendationRow(Recommendation(reason: reason, items: [watched] + movies.prefix(5))) == nil)
        #expect(HomeViewModel.recommendationRow(Recommendation(reason: reason, items: [watched] + movies))?.items == movies)
    }

    @Test(arguments: [
        (Recommendation.Reason.watched(movieID: "arrival", name: "Arrival"), "Because You Watched Arrival"),
        (.liked(movieID: nil, name: "Dune"), "Because You Liked Dune"),
        (.directedBy(name: "Greta Gerwig"), "Directed by Greta Gerwig"),
        (.starring(name: "Amy Adams"), "Starring Amy Adams"),
    ])
    func titlesEachRecommendationForWhyItsRecommended(_ reason: Recommendation.Reason, _ title: String) {
        #expect(HomeViewModel.title(for: reason) == title)
    }

    @Test func tailorsARowOfUnwatchedMoviesSharingWhatWasWatchedRecently() async throws {
        let director = MockJellyfinServer.Person(name: "Denis Villeneuve", type: "Director")
        let mock = MockJellyfinServer(libraries: [movies], items: [
            watchedMovie("Arrival", genres: ["Science Fiction"], people: [director]),
            watchedMovie("Notting Hill", genres: ["Romance"], daysBefore: 365),
            unwatchedMovie("Love Actually", genres: ["Romance"]),
            unwatchedMovie("Prisoners", genres: ["Thriller"], people: [director], rating: 8.1),
            unwatchedMovie("Heat", genres: ["Crime"]),
            unwatchedMovie("Interstellar", genres: ["Science Fiction"], rating: 8.7),
            unwatchedMovie("Moon", genres: ["Science Fiction"], rating: 7.9),
            unwatchedMovie("Gravity", genres: ["Science Fiction"], rating: 7.7),
            unwatchedMovie("Contact", genres: ["Science Fiction"], rating: 7.5),
        ])
        let home = HomeViewModel(client: client, session: try await signIn(to: mock))

        await home.load()

        let tailored = try #require(home.groups.first { $0.id == HomeViewModel.tailoredForYouID })
        // The genre and the director of the most recent count most, the same, so the better rated goes
        // first; what shares nothing is left out.
        #expect(tailored.items.map(\.name) == ["Interstellar", "Prisoners", "Moon", "Gravity", "Contact", "Love Actually"])
    }

    @Test func leavesOutTailoredForYouWithFewerThanSixMovies() async throws {
        let mock = MockJellyfinServer(libraries: [movies], items: [watchedMovie("Arrival", genres: ["Science Fiction"])]
            + unwatchedMovies("Space", count: 5, genres: ["Science Fiction"]))
        let home = HomeViewModel(client: client, session: try await signIn(to: mock))

        await home.load()

        #expect(home.groups.map(\.title) == ["Latest Movies"])
    }

    @Test func hasNoTailoredRowWithoutAnythingWatched() async throws {
        let mock = MockJellyfinServer(libraries: [movies], items: [movie("Arrival"), movie("Dune")])
        let home = HomeViewModel(client: client, session: try await signIn(to: mock))

        await home.load()

        #expect(!home.groups.contains { $0.id == HomeViewModel.tailoredForYouID })
        #expect(tailoringRequests(to: mock) == 0)
    }

    @Test func picksTailoredForYouAgainOnlyOnceSomethingElseIsWatched() async throws {
        let others = unwatchedMovies("Space", count: 6, genres: ["Science Fiction"])
        let mock = MockJellyfinServer(libraries: [movies], items: [
            watchedMovie("Arrival", genres: ["Science Fiction"]),
            unwatchedMovie("Interstellar", genres: ["Science Fiction"], rating: 8.7),
        ] + others)
        let home = HomeViewModel(client: client, session: try await signIn(to: mock))
        await home.load()
        let picks = tailoringRequests(to: mock)
        let rows = home.groups

        await home.load()

        #expect(tailoringRequests(to: mock) == picks)
        #expect(home.groups == rows)

        // Watched somewhere since.
        let interstellar = try #require(mock.items.firstIndex { $0.name == "Interstellar" })
        mock.items[interstellar].isPlayed = true
        mock.items[interstellar].lastPlayed = lastNight.addingTimeInterval(60 * 60)
        await home.load()

        #expect(tailoringRequests(to: mock) > picks)
        #expect(home.groups.first { $0.id == HomeViewModel.tailoredForYouID }?.items.map(\.name) == names(others))
    }

    @Test func picksTailoredForYouAgainAfterAWhile() async throws {
        let others = unwatchedMovies("Space", count: 6, genres: ["Science Fiction"])
        let mock = MockJellyfinServer(libraries: [movies], items: [watchedMovie("Arrival", genres: ["Science Fiction"])] + others)
        let home = HomeViewModel(client: client, session: try await signIn(to: mock), tailoringRefreshAfter: .zero)
        await home.load()
        let picks = tailoringRequests(to: mock)

        // Added since.
        mock.items.insert(unwatchedMovie("Contact", genres: ["Science Fiction"], rating: 9), at: 0)
        await home.load()

        #expect(tailoringRequests(to: mock) > picks)
        #expect(home.groups.first { $0.id == HomeViewModel.tailoredForYouID }?.items.map(\.name) == ["Contact"] + names(others))
    }

    @Test func leavesOutOfTailoredForYouWhatsBeenStartedSince() {
        let started = MediaItem(id: "interstellar", name: "Interstellar", kind: .movie)
        let continueWatching = RelatedMediaGroup(id: HomeViewModel.continueWatchingID, title: "Continue Watching", items: [started])
        let others = (1...6).map { MediaItem(id: "m\($0)", name: "Movie \($0)", kind: .movie) }

        #expect(HomeViewModel.tailoredForYou([started] + others, leavingOut: continueWatching)?.items == others)
        // Five left once the one started is left out.
        #expect(HomeViewModel.tailoredForYou([started] + others.prefix(5), leavingOut: continueWatching) == nil)
        #expect(HomeViewModel.tailoredForYou(Array(others.prefix(5)), leavingOut: nil) == nil)
        #expect(HomeViewModel.tailoredForYou([], leavingOut: nil) == nil)
    }

    // MARK: Loading ahead of focus

    /// Libraries "Library 1" and on, each with a movie of its own, the newest in the last.
    func librariesEachWithAMovie(_ count: Int) -> (libraries: [MockJellyfinServer.Library], items: [MockJellyfinServer.Item]) {
        let libraries = (1...count).map { MockJellyfinServer.Library(name: "Library \($0)", collectionType: "movies") }
        let items = libraries.reversed().map { MockJellyfinServer.Item(name: "Newest in \($0.name)", libraryID: $0.id) }
        return (libraries, items)
    }

    func latestTitles(_ range: ClosedRange<Int>) -> [String] {
        range.map { "Latest Library \($0)" }
    }

    /// Requests for a library's latest items, for its Latest row.
    func latestRequests(to mock: MockJellyfinServer) -> Int {
        mock.requests.count {
            $0.url?.path == "/Items/Latest" && $0.url?.query()?.contains("parentId") == true
                && $0.url?.query()?.contains("DateLastMediaAdded") != true
        }
    }

    /// Waits for `condition`, for far longer than the mock server takes to answer.
    func waitUntil(_ condition: () -> Bool) async {
        for _ in 0..<500 where !condition() {
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    @Test func showsTheBannerAndContinueWatchingBeforeTheRowsBelow() async throws {
        let similar = unwatchedMovies("Like Arrival", count: 6)
        var arrival = watchedMovie("Arrival")
        arrival.similar = similar.map(\.id)
        let mock = MockJellyfinServer(libraries: [movies], items: [movie("Heat", watched: 30), arrival] + similar)
        let home = HomeViewModel(client: client, session: try await signIn(to: mock))
        mock.hold("/Movies/Recommendations")

        let loading = Task { await home.load() }
        await waitUntil { !home.bannerItems.isEmpty }

        #expect(home.groups.map(\.title) == ["Continue Watching"])
        #expect(!home.isLoading)
        // What comes after the recommendations, which are still on their way, waits for them.
        mock.release("/Movies/Recommendations")
        await loading.value
        #expect(home.groups.map(\.title) == ["Continue Watching", "Because You Watched Arrival", "Latest Movies"])
    }

    @Test func loadsRowsAheadOfTheRowFocusIsIn() async throws {
        let (libraries, items) = librariesEachWithAMovie(8)
        let mock = MockJellyfinServer(libraries: libraries, items: items)
        let home = HomeViewModel(client: client, session: try await signIn(to: mock))

        // Before focus comes into the rows, as many past the first, so the first moves never wait. Every
        // row loads to be ranked, fewer than a group, but only those show.
        await home.load()
        try #require(home.groups.map(\.title) == latestTitles(1...(HomeViewModel.rowsAhead + 1)))
        #expect(latestRequests(to: mock) == 8)

        await home.focusEntered(row: home.groups[1].id)
        try #require(home.groups.map(\.title) == latestTitles(1...5))

        await home.focusEntered(row: home.groups[4].id)
        #expect(home.groups.map(\.title) == latestTitles(1...8))

        // Back up, nothing more to load.
        await home.focusEntered(row: home.groups[0].id)
        #expect(latestRequests(to: mock) == 8)
    }

    @Test func ranksTheNextGroupOfRowsAsFocusNearsTheEndOfTheLast() async throws {
        let size = HomeViewModel.rankingGroupSize
        let (libraries, items) = librariesEachWithAMovie(size + 8)
        let mock = MockJellyfinServer(libraries: libraries, items: items)
        let home = HomeViewModel(client: client, session: try await signIn(to: mock))

        // The first group loads to be ranked, but only the rows focus goes to next show.
        await home.load()
        #expect(latestRequests(to: mock) == size)
        #expect(home.groups.count == HomeViewModel.rowsAhead + 1)

        // Down the rows, until fewer than `groupLead` of those ranked are left past those showing.
        let gathersFrom = size - HomeViewModel.groupLead - HomeViewModel.rowsAhead
        for row in 0..<gathersFrom { await home.focusEntered(row: home.groups[row].id) }
        #expect(latestRequests(to: mock) == size)
        await home.focusEntered(row: home.groups[gathersFrom].id)
        #expect(latestRequests(to: mock) == size + 8)

        await home.goDownToTheLastRow()
        #expect(home.groups.map(\.title) == latestTitles(1...(size + 8)))
    }

    @Test func goesOnPastSourcesWithNothingToShow() async throws {
        let (libraries, items) = librariesEachWithAMovie(4)
        // Nothing watched: no Tailored for You or recommendations, which leaves the Latest rows to load.
        let mock = MockJellyfinServer(libraries: libraries, items: items)
        let home = HomeViewModel(client: client, session: try await signIn(to: mock))

        await home.load()

        #expect(home.groups.map(\.title) == latestTitles(1...4))
    }

    @Test func addsRowsAfterTheOthersInOrderWhateverLoadsFirst() async throws {
        let similar = unwatchedMovies("Like Arrival", count: 6)
        var arrival = watchedMovie("Arrival")
        arrival.similar = similar.map(\.id)
        let mock = MockJellyfinServer(libraries: [movies], items: [arrival] + similar)
        let home = HomeViewModel(client: client, session: try await signIn(to: mock))
        mock.hold("/Movies/Recommendations")

        let loading = Task { await home.load() }
        await waitUntil { latestRequests(to: mock) > 0 }
        try await Task.sleep(for: .milliseconds(100))

        // The latest movies have loaded, but wait for the recommendations before them.
        #expect(home.groups.isEmpty)
        #expect(!home.bannerItems.isEmpty)
        mock.release("/Movies/Recommendations")
        await loading.value

        #expect(home.groups.map(\.title) == ["Because You Watched Arrival", "Latest Movies"])
    }

    @Test func loadsTheRowsItHadAgainTogether() async throws {
        let (libraries, items) = librariesEachWithAMovie(8)
        let mock = MockJellyfinServer(libraries: libraries, items: items)
        let home = HomeViewModel(client: client, session: try await signIn(to: mock))
        await home.load()
        await home.goDownToTheLastRow()
        let rows = home.groups
        let requests = latestRequests(to: mock)
        #expect(rows.count == 8)

        await home.load()

        // As many as it had, every one asked again, and nothing replaced.
        #expect(home.groups == rows)
        #expect(latestRequests(to: mock) == requests + 8)

        // Added to the last library since: its row is brought up to date in place.
        mock.items.insert(MockJellyfinServer.Item(name: "Added", libraryID: libraries[7].id), at: 0)
        await home.load()

        #expect(home.groups.map(\.title) == latestTitles(1...8))
        #expect(home.groups.last?.items.map(\.name) == ["Added", "Newest in Library 8"])
    }

    @Test func keepsTheRowsOnScreenWhereTheyAreAsItLoadsAgain() async throws {
        let (libraries, items) = librariesEachWithAMovie(8)
        let mock = MockJellyfinServer(libraries: libraries, items: items)
        let home = HomeViewModel(client: client, session: try await signIn(to: mock))
        await home.load()
        // Focus in the fourth row: it and the two after it are on screen, and those above it.
        for row in 0...3 { await home.focusEntered(row: home.groups[row].id) }
        // Since: the first library has something new, and the second nothing left to show.
        mock.items.insert(MockJellyfinServer.Item(name: "Added", libraryID: libraries[0].id), at: 0)
        mock.items.removeAll { $0.name == "Newest in Library 2" }

        await home.load()

        // Nothing on screen moved: the first row is up to date in place, and the second stays as it was
        // until Home loads again at its top. Rows below follow as they loaded.
        #expect(home.groups.map(\.title) == latestTitles(1...8))
        #expect(home.groups[0].items.map(\.name) == ["Added", "Newest in Library 1"])
        #expect(home.groups[1].items.map(\.name) == ["Newest in Library 2"])

        home.focusEnteredBanner()
        await home.load()

        // At the top, the rows are as they loaded.
        #expect(home.groups.map(\.title) == latestTitles(1...1) + latestTitles(3...8))
    }

    @Test func rowsLoadedAgainKeepTheirPlacesOnlyThroughThoseOnScreen() {
        func row(_ id: String, _ items: [String] = []) -> RelatedMediaGroup {
            RelatedMediaGroup(id: id, title: id, items: items.map { MediaItem(id: $0, name: $0, kind: .movie) })
        }
        let showing = [row("a", ["1"]), row("b"), row("c"), row("d"), row("e")]
        // b has gone, a has changed, and a new row x comes first.
        let loaded = [row("x"), row("a", ["2"]), row("c"), row("d"), row("e"), row("f")]

        let kept = HomeViewModel.rows(loaded, keepingPlacesOf: showing, through: 2)
        #expect(kept.map(\.id) == ["a", "b", "c", "x", "d", "e", "f"])
        #expect(kept[0].items.map(\.id) == ["2"])

        #expect(HomeViewModel.rows(loaded, keepingPlacesOf: showing, through: nil) == loaded)
    }

    @Test func keepsWhatsShowingWhileItLoadsAgain() async throws {
        let (libraries, items) = librariesEachWithAMovie(8)
        let mock = MockJellyfinServer(libraries: libraries, items: items)
        let home = HomeViewModel(client: client, session: try await signIn(to: mock))
        await home.load()
        await home.goDownToTheLastRow()
        let rows = home.groups
        mock.items.insert(MockJellyfinServer.Item(name: "Added", libraryID: libraries[0].id), at: 0)
        mock.hold("/Items/Latest")

        let loading = Task { await home.load() }
        await waitUntil { mock.requests.count { $0.url?.path == "/UserItems/Resume" } > 1 }
        try await Task.sleep(for: .milliseconds(100))

        #expect(home.groups == rows)
        mock.release("/Items/Latest")
        await loading.value
        #expect(home.groups.count == rows.count)
        #expect(home.groups.first?.items.map(\.name) == ["Added", "Newest in Library 1"])
    }

    @Test func holdsRowsAddedWhileSomethingIsOpenOverHome() async throws {
        let (libraries, items) = librariesEachWithAMovie(8)
        let mock = MockJellyfinServer(libraries: libraries, items: items)
        let home = HomeViewModel(client: client, session: try await signIn(to: mock))
        await home.load()
        try #require(home.groups.count == 4)

        // A row is open, say.
        home.holdsRows = true
        await home.focusEntered(row: home.groups[3].id)

        #expect(home.groups.map(\.title) == latestTitles(1...4))

        home.holdsRows = false

        #expect(home.groups.map(\.title) == latestTitles(1...7))
    }

    @Test func loadsAgainWhenShownWhileLoadingRowsAhead() async throws {
        // More than a group, so Home gathers the next as focus nears the end of the first.
        let (libraries, items) = librariesEachWithAMovie(HomeViewModel.rankingGroupSize + 8)
        let mock = MockJellyfinServer(libraries: libraries, items: items)
        let home = HomeViewModel(client: client, session: try await signIn(to: mock))
        await home.load()
        let gathersFrom = HomeViewModel.rankingGroupSize - HomeViewModel.groupLead - HomeViewModel.rowsAhead
        for row in 0..<gathersFrom { await home.focusEntered(row: home.groups[row].id) }
        #expect(latestRequests(to: mock) == HomeViewModel.rankingGroupSize)
        mock.hold("/Items/Latest")
        let loadingAhead = Task { await home.focusEntered(row: home.groups[gathersFrom].id) }
        await waitUntil { mock.heldRequests(for: "/Items/Latest") > 0 }
        try #require(mock.heldRequests(for: "/Items/Latest") > 0)

        // Shown again meanwhile, with something added.
        mock.items.insert(MockJellyfinServer.Item(name: "Added", libraryID: libraries[0].id), at: 0)
        let loading = Task { await home.load() }
        try await Task.sleep(for: .milliseconds(100))
        mock.release("/Items/Latest")
        await loadingAhead.value
        await loading.value

        #expect(home.groups.map(\.title) == latestTitles(1...(gathersFrom + HomeViewModel.rowsAhead + 1)))
        #expect(home.groups.first?.items.map(\.name) == ["Added", "Newest in Library 1"])
    }

    // MARK: Loading again

    @Test func drawsArtworkFromTheProfilesServer() async throws {
        let mock = MockJellyfinServer()
        let session = try await signIn(to: mock)

        let home = HomeViewModel(client: client, session: session)

        #expect((home.images as? JellyfinImageResolver)?.server == session.server)
    }

    @Test func loadsAgainEachTimeItShowsAndPicksUpWhatsNew() async throws {
        let mock = MockJellyfinServer(libraries: [movies], items: [movie("Arrival")])
        let home = HomeViewModel(client: client, session: try await signIn(to: mock))
        await home.load()

        mock.items.insert(movie("Dune"), at: 0)
        await home.load()

        #expect(bannerRequests(to: mock) == 2)
        #expect(home.bannerItems.map(\.name) == ["Dune", "Arrival"])
        #expect(home.groups.first?.items.map(\.name) == ["Dune", "Arrival"])
    }

    @Test func keepsItsRowsWhenNothingChanged() async throws {
        let mock = MockJellyfinServer(libraries: [movies], items: [movie("Arrival")])
        let home = HomeViewModel(client: client, session: try await signIn(to: mock))
        await home.load()
        let rows = home.groups

        await home.load()

        #expect(home.groups == rows)
        #expect(home.message == nil)
    }

    @Test func keepsShowingItsRowsWhileLoadingAgain() async throws {
        let mock = MockJellyfinServer(libraries: [movies], items: [movie("Arrival")])
        let home = HomeViewModel(client: client, session: try await signIn(to: mock))
        await home.load()

        let again = Task { await home.load() }
        await Task.yield()

        #expect(!home.isLoading)
        #expect(!home.groups.isEmpty)
        await again.value
    }

    @Test func keepsItsRowsWhenItCannotBringThemUpToDate() async throws {
        let mock = MockJellyfinServer(name: "Living Room", libraries: [movies], items: [movie("Arrival")])
        let home = HomeViewModel(client: client, session: try await signIn(to: mock))
        await home.load()
        mock.revokeAllSessions()

        await home.load()

        #expect(home.bannerItems.map(\.name) == ["Arrival"])
        #expect(home.groups.first?.items.map(\.name) == ["Arrival"])
        #expect(home.message == "Living Room no longer accepts this sign-in. Switch profiles to sign in again.")
    }

    @Test func keepsLoadingWhenTheViewThatAskedGoesAway() async throws {
        let mock = MockJellyfinServer(libraries: [movies], items: [movie("Arrival")])
        let home = HomeViewModel(client: client, session: try await signIn(to: mock))

        // SwiftUI cancels a view's task when it replaces the view, and the new one asks again.
        let replacedView = Task { await home.load() }
        await Task.yield()
        replacedView.cancel()
        await home.load()

        #expect(home.bannerItems.map(\.name) == ["Arrival"])
        #expect(home.message == nil)
        #expect(bannerRequests(to: mock) == 1)
    }

    // MARK: Coming back to the app

    /// The app going to the background and coming back, as Home's scene says it.
    func goToTheBackgroundAndBack(_ home: HomeViewModel, isShowing: Bool = true) async {
        for phase in [ScenePhase.inactive, .background, .inactive, .active] {
            await home.scenePhaseChanged(to: phase, isShowing: isShowing)
        }
    }

    @Test func loadsAgainComingBackFromTheBackground() async throws {
        let mock = MockJellyfinServer(libraries: [movies], items: [movie("Arrival")])
        let home = HomeViewModel(client: client, session: try await signIn(to: mock))
        await home.load()

        // Watched somewhere else meanwhile, and something new added.
        mock.items[0].watchedMinutes = 30
        mock.items.insert(movie("Dune"), at: 0)
        await goToTheBackgroundAndBack(home)

        #expect(bannerRequests(to: mock) == 2)
        #expect(home.bannerItems.map(\.name) == ["Dune", "Arrival"])
        #expect(home.groups.first?.title == "Continue Watching")
        #expect(home.groups.first?.items.map(\.name) == ["Arrival"])
    }

    @Test func doesNotLoadAgainAfterAMomentsInterruption() async throws {
        let mock = MockJellyfinServer(libraries: [movies], items: [movie("Arrival")])
        let home = HomeViewModel(client: client, session: try await signIn(to: mock))
        await home.load()

        // As a system alert, or the volume showing, makes the app inactive for a moment.
        await home.scenePhaseChanged(to: .inactive, isShowing: true)
        await home.scenePhaseChanged(to: .active, isShowing: true)

        #expect(bannerRequests(to: mock) == 1)
    }

    @Test func leavesLoadingToBeingShownWhenItIsntShowing() async throws {
        let mock = MockJellyfinServer(libraries: [movies], items: [movie("Arrival")])
        let home = HomeViewModel(client: client, session: try await signIn(to: mock))
        await home.load()

        await goToTheBackgroundAndBack(home, isShowing: false)

        #expect(bannerRequests(to: mock) == 1)
    }

    @Test func showsWhatLoadedOnceNothingIsOpenOverIt() async throws {
        let mock = MockJellyfinServer(libraries: [movies], items: [movie("Arrival")])
        let home = HomeViewModel(client: client, session: try await signIn(to: mock))
        await home.load()
        let rows = home.groups

        // A row is open, say, or the player is up.
        home.holdsRows = true
        mock.items.insert(movie("Dune"), at: 0)
        await goToTheBackgroundAndBack(home)

        #expect(home.groups == rows)
        #expect(home.bannerItems.map(\.name) == ["Arrival"])

        home.holdsRows = false

        #expect(home.bannerItems.map(\.name) == ["Dune", "Arrival"])
        #expect(home.groups.first?.items.map(\.name) == ["Dune", "Arrival"])
    }

    @Test func showsItsFirstRowsWhateverIsOpen() async throws {
        let mock = MockJellyfinServer(libraries: [movies], items: [movie("Arrival")])
        let home = HomeViewModel(client: client, session: try await signIn(to: mock))

        // Nothing showing yet, nothing can be open in it.
        home.holdsRows = true
        await home.load()

        #expect(home.bannerItems.map(\.name) == ["Arrival"])
    }

    // MARK: Messages

    @Test func saysWhenNothingHasBeenAddedYet() async throws {
        let mock = MockJellyfinServer(items: [])
        let home = HomeViewModel(client: client, session: try await signIn(to: mock))

        await home.load()

        #expect(home.bannerItems.isEmpty)
        #expect(home.groups.isEmpty)
        #expect(home.message == "Nothing has been added to your libraries yet.")
        #expect(!home.canRetry)
    }

    @Test func explainsAServerItCannotReach() async {
        let home = HomeViewModel(client: client, session: .sample(server: ServerInfo(
            id: "gone",
            name: "Living Room",
            version: "10.11.2",
            url: MockJellyfinServer.uniqueURL()
        )))

        await home.load()

        #expect(home.groups.isEmpty)
        #expect(home.message == "Couldn't reach Living Room. Check that it's still running, and try again.")
        #expect(home.canRetry)
    }

    @Test func explainsASignInTheServerNoLongerAccepts() async throws {
        let mock = MockJellyfinServer(name: "Living Room")
        let home = HomeViewModel(client: client, session: try await signIn(to: mock))
        mock.revokeAllSessions()

        await home.load()

        #expect(home.message == "Living Room no longer accepts this sign-in. Switch profiles to sign in again.")
    }

    @Test func triesAgainAfterAFailure() async {
        let mock = MockJellyfinServer(name: "Living Room", behavior: .failing(status: 500))
        let home = HomeViewModel(client: client, session: .sample(server: ServerInfo(id: "s", name: "Living Room", version: "10.11.2", url: mock.url)))
        await home.load()
        #expect(home.message == "Living Room ran into a problem loading what's new. Try again in a moment.")
        // Home's requests go out together, and the first to fail cancels the rest, so how many reach
        // the server varies; trying again sends more.
        let requests = mock.requests.count

        await home.load()

        #expect(mock.requests.count > requests)
    }

    @Test func hasNothingToLoadWithoutAProfile() async {
        let home = HomeViewModel(client: client, session: nil)

        await home.load()

        #expect(home.groups.isEmpty)
        #expect(home.images == nil)
    }
}
