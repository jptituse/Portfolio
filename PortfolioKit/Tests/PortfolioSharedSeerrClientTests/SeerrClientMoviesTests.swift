import Foundation
import PortfolioShared
import PortfolioSharedTestSupport
import Testing

@testable import PortfolioSharedSeerrClient

/// What Seerr suggests for a movie someone watched, a movie's details, and requesting it.
struct SeerrClientMoviesTests {
    let client = SeerrClient.mocked

    /// Someone signed in to `seerr` with their Jellyfin password.
    func signIn(to seerr: MockSeerrServer) async throws -> SeerrSession {
        let server = try await client.validateServer(at: seerr.url)
        return try await client.signIn(to: server, username: "alex", password: "hunter2")
    }

    /// A Seerr whose movie 1, Arrival, someone watched.
    func makeSeerr(
        recommendations: [MockSeerrServer.Movie],
        similar: [MockSeerrServer.Movie] = [],
        canRequest: Bool = true,
        autoApproves: Bool = false
    ) -> MockSeerrServer {
        var watched = MockSeerrServer.Movie(id: 1, title: "Arrival")
        watched.recommendations = recommendations.map(\.id)
        watched.similar = similar.map(\.id)
        var movies = [watched]
        for movie in recommendations + similar where !movies.contains(where: { $0.id == movie.id }) {
            movies.append(movie)
        }
        return MockSeerrServer(jellyfin: MockJellyfinServer(), canRequest: canRequest, autoApproves: autoApproves, movies: movies)
    }

    // MARK: Suggestions

    @Test func suggestsTheRecommendedMoviesThenTheSimilarOnesEachOnce() async throws {
        let dune = MockSeerrServer.Movie(id: 2, title: "Dune")
        let contact = MockSeerrServer.Movie(id: 3, title: "Contact")
        let interstellar = MockSeerrServer.Movie(id: 4, title: "Interstellar")
        let seerr = makeSeerr(recommendations: [dune, contact], similar: [contact, interstellar])
        let session = try await signIn(to: seerr)

        let suggested = try await client.suggestedMovies(like: 1, session: session)

        #expect(suggested.map(\.name) == ["Dune", "Contact", "Interstellar"])
        #expect(suggested.map(\.tmdbID) == [2, 3, 4])
        let paths = seerr.requests.compactMap(\.url?.path)
        #expect(paths.contains("/api/v1/movie/1/recommendations"))
        #expect(paths.contains("/api/v1/movie/1/similar"))
    }

    @Test func marksWhatItSuggestsAsNotOnTheServer() async throws {
        var dune = MockSeerrServer.Movie(id: 438_631, title: "Dune", posterPath: "/poster.jpg", backdropPath: "/backdrop.jpg", releaseDate: "2021-09-15")
        dune.overview = "A noble family becomes embroiled in a war."
        dune.voteAverage = 7.8
        let seerr = makeSeerr(recommendations: [dune])
        let session = try await signIn(to: seerr)

        let suggested = try #require(try await client.suggestedMovies(like: 1, session: session).first)

        #expect(suggested.id == "seerr-movie-438631")
        #expect(!suggested.isOnServer)
        #expect(suggested.kind == .movie)
        #expect(suggested.overview == "A noble family becomes embroiled in a war.")
        #expect(suggested.productionYear == 2021)
        #expect(suggested.premiereDate == Date(timeIntervalSince1970: 1_631_664_000))
        #expect(suggested.communityRating == 7.8)
        #expect(suggested.images == [.primary: "/poster.jpg", .backdrop(): "/backdrop.jpg"])
        #expect(suggested.primaryImageAspectRatio == 2.0 / 3)
    }

    @Test func leavesOutWhatSeerrHasOnItsServerBlocklistedAndAdultMovies() async throws {
        var available = MockSeerrServer.Movie(id: 2, title: "On Seerr's Server")
        available.mediaStatus = 5
        var blocklisted = MockSeerrServer.Movie(id: 3, title: "Blocklisted")
        blocklisted.mediaStatus = 6
        var adult = MockSeerrServer.Movie(id: 4, title: "Adult")
        adult.adult = true
        var requested = MockSeerrServer.Movie(id: 5, title: "Requested")
        requested.mediaStatus = 2
        let posterless = MockSeerrServer.Movie(id: 6, title: "Without a Poster", posterPath: nil)
        let seerr = makeSeerr(recommendations: [available, blocklisted, adult, requested, posterless])
        let session = try await signIn(to: seerr)

        let suggested = try await client.suggestedMovies(like: 1, session: session)

        #expect(suggested.map(\.name) == ["Requested"])
    }

    @Test func asksForTheFirstPageOfEachList() async throws {
        let seerr = makeSeerr(recommendations: [.init(id: 2, title: "Dune")])
        let session = try await signIn(to: seerr)

        _ = try await client.suggestedMovies(like: 1, session: session)

        let request = try #require(seerr.requests.first { $0.url?.path == "/api/v1/movie/1/recommendations" })
        #expect(request.url?.query == "page=1")
    }

    @Test func saysWhenSeerrHasLetTheSessionGo() async throws {
        let seerr = makeSeerr(recommendations: [.init(id: 2, title: "Dune")])
        let session = try await signIn(to: seerr)
        seerr.expireAllSessions()

        await #expect(throws: SeerrError.signedOut) { try await client.suggestedMovies(like: 1, session: session) }
    }

    // MARK: A movie

    @Test func describesAMovieAsItsCardAndPageShowIt() async throws {
        var dune = MockSeerrServer.Movie(id: 2, title: "Dune", releaseDate: "2021-09-15")
        dune.runtime = 155
        dune.genres = ["Science Fiction", "Adventure"]
        dune.certification = "PG-13"
        dune.cast = ["Timothée Chalamet", "Rebecca Ferguson"]
        dune.director = "Denis Villeneuve"
        dune.criticsScore = 83
        dune.budget = 165_000_000
        dune.revenue = 402_027_830
        dune.spokenLanguages = ["en", "zh"]
        let seerr = makeSeerr(recommendations: [dune])
        let session = try await signIn(to: seerr)

        let (item, details) = try await client.movie(2, region: "GB", session: session)

        #expect(item.name == "Dune")
        #expect(item.runtime == .seconds(155 * 60))
        #expect(item.genres == ["Science Fiction", "Adventure"])
        // Rated in the US, with none given in Great Britain.
        #expect(item.officialRating == "PG-13")
        #expect(!item.isOnServer)
        #expect(details.credits.map(\.name) == ["Timothée Chalamet", "Rebecca Ferguson", "Denis Villeneuve"])
        #expect(details.credits.map(\.kind) == [.actor, .actor, .director])
        #expect(details.credits.first?.imageTag == "/person0.jpg")
        #expect(details.studios == ["Studio"])
        #expect(details.countries == ["United States of America"])
        #expect(details.criticRating == 83)
        #expect(details.originalLanguage == "en")
        #expect(details.spokenLanguages == ["en", "zh"])
        #expect(details.budget == 165_000_000)
        #expect(details.revenue == 402_027_830)
        #expect(item.requestStatus == .notRequested)
        let paths = seerr.requests.compactMap(\.url?.path)
        #expect(paths.contains("/api/v1/movie/2/ratings"))
    }

    @Test func describesAMovieWithoutWhatTMDbOrRottenTomatoesDontKnow() async throws {
        let seerr = makeSeerr(recommendations: [.init(id: 2, title: "Dune")])
        let session = try await signIn(to: seerr)

        // Seerr finds no Rotten Tomatoes scores for it, and TMDb has no budget or box office.
        let details = try await client.movie(2, session: session).details

        #expect(details.criticRating == nil)
        #expect(details.budget == nil)
        #expect(details.revenue == nil)
    }

    @Test func findsAMoviesTrailerOnYouTube() async throws {
        let seerr = makeSeerr(recommendations: [.init(id: 2, title: "Dune")])
        // TMDb's order: a featurette, a teaser, the trailer on another site, then on YouTube.
        seerr.movies[1].videos = [
            .init(key: "making-of", type: "Featurette"),
            .init(key: "teaser", type: "Teaser"),
            .init(key: "elsewhere", site: "Vimeo"),
            .init(key: "n9xhJrPXop4"),
        ]
        let session = try await signIn(to: seerr)

        #expect(try await client.movie(2, session: session).details.youTubeTrailerID == "n9xhJrPXop4")
    }

    @Test func takesATeaserForAMovieWithoutATrailerAndNothingElse() async throws {
        let seerr = makeSeerr(recommendations: [.init(id: 2, title: "Dune"), .init(id: 3, title: "Contact")])
        seerr.movies[1].videos = [.init(key: "clip", type: "Clip"), .init(key: "teaser", type: "Teaser")]
        seerr.movies[2].videos = [.init(key: "clip", type: "Clip"), .init(key: "making-of", type: "Featurette")]
        let session = try await signIn(to: seerr)

        #expect(try await client.movie(2, session: session).details.youTubeTrailerID == "teaser")
        #expect(try await client.movie(3, session: session).details.youTubeTrailerID == nil)
    }

    @Test func saysWhereAskingForEachMovieItSuggestsHasGotTo() async throws {
        var requested = MockSeerrServer.Movie(id: 2, title: "Requested")
        requested.mediaStatus = 2
        var approved = MockSeerrServer.Movie(id: 3, title: "Approved")
        approved.mediaStatus = 3
        var declined = MockSeerrServer.Movie(id: 4, title: "Declined")
        // Declining a request leaves the movie unknown to Seerr again.
        declined.mediaStatus = 1
        let unknown = MockSeerrServer.Movie(id: 5, title: "Unknown")
        let seerr = makeSeerr(recommendations: [requested, approved, declined, unknown])
        let session = try await signIn(to: seerr)

        let suggested = try await client.suggestedMovies(like: 1, session: session)

        #expect(suggested.map(\.requestStatus) == [.requested, .approved, .notRequested, .notRequested])
    }

    // MARK: Downloads

    @Test func saysHowMuchOfASuggestionDownloadingHasArrived() async throws {
        var downloading = MockSeerrServer.Movie(id: 2, title: "Downloading")
        downloading.mediaStatus = 3
        downloading.downloads = [.init(size: 8_000_000_000, sizeLeft: 2_000_000_000)]
        let seerr = makeSeerr(recommendations: [downloading])
        let session = try await signIn(to: seerr)

        let suggested = try await client.suggestedMovies(like: 1, session: session)

        #expect(suggested.map(\.requestStatus) == [.downloading(progress: 0.75)])
    }

    @Test func saysHowMuchOfAMovieDownloadingHasArrivedOnItsDetails() async throws {
        var dune = MockSeerrServer.Movie(id: 2, title: "Dune")
        dune.mediaStatus = 3
        dune.downloads = [.init(size: 1_000, sizeLeft: 600)]
        let seerr = makeSeerr(recommendations: [dune])
        let session = try await signIn(to: seerr)

        #expect(try await client.movie(2, session: session).item.requestStatus == .downloading(progress: 0.4))
    }

    @Test func followsARequestAsItDownloadsWithoutReadingTheRestOfTheMovieAgain() async throws {
        let seerr = makeSeerr(recommendations: [.init(id: 2, title: "Dune")], autoApproves: true)
        let session = try await signIn(to: seerr)
        _ = try await client.requestMovie(2, session: session)
        #expect(try await client.requestStatus(ofMovie: 2, session: session) == .approved)

        seerr.movies[1].downloads = [.init(size: 1_000, sizeLeft: 900)]
        #expect(try await client.requestStatus(ofMovie: 2, session: session) == .downloading(progress: 0.1))

        seerr.movies[1].downloads = []
        seerr.movies[1].mediaStatus = 5
        #expect(try await client.requestStatus(ofMovie: 2, session: session) == .available)
        // Its details alone, without Rotten Tomatoes' scores.
        #expect(!seerr.requests.contains { $0.url?.path == "/api/v1/movie/2/ratings" })
    }

    // MARK: Requesting

    @Test func requestsAMovieAsWhoeversSignedIn() async throws {
        let seerr = makeSeerr(recommendations: [.init(id: 2, title: "Dune")])
        let session = try await signIn(to: seerr)

        let request = try await client.requestMovie(2, session: session)

        #expect(request.status == .requested)
        // A movie request, by its TMDb ID, as the spec's body has it; the mock takes no other.
        #expect(seerr.movieRequests.map(\.tmdbID) == [2])
        #expect(seerr.movieRequests.map(\.requestedBy) == ["alex"])
        #expect(try await client.movie(2, session: session).item.requestStatus == .requested)
    }

    @Test func showsARequestApprovedAtOnce() async throws {
        let seerr = makeSeerr(recommendations: [.init(id: 2, title: "Dune")], autoApproves: true)
        let session = try await signIn(to: seerr)

        #expect(try await client.requestMovie(2, session: session).status == .approved)
        #expect(try await client.movie(2, session: session).item.requestStatus == .approved)
    }

    @Test func followsARequestAsItsApprovedAndAdded() async throws {
        let seerr = makeSeerr(recommendations: [.init(id: 2, title: "Dune")])
        let session = try await signIn(to: seerr)
        let request = try await client.requestMovie(2, session: session)

        seerr.setStatus(2, ofRequest: 1)
        #expect(try await client.request(request.id, session: session).status == .approved)

        seerr.setStatus(3, ofRequest: 1)
        #expect(try await client.request(request.id, session: session).status == .declined)

        seerr.setStatus(5, ofRequest: 1)
        seerr.movies[1].mediaStatus = 5
        #expect(try await client.request(request.id, session: session).status == .available)
        #expect(try await client.movie(2, session: session).item.requestStatus == .available)
    }

    @Test func saysWhenItsBeenAskedForAlready() async throws {
        let seerr = makeSeerr(recommendations: [.init(id: 2, title: "Dune")])
        let session = try await signIn(to: seerr)
        _ = try await client.requestMovie(2, session: session)

        await #expect(throws: SeerrError.alreadyRequested) { try await client.requestMovie(2, session: session) }
    }

    @Test func saysWhySeerrDoesntAllowARequest() async throws {
        let seerr = makeSeerr(recommendations: [.init(id: 2, title: "Dune")], canRequest: false)
        let session = try await signIn(to: seerr)

        await #expect(throws: SeerrError.notAllowed("You do not have permission to request movies.")) {
            try await client.requestMovie(2, session: session)
        }
    }

    @Test func tellsAnExpiredSessionFromARequestNotAllowed() async throws {
        let seerr = makeSeerr(recommendations: [.init(id: 2, title: "Dune")])
        let session = try await signIn(to: seerr)
        seerr.expireAllSessions()

        await #expect(throws: SeerrError.signedOut) { try await client.requestMovie(2, session: session) }
    }
}
