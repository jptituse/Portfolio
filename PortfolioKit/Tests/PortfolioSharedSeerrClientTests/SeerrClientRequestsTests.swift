import Foundation
import PortfolioShared
import PortfolioSharedTestSupport
import Testing

@testable import PortfolioSharedSeerrClient

/// Everyone's requests, as someone who runs Seerr sees them: whether they may, listing them, and
/// approving and declining them.
struct SeerrClientRequestsTests {
    let client = SeerrClient.mocked
    /// When the requests were made: a day apart, the first oldest.
    let start = Date(timeIntervalSince1970: 1_796_000_000)

    /// Someone signed in to `seerr` with their Jellyfin password, by default alex, who manages requests.
    func signIn(to seerr: MockSeerrServer, as name: String = "alex") async throws -> SeerrSession {
        let server = try await client.validateServer(at: seerr.url)
        return try await client.signIn(to: server, username: name, password: "hunter2")
    }

    /// A Seerr where alex manages requests and sam only requests, with Dune and Arrival, and Severance.
    func makeSeerr(permissions: Int = MockSeerrServer.manageRequestsPermission | MockSeerrServer.requestPermission) -> MockSeerrServer {
        let jellyfin = MockJellyfinServer(accounts: [.init(name: "alex", password: "hunter2"), .init(name: "sam", password: "hunter2")])
        var dune = MockSeerrServer.Movie(id: 438_631, title: "Dune", posterPath: "/dune.jpg", backdropPath: "/dune-backdrop.jpg", releaseDate: "2021-09-15")
        dune.genres = ["Science Fiction"]
        dune.certification = "PG-13"
        let arrival = MockSeerrServer.Movie(id: 329_865, title: "Arrival", posterPath: "/arrival.jpg", releaseDate: "2016-11-10")
        let seerr = MockSeerrServer(jellyfin: jellyfin, movies: [dune, arrival])
        var severance = MockSeerrServer.Show(id: 95_396, name: "Severance", posterPath: "/severance.jpg", backdropPath: "/severance-backdrop.jpg", firstAirDate: "2022-02-17")
        severance.genres = ["Drama", "Mystery"]
        severance.contentRating = "TV-MA"
        severance.overview = "Mark leads a team of office workers."
        seerr.shows = [severance]
        seerr.permissions = ["alex": permissions]
        return seerr
    }

    /// Sam asks for Dune, then Severance's first two seasons, then Arrival, a day apart, each pending
    /// unless said.
    func addRequests(to seerr: MockSeerrServer, statuses: [Int] = [1, 1, 1]) {
        seerr.addRequest(forMovie: 438_631, by: "sam", status: statuses[0], at: start)
        seerr.addRequest(forShow: 95_396, seasons: [2, 1], by: "sam", status: statuses[1], at: start.addingTimeInterval(86_400))
        seerr.addRequest(forMovie: 329_865, by: "sam", status: statuses[2], at: start.addingTimeInterval(2 * 86_400))
    }

    // MARK: Who may

    @Test(arguments: [
        (MockSeerrServer.adminPermission, true),
        (MockSeerrServer.manageRequestsPermission, true),
        (MockSeerrServer.manageRequestsPermission | MockSeerrServer.requestPermission, true),
        (MockSeerrServer.requestPermission, false),
        (MockSeerrServer.requestViewPermission | MockSeerrServer.requestPermission, false),
        (0, false),
    ])
    func letsAnAdminOrSomeoneWhoManagesRequestsManageThem(permissions: Int, canManage: Bool) async throws {
        let seerr = makeSeerr(permissions: permissions)
        let session = try await signIn(to: seerr)

        #expect(try await client.canManageRequests(session: session) == canManage)
        #expect(seerr.requests.contains { $0.url?.path == "/api/v1/auth/me" })
    }

    @Test func checksTheBitsAsSeerrDoes() {
        // ADMIN is 2 and MANAGE_REQUESTS 16 in Seerr's `Permission`; either allows it.
        #expect(SeerrPermissions(rawValue: 2).canManageRequests)
        #expect(SeerrPermissions(rawValue: 16).canManageRequests)
        #expect(SeerrPermissions(rawValue: 2 | 4 | 8).canManageRequests)
        #expect(!SeerrPermissions(rawValue: 32 | 64 | 128 | 16_384).canManageRequests)
    }

    // MARK: Listing

    @Test func listsThePendingRequestsNewestFirstWithWhatTheyAskFor() async throws {
        let seerr = makeSeerr()
        addRequests(to: seerr)
        let session = try await signIn(to: seerr)

        let (requests, next) = try await client.requests(withStatus: .requested, region: "US", session: session)

        #expect(requests.map(\.title) == ["Arrival", "Severance", "Dune"])
        #expect(requests.map(\.id) == ["3", "2", "1"])
        #expect(requests.allSatisfy { $0.status == .requested })
        #expect(requests.allSatisfy { $0.requestedBy == "sam" })
        #expect(requests.map(\.requestedAt) == [start.addingTimeInterval(2 * 86_400), start.addingTimeInterval(86_400), start])
        #expect(next == nil)
        let list = try #require(seerr.requests.first { $0.url?.path == "/api/v1/request" })
        let query = try #require(list.url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }?.queryItems)
        #expect(query.contains(URLQueryItem(name: "filter", value: "pending")))
        #expect(query.contains(URLQueryItem(name: "sort", value: "added")))
        #expect(query.contains(URLQueryItem(name: "sortDirection", value: "desc")))
        #expect(query.contains(URLQueryItem(name: "skip", value: "0")))
    }

    @Test func describesAShowsRequestWithItsSeasons() async throws {
        let seerr = makeSeerr()
        addRequests(to: seerr)
        let session = try await signIn(to: seerr)

        let severance = try #require(try await client.requests(withStatus: .requested, region: "US", session: session).requests.first { $0.id == "2" })

        #expect(severance.seasons == [1, 2])
        let item = try #require(severance.item)
        #expect(item.id == "seerr-tv-95396")
        #expect(item.kind == .series)
        #expect(item.tmdbID == 95_396)
        #expect(!item.isOnServer)
        #expect(item.productionYear == 2022)
        #expect(item.genres == ["Drama", "Mystery"])
        #expect(item.officialRating == "TV-MA")
        #expect(item.overview == "Mark leads a team of office workers.")
        #expect(item.images == [.primary: "/severance.jpg", .backdrop(): "/severance-backdrop.jpg"])
        #expect(seerr.requests.contains { $0.url?.path == "/api/v1/tv/95396" })
    }

    @Test func describesAMovieRequestAsACardShowsIt() async throws {
        let seerr = makeSeerr()
        addRequests(to: seerr)
        let session = try await signIn(to: seerr)

        let dune = try #require(try await client.requests(withStatus: .requested, region: "US", session: session).requests.first { $0.id == "1" })

        #expect(dune.seasons.isEmpty)
        #expect(!dune.is4K)
        let item = try #require(dune.item)
        #expect(item.id == "seerr-movie-438631")
        #expect(item.kind == .movie)
        #expect(item.officialRating == "PG-13")
        #expect(item.images[.primary] == "/dune.jpg")
    }

    @Test func asksForEachTitleOnce() async throws {
        let seerr = makeSeerr()
        seerr.addRequest(forMovie: 438_631, by: "sam", at: start)
        seerr.addRequest(forMovie: 438_631, by: "alex", is4k: true, at: start.addingTimeInterval(60))
        let session = try await signIn(to: seerr)

        let requests = try await client.requests(withStatus: nil, session: session).requests

        #expect(requests.map(\.is4K) == [true, false])
        #expect(requests.map(\.title) == ["Dune", "Dune"])
        #expect(seerr.requests.count { $0.url?.path == "/api/v1/movie/438631" } == 1)
    }

    @Test func leavesARequestWithoutWhatItAsksForWhereSeerrCantSay() async throws {
        let seerr = makeSeerr()
        seerr.addRequest(forMovie: 1, by: "sam", at: start)
        let session = try await signIn(to: seerr)

        let requests = try await client.requests(withStatus: .requested, session: session).requests

        #expect(requests.map(\.id) == ["1"])
        #expect(requests.first?.item == nil)
    }

    @Test func filtersApprovedAndAllAsSeerrDoes() async throws {
        let seerr = makeSeerr()
        addRequests(to: seerr, statuses: [2, 3, 1])
        let session = try await signIn(to: seerr)

        let approved = try await client.requests(withStatus: .approved, session: session).requests
        let all = try await client.requests(withStatus: nil, session: session).requests

        #expect(approved.map(\.title) == ["Dune"])
        #expect(approved.map(\.status) == [.approved])
        #expect(all.map(\.title) == ["Arrival", "Severance", "Dune"])
        #expect(all.map(\.status) == [.requested, .declined, .approved])
        let filters = seerr.requests.filter { $0.url?.path == "/api/v1/request" }.compactMap {
            URLComponents(url: $0.url!, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "filter" }?.value
        }
        #expect(filters == ["approved", "all"])
    }

    @Test func listsAnApprovedRequestDownloadingWithHowMuchOfItsVersionHasArrived() async throws {
        let seerr = makeSeerr()
        addRequests(to: seerr, statuses: [2, 1, 2])
        // Dune is downloading, 40% there; only Arrival's 4K version is, which no one asked for.
        seerr.movies[0].downloads = [.init(size: 100, sizeLeft: 60)]
        seerr.movies[1].downloads4k = [.init(size: 100, sizeLeft: 10)]
        let session = try await signIn(to: seerr)

        let approved = try await client.requests(withStatus: .approved, session: session).requests

        #expect(approved.map(\.title) == ["Arrival", "Dune"])
        #expect(approved.map(\.status) == [.approved, .downloading(progress: 0.4)])
        #expect(try await client.requestStatus("1", session: session) == .downloading(progress: 0.4))
    }

    @Test func findsTheDeclinedOnesAmongAllOfThemSinceSeerrHasNoFilterForThem() async throws {
        let seerr = makeSeerr()
        addRequests(to: seerr, statuses: [3, 1, 3])
        let session = try await signIn(to: seerr)

        let (declined, next) = try await client.requests(withStatus: .declined, session: session)

        #expect(declined.map(\.title) == ["Arrival", "Dune"])
        #expect(declined.allSatisfy { $0.status == .declined })
        #expect(next == nil)
    }

    @Test func pagesThroughThemFromWhereThePageBeforeEnded() async throws {
        let seerr = makeSeerr()
        addRequests(to: seerr)
        let session = try await signIn(to: seerr)

        let first = try await client.requests(withStatus: .requested, limit: 2, session: session)
        let next = try #require(first.next)
        let second = try await client.requests(withStatus: .requested, startingAt: next, limit: 2, session: session)

        #expect(first.requests.map(\.title) == ["Arrival", "Severance"])
        #expect(next == 2)
        #expect(second.requests.map(\.title) == ["Dune"])
        #expect(second.next == nil)
    }

    @Test func pagesThroughTheDeclinedOnesAmongAllOfThem() async throws {
        let seerr = makeSeerr()
        // 150 pending, then two declined: past the first 100 asked for.
        for index in 0..<150 {
            seerr.addRequest(forMovie: 329_865, by: "sam", at: start.addingTimeInterval(Double(200 - index)))
        }
        seerr.addRequest(forMovie: 438_631, by: "sam", status: 3, at: start)
        seerr.addRequest(forMovie: 438_631, by: "sam", status: 3, at: start.addingTimeInterval(-1))
        let session = try await signIn(to: seerr)

        let first = try await client.requests(withStatus: .declined, limit: 1, session: session)

        #expect(first.requests.map(\.id) == ["151", "152"])
        #expect(first.next == nil)
    }

    @Test func seesOnlyTheirOwnRequestsWithoutManageRequests() async throws {
        let seerr = makeSeerr(permissions: MockSeerrServer.requestPermission)
        addRequests(to: seerr)
        let session = try await signIn(to: seerr)

        #expect(try await client.requests(withStatus: nil, session: session).requests.isEmpty)
    }

    // MARK: Approving and declining

    @Test func approvesAPendingRequest() async throws {
        let seerr = makeSeerr()
        addRequests(to: seerr)
        let session = try await signIn(to: seerr)

        let status = try await client.approveRequest("2", session: session)

        #expect(status == .approved)
        #expect(seerr.movieRequests.first { $0.id == 2 }?.status == 2)
        #expect(seerr.movieRequests.first { $0.id == 2 }?.modifiedBy == "alex")
        let approve = try #require(seerr.requests.last { $0.httpMethod == "POST" })
        #expect(approve.url?.path == "/api/v1/request/2/approve")
        #expect(approve.httpBody == nil)
    }

    @Test func declinesAPendingRequest() async throws {
        let seerr = makeSeerr()
        addRequests(to: seerr)
        let session = try await signIn(to: seerr)

        let status = try await client.declineRequest("1", session: session)

        #expect(status == .declined)
        #expect(seerr.movieRequests.first { $0.id == 1 }?.status == 3)
        #expect(seerr.requests.last { $0.httpMethod == "POST" }?.url?.path == "/api/v1/request/1/decline")
    }

    @Test func approvesWithSeerrsCSRFProtectionOn() async throws {
        let jellyfin = MockJellyfinServer()
        let seerr = MockSeerrServer(jellyfin: jellyfin, csrfProtection: true, movies: [.init(id: 1, title: "Dune")])
        seerr.permissions = ["alex": MockSeerrServer.adminPermission]
        seerr.addRequest(forMovie: 1, by: "sam", at: start)
        let session = try await signIn(to: seerr)

        #expect(try await client.approveRequest("1", session: session) == .approved)
    }

    @Test func saysWhereARequestSomeoneElseDecidedFirstHasGot() async throws {
        let seerr = makeSeerr()
        addRequests(to: seerr)
        let session = try await signIn(to: seerr)
        seerr.setStatus(3, ofRequest: 1)

        #expect(try await client.approveRequest("1", session: session) == .declined)
        #expect(try await client.requestStatus("1", session: session) == .declined)
    }

    @Test func saysSeerrDoesntAllowItWithoutManageRequests() async throws {
        let seerr = makeSeerr(permissions: MockSeerrServer.requestPermission)
        addRequests(to: seerr)
        let session = try await signIn(to: seerr, as: "alex")

        // Seerr turns them away as it does nobody signed in, but still takes the session.
        await #expect(throws: SeerrError.notAllowed(nil)) { try await client.approveRequest("1", session: session) }
        #expect(seerr.movieRequests.first { $0.id == 1 }?.status == 1)
    }

    @Test func saysWhenSeerrHasLetTheSessionGoWhileDeciding() async throws {
        let seerr = makeSeerr()
        addRequests(to: seerr)
        let session = try await signIn(to: seerr)
        seerr.expireAllSessions()

        await #expect(throws: SeerrError.signedOut) { try await client.declineRequest("1", session: session) }
    }

    // MARK: Changing where one goes

    /// Sam's pending request for `title`, as listed.
    func pending(_ title: String, on seerr: MockSeerrServer, session: SeerrSession) async throws -> MediaRequest {
        let (requests, _) = try await client.requests(withStatus: .requested, region: "US", session: session)
        return try #require(requests.first { $0.title == title })
    }

    @Test func changesWhereAPendingMovieRequestGoesKeepingItsTags() async throws {
        let seerr = makeSeerr()
        seerr.addRequest(forMovie: 438_631, by: "sam", serverID: 0, profileID: 4, rootFolder: "/movies", tags: [3, 7], at: start)
        let session = try await signIn(to: seerr)
        let dune = try await pending("Dune", on: seerr, session: session)
        #expect(dune.destination.tags == [3, 7])

        let changed = try await client.editRequest(
            dune,
            isShow: false,
            options: MovieRequestOptions(serverID: 1, profileID: 2, rootFolder: "/archive", languageProfileID: 9),
            session: session
        )

        #expect(changed)
        let edit = try #require(seerr.requests.last { $0.httpMethod == "PUT" })
        #expect(edit.url?.path == "/api/v1/request/1")
        let body = try #require(seerr.requestEdits.first)
        #expect(body["mediaType"] as? String == "movie")
        #expect(body["serverId"] as? Int == 1)
        #expect(body["profileId"] as? Int == 2)
        #expect(body["rootFolder"] as? String == "/archive")
        #expect(body["tags"] as? [Int] == [3, 7])
        // A movie has no language profile or seasons.
        #expect(body["languageProfileId"] == nil)
        #expect(body["seasons"] == nil)
        let stored = try #require(seerr.movieRequests.first { $0.id == 1 })
        #expect(stored.serverID == 1)
        #expect(stored.profileID == 2)
        #expect(stored.rootFolder == "/archive")
        #expect(stored.status == 1)
    }

    @Test func changesWhereAPendingShowRequestGoesWithItsSeasonsAsTheyAre() async throws {
        let seerr = makeSeerr()
        addRequests(to: seerr)
        let session = try await signIn(to: seerr)
        let severance = try await pending("Severance", on: seerr, session: session)

        let changed = try await client.editRequest(
            severance,
            isShow: true,
            options: MovieRequestOptions(serverID: 0, profileID: 6, rootFolder: "/anime", languageProfileID: 2),
            session: session
        )

        #expect(changed)
        let body = try #require(seerr.requestEdits.first)
        #expect(body["mediaType"] as? String == "tv")
        #expect(body["seasons"] as? [Int] == severance.seasons)
        #expect(body["languageProfileId"] as? Int == 2)
        #expect(seerr.movieRequests.first { $0.id == 2 }?.languageProfileID == 2)
    }

    @Test func changesWhereOneGoesWithSeerrsCSRFProtectionOn() async throws {
        let jellyfin = MockJellyfinServer()
        let seerr = MockSeerrServer(jellyfin: jellyfin, csrfProtection: true, movies: [.init(id: 1, title: "Dune")])
        seerr.permissions = ["alex": MockSeerrServer.adminPermission]
        seerr.addRequest(forMovie: 1, by: "sam", at: start)
        let session = try await signIn(to: seerr)
        let dune = try await pending("Dune", on: seerr, session: session)

        #expect(try await client.editRequest(dune, isShow: false, options: MovieRequestOptions(profileID: 2), session: session))
        #expect(seerr.movieRequests.first?.profileID == 2)
    }

    @Test func leavesOneSomeoneElseDecidedFirstAsItIs() async throws {
        let seerr = makeSeerr()
        addRequests(to: seerr)
        let session = try await signIn(to: seerr)
        let dune = try await pending("Dune", on: seerr, session: session)
        seerr.setStatus(2, ofRequest: 1)

        let changed = try await client.editRequest(dune, isShow: false, options: MovieRequestOptions(profileID: 2), session: session)

        #expect(!changed)
        #expect(seerr.movieRequests.first { $0.id == 1 }?.profileID == nil)
    }

    @Test func saysSeerrDoesntAllowChangingSomeoneElsesWithoutManageRequests() async throws {
        let seerr = makeSeerr(permissions: MockSeerrServer.requestPermission)
        seerr.addRequest(forMovie: 438_631, by: "sam", at: start)
        let session = try await signIn(to: seerr, as: "alex")
        // Without Manage Requests, Seerr lists only their own, so sam's is made here.
        let sams = MediaRequest(id: "1", status: .requested, requestedBy: "sam", requestedAt: start)

        await #expect(throws: SeerrError.self) {
            try await client.editRequest(sams, isShow: false, options: MovieRequestOptions(profileID: 2), session: session)
        }
        #expect(seerr.movieRequests.first?.profileID == nil)
    }

    @Test func saysWhenSeerrDoesntHaveTheRequest() async throws {
        let seerr = makeSeerr()
        let session = try await signIn(to: seerr)

        await #expect(throws: SeerrError.serverError(statusCode: 404)) { try await client.approveRequest("9", session: session) }
    }
}

private extension MediaRequest {
    var title: String? { item?.name }
}
