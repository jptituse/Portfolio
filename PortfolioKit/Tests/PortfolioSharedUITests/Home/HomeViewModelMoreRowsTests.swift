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
        var collection = MockJellyfinServer.Item(name: "Space Collection", type: "BoxSet", imageTags: ["Logo": "space-logo"], backdropTags: ["space-backdrop"])
        collection.overview = "Three films about space."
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

    @Test func takesItsSourcesInOrderAsPlainData() throws {
        let library = Library(id: "movies", name: "Movies", kind: .movies)
        let shows = Library(id: "shows", name: "TV Shows", kind: .tvShows)

        // The Top 10 Shows a few rows after the Top 10 Movies: after the first library's latest, at least.
        // A collection between the two, and one after the Top 10 Shows, never one before the Top 10 Movies.
        #expect(HomeViewModel.sources(latestOf: [library, shows]).prefix(9) == [
            .tailoredForYou, .topMovies, .recommendations(chunk: 0), .collection(rank: 0), .latest(library), .topShows,
            .collection(rank: 1), .latest(shows), .favorites,
        ])
        #expect(HomeViewModel.sources(latestOf: []).prefix(7) == [
            .tailoredForYou, .topMovies, .recommendations(chunk: 0), .collection(rank: 0), .topShows, .collection(rank: 1), .favorites,
        ])
        let sources = HomeViewModel.sources(latestOf: [library])

        #expect(Array(sources.prefix(8)) == [
            .tailoredForYou, .topMovies, .recommendations(chunk: 0), .collection(rank: 0), .latest(library), .topShows,
            .collection(rank: 1), .favorites,
        ])
        // By turns: a genre's movies, two more recommendations, a genre's shows, a director's or an actor's
        // movies, one of Seerr's rows, a collection.
        #expect(Array(sources[8..<26]) == [
            .genreMovies(rank: 0), .recommendations(chunk: 1), .genreShows(rank: 0), .person(rank: 0), .popularMoviesToRequest,
            .collection(rank: 2),
            .genreMovies(rank: 1), .recommendations(chunk: 2), .genreShows(rank: 1), .person(rank: 1), .popularShowsToRequest,
            .collection(rank: 3),
            .genreMovies(rank: 2), .recommendations(chunk: 3), .genreShows(rank: 2), .person(rank: 2),
            .popularGenreMoviesToRequest(rank: 0), .collection(rank: 4),
        ])
        // Every genre, person, recommendation and collection, up to each kind's bound.
        func count(_ kind: (HomeViewModel.RowSource) -> Bool) -> Int { sources.count(where: kind) }
        #expect(count { if case .genreMovies = $0 { true } else { false } } == HomeViewModel.genreRowCount)
        #expect(count { if case .genreShows = $0 { true } else { false } } == HomeViewModel.genreRowCount)
        #expect(count { if case .popularGenreMoviesToRequest = $0 { true } else { false } } == HomeViewModel.requestGenreRowCount)
        #expect(count { if case .person = $0 { true } else { false } } == HomeViewModel.personRowCount)
        #expect(count { if case .recommendations = $0 { true } else { false } } == HomeViewModel.recommendationChunkCount)
        #expect(count { if case .collection = $0 { true } else { false } } == HomeViewModel.collectionRowLimit)
        // The rest of the collections once the others have run out: Seerr's rows run longest, the popular
        // movies, the popular shows and each genre's, each turn ending with a collection.
        let lastOther = try #require(sources.lastIndex { if case .collection = $0 { false } else { true } })
        #expect(sources[lastOther] == .popularGenreMoviesToRequest(rank: HomeViewModel.requestGenreRowCount - 1))
        let collectionsAfter = HomeViewModel.requestGenreRowCount + 3
        #expect(Array(sources[(lastOther + 1)...]) == (collectionsAfter..<HomeViewModel.collectionRowLimit).map(HomeViewModel.RowSource.collection))
    }

    @Test func splitsTheServersRecommendationsIntoChunks() {
        #expect(HomeViewModel.recommendationRange(ofChunk: 0) == 0..<4)
        #expect(HomeViewModel.recommendationRange(ofChunk: 1) == 4..<6)
        #expect(HomeViewModel.recommendationRange(ofChunk: 18) == 38..<40)
        #expect(HomeViewModel.recommendationChunkCount == 19)
        #expect(HomeViewModel.recommendationCount == 40)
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

    @Test func placesTheLatestRowsFavoritesGenresAndCollectionsAsTheirSourcesGo() async throws {
        let mock = makeJellyfin()
        let home = HomeViewModel(client: client, session: try await signIn(to: mock))

        await home.load()
        await home.goDownToTheLastRow()

        // Drama has two shows the profile hasn't watched, too few; a collection of two is too small. In a
        // library this small, most rows share titles: each place goes to the first of the rows left, as
        // their sources go, that shares nothing with the two rows before it, else the first that still has
        // enough without what it shares; then, with nothing more to come, those that would be left with
        // too few, sharing fewest first.
        #expect(home.groups.map(\.title) == [
            "Continue Watching", "We Think You'll Love These", "Comedy Shows", "Latest Movies", "Space Collection",
            "Latest Shows", "Romance Movies", "Science Fiction Movies", "Your Favorites",
        ])
        let tailored = try #require(row("We Think You'll Love These", in: home))
        let latestMovies = try #require(row("Latest Movies", in: home))
        #expect(Set(latestMovies.items.map(\.id)).isDisjoint(with: tailored.items.map(\.id)))
    }

    // MARK: Favorites

    @Test func listsTheFavoritesButWhatTheRowsJustBeforeShow() async throws {
        let mock = makeJellyfin()
        let home = HomeViewModel(client: client, session: try await signIn(to: mock))

        await home.load()
        await home.goDownToTheLastRow()

        // Newest first (`JellyfinServerClientHomeRowsTests`), but Love 1, which Romance Movies shows just
        // before.
        let favorites = try #require(row("Your Favorites", in: home))
        #expect(favorites.id == HomeViewModel.favoritesID)
        #expect(favorites.items.map(\.name) == ["Severance"])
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
        await home.goDownToTheLastRow()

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
        await home.goDownToTheLastRow()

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
        await home.goDownToTheLastRow()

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
        await home.goDownToTheLastRow()

        let collection = try #require(row("Space Collection", in: home))
        #expect(collection.items.map(\.name) == ["Space 1", "Space 2", "Space 3"])
        #expect(row("Duo", in: home) == nil)
        // The row carries the collection itself, with what its description and backdrop show.
        let item = try #require(collection.collection)
        #expect(item.name == "Space Collection")
        #expect(item.kind == .boxSet)
        #expect(item.overview == "Three films about space.")
        #expect(item.image(.logo) != nil)
        #expect(item.image(.backdrop()) != nil)
        #expect(collection.style.hasLargePosters)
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
        await home.goDownToTheLastRow()

        #expect(home.collections.map(\.name) == ["Newer", "Older"])
        // The first to show; with too few rows to come between them, the second doesn't
        // (`HomeSpecialSectionsTests`).
        #expect(home.groups.first { ["Newer", "Older"].contains($0.title) }?.title == "Newer")
    }

    @Test func saysWhichCollectionsItGoesOnToOnceItHasAskedForThem() async throws {
        let older = MockJellyfinServer.Item(name: "Older", type: "BoxSet")
        let newer = MockJellyfinServer.Item(name: "Newer", type: "BoxSet")
        var items = [newer, older]
        for (index, collection) in [older, newer, older, newer, older, newer].enumerated() {
            var movie = movie("Movie \(index)")
            movie.collectionIDs = [collection.id]
            movie.isFavorite = index == 0
            items.append(movie)
        }
        let mock = MockJellyfinServer(libraries: [movies], items: items)
        let home = HomeViewModel(client: client, session: try await signIn(to: mock))

        #expect(home.collections.isEmpty, "Not asked for yet")
        await home.load()
        await home.goDownToTheLastRow()

        #expect(home.collections.map(\.name) == ["Newer", "Older"])
    }

    // MARK: Every genre, person and collection

    @Test func showsARowForEveryGenreTheProfileWatchesMoviesIn() async throws {
        // Eight genres watched, more than Home once had rows for, each with six movies not watched.
        let genres = (1...8).map { "Genre \($0)" }
        var items: [MockJellyfinServer.Item] = []
        for (index, genre) in genres.enumerated() {
            items.append(movie("Seen \(genre)", genres: [genre], playedDaysBefore: Double(index)))
            items += movies(genre, count: 6, genres: [genre])
        }
        let mock = MockJellyfinServer(libraries: [movies], items: items)
        let home = HomeViewModel(client: client, session: try await signIn(to: mock))

        await home.load()
        await home.goDownToTheLastRow()

        let titles = Set(home.groups.map(\.title))
        #expect(genres.allSatisfy { titles.contains("\($0) Movies") })
    }

    /// The profile watched six movies with nobody credited most recently, and before them Arrival,
    /// directed by Denis Villeneuve and starring Amy Adams, so the server recommends nothing of either
    /// (it looks at the six played most recently), but `Taste` weighs them. They haven't watched six
    /// other movies of each, and they've watched one more with Amy Adams.
    func makeJellyfinWithPeopleWatched() -> (MockJellyfinServer, directed: [MockJellyfinServer.Item], starring: [MockJellyfinServer.Item]) {
        let director = MockJellyfinServer.Person(name: "Denis Villeneuve", type: "Director")
        let actor = MockJellyfinServer.Person(name: "Amy Adams")
        let recent = (1...6).map { movie("Recent \($0)", playedDaysBefore: Double($0 - 1)) }
        var arrival = movie("Arrival", playedDaysBefore: 6)
        arrival.people = [director, actor]
        var seen = movie("Seen", playedDaysBefore: 7)
        seen.people = [actor]
        var directed = movies("Directed", count: 6, genres: [])
        for index in directed.indices { directed[index].people = [director] }
        var starring = movies("Starring", count: 6, genres: [])
        for index in starring.indices { starring[index].people = [actor] }
        let mock = MockJellyfinServer(libraries: [movies], items: recent + [arrival, seen] + directed + starring)
        return (mock, directed, starring)
    }

    @Test func showsTheMoviesOfTheDirectorsAndActorsTheProfileWatchesMost() async throws {
        let (mock, directed, starring) = makeJellyfinWithPeopleWatched()
        let home = HomeViewModel(client: client, session: try await signIn(to: mock))

        await home.load()
        await home.goDownToTheLastRow()

        // As the server's recommendations of someone's movies are titled and made: those not watched.
        let directedBy = try #require(row("Directed by Denis Villeneuve", in: home))
        #expect(directedBy.items.map(\.name) == directed.map(\.name))
        #expect(directedBy.id == "recommendation-director-Denis Villeneuve")
        #expect(row("Starring Amy Adams", in: home)?.items.map(\.name) == starring.map(\.name))
        // Each asked for by what they're credited as.
        #expect(requests(to: mock, asking: "personTypes", "Director").count == 1)
        #expect(requests(to: mock, asking: "personTypes", "Actor").count == 1)
    }

    @Test func showsAPersonsRowOnceWhereTheServerRecommendsTheirMoviesToo() async throws {
        let director = MockJellyfinServer.Person(name: "Denis Villeneuve", type: "Director")
        var arrival = movie("Arrival", playedDaysBefore: 0)
        arrival.people = [director]
        var directed = movies("Directed", count: 6, genres: [])
        for index in directed.indices { directed[index].people = [director] }
        let mock = MockJellyfinServer(libraries: [movies], items: [arrival] + directed)
        let home = HomeViewModel(client: client, session: try await signIn(to: mock))

        await home.load()
        await home.goDownToTheLastRow()

        #expect(home.groups.count { $0.title == "Directed by Denis Villeneuve" } == 1)
    }

    /// `count` collections, "Collection 1" the newest, each with three movies.
    func makeJellyfinWithCollections(_ count: Int) -> MockJellyfinServer {
        var items: [MockJellyfinServer.Item] = []
        for number in 1...count {
            let collection = MockJellyfinServer.Item(name: "Collection \(number)", type: "BoxSet")
            items.append(collection)
            for movieNumber in 1...3 {
                var movie = movie("Collection \(number) Movie \(movieNumber)")
                movie.collectionIDs = [collection.id]
                items.append(movie)
            }
        }
        return MockJellyfinServer(libraries: [movies], items: items)
    }

    /// Where each request for collections started, as Home asked for them.
    func collectionStarts(asked mock: MockJellyfinServer) -> [String] {
        requests(to: mock, asking: "includeItemTypes", "BoxSet").map { query(of: $0).first { $0.name == "startIndex" }?.value ?? "0" }
    }

    @Test func ranksEveryCollectionTwentyAtATime() async throws {
        let mock = makeJellyfinWithCollections(25)
        let home = HomeViewModel(client: client, session: try await signIn(to: mock))

        await home.load()
        await home.goDownToTheLastRow()

        // A batch at a time, and nothing past one that wasn't full.
        #expect(collectionStarts(asked: mock) == ["0", "20"])
        #expect(home.collections.count == 25)
        #expect(Set(home.collections.suffix(5).map(\.name)) == Set((21...25).map { "Collection \($0)" }))
    }

    @Test func asksForNoCollectionsPastThoseItCouldShow() async throws {
        // With only the Latest row to come between them, Home can show one collection, and once nothing
        // but collections is left to load, it asks for no more of them.
        let mock = makeJellyfinWithCollections(70)
        let home = HomeViewModel(client: client, session: try await signIn(to: mock))

        await home.load()
        await home.goDownToTheLastRow()

        #expect(home.groups.count == 2)
        #expect(home.groups.contains { $0.title == "Latest Movies" })
        #expect(!collectionStarts(asked: mock).contains("60"))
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

        // The chunk counts as one row while it loads, so the Latest row starts meanwhile, but it has
        // movies the two rows before it have, so it waits.
        let first = (1...4).map { "Because You Watched W\($0)" }
        #expect(home.groups.map(\.title) == first)

        await home.goDownToTheLastRow()

        // After the Latest rows, with the first genre's movies, of which there are none; then the Latest
        // row, which shares movies with those before it wherever it goes, once nothing more is to come.
        #expect(home.groups.map(\.title) == first + ["Because You Watched W5", "Latest Movies"])
        // One request for the first four, and one for all of them.
        let requests = mock.requests.filter { $0.url?.path == "/Movies/Recommendations" }
        #expect(requests.map { query(of: $0).first { $0.name == "categoryLimit" }?.value }.sorted { ($0 ?? "") < ($1 ?? "") } == ["4", "40"])
    }

    // MARK: Loading ahead and again

    @Test func ranksTheRowsLoadedAheadButShowsOnlyThoseNearFocus() async throws {
        let mock = makeJellyfin()
        let home = HomeViewModel(client: client, session: try await signIn(to: mock))

        await home.load()

        // Every source has loaded, to rank its rows, the genres' rows among them, but Home shows only as
        // far as focus goes next.
        #expect(home.groups.count == HomeViewModel.rowsAhead + 1)
        #expect(!requests(to: mock, asking: "genreIds").isEmpty)
        #expect(requests(to: mock, asking: "includeItemTypes", "BoxSet").count == 1)

        await home.goDownToTheLastRow()

        #expect(home.groups.count > HomeViewModel.rowsAhead + 1)
        #expect(home.groups.contains { $0.title == "Romance Movies" })
        #expect(requests(to: mock, asking: "includeItemTypes", "BoxSet").count == 1)
    }

    // MARK: Order

    @Test func keepsTheLibrariesOrderWhateverTheProfileWatches() async throws {
        // Romance Films comes first in the profile's order, though they've watched only science fiction:
        // ranking the rows by what they watch is the server's.
        let romance = MockJellyfinServer.Library(name: "Romance Films", collectionType: "movies")
        let sciFi = MockJellyfinServer.Library(name: "Science Fiction Films", collectionType: "movies")
        let love = (1...6).map { MockJellyfinServer.Item(name: "Love \($0)", libraryID: romance.id, genres: ["Romance"]) }
        let space = (1...6).map { number in
            var item = MockJellyfinServer.Item(name: "Space \(number)", libraryID: sciFi.id, genres: ["Science Fiction"])
            item.isPlayed = true
            item.playCount = 1
            item.lastPlayed = played(daysBefore: Double(number))
            return item
        }
        let mock = MockJellyfinServer(libraries: [romance, sciFi], items: love + space)
        let home = HomeViewModel(client: client, session: try await signIn(to: mock))

        await home.load()
        await home.goDownToTheLastRow()

        #expect(home.groups.map(\.title) == ["Latest Romance Films", "Latest Science Fiction Films"])
    }

    @Test func keepsTheCollectionsInTheServersOrderWhateverTheProfileWatches() async throws {
        // The server lists Space first, as a real one lists the newest added first; the profile watches
        // westerns.
        let westerns = MockJellyfinServer.Item(name: "Westerns", type: "BoxSet")
        let space = MockJellyfinServer.Item(name: "Space", type: "BoxSet")
        var items = [space, westerns]
        for (collection, genre) in [(westerns, "Western"), (space, "Science Fiction")] {
            for number in 1...3 {
                var movie = movie("\(collection.name) \(number)", genres: [genre])
                movie.collectionIDs = [collection.id]
                items.append(movie)
            }
        }
        items.append(movie("Unforgiven", genres: ["Western"], playedDaysBefore: 0))
        let mock = MockJellyfinServer(libraries: [movies], items: items)
        let home = HomeViewModel(client: client, session: try await signIn(to: mock))

        await home.load()
        await home.goDownToTheLastRow()

        #expect(home.collections.map(\.name) == ["Space", "Westerns"])
        #expect(home.groups.first { ["Westerns", "Space"].contains($0.title) }?.title == "Space")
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
        await home.goDownToTheLastRow()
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
        await home.goDownToTheLastRow()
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
        await home.goDownToTheLastRow()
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
        await home.goDownToTheLastRow()
        let asked = slowRowRequests(to: mock)

        let collection = try #require(mock.items.first { $0.name == "Space Collection" })
        preferences.hero = .collection(id: collection.id, name: collection.name)
        await home.load()

        #expect(slowRowRequests(to: mock) > asked)
    }
}
