import Foundation
import JellyfinAPI
import PortfolioShared
import PortfolioSharedTestSupport
import Testing

@testable import PortfolioSharedJellyfinClient

/// Recommendations from the server, and what Tailored for You asks it for.
struct JellyfinServerClientRecommendationsTests {
    let client = JellyfinServerClient.mocked
    let lastNight = Date(timeIntervalSince1970: 1_780_000_000)

    func signIn(to mock: MockJellyfinServer) async throws -> UserSession {
        let server = try await client.validateServer(at: mock.url)
        return try await client.signIn(to: server, username: "alex", password: "hunter2")
    }

    func query(of request: URLRequest?) throws -> [URLQueryItem] {
        try #require(request?.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }?.queryItems)
    }

    func movie(_ name: String, playedDaysBefore days: Double? = nil, playCount: Int = 1) -> MockJellyfinServer.Item {
        var item = MockJellyfinServer.Item(name: name)
        if let days {
            item.isPlayed = true
            item.playCount = playCount
            item.lastPlayed = lastNight.addingTimeInterval(-days * 24 * 60 * 60)
        }
        return item
    }

    // MARK: Recommendations

    @Test func mapsEachKindOfRecommendation() throws {
        let dtos = try Fixture.decode([RecommendationDto].self, from: "movie-recommendations")

        let recommendations = dtos.compactMap(Recommendation.init)

        #expect(recommendations.map(\.reason) == [
            .watched(movieID: "3e5c7a9b1d2f4e6a8c0b2d4f6a8c0e2b", name: "Arrival"),
            .liked(movieID: "9d8c7b6a5f4e3d2c1b0a9f8e7d6c5b4a", name: "Dune"),
            .directedBy(name: "Denis Villeneuve"),
            .starring(name: "Amy Adams"),
            .directedBy(name: "Greta Gerwig"),
            .starring(name: "Saoirse Ronan"),
        ])
        #expect(recommendations.first?.items.map(\.name) == ["Contact"])
        #expect(recommendations.first?.items.first?.images[.primary] == "p-c0n7")
    }

    @Test func keepsOnlyMovies() throws {
        let dtos = try Fixture.decode([RecommendationDto].self, from: "movie-recommendations")

        let recommendations = dtos.compactMap(Recommendation.init)

        // Its trailer is left out, and a recommendation of nothing but a trailer.
        #expect(recommendations.allSatisfy { $0.items.allSatisfy { $0.kind == .movie } })
        #expect(!recommendations.contains { $0.reason == .watched(movieID: "1a2b3c4d5e6f708192a3b4c5d6e7f809", name: "Tenet") })
    }

    @Test func recommendsWhatTheServerRecommendsInItsOrder() async throws {
        let villeneuve = MockJellyfinServer.Person(name: "Denis Villeneuve", type: "Director")
        let adams = MockJellyfinServer.Person(name: "Amy Adams")
        let contact = movie("Contact")
        let bladeRunner = movie("Blade Runner 2049")
        var prisoners = movie("Prisoners")
        prisoners.people = [villeneuve]
        var arrival = movie("Arrival", playedDaysBefore: 1)
        arrival.similar = [contact.id]
        arrival.people = [villeneuve, adams]
        var dune = movie("Dune")
        dune.isFavorite = true
        dune.similar = [bladeRunner.id]
        let mock = MockJellyfinServer(items: [arrival, dune, contact, bladeRunner, prisoners])
        let session = try await signIn(to: mock)

        let recommendations = try await client.movieRecommendations(for: session, categoryLimit: 6, itemLimit: 12)

        #expect(recommendations.map(\.reason) == [
            .watched(movieID: arrival.id, name: "Arrival"),
            .liked(movieID: dune.id, name: "Dune"),
            .directedBy(name: "Denis Villeneuve"),
            .starring(name: "Amy Adams"),
        ])
        #expect(recommendations.map { $0.items.map(\.name) } == [["Contact"], ["Blade Runner 2049"], ["Arrival", "Prisoners"], ["Arrival"]])
    }

    @Test func asksForTheRecommendationsWithItsLimits() async throws {
        let mock = MockJellyfinServer()
        let session = try await signIn(to: mock)

        _ = try await client.movieRecommendations(for: session, categoryLimit: 4, itemLimit: 12)

        let request = mock.requests.last
        #expect(request?.url?.path == "/Movies/Recommendations")
        let query = try query(of: request)
        #expect(query.contains(URLQueryItem(name: "userId", value: session.user.id)))
        #expect(query.contains(URLQueryItem(name: "categoryLimit", value: "4")))
        #expect(query.contains(URLQueryItem(name: "itemLimit", value: "12")))
        // The posters' shapes, so the rows can lay them out before they load.
        #expect(query.contains(URLQueryItem(name: "fields", value: "PrimaryImageAspectRatio")))
    }

    @Test func reportsASessionTheServerNoLongerAcceptsWhenRecommending() async throws {
        let mock = MockJellyfinServer()
        let session = try await signIn(to: mock)
        mock.revokeAllSessions()

        await #expect(throws: JellyfinError.unauthorized) {
            try await client.movieRecommendations(for: session, categoryLimit: 4, itemLimit: 12)
        }
    }

    // MARK: What's been watched

    @Test func listsTheMoviesWatchedTheMostRecentlyPlayedFirst() async throws {
        let mock = MockJellyfinServer(items: [
            movie("Arrival", playedDaysBefore: 2),
            movie("Heat"),
            movie("Dune", playedDaysBefore: 1, playCount: 2),
            MockJellyfinServer.Item(name: "Severance", type: "Series"),
        ])
        let session = try await signIn(to: mock)

        let watched = try await client.watchedMovies(for: session, limit: 50)

        #expect(watched.map(\.name) == ["Dune", "Arrival"])
        #expect(watched.first?.userData.playCount == 2)
        #expect(watched.first?.userData.lastPlayed == lastNight.addingTimeInterval(-24 * 60 * 60))
        let query = try query(of: mock.requests.last)
        #expect(query.contains(URLQueryItem(name: "isPlayed", value: "true")))
        #expect(query.contains(URLQueryItem(name: "includeItemTypes", value: "Movie")))
        #expect(query.filter { $0.name == "sortBy" }.map(\.value) == ["DatePlayed", "SortName"])
        #expect(query.contains(URLQueryItem(name: "limit", value: "50")))
        // Only which and when.
        #expect(query.contains(URLQueryItem(name: "enableImages", value: "false")))
        #expect(!query.contains { $0.name == "fields" })
    }

    @Test func listsTheMoviesWatchedWithWhatATasteWeighs() async throws {
        var arrival = movie("Arrival", playedDaysBefore: 1)
        arrival.genres = ["Science Fiction"]
        arrival.people = [MockJellyfinServer.Person(name: "Denis Villeneuve", type: "Director"), MockJellyfinServer.Person(name: "Amy Adams")]
        arrival.studios = ["Lava Bear"]
        let mock = MockJellyfinServer(items: [arrival, movie("Heat")])
        let session = try await signIn(to: mock)

        let watched = try await client.watchedMoviesWithDetails(for: session, limit: 50)

        #expect(watched.map { $0.item.name } == ["Arrival"])
        #expect(watched.first?.item.genres == ["Science Fiction"])
        #expect(watched.first?.details.credits.map(\.name) == ["Denis Villeneuve", "Amy Adams"])
        #expect(watched.first?.details.credits.map(\.kind) == [.director, .actor])
        #expect(watched.first?.details.studios == ["Lava Bear"])
        // The sample file's default audio is English.
        #expect(watched.first?.details.version?.audio.first { $0.isDefault }?.language == "eng")
        let fields = try query(of: mock.requests.last).filter { $0.name == "fields" }.map(\.value)
        #expect(fields == ["Genres", "People", "Studios", "MediaSources"])
    }

    // MARK: What hasn't been watched

    @Test func listsUnwatchedMoviesWithThePeopleAskedForTheBestRatedFirst() async throws {
        let villeneuve = MockJellyfinServer.Person(name: "Denis Villeneuve", type: "Director")
        var prisoners = movie("Prisoners")
        prisoners.people = [villeneuve]
        prisoners.communityRating = 8.1
        var enemy = movie("Enemy")
        enemy.people = [villeneuve]
        enemy.communityRating = 6.9
        var sicario = movie("Sicario", playedDaysBefore: 3)
        sicario.people = [villeneuve]
        let mock = MockJellyfinServer(items: [enemy, sicario, movie("Heat"), prisoners])
        let session = try await signIn(to: mock)

        let found = try await client.unwatchedMovies(for: session, featuring: [villeneuve.id], limit: 60)

        #expect(found.map { $0.item.name } == ["Prisoners", "Enemy"])
        #expect(found.first?.details.credits.map(\.name) == ["Denis Villeneuve"])
        let query = try query(of: mock.requests.last)
        #expect(query.contains(URLQueryItem(name: "personIds", value: villeneuve.id)))
        #expect(query.contains(URLQueryItem(name: "isPlayed", value: "false")))
        #expect(query.contains(URLQueryItem(name: "limit", value: "60")))
        #expect(query.filter { $0.name == "sortBy" }.map(\.value) == ["CommunityRating", "SortName"])
        // As cards show them, with what a taste weighs.
        #expect(query.filter { $0.name == "fields" }.map(\.value) == ["Overview", "Genres", "PrimaryImageAspectRatio", "DateCreated", "ProviderIds", "People", "Studios", "MediaSources"])
        #expect(query.contains(URLQueryItem(name: "enableImages", value: "true")))
    }

    @Test func listsUnwatchedMoviesInTheGenresAskedFor() async throws {
        var contact = movie("Contact")
        contact.genres = ["Science Fiction", "Drama"]
        var heat = movie("Heat")
        heat.genres = ["Crime"]
        var amelie = movie("Amélie")
        amelie.genres = ["Romance"]
        let mock = MockJellyfinServer(items: [contact, heat, amelie])
        let session = try await signIn(to: mock)

        let found = try await client.unwatchedMovies(for: session, inGenres: ["Science Fiction", "Crime"], limit: 60)

        #expect(found.map { $0.item.name } == ["Contact", "Heat"])
        #expect(try query(of: mock.requests.last).filter { $0.name == "genres" }.map(\.value) == ["Science Fiction", "Crime"])
    }

    @Test func asksForNoUnwatchedMoviesWithoutAnyoneOrAGenre() async throws {
        let mock = MockJellyfinServer(items: [movie("Heat")])
        let session = try await signIn(to: mock)
        let requests = mock.requests.count

        #expect(try await client.unwatchedMovies(for: session, featuring: [], limit: 60).isEmpty)
        #expect(try await client.unwatchedMovies(for: session, inGenres: [], limit: 60).isEmpty)
        #expect(mock.requests.count == requests)
    }
}
