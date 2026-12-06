import Foundation
import PortfolioShared
import PortfolioSharedTestSupport
import Testing

@testable import PortfolioSharedSeerrClient

/// What someone may choose as they request a movie: what Seerr lets them do, its Radarr servers with
/// their profiles and folders, and a request carrying what they chose.
struct SeerrClientRequestOptionsTests {
    let client = SeerrClient.mocked

    func signIn(to seerr: MockSeerrServer) async throws -> SeerrSession {
        let server = try await client.validateServer(at: seerr.url)
        return try await client.signIn(to: server, username: "alex", password: "hunter2")
    }

    /// A Seerr with Dune (TMDb 2), a standard server with two profiles and folders, and a 4K one.
    func makeSeerr(permissions: Int = MockSeerrServer.requestPermission) -> MockSeerrServer {
        let seerr = MockSeerrServer(jellyfin: MockJellyfinServer(), movies: [.init(id: 2, title: "Dune")])
        seerr.permissions = ["alex": permissions]
        var radarr = MockSeerrServer.RadarrServer(id: 0, name: "Radarr", isDefault: true, activeProfileId: 4, activeDirectory: "/movies")
        radarr.profiles = [(1, "Any"), (4, "HD-1080p")]
        radarr.rootFolders = [("/movies", 2_000), ("/movies-kids", 500)]
        var radarr4K = MockSeerrServer.RadarrServer(id: 1, name: "Radarr 4K", is4k: true, isDefault: true, activeProfileId: 5, activeDirectory: "/movies-4k")
        radarr4K.profiles = [(5, "Ultra-HD")]
        radarr4K.rootFolders = [("/movies-4k", 9_000)]
        seerr.radarrServers = [radarr, radarr4K]
        return seerr
    }

    @Test func readsWhatSomeoneMayDo() async throws {
        let seerr = makeSeerr(permissions: MockSeerrServer.requestPermission | MockSeerrServer.request4KMoviePermission)
        let session = try await signIn(to: seerr)

        let permissions = try await client.permissions(of: session)

        #expect(permissions == [.request, .request4KMovie])
        #expect(permissions.canRequest4KMovies)
        #expect(!permissions.canChooseRequestOptions)
    }

    @Test func letsAnAdminDoAnything() {
        let admin = SeerrPermissions.admin
        #expect(admin.canRequest4KMovies)
        #expect(admin.canChooseRequestOptions)
        #expect(SeerrPermissions.manageRequests.canChooseRequestOptions)
        #expect(SeerrPermissions.requestAdvanced.canChooseRequestOptions)
        #expect(SeerrPermissions.request4K.canRequest4KMovies)
        #expect(!SeerrPermissions.request.canRequest4KMovies)
        #expect(!SeerrPermissions.request.canChooseRequestOptions)
    }

    @Test func listsTheRadarrServersWithTheirProfilesAndFolders() async throws {
        let seerr = makeSeerr()
        let session = try await signIn(to: seerr)

        let servers = try await client.radarrServers(session: session)

        #expect(servers.map(\.name) == ["Radarr", "Radarr 4K"])
        #expect(servers.map(\.is4K) == [false, true])
        #expect(servers.map(\.isDefault) == [true, true])
        let radarr = try #require(servers.first)
        #expect(radarr.defaultProfileID == 4)
        #expect(radarr.defaultRootFolder == "/movies")
        #expect(radarr.profiles == [.init(id: 1, name: "Any"), .init(id: 4, name: "HD-1080p")])
        #expect(radarr.rootFolders == [.init(path: "/movies", freeSpace: 2_000), .init(path: "/movies-kids", freeSpace: 500)])
        let paths = seerr.requests.compactMap(\.url?.path)
        #expect(paths.contains("/api/v1/service/radarr"))
        #expect(paths.contains("/api/v1/service/radarr/0"))
        #expect(paths.contains("/api/v1/service/radarr/1"))
    }

    @Test func listsAServerSeerrCantReachWithoutProfilesOrFolders() async throws {
        let seerr = makeSeerr()
        seerr.radarrServers[1].isReachable = false
        let session = try await signIn(to: seerr)

        let servers = try await client.radarrServers(session: session)

        #expect(servers.map(\.name) == ["Radarr", "Radarr 4K"])
        #expect(servers[0].profiles.count == 2)
        #expect(servers[1].profiles.isEmpty)
        #expect(servers[1].rootFolders.isEmpty)
    }

    @Test func saysWhenSeerrCantListTheServers() async throws {
        let seerr = makeSeerr()
        seerr.failsToListServers = true
        let session = try await signIn(to: seerr)

        await #expect(throws: SeerrError.serverError(statusCode: 500)) {
            try await client.radarrServers(session: session)
        }
    }

    @Test func requestsTheStandardVersionOnSeerrsDefaultsWithoutOptions() async throws {
        let seerr = makeSeerr()
        let session = try await signIn(to: seerr)

        _ = try await client.requestMovie(2, session: session)

        let body = try #require(seerr.requestBodies.last)
        #expect(Set(body.keys) == ["mediaType", "mediaId"])
    }

    @Test func requestsWithWhatWasChosen() async throws {
        let seerr = makeSeerr(permissions: MockSeerrServer.requestPermission | MockSeerrServer.requestAdvancedPermission)
        let session = try await signIn(to: seerr)

        _ = try await client.requestMovie(2, options: MovieRequestOptions(serverID: 0, profileID: 1, rootFolder: "/movies-kids"), session: session)

        let body = try #require(seerr.requestBodies.last)
        #expect(body["is4k"] as? Bool == false)
        #expect(body["serverId"] as? Int == 0)
        #expect(body["profileId"] as? Int == 1)
        #expect(body["rootFolder"] as? String == "/movies-kids")
        // Seerr took them, from someone it lets choose.
        let made = try #require(seerr.movieRequests.last)
        #expect(made.profileID == 1)
        #expect(made.rootFolder == "/movies-kids")
    }

    @Test func requestsThe4KVersion() async throws {
        let seerr = makeSeerr(permissions: MockSeerrServer.requestPermission | MockSeerrServer.request4KPermission)
        let session = try await signIn(to: seerr)

        let request = try await client.requestMovie(2, options: MovieRequestOptions(is4K: true), session: session)

        #expect(request.status == .requested)
        let body = try #require(seerr.requestBodies.last)
        #expect(body["is4k"] as? Bool == true)
        #expect(body["serverId"] == nil)
        #expect(seerr.movieRequests.last?.is4k == true)
        // Seerr marks the 4K version asked for, and the movie reads as asked for.
        #expect(try await client.requestStatus(ofMovie: 2, session: session) == .requested)
    }
}
