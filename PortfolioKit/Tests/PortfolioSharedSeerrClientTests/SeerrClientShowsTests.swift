import Foundation
import PortfolioShared
import PortfolioSharedTestSupport
import Testing

@testable import PortfolioSharedSeerrClient

/// Shows beyond the server, through Seerr: a show's details with its seasons and where asking for each has
/// got to, shows like it, its Sonarr servers, how Seerr takes seasons, and requests for seasons carrying
/// what was chosen.
struct SeerrClientShowsTests {
    let client = SeerrClient.mocked

    func signIn(to seerr: MockSeerrServer) async throws -> SeerrSession {
        let server = try await client.validateServer(at: seerr.url)
        return try await client.signIn(to: server, username: "alex", password: "hunter2")
    }

    /// Severance (TMDb 95396): its specials, two seasons with episodes and one still to air, the first
    /// there and the second asked for, in Seerr's own app.
    func makeSeerr(permissions: Int = MockSeerrServer.requestPermission) -> MockSeerrServer {
        let seerr = MockSeerrServer(jellyfin: MockJellyfinServer())
        seerr.permissions = ["alex": permissions]
        var show = MockSeerrServer.Show(id: 95396, name: "Severance", posterPath: "/severance.jpg", backdropPath: "/lumon.jpg", firstAirDate: "2022-02-17")
        show.overview = "Mark leads a team of office workers."
        show.genres = ["Drama", "Mystery"]
        show.contentRating = "TV-MA"
        show.seasons = [
            .init(number: 0, episodeCount: 2),
            .init(number: 1, episodeCount: 9, airDate: "2022-02-17"),
            .init(number: 2, episodeCount: 10, airDate: "2025-01-16"),
            .init(number: 3, episodeCount: 0),
        ]
        show.mediaStatus = 4
        show.seasonStatuses = [1: 5]
        show.cast = ["Adam Scott", "Britt Lower"]
        show.creators = ["Dan Erickson"]
        show.networks = ["Apple TV+"]
        show.status = "Returning Series"
        show.episodeRunTime = 50
        show.criticsScore = 97
        show.recommendations = [1, 2]
        show.similar = [2, 3, 4]
        seerr.shows = [
            show,
            MockSeerrServer.Show(id: 1, name: "Dark", firstAirDate: "2017-12-01"),
            MockSeerrServer.Show(id: 2, name: "Mr. Robot", firstAirDate: "2015-06-24"),
            {
                var all = MockSeerrServer.Show(id: 3, name: "Lost", firstAirDate: "2004-09-22")
                all.mediaStatus = 5
                return all
            }(),
            {
                var blocked = MockSeerrServer.Show(id: 4, name: "Blocked", firstAirDate: "2010-01-01")
                blocked.mediaStatus = 6
                return blocked
            }(),
        ]
        seerr.addRequest(forShow: 95396, seasons: [2], by: "jamie", at: .now)
        var sonarr = MockSeerrServer.SonarrServer(id: 0, name: "Sonarr", isDefault: true, activeProfileId: 4, activeDirectory: "/tv")
        sonarr.activeLanguageProfileId = 1
        sonarr.activeAnimeProfileId = 6
        sonarr.activeAnimeDirectory = "/anime"
        sonarr.profiles = [(1, "Any"), (4, "HD-1080p"), (6, "Anime")]
        sonarr.rootFolders = [("/tv", 3_000), ("/anime", 1_000)]
        sonarr.languageProfiles = [(1, "English"), (2, "Japanese")]
        var sonarr4K = MockSeerrServer.SonarrServer(id: 1, name: "Sonarr 4K", is4k: true, isDefault: true, activeProfileId: 5, activeDirectory: "/tv-4k")
        sonarr4K.profiles = [(5, "Ultra-HD")]
        sonarr4K.rootFolders = [("/tv-4k", 9_000)]
        seerr.sonarrServers = [sonarr, sonarr4K]
        return seerr
    }

    @Test func readsAShowWithItsSeasonsAndWhereAskingForEachHasGotTo() async throws {
        let seerr = makeSeerr()
        let session = try await signIn(to: seerr)

        let show = try await client.show(95396, region: "US", session: session)

        #expect(show.item.id == "seerr-tv-95396")
        #expect(show.item.kind == .series)
        #expect(!show.item.isOnServer)
        #expect(show.item.tmdbID == 95396)
        #expect(show.item.productionYear == 2022)
        #expect(show.item.runtime == .seconds(50 * 60))
        #expect(show.item.officialRating == "TV-MA")
        #expect(show.item.requestStatus == .partiallyAvailable)
        #expect(show.details.seasons.map(\.number) == [0, 1, 2, 3])
        #expect(show.details.seasons.map(\.episodeCount) == [2, 9, 10, 0])
        #expect(show.details.seasons[1].name == "Season 1")
        #expect(show.details.networks == ["Apple TV+"])
        #expect(show.details.showStatus == .returning)
        #expect(show.details.criticRating == 97)
        #expect(show.details.credits.map(\.name) == ["Dan Erickson", "Adam Scott", "Britt Lower"])
        #expect(show.details.credits.first?.kind == .creator)
        // The first season is there, and the second asked for in Seerr's own app, waiting for approval.
        #expect(show.seasons.standard == [1: .available, 2: .requested])
        #expect(show.seasons.fourK.isEmpty)
        #expect(show.seasons.isTaken(1, is4K: false))
        #expect(show.seasons.isTaken(2, is4K: false))
        #expect(!show.seasons.isTaken(2, is4K: true))
        #expect(!show.seasons.isTaken(0, is4K: false))
        #expect(!show.isAnime)
    }

    @Test func readsHowMuchOfASeasonHasDownloaded() async throws {
        let seerr = makeSeerr()
        seerr.shows[0].seasonStatuses = [1: 5, 2: 3]
        seerr.shows[0].downloads = [2: .init(size: 1_000, sizeLeft: 600)]
        let session = try await signIn(to: seerr)

        let (status, seasons) = try await client.requestStatus(ofShow: 95396, session: session)

        #expect(status == .partiallyAvailable)
        #expect(seasons.standard[1] == .available)
        #expect(seasons.standard[2] == .downloading(progress: 0.4))
        #expect(seasons.shownStatus(of: 2) == .downloading(progress: 0.4))
    }

    @Test func findsAShowsTrailerOnYouTube() async throws {
        let seerr = makeSeerr()
        seerr.shows[0].videos = [.init(key: "teaser", type: "Teaser"), .init(key: "xEQP4VVuyrY")]
        let session = try await signIn(to: seerr)

        #expect(try await client.show(95396, session: session).details.youTubeTrailerID == "xEQP4VVuyrY")
    }

    @Test func readsAnAnimeShowsKeyword() async throws {
        let seerr = makeSeerr()
        seerr.shows[0].isAnime = true
        let session = try await signIn(to: seerr)

        #expect(try await client.show(95396, session: session).isAnime)
    }

    @Test func suggestsShowsLikeOneLeavingOutThoseThereOrBlocklisted() async throws {
        let seerr = makeSeerr()
        let session = try await signIn(to: seerr)

        let suggested = try await client.suggestedShows(like: 95396, session: session)

        // Recommendations, then similar shows, each once, without Lost (all there) and the blocklisted one.
        #expect(suggested.map(\.name) == ["Dark", "Mr. Robot"])
        #expect(suggested.map(\.id) == ["seerr-tv-1", "seerr-tv-2"])
        #expect(suggested.allSatisfy { $0.kind == .series && !$0.isOnServer && $0.requestStatus == .notRequested })
        let paths = seerr.requests.compactMap(\.url?.path)
        #expect(paths.contains("/api/v1/tv/95396/recommendations"))
        #expect(paths.contains("/api/v1/tv/95396/similar"))
    }

    @Test func asksForTheSeasonsChosen() async throws {
        let seerr = makeSeerr()
        let session = try await signIn(to: seerr)

        let request = try await client.requestShow(95396, options: MovieRequestOptions(seasons: [0, 3, 2]), session: session)

        let body = try #require(seerr.requestBodies.last)
        #expect(body["mediaType"] as? String == "tv")
        #expect(body["mediaId"] as? Int == 95396)
        #expect(body["seasons"] as? [Int] == [0, 2, 3])
        #expect(body["is4k"] as? Bool == false)
        #expect(body["serverId"] == nil)
        // Seerr left out the season asked for already, and the specials, which it doesn't take here.
        #expect(request.seasons == [3])
        #expect(request.status == .requested)
    }

    @Test func asksForEverySeasonWithoutAChoice() async throws {
        let seerr = makeSeerr()
        // Nothing of it there yet.
        seerr.shows[0].mediaStatus = nil
        seerr.shows[0].seasonStatuses = [:]
        let session = try await signIn(to: seerr)

        let request = try await client.requestShow(95396, session: session)

        let body = try #require(seerr.requestBodies.last)
        #expect(body["seasons"] as? String == "all")
        #expect(Set(body.keys) == ["mediaType", "mediaId", "seasons"])
        // Every season with episodes but the specials, less the one asked for already.
        #expect(request.seasons == [1])
        #expect(seerr.movieRequests.count == 2)
        #expect(seerr.shows[0].mediaStatus == 2)
    }

    @Test func asksFor4KOnTheServerProfileFolderAndLanguageChosen() async throws {
        let seerr = makeSeerr(permissions: MockSeerrServer.requestPermission | MockSeerrServer.request4KTVPermission | MockSeerrServer.requestAdvancedPermission)
        let session = try await signIn(to: seerr)

        let options = MovieRequestOptions(is4K: true, seasons: [1, 2], serverID: 1, profileID: 5, rootFolder: "/tv-4k", languageProfileID: 2)
        let request = try await client.requestShow(95396, options: options, session: session)

        let body = try #require(seerr.requestBodies.last)
        #expect(body["is4k"] as? Bool == true)
        #expect(body["serverId"] as? Int == 1)
        #expect(body["profileId"] as? Int == 5)
        #expect(body["rootFolder"] as? String == "/tv-4k")
        #expect(body["languageProfileId"] as? Int == 2)
        // The 4K version keeps its own seasons: neither is asked for or there in it.
        #expect(request.seasons == [1, 2])
        #expect(request.is4K)
        let made = try #require(seerr.movieRequests.last)
        #expect(made.serverID == 1)
        #expect(made.languageProfileID == 2)
        #expect(seerr.shows[0].mediaStatus4k == 2)
    }

    @Test func saysWhenEverySeasonAskedForIsTakenAlready() async throws {
        let seerr = makeSeerr()
        let session = try await signIn(to: seerr)

        // Seerr answers 202, with nothing made.
        await #expect(throws: SeerrError.alreadyRequested) {
            try await client.requestShow(95396, options: MovieRequestOptions(seasons: [1, 2]), session: session)
        }
        #expect(seerr.movieRequests.count == 1)
    }

    @Test func isTurnedDownFor4KWithoutItsPermission() async throws {
        let seerr = makeSeerr()
        let session = try await signIn(to: seerr)

        await #expect(throws: SeerrError.notAllowed("You do not have permission to make 4K series requests.")) {
            try await client.requestShow(95396, options: MovieRequestOptions(is4K: true, seasons: [3]), session: session)
        }
    }

    @Test func readsHowSeerrTakesSeasons() async throws {
        let seerr = makeSeerr()
        seerr.partialRequestsEnabled = false
        seerr.enableSpecialEpisodes = true
        let session = try await signIn(to: seerr)

        let settings = try await client.requestSettings(session: session)

        #expect(settings == SeerrRequestSettings(partialRequests: false, specialEpisodes: true, movies4K: false, shows4K: true))
    }

    @Test func listsTheSonarrServersWithTheirLanguageProfilesAndAnimeDefaults() async throws {
        let seerr = makeSeerr()
        let session = try await signIn(to: seerr)

        let servers = try await client.sonarrServers(session: session)

        #expect(servers.map(\.name) == ["Sonarr", "Sonarr 4K"])
        let sonarr = try #require(servers.first)
        #expect(sonarr.languageProfiles == [.init(id: 1, name: "English"), .init(id: 2, name: "Japanese")])
        #expect(sonarr.defaultLanguageProfileID == 1)
        #expect(sonarr.defaultProfileID(isAnime: false) == 4)
        #expect(sonarr.defaultProfileID(isAnime: true) == 6)
        #expect(sonarr.defaultRootFolder(isAnime: true) == "/anime")
        #expect(sonarr.defaultLanguageProfileID(isAnime: true) == 1)
        // A Sonarr 4 has no language profiles.
        #expect(servers[1].languageProfiles.isEmpty)
        #expect(servers[1].defaultRootFolder(isAnime: true) == "/tv-4k")
    }

    @Test func readsWhoMayRequestShowsAndTheir4KVersions() {
        #expect(SeerrPermissions.request.canRequestShows)
        #expect(SeerrPermissions.requestTV.canRequestShows)
        #expect(!SeerrPermissions.requestMovie.canRequestShows)
        #expect(SeerrPermissions.request4KTV.canRequest4KShows)
        #expect(SeerrPermissions.request4K.canRequest4KShows)
        #expect(!SeerrPermissions.request4KMovie.canRequest4KShows)
        #expect(SeerrPermissions.admin.canRequest4KShows)
    }
}
