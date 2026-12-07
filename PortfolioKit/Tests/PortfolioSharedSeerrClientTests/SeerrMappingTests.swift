import Foundation
import PortfolioShared
import Testing

@testable import PortfolioSharedSeerrClient

/// Where asking for a movie has got to, from what Seerr knows of it, how much of it has downloaded, what
/// someone is credited on, and where its images are.
struct SeerrMappingTests {
    /// Seerr's record of a movie, as its server sends one: its downloads, as `DownloadingItem`s, by size
    /// and what's left, in bytes.
    func media(
        _ status: Int?,
        status4k: Int? = nil,
        requests: [(id: Int, status: Int, is4k: Bool)] = [],
        downloads: [(size: Double, left: Double)] = [],
        downloads4k: [(size: Double, left: Double)] = []
    ) throws -> SeerrAPI.MediaInfo {
        func items(_ downloads: [(size: Double, left: Double)]) -> [[String: Any]] {
            downloads.map { ["mediaType": "movie", "externalId": 7, "size": $0.size, "sizeLeft": $0.left, "status": "downloading", "timeLeft": "00:10:00", "title": "Dune"] }
        }
        var json: [String: Any] = [
            "requests": requests.map { ["id": $0.id, "status": $0.status, "is4k": $0.is4k] },
            "downloadStatus": items(downloads),
            "downloadStatus4k": items(downloads4k),
        ]
        json["status"] = status
        json["status4k"] = status4k
        return try JSONDecoder().decode(SeerrAPI.MediaInfo.self, from: JSONSerialization.data(withJSONObject: json))
    }

    @Test func readsAvailabilityFirst() throws {
        #expect(MediaRequest.Status(nil) == .notRequested)
        #expect(MediaRequest.Status(try media(1)) == .notRequested)
        #expect(MediaRequest.Status(try media(2)) == .requested)
        #expect(MediaRequest.Status(try media(3)) == .approved)
        #expect(MediaRequest.Status(try media(4)) == .partiallyAvailable)
        #expect(MediaRequest.Status(try media(5)) == .available)
    }

    // MARK: Downloads

    @Test func readsAnApprovedMovieDownloadingWithHowMuchHasArrived() throws {
        let downloading = MediaRequest.Status(try media(3, downloads: [(size: 4_000, left: 3_000)]))

        #expect(downloading == .downloading(progress: 0.25))
    }

    @Test func addsUpEveryDownloadOfIt() throws {
        // Radarr can be fetching more than one file for a movie at once.
        let status = MediaRequest.Status(try media(3, downloads: [(size: 3_000, left: 0), (size: 1_000, left: 1_000)]))

        #expect(status == .downloading(progress: 0.75))
    }

    @Test func readsThe4KVersionsDownloadOnlyWhenItsTheOnlyOne() throws {
        #expect(MediaRequest.Status(try media(3, downloads4k: [(size: 2_000, left: 500)])) == .downloading(progress: 0.75))
        #expect(MediaRequest.Status(try media(3, downloads: [(size: 2_000, left: 2_000)], downloads4k: [(size: 2_000, left: 0)]))
            == .downloading(progress: 0))
    }

    @Test func startsADownloadWhoseSizeIsntKnownYetAtNothing() throws {
        #expect(MediaRequest.Status(try media(3, downloads: [(size: 0, left: 0)])) == .downloading(progress: 0))
    }

    @Test func readsADownloadOnlyOnceItsApproved() throws {
        // On the server already, as Radarr fetches a better copy, or still waiting for approval.
        #expect(MediaRequest.Status(try media(5, downloads: [(size: 4_000, left: 1_000)])) == .available)
        #expect(MediaRequest.Status(try media(2, downloads: [(size: 4_000, left: 1_000)])) == .requested)
        // Approved with nothing downloading yet: waiting for its download to start.
        #expect(MediaRequest.Status(try media(3)) == .approved)
    }

    @Test func readsARequestsDownloadFromItsMedia() throws {
        let json: [String: Any] = [
            "id": 9, "status": 2, "is4k": false,
            "media": ["status": 3, "downloadStatus": [["size": 1_000, "sizeLeft": 100]], "downloadStatus4k": []],
        ]
        let request = try JSONDecoder().decode(SeerrAPI.Request.self, from: JSONSerialization.data(withJSONObject: json))

        #expect(MediaRequest(request).status == .downloading(progress: 0.9))
    }

    // MARK: Credits

    @Test func readsTheMoviesSomeoneIsCreditedOnLeavingOutShows() throws {
        let json: [String: Any] = [
            "id": 137_427,
            "cast": [
                ["id": 1, "mediaType": "movie", "title": "Prisoners", "popularity": 30.5, "character": "Himself", "adult": false],
                // A show has a name and no title.
                ["id": 2, "mediaType": "tv", "name": "Dune: Prophecy", "popularity": 80, "character": "Himself", "adult": false],
            ],
            "crew": [
                ["id": 3, "mediaType": "movie", "title": "Arrival", "popularity": 50, "job": "Director", "department": "Directing",
                 "mediaInfo": ["status": 3, "downloadStatus": [], "downloadStatus4k": []]],
            ],
        ]
        let credits = try JSONDecoder().decode(SeerrAPI.CombinedCredits.self, from: JSONSerialization.data(withJSONObject: json))

        #expect(credits.cast?.compactMap(\.movie).map(\.title) == ["Prisoners"])
        let arrival = try #require(credits.crew?.first)
        #expect(arrival.job == "Director")
        #expect(arrival.popularity == 50)
        #expect(arrival.movie.flatMap { MediaItem($0).requestStatus } == .approved)
    }

    @Test func readsADeclinedRequestFromTheLatestOne() throws {
        // Turning a request down leaves the movie unknown to Seerr again.
        #expect(MediaRequest.Status(try media(1, requests: [(1, 2, false), (2, 3, false)])) == .declined)
        #expect(MediaRequest.Status(try media(1, requests: [(1, 3, false), (2, 1, false)])) == .requested)
    }

    @Test func readsThe4KVersionOnlyWhileTheStandardOneIsntAskedFor() throws {
        // Asked for only in 4K: asked for, not one to ask for again.
        #expect(MediaRequest.Status(try media(1, status4k: 2, requests: [(1, 1, true)])) == .requested)
        #expect(MediaRequest.Status(try media(1, requests: [(1, 1, true)])) == .requested)
        #expect(MediaRequest.Status(try media(1, status4k: 3)) == .approved)
        #expect(MediaRequest.Status(try media(1, status4k: 3, downloads4k: [(1_000, 250)])) == .downloading(progress: 0.75))
        #expect(MediaRequest.Status(try media(1, status4k: 5)) == .available)
        // The standard version turned down, and the 4K one asked for since.
        #expect(MediaRequest.Status(try media(1, status4k: 2, requests: [(1, 3, false), (2, 1, true)])) == .requested)
        // The standard version asked for: that's where asking has got to, whatever the 4K one's doing.
        #expect(MediaRequest.Status(try media(2, status4k: 5)) == .requested)
        #expect(MediaRequest.Status(try media(1, requests: [(1, 1, false), (2, 2, true)])) == .requested)
        // A 4K request turned down leaves it to ask for.
        #expect(MediaRequest.Status(try media(1, requests: [(1, 3, true)])) == .notRequested)
    }

    @Test func readsARequestsAvailabilityInTheVersionItAsksFor() throws {
        func request(is4k: Bool, status: Int, media: [String: Any]) throws -> MediaRequest {
            let json: [String: Any] = ["id": 1, "status": status, "is4k": is4k, "media": media]
            return MediaRequest(try JSONDecoder().decode(SeerrAPI.Request.self, from: JSONSerialization.data(withJSONObject: json)))
        }
        // Its 4K version is there, and the standard one isn't.
        let fourK = try request(is4k: true, status: 5, media: ["status": 1, "status4k": 5])
        #expect(fourK.status == .available)
        let standard = try request(is4k: false, status: 1, media: ["status": 2, "status4k": 5])
        #expect(standard.status == .requested)
    }

    @Test func letsAMovieRemovedSinceBeAskedForAgain() throws {
        #expect(MediaRequest.Status(try media(7, requests: [(1, 5, false)])) == .notRequested)
    }

    @Test func readsARequestsOwnStatus() {
        #expect(MediaRequest.Status(request: 1) == .requested)
        #expect(MediaRequest.Status(request: 2) == .approved)
        #expect(MediaRequest.Status(request: 3) == .declined)
        // Approved, but it didn't reach Radarr: whoever runs Seerr sends it again.
        #expect(MediaRequest.Status(request: 4) == .approved)
        #expect(MediaRequest.Status(request: 5) == .available)
    }

    @Test func readsWhenAMovieFirstCameOutOnDigitalOrDiscAnywhere() throws {
        func details(_ releases: [(country: String, dates: [(type: Int, date: String)])]) throws -> MediaItemDetails {
            let json: [String: Any] = [
                "id": 1,
                "title": "Dune",
                "releaseDate": "2021-09-15",
                "releases": ["results": releases.map { country in
                    ["iso_3166_1": country.country, "release_dates": country.dates.map { ["certification": "", "type": $0.type, "release_date": $0.date, "note": ""] }]
                }],
            ]
            return MediaItemDetails(try JSONDecoder().decode(SeerrAPI.MovieDetails.self, from: JSONSerialization.data(withJSONObject: json)))
        }

        // The earliest digital (4) or physical (5) release, in any country; theatrical ones (1–3) and TV
        // (6) don't count.
        let found = try details([
            ("US", [(3, "2021-10-22T00:00:00.000Z"), (4, "2021-12-01T00:00:00.000Z"), (5, "2022-01-11T00:00:00.000Z")]),
            ("GB", [(2, "2021-09-15T00:00:00.000Z"), (5, "2021-11-29T00:00:00.000Z")]),
            ("DE", [(6, "2021-11-01T00:00:00.000Z")]),
        ])
        #expect(found.homeReleaseDate == (try Date("2021-11-29T00:00:00Z", strategy: .iso8601)))
        // Only in theaters, or nothing known: none.
        #expect(try details([("US", [(3, "2021-10-22T00:00:00.000Z")])]).homeReleaseDate == nil)
        #expect(try details([]).homeReleaseDate == nil)
    }

    @Test func findsImagesOnTMDbAtTheSmallestSizeThatCovers() {
        let resolver = SeerrImageResolver()
        let movie = MediaItem(id: "seerr-movie-1", name: "Dune", kind: .movie, images: [.primary: "/poster.jpg", .backdrop(): "/backdrop.jpg"], isOnServer: false)

        #expect(resolver.url(for: movie, .primary, pixelSize: CGSize(width: 300, height: 450))?.absoluteString == "https://image.tmdb.org/t/p/w342/poster.jpg")
        #expect(resolver.url(for: movie, .backdrop(), pixelSize: CGSize(width: 1200, height: 675))?.absoluteString == "https://image.tmdb.org/t/p/w1280/backdrop.jpg")
        // The screen of a 4K TV is wider than any of TMDb's sizes.
        #expect(resolver.url(for: movie, .backdrop(), pixelSize: CGSize(width: 3840, height: 2160))?.absoluteString == "https://image.tmdb.org/t/p/original/backdrop.jpg")
        #expect(resolver.url(for: movie, .logo, pixelSize: CGSize(width: 300, height: 100)) == nil)
        #expect(resolver.url(for: Person(id: "tmdb-person-1", name: "Zendaya", imageTag: "/zendaya.jpg"), pixelSize: CGSize(width: 150, height: 150))?
            .absoluteString == "https://image.tmdb.org/t/p/w185/zendaya.jpg")
        // Cast & Crew's circle at 1080p, which w185 doesn't cover: 632 tall, 421 wide.
        #expect(resolver.url(for: Person(id: "tmdb-person-1", name: "Zendaya", imageTag: "/zendaya.jpg"), pixelSize: CGSize(width: 300, height: 300))?
            .absoluteString == "https://image.tmdb.org/t/p/h632/zendaya.jpg")
        #expect(resolver.url(for: Person(id: "tmdb-person-1", name: "Zendaya", imageTag: "/zendaya.jpg"), pixelSize: CGSize(width: 520, height: 520))?
            .absoluteString == "https://image.tmdb.org/t/p/original/zendaya.jpg")
    }

    // MARK: Original titles

    @Test func readsAnOriginalTitleOnlyWhereItDiffersFromTheTitleListed() throws {
        func movie(_ title: String, original: String?) throws -> MediaItem {
            var json: [String: Any] = ["id": 968_628, "title": title]
            json["originalTitle"] = original
            return MediaItem(try JSONDecoder().decode(SeerrAPI.MovieResult.self, from: JSONSerialization.data(withJSONObject: json)))
        }
        func show(_ name: String, original: String?) throws -> MediaItem {
            var json: [String: Any] = ["id": 75_208, "name": name]
            json["originalName"] = original
            return MediaItem(try JSONDecoder().decode(SeerrAPI.ShowResult.self, from: JSONSerialization.data(withJSONObject: json)))
        }

        #expect(try movie("Hong Kong porno guide: Onna asobi no passport", original: "香港ポルノガイド　女遊びのパスポート").originalTitle
            == "香港ポルノガイド　女遊びのパスポート")
        #expect(try movie("Arrival", original: "Arrival").originalTitle == nil)
        #expect(try movie("Arrival", original: "").originalTitle == nil)
        #expect(try movie("Arrival", original: nil).originalTitle == nil)
        #expect(try show("Asobi Asobase - workshop of fun -", original: "あそびあそばせ").originalTitle == "あそびあそばせ")
        #expect(try show("Severance", original: "Severance").originalTitle == nil)
    }
}
