import Foundation
import PortfolioShared
import PortfolioSharedTestSupport
import Testing

@testable import PortfolioSharedJellyfinClient

struct JellyfinServerClientPeopleTests {
    let client = JellyfinServerClient.mocked

    func signIn(to mock: MockJellyfinServer) async throws -> UserSession {
        let server = try await client.validateServer(at: mock.url)
        return try await client.signIn(to: server, username: "alex", password: "hunter2")
    }

    /// Midnight UTC on a day, as Jellyfin gives days.
    func day(_ year: Int, _ month: Int, _ day: Int) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar.date(from: DateComponents(year: year, month: month, day: day))!
    }

    func item(_ name: String, _ type: String = "Movie", premiered: Date? = nil, year: Int? = nil, people: [MockJellyfinServer.Person] = []) -> MockJellyfinServer.Item {
        var item = MockJellyfinServer.Item(name: name, type: type)
        item.premiereDate = premiered
        item.productionYear = year
        item.people = people
        return item
    }

    func episode(of show: MockJellyfinServer.Item, people: [MockJellyfinServer.Person]) -> MockJellyfinServer.Item {
        var episode = item("An Episode of \(show.name)", "Episode", people: people)
        episode.seriesID = show.id
        episode.seriesName = show.name
        return episode
    }

    func queries(_ mock: MockJellyfinServer, of type: String) -> [[URLQueryItem]] {
        mock.requests.compactMap { request in
            guard request.url?.path == "/Items", let url = request.url,
                let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
                query.contains(URLQueryItem(name: "includeItemTypes", value: type)) else {
                return nil
            }
            return query
        }
    }

    @Test func findsWhoSomeoneIsFromTheirOwnItem() async throws {
        var margot = MockJellyfinServer.Person(name: "Margot Ellery", imageTag: "i-margot")
        margot.overview = "  Margot Ellery is an actor from the coast.\n"
        margot.birthDate = day(1931, 2, 14)
        margot.deathDate = day(2019, 9, 3)
        margot.birthplace = "Brest, Finistère, France"
        let mock = MockJellyfinServer(items: [item("The Lighthouse Keeper", people: [margot])])
        let session = try await signIn(to: mock)

        let details = try await client.details(of: Person(id: margot.id, name: "Margot Ellery"), session: session)

        #expect(details == PersonDetails(
            biography: "Margot Ellery is an actor from the coast.",
            birthDate: day(1931, 2, 14),
            deathDate: day(2019, 9, 3),
            birthplace: "Brest, Finistère, France"
        ))
        let request = try #require(mock.requests.last)
        let query = URLComponents(url: try #require(request.url), resolvingAgainstBaseURL: false)?.queryItems
        #expect(request.url?.path == "/Items/\(margot.id)")
        #expect(query?.contains(URLQueryItem(name: "userId", value: session.user.id)) == true)
    }

    // MARK: TMDb IDs

    @Test func findsSomeonesTMDbIDByTheirName() async throws {
        var director = MockJellyfinServer.Person(name: "Zoë Saldaña-Villeneuve", type: "Director")
        director.tmdbID = 137_427
        let mock = MockJellyfinServer(items: [item("Arrival", people: [director])])
        let session = try await signIn(to: mock)

        #expect(try await client.personTMDbID(named: "Zoë Saldaña-Villeneuve", session: session) == 137_427)
        // Named in the path, encoded once.
        let request = try #require(mock.requests.last)
        #expect(request.url?.path == "/Persons/Zoë Saldaña-Villeneuve")
        #expect(request.url?.absoluteString.contains("/Persons/Zo%C3%AB%20Salda%C3%B1a-Villeneuve?") == true)
        let query = URLComponents(url: try #require(request.url), resolvingAgainstBaseURL: false)?.queryItems
        #expect(query?.contains(URLQueryItem(name: "userId", value: session.user.id)) == true)
    }

    @Test func findsNoTMDbIDForSomeoneTheServerDoesntKnowOrKnowsNoneFor() async throws {
        let mock = MockJellyfinServer(items: [item("Arrival", people: [.init(name: "Amy Adams")])])
        let session = try await signIn(to: mock)

        #expect(try await client.personTMDbID(named: "Amy Adams", session: session) == nil)
        #expect(try await client.personTMDbID(named: "No One", session: session) == nil)
    }

    @Test func knowsNothingMoreOfSomeoneTheServerHasNothingOn() async throws {
        let margot = MockJellyfinServer.Person(name: "Margot Ellery")
        let mock = MockJellyfinServer(items: [item("The Lighthouse Keeper", people: [margot])])
        let session = try await signIn(to: mock)

        let details = try await client.details(of: Person(id: margot.id, name: "Margot Ellery"), session: session)

        #expect(details == PersonDetails())
    }

    @Test func findsEveryMovieSomeoneIsInPageByPageNewestFirst() async throws {
        let margot = MockJellyfinServer.Person(name: "Margot Ellery")
        let movies = [
            item("Harbor Lights", premiered: day(1962, 5, 1), people: [margot]),
            item("Salt", premiered: day(1975, 3, 2), people: [margot]),
            item("Undated", people: [margot]),
            item("Tidewater", year: 1975, people: [margot]),
            item("North Wind", premiered: day(1958, 11, 20), people: [margot]),
            item("Someone Else's", premiered: day(2001, 1, 1), people: [MockJellyfinServer.Person(name: "Noor Halvorsen")]),
        ]
        let mock = MockJellyfinServer(items: movies)
        let session = try await signIn(to: mock)

        let found = try await client.movies(featuring: Person(id: margot.id, name: "Margot Ellery"), session: session, pageSize: 2)

        // By premiere date, else the start of the year it was made, undated last.
        #expect(found.map(\.name) == ["Salt", "Tidewater", "Harbor Lights", "North Wind", "Undated"])
        // Every page, as the user, for the person.
        let asked = queries(mock, of: "Movie")
        #expect(asked.map { $0.first { $0.name == "startIndex" }?.value } == ["0", "2", "4"])
        for query in asked {
            #expect(query.contains(URLQueryItem(name: "userId", value: session.user.id)))
            #expect(query.contains(URLQueryItem(name: "personIds", value: margot.id)))
            #expect(query.contains(URLQueryItem(name: "limit", value: "2")))
        }
    }

    @Test func findsShowsSomeoneIsInOnlyOnSomeEpisodesThroughThoseEpisodes() async throws {
        let margot = MockJellyfinServer.Person(name: "Margot Ellery", type: "GuestStar")
        let regular = item("The Harbor", "Series", premiered: day(1990, 9, 1), people: [margot])
        let guest = item("Night Ferry", "Series", premiered: day(2004, 1, 5))
        let twice = item("Coastline", "Series", premiered: day(1981, 4, 12))
        let other = item("Inland", "Series", premiered: day(2010, 6, 6))
        let mock = MockJellyfinServer(items: [
            regular, guest, twice, other,
            // An episode of a show they're credited on as a whole: it's there once.
            episode(of: regular, people: [margot]),
            episode(of: guest, people: [margot]),
            episode(of: twice, people: [margot]),
            episode(of: twice, people: [margot]),
            episode(of: other, people: [MockJellyfinServer.Person(name: "Noor Halvorsen")]),
        ])
        let session = try await signIn(to: mock)

        let shows = try await client.shows(featuring: Person(id: margot.id, name: "Margot Ellery"), session: session, pageSize: 2)

        #expect(shows.map(\.name) == ["Night Ferry", "The Harbor", "Coastline"])
        #expect(shows.allSatisfy { $0.kind == .series })
        // Every page of their episodes, as the user.
        let episodes = queries(mock, of: "Episode")
        #expect(episodes.map { $0.first { $0.name == "startIndex" }?.value } == ["0", "2"])
        #expect(episodes.allSatisfy { $0.contains(URLQueryItem(name: "userId", value: session.user.id)) })
        // The shows found through them asked for together, as the user.
        let byID = mock.requests.compactMap { request -> [URLQueryItem]? in
            guard request.url?.path == "/Items", let url = request.url,
                let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
                query.contains(where: { $0.name == "ids" }) else {
                return nil
            }
            return query
        }
        #expect(byID.count == 1)
        #expect(byID.first?.contains(URLQueryItem(name: "userId", value: session.user.id)) == true)
    }

    @Test func listsAShowOnceThoughEveryPageOfEpisodesIsInIt() async throws {
        let margot = MockJellyfinServer.Person(name: "Margot Ellery")
        let show = item("Coastline", "Series")
        let mock = MockJellyfinServer(items: [show] + (1...5).map { _ in episode(of: show, people: [margot]) })
        let session = try await signIn(to: mock)

        let shows = try await client.shows(featuring: Person(id: margot.id, name: "Margot Ellery"), session: session, pageSize: 2)

        #expect(shows.map(\.name) == ["Coastline"])
        #expect(queries(mock, of: "Episode").count == 3)
    }

    @Test func putsWhatCameOutTogetherInOrderOfName() {
        let date = Date(timeIntervalSince1970: 0)
        let items = ["Tidewater", "harbor", "Salt"].map { MediaItem(id: $0, name: $0, kind: .movie, premiereDate: date) }

        #expect(JellyfinServerClient.newestFirst(items).map(\.name) == ["harbor", "Salt", "Tidewater"])
    }

    @Test func saysWhenTheServerNoLongerAcceptsTheSession() async throws {
        let margot = MockJellyfinServer.Person(name: "Margot Ellery")
        let mock = MockJellyfinServer(items: [item("Salt", people: [margot])])
        let session = try await signIn(to: mock)
        let expired = UserSession(server: session.server, user: session.user, accessToken: "expired")

        await #expect(throws: JellyfinError.unauthorized) {
            try await client.shows(featuring: Person(id: margot.id, name: "Margot Ellery"), session: expired)
        }
    }
}
