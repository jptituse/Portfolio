import Foundation
import PortfolioShared
import PortfolioSharedJellyfinClient
import PortfolioSharedTestSupport
import Testing

@testable import PortfolioSharedUI

/// Home's rows past the Latest rows, from the server: Your Favorites, the genres the profile watches
/// movies and shows in most, more of the server's recommendations, and collections, in the order their
/// sources go, loaded ahead of focus and kept while they change slowly, against a mock Jellyfin server.
@MainActor
struct HomeViewModelMoreRowsTests {
    let client = JellyfinServerClient.mocked
    let movies = MockJellyfinServer.Library(name: "Movies", collectionType: "movies")
    let shows = MockJellyfinServer.Library(name: "Shows", collectionType: "tvshows")
    /// When the most recent of the movies and episodes below was played.
    let lastNight = Date(timeIntervalSince1970: 1_780_000_000)

    func signIn(to mock: MockJellyfinServer) async throws -> UserSession {
        let server = try await client.validateServer(at: mock.url)
        return try await client.signIn(to: server, username: "alex", password: "hunter2")
    }

    func preferences(for session: UserSession) -> ProfilePreferences {
        ProfilePreferences(profile: ProfileID(serverID: session.server.id, userID: session.user.id), defaults: .forTesting())
    }

    func played(daysBefore days: Double) -> Date {
        lastNight.addingTimeInterval(-days * 24 * 60 * 60)
    }

    func movie(_ name: String, genres: [String] = [], rating: Double? = nil, playedDaysBefore days: Double? = nil) -> MockJellyfinServer.Item {
        var item = MockJellyfinServer.Item(name: name, libraryID: movies.id, genres: genres)
        item.communityRating = rating
        if let days {
            item.isPlayed = true
            item.playCount = 1
            item.lastPlayed = played(daysBefore: days)
        }
        return item
    }

    func show(_ name: String, genres: [String], rating: Double, isPlayed: Bool = false) -> MockJellyfinServer.Item {
        var item = MockJellyfinServer.Item(name: name, type: "Series", libraryID: shows.id, genres: genres)
        item.id = name.lowercased().replacingOccurrences(of: " ", with: "-")
        item.communityRating = rating
        item.isPlayed = isPlayed
        return item
    }

    /// An episode of `show`, watched `daysBefore` last night, or not watched and next up.
    func episode(of show: MockJellyfinServer.Item, _ number: Int, playedDaysBefore days: Double?) -> MockJellyfinServer.Item {
        var item = MockJellyfinServer.Item(name: "\(show.name) \(number)", type: "Episode", libraryID: shows.id)
        item.seriesID = show.id
        item.seriesName = show.name
        item.seasonNumber = 1
        item.episodeNumber = number
        if let days {
            item.isPlayed = true
            item.playCount = 1
            item.lastPlayed = played(daysBefore: days)
        } else {
            item.isNextUp = true
        }
        return item
    }

    /// `count` movies "`name` 1" and on, in `genres`, each rated a little less than the last, from 8.0.
    func movies(_ name: String, count: Int, genres: [String]) -> [MockJellyfinServer.Item] {
        (1...count).map { movie("\(name) \($0)", genres: genres, rating: 8 - Double($0) / 10) }
    }

    /// The profile watched Arrival (Science Fiction) last night and Notting Hill (Romance) a month ago,
    /// and three episodes of The Bear (Comedy and Drama) and one of Abbott Elementary (Comedy). They
    /// haven't watched 7 movies of Science Fiction, 6 of Romance and 6 shows of Comedy ("Sitcom 1"…, the
    /// first of which is next up), nor Severance (Drama), a favorite, and they've watched all of The
    /// Office (Comedy). Love 1 is a favorite too. The Space Collection has three movies, and a
    /// collection of two has too few for a row.
    func makeJellyfin() -> MockJellyfinServer {
        let bear = show("The Bear", genres: ["Comedy", "Drama"], rating: 8.6)
        let abbott = show("Abbott Elementary", genres: ["Comedy"], rating: 8.2)
        let sitcoms = (1...6).map { show("Sitcom \($0)", genres: ["Comedy"], rating: 8 - Double($0) / 10) }
        var severance = show("Severance", genres: ["Drama"], rating: 8.7)
        severance.isFavorite = true
        let office = show("The Office", genres: ["Comedy"], rating: 9, isPlayed: true)
        var space = movies("Space", count: 7, genres: ["Science Fiction"])
        var love = movies("Love", count: 6, genres: ["Romance"])
        love[0].isFavorite = true
        let collection = MockJellyfinServer.Item(name: "Space Collection", type: "BoxSet")
        let duo = MockJellyfinServer.Item(name: "Duo", type: "BoxSet")
        for (index, year) in [(2, 2001), (0, 1968), (1, 1972)] {
            space[index].collectionIDs = [collection.id]
            space[index].premiereDate = DateComponents(calendar: .current, timeZone: .gmt, year: year, month: 6, day: 1).date
        }
        love[4].collectionIDs = [duo.id]
        love[5].collectionIDs = [duo.id]
        let episodes = (1...3).map { episode(of: bear, $0, playedDaysBefore: Double(3 - $0)) }
            + [episode(of: abbott, 1, playedDaysBefore: 10), episode(of: sitcoms[0], 1, playedDaysBefore: nil)]
        return MockJellyfinServer(libraries: [movies, shows], items: [severance, collection, duo] + love + space + [
            movie("Arrival", genres: ["Science Fiction"], playedDaysBefore: 0),
            movie("Notting Hill", genres: ["Romance"], playedDaysBefore: 30),
            bear, abbott, office,
        ] + sitcoms + episodes)
    }

    /// Focus goes down Home's rows one by one to the last, each loaded by the time it gets there.
    func goDownToTheLastRow(of home: HomeViewModel) async {
        var row = 0
        while row < home.groups.count {
            await home.focusEntered(row: home.groups[row].id)
            row += 1
        }
    }

    func query(of request: URLRequest) -> [URLQueryItem] {
        request.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }?.queryItems ?? []
    }

    /// The `/Items` requests whose query has `name`, and `value` if given.
    func requests(to mock: MockJellyfinServer, asking name: String, _ value: String? = nil) -> [URLRequest] {
        mock.requests.filter { request in
            request.url?.path == "/Items" && query(of: request).contains { $0.name == name && (value == nil || $0.value == value) }
        }
    }

    func row(_ title: String, in home: HomeViewModel) -> RelatedMediaGroup? {
        home.groups.first { $0.title == title }
    }

    // MARK: Order

    @Test func takesItsSourcesInOrderAsPlainData() {
        let library = Library(id: "movies", name: "Movies", kind: .movies)
        let shows = Library(id: "shows", name: "TV Shows", kind: .tvShows)

        // The Top 10 Shows a few rows after the Top 10 Movies: after the first library's latest, at least.
        #expect(HomeViewModel.sources(latestOf: [library, shows]).prefix(7) == [
            .tailoredForYou, .topMovies, .recommendations(chunk: 0), .latest(library), .topShows, .latest(shows), .favorites,
        ])
        #expect(HomeViewModel.sources(latestOf: []).prefix(5) == [.tailoredForYou, .topMovies, .recommendations(chunk: 0), .topShows, .favorites])
        let sources = HomeViewModel.sources(latestOf: [library])

        #expect(Array(sources.prefix(6)) == [.tailoredForYou, .topMovies, .recommendations(chunk: 0), .latest(library), .topShows, .favorites])
        // By turns: a genre's movies, two more recommendations, a genre's shows, one of Seerr's rows.
        #expect(Array(sources[6..<18]) == [
            .genreMovies(rank: 0), .recommendations(chunk: 1), .genreShows(rank: 0), .popularMoviesToRequest,
            .genreMovies(rank: 1), .recommendations(chunk: 2), .genreShows(rank: 1), .popularShowsToRequest,
            .genreMovies(rank: 2), .recommendations(chunk: 3), .genreShows(rank: 2), .popularGenreMoviesToRequest(rank: 0),
        ])
        #expect(Array(sources[26..<30]) == [
            .genreMovies(rank: 5), .recommendations(chunk: 6), .genreShows(rank: 5), .popularGenreMoviesToRequest(rank: 3),
        ])
        #expect(Array(sources.suffix(from: 30)) == (0..<HomeViewModel.collectionRowLimit).map(HomeViewModel.RowSource.collection))
    }

    @Test func splitsTheServersRecommendationsIntoChunks() {
        #expect(HomeViewModel.recommendationRange(ofChunk: 0) == 0..<4)
        #expect(HomeViewModel.recommendationRange(ofChunk: 1) == 4..<6)
        #expect(HomeViewModel.recommendationRange(ofChunk: 6) == 14..<16)
        #expect(HomeViewModel.recommendationChunkCount == 7)
        #expect(HomeViewModel.recommendationCount == 16)
    }

    @Test func takesTheServersRecommendationsInTheTurnItTookThem() {
        func recommendation(_ reason: Recommendation.Reason) -> Recommendation {
            Recommendation(reason: reason, items: [])
        }
        let watched = (1...4).map { recommendation(.watched(movieID: "w\($0)", name: "W\($0)")) }
        let liked = (1...3).map { recommendation(.liked(movieID: "l\($0)", name: "L\($0)")) }
        let directed = recommendation(.directedBy(name: "D"))
        let starring = recommendation(.starring(name: "A"))

        // As Jellyfin lists them: by kind.
        let inTurn = HomeViewModel.inTurn(watched + liked + [directed, starring])

        #expect(inTurn.map(\.id) == [watched[0], watched[1], liked[0], liked[1], directed, starring, watched[2], watched[3], liked[2]].map(\.id))
    }

    @Test func goesOnFromTheLatestRowsToFavoritesGenresAndCollections() async throws {
        let mock = makeJellyfin()
        let home = HomeViewModel(client: client, session: try await signIn(to: mock))

        await home.load()
        await goDownToTheLastRow(of: home)

        let titles = home.groups.map(\.title)
        let favorites = try #require(titles.firstIndex(of: "Your Favorites"))
        #expect(titles.firstIndex(of: "Latest Shows").map { $0 < favorites } == true)
        // Drama has two shows the profile hasn't watched, too few; a collection of two is too small.
        #expect(Array(titles[favorites...]) == ["Your Favorites", "Science Fiction Movies", "Comedy Shows", "Romance Movies", "Space Collection"])
    }

    // MARK: Favorites

    @Test func listsTheFavoritesTheNewestFirst() async throws {
        let mock = makeJellyfin()
        let home = HomeViewModel(client: client, session: try await signIn(to: mock))

        await home.load()
        await goDownToTheLastRow(of: home)

        let favorites = try #require(row("Your Favorites", in: home))
        #expect(favorites.id == HomeViewModel.favoritesID)
        #expect(favorites.items.map(\.name) == ["Severance", "Love 1"])
    }

    @Test func showsYourFavoritesWithOneFavoriteAndNotWithout() async throws {
        var dune = movie("Dune")
        dune.isFavorite = true
        let one = MockJellyfinServer(libraries: [movies], items: [dune, movie("Heat")])
        let none = MockJellyfinServer(libraries: [movies], items: [movie("Dune"), movie("Heat")])
        let withOne = HomeViewModel(client: client, session: try await signIn(to: one))
        let withNone = HomeViewModel(client: client, session: try await signIn(to: none))

        await withOne.load()
        await withNone.load()

        #expect(withOne.groups.map(\.title) == ["Latest Movies", "Your Favorites"])
        #expect(withNone.groups.map(\.title) == ["Latest Movies"])
    }

    // MARK: Genres

    @Test func showsTheBestRatedMoviesOfTheGenresWatchedMost() async throws {
        let mock = makeJellyfin()
        let home = HomeViewModel(client: client, session: try await signIn(to: mock))

        await home.load()
        await goDownToTheLastRow(of: home)

        let sciFi = try #require(row("Science Fiction Movies", in: home))
        #expect(sciFi.items.map(\.name) == (1...7).map { "Space \($0)" })
        #expect(sciFi.id == "genre-movies-\(MockJellyfinServer.genreID("Science Fiction"))")
        #expect(row("Romance Movies", in: home)?.items.map(\.name) == (1...6).map { "Love \($0)" })
        // Asked by each genre's identifier, which the server's genres give.
        let asked = Set(requests(to: mock, asking: "genreIds").flatMap { query(of: $0).filter { $0.name == "genreIds" }.compactMap(\.value) })
        #expect(asked.isSuperset(of: [MockJellyfinServer.genreID("Science Fiction"), MockJellyfinServer.genreID("Romance")]))
        #expect(mock.requests.contains { $0.url?.path == "/Genres" })
    }

    @Test func asksForWhatWasWatchedOnceForTailoredForYouAndTheGenres() async throws {
        let mock = makeJellyfin()
        let home = HomeViewModel(client: client, session: try await signIn(to: mock))

        await home.load()
        await goDownToTheLastRow(of: home)

        // The light one that says whether anything was watched since, and the one with what a taste weighs.
        let watchedMovies = requests(to: mock, asking: "isPlayed", "true").filter { request in
            query(of: request).contains(URLQueryItem(name: "includeItemTypes", value: "Movie"))
        }
        #expect(watchedMovies.count == 2)
    }

    @Test func showsTheBestRatedShowsOfTheGenresWatchedMostButThoseInContinueWatchingOrWatched() async throws {
        let mock = makeJellyfin()
        let home = HomeViewModel(client: client, session: try await signIn(to: mock))

        await home.load()
        await goDownToTheLastRow(of: home)

        // Comedy counts most: The Bear's and Abbott Elementary's. Sitcom 1's next episode is in Continue
        // Watching, and The Office has been watched to the end.
        let comedy = try #require(row("Comedy Shows", in: home))
        #expect(comedy.items.map(\.name) == ["The Bear", "Abbott Elementary"] + (2...6).map { "Sitcom \($0)" })
        #expect(comedy.id == "genre-shows-\(MockJellyfinServer.genreID("Comedy"))")
        #expect(row("Drama Shows", in: home) == nil)
        // The episodes watched, then their shows' genres, asked once.
        #expect(requests(to: mock, asking: "includeItemTypes", "Episode").count == 1)
    }

    @Test func leavesOutOfAGenresRowWhatsInContinueWatching() {
        let movies = (1...7).map { MediaItem(id: "m\($0)", name: "Movie \($0)", kind: .movie) }
        let shows = (1...7).map { MediaItem(id: "s\($0)", name: "Show \($0)", kind: .series) }
        let continueWatching = RelatedMediaGroup(id: HomeViewModel.continueWatchingID, title: "Continue Watching", items: [
            movies[0],
            MediaItem(id: "e1", name: "Pilot", kind: .episode, episode: EpisodeInfo(seriesID: "s1")),
        ])
        let movieRow = RelatedMediaGroup(id: "genre-movies-sf", title: "Science Fiction Movies", items: movies)
        let showRow = RelatedMediaGroup(id: "genre-shows-c", title: "Comedy Shows", items: shows)

        let finishedMovies = HomeViewModel.finished([movieRow], of: .genreMovies(rank: 0), leavingOut: continueWatching)
        let finishedShows = HomeViewModel.finished([showRow], of: .genreShows(rank: 0), leavingOut: continueWatching)
        let tooFew = HomeViewModel.finished(
            [RelatedMediaGroup(id: "genre-movies-sf", title: "Science Fiction Movies", items: Array(movies.prefix(6)))],
            of: .genreMovies(rank: 0),
            leavingOut: continueWatching
        )

        #expect(finishedMovies.first?.items == Array(movies.dropFirst()))
        #expect(finishedShows.first?.items == Array(shows.dropFirst()))
        // Five left once the one started is left out.
        #expect(tooFew.isEmpty)
    }

    // MARK: Collections

    @Test func showsEachCollectionsItemsInTheOrderTheyCameOut() async throws {
        let mock = makeJellyfin()
        let home = HomeViewModel(client: client, session: try await signIn(to: mock))

        await home.load()
        await goDownToTheLastRow(of: home)

        let collection = try #require(row("Space Collection", in: home))
        #expect(collection.items.map(\.name) == ["Space 1", "Space 2", "Space 3"])
        #expect(row("Duo", in: home) == nil)
        #expect(HomeViewModel.collectionRow(MediaItem(id: "c", name: "Duo", kind: .boxSet), items: Array(collection.items.prefix(2))) == nil)
    }

    @Test func showsTheCollectionsAddedMostRecentlyFirst() async throws {
        let older = MockJellyfinServer.Item(name: "Older", type: "BoxSet")
        let newer = MockJellyfinServer.Item(name: "Newer", type: "BoxSet")
        var items = [newer, older]
        for (index, collection) in [older, newer, older, newer, older, newer].enumerated() {
            var movie = movie("Movie \(index)")
            movie.collectionIDs = [collection.id]
            items.append(movie)
        }
        let mock = MockJellyfinServer(libraries: [movies], items: items)
        let home = HomeViewModel(client: client, session: try await signIn(to: mock))

        await home.load()
        await goDownToTheLastRow(of: home)

        #expect(home.groups.map(\.title).suffix(2) == ["Newer", "Older"])
    }

    // MARK: More recommendations

    /// The profile watched W1 to W5, W1 the most recently, and the server finds six movies like each.
    func makeJellyfinWithFiveRecommendations() -> MockJellyfinServer {
        var items: [MockJellyfinServer.Item] = []
        for number in 1...5 {
            let like = (1...6).map { movie("Like W\(number) \($0)") }
            var watched = movie("W\(number)", playedDaysBefore: Double(number))
            watched.similar = like.map(\.id)
            items += [watched] + like
        }
        return MockJellyfinServer(libraries: [movies], items: items)
    }

    @Test func showsTheFirstFourRecommendationsFirstAndTheRestFurtherDown() async throws {
        let mock = makeJellyfinWithFiveRecommendations()
        let home = HomeViewModel(client: client, session: try await signIn(to: mock))

        await home.load()

        // The chunk counts as one row while it loads, so the Latest row starts meanwhile.
        let first = (1...4).map { "Because You Watched W\($0)" }
        #expect(home.groups.map(\.title) == first + ["Latest Movies"])

        await goDownToTheLastRow(of: home)

        // After the Latest rows, with the first genre's movies, of which there are none.
        #expect(home.groups.map(\.title) == first + ["Latest Movies", "Because You Watched W5"])
        // One request for all of them.
        #expect(mock.requests.count { $0.url?.path == "/Movies/Recommendations" } == 1)
        let request = try #require(mock.requests.first { $0.url?.path == "/Movies/Recommendations" })
        #expect(query(of: request).contains(URLQueryItem(name: "categoryLimit", value: "16")))
    }

    // MARK: Loading ahead and again

    @Test func asksForTheRowsFurtherDownOnlyAsFocusComesNear() async throws {
        let mock = makeJellyfin()
        let home = HomeViewModel(client: client, session: try await signIn(to: mock))

        await home.load()

        #expect(!home.groups.contains { $0.title == "Space Collection" })
        #expect(requests(to: mock, asking: "includeItemTypes", "BoxSet").isEmpty)

        await goDownToTheLastRow(of: home)

        #expect(home.groups.contains { $0.title == "Space Collection" })
        #expect(requests(to: mock, asking: "includeItemTypes", "BoxSet").count == 1)
    }

    /// Requests for the rows that change slowly: a genre's movies or shows, the episodes watched, and
    /// the collections.
    func slowRowRequests(to mock: MockJellyfinServer) -> Int {
        requests(to: mock, asking: "genreIds").count + requests(to: mock, asking: "includeItemTypes", "Episode").count
            + requests(to: mock, asking: "includeItemTypes", "BoxSet").count
    }

    @Test func showsTheRowsThatChangeSlowlyAgainWithoutAskingForThem() async throws {
        let mock = makeJellyfin()
        let home = HomeViewModel(client: client, session: try await signIn(to: mock))
        await home.load()
        await goDownToTheLastRow(of: home)
        let rows = home.groups
        let asked = slowRowRequests(to: mock)
        let favoritesAsked = requests(to: mock, asking: "isFavorite").count

        await home.load()

        #expect(home.groups == rows)
        #expect(slowRowRequests(to: mock) == asked)
        // Favorites change as the profile marks them, so they're asked again.
        #expect(requests(to: mock, asking: "isFavorite").count == favoritesAsked + 1)
    }

    @Test func asksForTheRowsThatFollowWhatsWatchedAgainOnceSomethingHasPlayed() async throws {
        let mock = makeJellyfin()
        let home = HomeViewModel(client: client, session: try await signIn(to: mock))
        await home.load()
        await goDownToTheLastRow(of: home)
        let watched = try #require(row("Science Fiction Movies", in: home)?.items.first)
        let collectionsAsked = requests(to: mock, asking: "includeItemTypes", "BoxSet").count

        // Played to the end.
        let index = try #require(mock.items.firstIndex { $0.id == watched.id })
        mock.items[index].isPlayed = true
        home.somethingPlayed()
        await home.load()

        #expect(row("Science Fiction Movies", in: home)?.items.contains { $0.id == watched.id } == false)
        // Collections don't follow what's watched, so they're kept.
        #expect(requests(to: mock, asking: "includeItemTypes", "BoxSet").count == collectionsAsked)
    }

    @Test func asksForTheRowsThatChangeSlowlyAgainAfterAWhile() async throws {
        let mock = makeJellyfin()
        let home = HomeViewModel(client: client, session: try await signIn(to: mock), rowRefreshAfter: .zero)
        await home.load()
        await goDownToTheLastRow(of: home)
        let asked = slowRowRequests(to: mock)

        // Added since.
        mock.items.insert(movie("Space 0", genres: ["Science Fiction"], rating: 9), at: 0)
        await home.load()

        #expect(slowRowRequests(to: mock) > asked)
        #expect(row("Science Fiction Movies", in: home)?.items.first?.name == "Space 0")
    }

    @Test func asksForTheRowsThatChangeSlowlyAgainOnceTheHeroChanges() async throws {
        let mock = makeJellyfin()
        let session = try await signIn(to: mock)
        let preferences = preferences(for: session)
        let home = HomeViewModel(client: client, session: session, preferences: preferences)
        await home.load()
        await goDownToTheLastRow(of: home)
        let asked = slowRowRequests(to: mock)

        let collection = try #require(mock.items.first { $0.name == "Space Collection" })
        preferences.hero = .collection(id: collection.id, name: collection.name)
        await home.load()

        #expect(slowRowRequests(to: mock) > asked)
    }
}
