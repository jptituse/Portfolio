import Foundation
import PortfolioShared
import PortfolioSharedTestSupport
import Testing

@testable import PortfolioSharedSeerrClient

/// TMDb's API, for the logos Seerr's answers leave out and the keywords that say what a title is: the
/// key the app ships with, from its `Secrets.plist`, the logo chosen for a movie or a show, and their
/// keywords.
struct TMDbClientTests {
    // MARK: Keys

    @Test func takesAV3APIKeyAndNothingElse() throws {
        #expect(TMDbKey(MockTMDbServer.sampleAPIKey) != nil)
        // With what's around it.
        #expect(TMDbKey("  \(MockTMDbServer.sampleAPIKey.uppercased())\n") != nil)

        #expect(TMDbKey("") == nil)
        #expect(TMDbKey("0123456789abcdef") == nil)
        #expect(TMDbKey(String(MockTMDbServer.sampleAPIKey.dropLast()) + "g") == nil)
        // A build setting left unset, and an API Read Access Token, which isn't sent as one.
        #expect(TMDbKey("$(TMDB_API_KEY)") == nil)
        #expect(TMDbKey("eyJhbGciOiJIUzI1NiJ9.eyJhdWQiOiJ0ZXN0In0.c2lnbmF0dXJl") == nil)
    }

    /// Writes `contents` as a property list to a file of its own, as the app's `Secrets.plist`.
    func secrets(_ contents: Any) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "Secrets-\(UUID().uuidString).plist")
        try PropertyListSerialization.data(fromPropertyList: contents, format: .xml, options: 0).write(to: url)
        return url
    }

    @Test func readsTheKeyFromSecretsPlist() throws {
        let url = try secrets(["TMDbAPIKey": MockTMDbServer.sampleAPIKey])
        defer { try? FileManager.default.removeItem(at: url) }

        #expect(TMDbKey(secretsAt: url) == TMDbKey(MockTMDbServer.sampleAPIKey))
    }

    @Test func hasNoKeyWithoutSecretsPlistOrItsEntry() throws {
        #expect(TMDbKey(secretsAt: FileManager.default.temporaryDirectory.appending(path: "Missing-\(UUID().uuidString).plist")) == nil)

        let contents: [Any] = [
            [String: Any](),
            ["TMDbAPIKey": ""],
            ["TMDbAPIKey": "$(TMDB_API_KEY)"],
            ["TMDbAPIKey": 42],
            ["Other": MockTMDbServer.sampleAPIKey],
            [MockTMDbServer.sampleAPIKey],
        ]
        for content in contents {
            let url = try secrets(content)
            defer { try? FileManager.default.removeItem(at: url) }
            #expect(TMDbKey(secretsAt: url) == nil)
        }

        let notAPropertyList = FileManager.default.temporaryDirectory.appending(path: "Secrets-\(UUID().uuidString).plist")
        try Data("TMDbAPIKey = \(MockTMDbServer.sampleAPIKey)".utf8).write(to: notAPropertyList)
        defer { try? FileManager.default.removeItem(at: notAPropertyList) }
        #expect(TMDbKey(secretsAt: notAPropertyList) == nil)
    }

    @Test func neverShowsTheKeyItself() throws {
        let key = try #require(TMDbKey(MockTMDbServer.sampleAPIKey))

        for shown in ["\(key)", String(describing: key), String(reflecting: key)] {
            #expect(!shown.contains(MockTMDbServer.sampleAPIKey))
        }
        var dumped = ""
        dump(key, to: &dumped)
        #expect(!dumped.contains(MockTMDbServer.sampleAPIKey))
    }

    @Test func sendsTheKeyAsTheAPIKeyQueryItem() async throws {
        let tmdb = MockTMDbServer()
        let key = try #require(TMDbKey(MockTMDbServer.sampleAPIKey))

        _ = try await TMDbClient.mocked(tmdb).logo(of: .movie(1), language: "en", key: key)

        let request = try #require(tmdb.requests.first)
        #expect(request.url?.query()?.contains("api_key=\(MockTMDbServer.sampleAPIKey)") == true)
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
    }

    @Test func saysWhenTMDbCantBeReached() async throws {
        let key = try #require(TMDbKey(MockTMDbServer.sampleAPIKey))

        // No mock listens at TMDb's own address.
        await #expect(throws: TMDbError.unreachable) { try await TMDbClient.mocked.logo(of: .movie(1), language: "en", key: key) }
    }

    // MARK: Logos

    let arrival = 329_865

    func logo(among logos: [MockTMDbServer.Logo], language: String?) async throws -> (logo: String?, request: URLRequest?) {
        let tmdb = MockTMDbServer(movieLogos: [arrival: logos])
        let key = try #require(TMDbKey(MockTMDbServer.sampleAPIKey))
        let logo = try await TMDbClient.mocked(tmdb).logo(of: .movie(arrival), language: language, key: key)
        return (logo, tmdb.imageRequests.first)
    }

    @Test func asksOnlyForLogosInTheLanguageThenEnglishThenNone() async throws {
        let (_, request) = try await logo(among: [], language: "fr")

        let url = try #require(request?.url)
        #expect(url.path == "/3/movie/\(arrival)/images")
        let languages = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "include_image_language" }?.value
        #expect(languages == "fr,en,null")
        #expect(TMDbClient.logoLanguages(preferring: "en") == ["en", nil])
        #expect(TMDbClient.logoLanguages(preferring: nil) == ["en", nil])
    }

    @Test func picksTheLogoInTheLanguageFirst() async throws {
        let logos: [MockTMDbServer.Logo] = [
            .init("/english.png", language: "en", voteAverage: 9),
            .init("/french.png", language: "fr", voteAverage: 3),
            .init("/none.png", language: nil, voteAverage: 10),
        ]

        #expect(try await logo(among: logos, language: "fr").logo == "/french.png")
        #expect(try await logo(among: logos, language: "de").logo == "/english.png")
        #expect(try await logo(among: logos, language: "en").logo == "/english.png")
    }

    @Test func picksOneInNoLanguageWithoutOneInTheLanguageOrEnglish() async throws {
        let logos: [MockTMDbServer.Logo] = [.init("/none.png", language: nil), .init("/japanese.png", language: "ja")]

        #expect(try await logo(among: logos, language: "fr").logo == "/none.png")
    }

    @Test func picksTheBestRatedInALanguage() async throws {
        let logos: [MockTMDbServer.Logo] = [
            .init("/fair.png", language: "en", voteAverage: 5.2, voteCount: 3),
            .init("/best.png", language: "en", voteAverage: 5.6, voteCount: 2),
            .init("/tied.png", language: "en", voteAverage: 5.6, voteCount: 1),
        ]

        #expect(try await logo(among: logos, language: "en").logo == "/best.png")
    }

    @Test func leavesOutSVGs() async throws {
        let logos: [MockTMDbServer.Logo] = [
            .init("/drawing.svg", language: "en", voteAverage: 9),
            .init("/picture.png", language: "en", voteAverage: 4),
            .init("/other.SVG", language: "fr", voteAverage: 9),
        ]

        #expect(try await logo(among: logos, language: "fr").logo == "/picture.png")
        #expect(try await logo(among: [.init("/only.svg", language: "en")], language: "en").logo == nil)
    }

    @Test func hasNoneForATitleWithoutLogosOrUnknownToTMDb() async throws {
        #expect(try await logo(among: [], language: "en").logo == nil)

        let tmdb = MockTMDbServer()
        let key = try #require(TMDbKey(MockTMDbServer.sampleAPIKey))
        #expect(try await TMDbClient.mocked(tmdb).logo(of: .movie(1), language: "en", key: key) == nil)
    }

    @Test func asksForAShowsLogosAsAShows() async throws {
        let tmdb = MockTMDbServer(movieLogos: [1_399: [.init("/movie.png", language: "en")]], showLogos: [1_399: [.init("/show.png", language: "en")]])
        let key = try #require(TMDbKey(MockTMDbServer.sampleAPIKey))

        #expect(try await TMDbClient.mocked(tmdb).logo(of: .show(1_399), language: "en", key: key) == "/show.png")
        #expect(tmdb.imageRequests.first?.url?.path == "/3/tv/1399/images")
    }

    @Test func turnsAKeyTMDbDoesntTakeIntoAnError() async throws {
        let tmdb = MockTMDbServer(movieLogos: [arrival: [.init("/arrival.png", language: "en")]])
        let wrongKey = try #require(TMDbKey("ffffffffffffffffffffffffffffffff"))

        await #expect(throws: TMDbError.invalidKey) {
            try await TMDbClient.mocked(tmdb).logo(of: .movie(arrival), language: "en", key: wrongKey)
        }
    }

    // MARK: Keywords

    @Test func readsAMoviesKeywordsAndAShows() async throws {
        let tmdb = MockTMDbServer(movieKeywords: [7: ["time travel", "erotic movie"]], showKeywords: [7: ["softcore"]])
        let key = try #require(TMDbKey(MockTMDbServer.sampleAPIKey))
        let client = TMDbClient.mocked(tmdb)

        // A movie's are its `keywords`, a show's its `results`.
        #expect(try await client.keywords(of: .movie(7), key: key) == ["time travel", "erotic movie"])
        #expect(try await client.keywords(of: .show(7), key: key) == ["softcore"])
        #expect(tmdb.keywordRequests.compactMap(\.url?.path) == ["/3/movie/7/keywords", "/3/tv/7/keywords"])
        #expect(tmdb.keywordRequests.allSatisfy { $0.url?.query()?.contains("api_key=\(MockTMDbServer.sampleAPIKey)") == true })
    }

    @Test func hasNoKeywordsForATitleTMDbDoesntHave() async throws {
        let tmdb = MockTMDbServer()
        let key = try #require(TMDbKey(MockTMDbServer.sampleAPIKey))
        tmdb.answer("/3/movie/8/keywords", with: 404)

        #expect(try await TMDbClient.mocked(tmdb).keywords(of: .movie(8), key: key).isEmpty)
    }

    @Test func waitsAsLongAsTMDbAsksWhenItsAskedTooOftenThenAsksAgain() async throws {
        let tmdb = MockTMDbServer(movieKeywords: [7: ["softcore"]])
        let key = try #require(TMDbKey(MockTMDbServer.sampleAPIKey))
        tmdb.answer("/3/movie/7/keywords", with: 429, times: 2, retryAfter: 0)

        #expect(try await TMDbClient.mocked(tmdb).keywords(of: .movie(7), key: key) == ["softcore"])
        #expect(tmdb.keywordRequests.count == 3)
    }

    @Test func givesUpOnceTMDbHasSaidItsAskedTooOftenThreeTimes() async throws {
        let tmdb = MockTMDbServer(movieKeywords: [7: ["softcore"]])
        let key = try #require(TMDbKey(MockTMDbServer.sampleAPIKey))
        tmdb.answer("/3/movie/7/keywords", with: 429, times: 3, retryAfter: 0)

        await #expect(throws: TMDbError.serverError(statusCode: 429)) {
            try await TMDbClient.mocked(tmdb).keywords(of: .movie(7), key: key)
        }
        #expect(tmdb.keywordRequests.count == TMDbClient.busyAttempts)
    }

    @Test func waitsNoLongerThanItsLimitWhateverTMDbAsks() {
        func response(retryAfter: String?) -> HTTPURLResponse {
            HTTPURLResponse(url: URL(string: "https://api.themoviedb.org")!, statusCode: 429, httpVersion: nil, headerFields: retryAfter.map { ["Retry-After": $0] })!
        }

        #expect(TMDbClient.busyWait(response(retryAfter: "2")) == .seconds(2))
        #expect(TMDbClient.busyWait(response(retryAfter: "3600")) == TMDbClient.busyWaitLimit)
        #expect(TMDbClient.busyWait(response(retryAfter: nil)) == .seconds(1))
        #expect(TMDbClient.busyWait(response(retryAfter: "soon")) == .seconds(1))
    }

    @Test func failsAKeywordsRequestTMDbFailsOrATurnedDownKey() async throws {
        let tmdb = MockTMDbServer(movieKeywords: [7: ["softcore"]])
        tmdb.answer("/3/movie/7/keywords", with: 500)
        let key = try #require(TMDbKey(MockTMDbServer.sampleAPIKey))
        let wrongKey = try #require(TMDbKey("ffffffffffffffffffffffffffffffff"))

        await #expect(throws: TMDbError.serverError(statusCode: 500)) {
            try await TMDbClient.mocked(tmdb).keywords(of: .movie(7), key: key)
        }
        await #expect(throws: TMDbError.invalidKey) {
            try await TMDbClient.mocked(tmdb).keywords(of: .movie(7), key: wrongKey)
        }
    }

    @Test func knowsMoviesAndShowsByTheirTMDbIDs() {
        #expect(TMDbTitle(MediaItem(id: "m", name: "Arrival", kind: .movie, tmdbID: 329_865)) == .movie(329_865))
        #expect(TMDbTitle(MediaItem(id: "s", name: "Severance", kind: .series, tmdbID: 95_396)) == .show(95_396))
        #expect(TMDbTitle(MediaItem(id: "e", name: "Pilot", kind: .episode, tmdbID: 1)) == nil)
        #expect(TMDbTitle(MediaItem(id: "n", name: "No ID", kind: .movie)) == nil)
    }
}
