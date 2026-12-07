import Foundation
import PortfolioShared
import PortfolioSharedJellyfinClient
import PortfolioSharedSeerrClient
import PortfolioSharedTestSupport
import Testing

@testable import PortfolioSharedUI

/// The Requests section, for someone who runs Seerr: whether it's listed, its requests, and approving and
/// declining them from their cards.
@MainActor
struct MediaRequestsViewModelTests {
    let client = JellyfinServerClient.mocked
    let sessionManager = SessionManager(store: MediaServerStore(storage: InMemorySecureStorage()), authority: JellyfinServerClient.mocked)
    /// TMDb, with logos for Dune and Severance, asked with the key the app ships with.
    let tmdb = MockTMDbServer(
        movieLogos: [438_631: [.init("/dune.png", language: "en")]],
        showLogos: [95_396: [.init("/severance.png", language: "en")]]
    )
    let seerr: SeerrAccounts
    let jellyfin = MockJellyfinServer(name: "Living Room")
    /// Now, for when requests were made: sam asked for Dune three days ago, Severance's first two
    /// seasons two days ago, and Arrival yesterday.
    let now = Date(timeIntervalSince1970: 1_796_000_000)

    init() {
        seerr = SeerrAccounts.mocked(tmdb: .mocked(tmdb), tmdbKey: TMDbKey(MockTMDbServer.sampleAPIKey))
    }

    /// A Seerr where alex has `permissions`, managing requests unless said, and sam has asked for three
    /// things, each pending unless said.
    func makeSeerr(
        permissions: Int = MockSeerrServer.manageRequestsPermission | MockSeerrServer.requestPermission,
        statuses: [Int] = [1, 1, 1]
    ) -> MockSeerrServer {
        let server = MockSeerrServer(jellyfin: jellyfin, movies: [
            MockSeerrServer.Movie(id: 438_631, title: "Dune", backdropPath: "/dune.jpg", releaseDate: "2021-09-15"),
            MockSeerrServer.Movie(id: 329_865, title: "Arrival", releaseDate: "2016-11-10"),
        ])
        server.shows = [MockSeerrServer.Show(id: 95_396, name: "Severance", firstAirDate: "2022-02-17")]
        server.permissions = ["alex": permissions]
        let day: TimeInterval = 86_400
        server.addRequest(forMovie: 438_631, by: "sam", status: statuses[0], at: now.addingTimeInterval(-3 * day))
        server.addRequest(forShow: 95_396, seasons: [1, 2], by: "sam", status: statuses[1], at: now.addingTimeInterval(-2 * day))
        server.addRequest(forMovie: 329_865, by: "sam", status: statuses[2], at: now.addingTimeInterval(-day))
        return server
    }

    /// The open profile, alex, signed in to `server` through Quick Connect.
    func profile(on server: MockSeerrServer) async throws -> CurrentProfileViewModel {
        let info = try await client.validateServer(at: jellyfin.url)
        let session = try await client.signIn(to: info, username: "alex", password: "hunter2")
        try sessionManager.signIn(session)
        try seerr.connect(try await seerr.client.validateServer(at: server.url), to: info.id)
        try await seerr.signIn(as: session, jellyfin: client)
        return CurrentProfileViewModel(client: client, sessionManager: sessionManager, seerr: seerr, devicePreferences: DevicePreferences(defaults: .forTesting()), defaults: .forTesting())
    }

    /// The section, for alex on `server`, at `now`, showing.
    func section(on server: MockSeerrServer) async throws -> (CurrentProfileViewModel, MediaRequestsViewModel) {
        let profile = try await profile(on: server)
        let section = MediaRequestsViewModel(service: profile.movieRequests.managing, serverName: "Living Room", now: { now }, settleDelay: .zero)
        return (profile, section)
    }

    /// Holds back an answer until it's opened.
    @MainActor
    final class Gate {
        private var waiting: [CheckedContinuation<Void, Never>] = []
        private var isOpen = false
        /// Whether the answer held back has been given.
        var answered = false

        func wait() async {
            guard !isOpen else { return }
            await withCheckedContinuation { waiting.append($0) }
        }

        func open() {
            isOpen = true
            waiting.forEach { $0.resume() }
            waiting = []
        }
    }

    func waitUntil(_ condition: () -> Bool) async {
        for _ in 0..<300 where !condition() {
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    /// How often Seerr was asked who's signed in, which it is to know whether they can manage requests.
    func permissionChecks(on server: MockSeerrServer) -> Int {
        server.requests.count { $0.url?.path == "/api/v1/auth/me" }
    }

    // MARK: Whether it's listed

    @Test(arguments: [MockSeerrServer.adminPermission, MockSeerrServer.manageRequestsPermission])
    func isListedForAnAdminOrSomeoneWhoManagesRequests(permissions: Int) async throws {
        let server = makeSeerr(permissions: permissions)
        let (_, section) = try await section(on: server)
        #expect(!section.isListed)

        section.start()
        await waitUntil { section.isListed }

        #expect(section.isListed)
    }

    @Test func isntListedForSomeoneWhoCanOnlyRequest() async throws {
        let server = makeSeerr(permissions: MockSeerrServer.requestPermission)
        let (_, section) = try await section(on: server)

        section.start()
        await waitUntil { permissionChecks(on: server) > 0 }
        try await Task.sleep(for: .milliseconds(100))

        #expect(!section.isListed)
    }

    @Test func isntListedWithoutSeerrAndAsksItNothing() async throws {
        let server = makeSeerr()
        let profile = try await profile(on: server)
        let session = try #require(sessionManager.state.session)
        await seerr.signOut(ProfileID(serverID: session.server.id, userID: session.user.id))
        let section = profile.makeMediaRequestsViewModel()
        let asked = server.requests.count

        section.start()
        try await Task.sleep(for: .milliseconds(100))

        #expect(!section.isListed)
        #expect(server.requests.count == asked)
    }

    @Test func followsSeerrBeingTurnedOffAndOnAndSigningOut() async throws {
        let server = makeSeerr()
        let (profile, section) = try await section(on: server)
        section.start()
        await waitUntil { section.isListed }

        profile.preferences?.usesSeerr = false
        await waitUntil { !section.isListed }
        #expect(!section.isListed)

        profile.preferences?.usesSeerr = true
        await waitUntil { section.isListed }
        #expect(section.isListed)

        let session = try #require(sessionManager.state.session)
        await seerr.signOut(ProfileID(serverID: session.server.id, userID: session.user.id))
        await waitUntil { !section.isListed }
        #expect(!section.isListed)
    }

    @Test func asksAgainEachTimeItShows() async throws {
        let server = makeSeerr()
        let (_, section) = try await section(on: server)
        section.start()
        await waitUntil { section.isListed }

        // An admin takes Manage Requests away.
        server.permissions = ["alex": MockSeerrServer.requestPermission]
        await section.load()
        await waitUntil { !section.isListed }

        #expect(!section.isListed)
    }

    // MARK: Listing

    @Test func listsThePendingRequestsNewestFirstWithWhoAskedAndWhen() async throws {
        let server = makeSeerr()
        let (_, section) = try await section(on: server)
        #expect(section.isLoading)

        await section.load()

        #expect(section.chosenFilter == .pending)
        #expect(section.requests.map(section.title(of:)) == ["Arrival", "Severance", "Dune"])
        #expect(section.requests.map(section.requester(of:)) == ["sam · yesterday", "sam · 2 days ago", "sam · 3 days ago"])
        #expect(section.requests.map(section.askedFor(in:)) == [nil, "Seasons 1–2", nil])
        #expect(section.requests.map(section.status(of:)) == [nil, nil, nil])
        #expect(!section.isLoading)
        #expect(section.message == nil)
    }

    @Test func listsRequestsForAdultContentWhateverTheProfileHides() async throws {
        let server = makeSeerr()
        server.movies[0].overview = "A tale of seduction on a desert planet."
        server.shows[0].name = "Severance: The Affair"
        let (profile, section) = try await section(on: server)
        #expect(profile.preferences?.hidesAdultContent == true)

        await section.load()

        #expect(section.requests.map(section.title(of:)) == ["Arrival", "Severance: The Affair", "Dune"])
    }

    @Test func showsTheFilterFocusRestsOn() async throws {
        let server = makeSeerr(statuses: [2, 3, 1])
        let (_, section) = try await section(on: server)
        await section.load()
        #expect(section.requests.map(section.title(of:)) == ["Arrival"])

        section.filterFocused(.approved)
        await waitUntil { section.shownFilter == .approved }
        #expect(section.requests.map(section.title(of:)) == ["Dune"])

        section.filterSelected(.declined)
        await waitUntil { section.shownFilter == .declined }
        #expect(section.requests.map(section.title(of:)) == ["Severance"])

        section.filterSelected(.all)
        await waitUntil { section.shownFilter == .all }
        #expect(section.requests.map(section.title(of:)) == ["Arrival", "Severance", "Dune"])
        #expect(section.requests.map(section.status(of:)) == ["Pending", "Declined", "Approved"])
    }

    @Test func saysWhenNothingsWaiting() async throws {
        let server = makeSeerr(statuses: [2, 2, 2])
        let (_, section) = try await section(on: server)

        await section.load()

        #expect(section.requests.isEmpty)
        #expect(section.message == "No requests are waiting for approval.")
    }

    @Test func drawsEachPosterFromTMDbWithoutMarkingIt() async throws {
        let server = makeSeerr()
        let (_, section) = try await section(on: server)
        section.setArtworkSizes(poster: CGSize(width: 260, height: 390), screen: CGSize(width: 1920, height: 1080), scale: 2)
        await section.load()

        let dune = try #require(section.requests.last)
        let card = section.card(for: dune)

        #expect(card.item.id == "request-1")
        #expect(!card.item.isOnServer)
        #expect(card.landscapeArtworkURL?.absoluteString == "https://image.tmdb.org/t/p/original/dune.jpg")
        // Its request indicator would mark every one.
        #expect(!card.showsRequestIndicator(in: .root))
    }

    @Test func marksNoPosterOrCardWithARequestIndicator() async throws {
        let server = makeSeerr()
        let (_, section) = try await section(on: server)
        await section.load()
        let dune = try #require(section.requests.last)

        let poster = section.card(for: dune)
        let review = section.openReview(of: dune)
        // As the card lands back on its poster, with its labels showing again.
        review.card.showsLabels = true
        review.card.viewState = .root

        for card in [poster, review.card] {
            #expect(card.requestStatus == nil)
            #expect(card.requestLabel == nil)
            #expect(card.requestIndicator == nil)
            #expect(!card.showsRequestIndicator(in: .root))
        }
    }

    @Test func findsTheLogoAsAPosterGetsFocusForTheCardThatGrows() async throws {
        let server = makeSeerr()
        let (_, section) = try await section(on: server)
        section.setArtworkSizes(poster: CGSize(width: 260, height: 390), screen: CGSize(width: 1920, height: 1080), scale: 2)
        await section.load()
        let severance = section.requests[1]

        section.posterFocused(severance)
        await waitUntil { !tmdb.imageRequests.isEmpty }
        try await Task.sleep(for: .milliseconds(100))
        let review = section.openReview(of: severance)

        // A show's, from TMDb's shows, there from the card's first frame.
        #expect(tmdb.imageRequests.map { $0.url?.path } == ["/3/tv/95396/images"])
        let logo = try #require(review.card.logoArtworkURL?.absoluteString)
        #expect(logo.hasPrefix("https://image.tmdb.org/t/p/") && logo.hasSuffix("/severance.png"))
        #expect(review.card.detailInfo.logoURL == review.card.logoArtworkURL)
    }

    @Test func findsTheLogoAsTheCardGrowsWithoutItsPosterHavingHadFocus() async throws {
        let server = makeSeerr()
        let (_, section) = try await section(on: server)
        section.setArtworkSizes(poster: CGSize(width: 260, height: 390), screen: CGSize(width: 1920, height: 1080), scale: 2)
        await section.load()

        let review = section.openReview(of: try #require(section.requests.last))
        await waitUntil { review.card.waitingLogo != nil }
        // Its details are away as it grows, so the logo waits for them.
        #expect(review.card.logoArtworkURL == nil)
        review.card.showsLabels = true

        #expect(review.card.logoArtworkURL?.absoluteString.hasSuffix("/dune.png") == true)
        #expect(tmdb.imageRequests.map { $0.url?.path } == ["/3/movie/438631/images"])
    }

    // MARK: Approving and declining

    @Test func approvingOneChangesItInPlaceThenItLeavesPending() async throws {
        let server = makeSeerr()
        let (_, section) = try await section(on: server)
        await section.load()
        let severance = section.requests[1]
        let review = section.openReview(of: severance)
        #expect(review.canDecide)
        #expect(review.approveTitle == "Approve")
        #expect(review.requestedLine == "Requested by sam 2 days ago · Seasons 1–2")
        #expect(review.statusMessage == "Waiting for approval. Approved, it’s added to Living Room.")

        review.approve()
        #expect(review.decision == .approving)
        #expect(review.approveTitle == "Approving…")
        await waitUntil { review.decision == nil }

        #expect(server.movieRequests.first { $0.id == 2 }?.status == 2)
        #expect(review.request.status == .approved)
        #expect(review.approveTitle == "Approved")
        #expect(review.showsApprove)
        #expect(!review.showsDecline)
        #expect(!review.canDecide)
        #expect(review.statusMessage == "Approved. It’s on its way to Living Room.")
        // In place, until its card closes.
        #expect(section.requests.map(section.title(of:)) == ["Arrival", "Severance", "Dune"])
        #expect(section.status(of: section.requests[1]) == "Approved")

        let landing = section.reviewClosed()

        #expect(landing == .request("1"))
        #expect(section.requests.map(section.title(of:)) == ["Arrival", "Dune"])
    }

    @Test func decliningAsksFirst() async throws {
        let server = makeSeerr()
        let (_, section) = try await section(on: server)
        await section.load()
        let review = section.openReview(of: section.requests[0])

        review.confirmDecline()
        #expect(review.isConfirmingDecline)
        #expect(review.declineConfirmationTitle == "Decline This Request?")
        #expect(review.declineConfirmationMessage == "sam’s request for Arrival is declined. They can ask for it again.")
        #expect(server.movieRequests.allSatisfy { $0.status == 1 })

        review.decline()
        await waitUntil { review.decision == nil }

        #expect(server.movieRequests.first { $0.id == 3 }?.status == 3)
        #expect(review.request.status == .declined)
        #expect(review.declineTitle == "Declined")
        #expect(!review.showsApprove)
        #expect(review.showsDecline)
        #expect(review.statusMessage == "Declined. sam can ask for it again.")
        // It leaves Pending, and focus goes to the one that took its place.
        #expect(section.reviewClosed() == .request("2"))
    }

    @Test func landsOnTheFiltersOnceTheLastHasGone() async throws {
        let server = makeSeerr(statuses: [2, 2, 1])
        let (_, section) = try await section(on: server)
        await section.load()
        let review = section.openReview(of: section.requests[0])

        review.approve()
        await waitUntil { review.decision == nil }

        #expect(section.reviewClosed() == .filters)
        #expect(section.requests.isEmpty)
        #expect(section.message == "No requests are waiting for approval.")
    }

    @Test func staysInAllOnceApproved() async throws {
        let server = makeSeerr()
        let (_, section) = try await section(on: server)
        section.filterSelected(.all)
        await section.load()
        let review = section.openReview(of: section.requests[0])

        review.approve()
        await waitUntil { review.decision == nil }

        #expect(section.reviewClosed() == nil)
        #expect(section.requests.count == 3)
        #expect(section.status(of: section.requests[0]) == "Approved")
    }

    @Test(arguments: [MediaRequestReviewViewModel.Decision.approving, .declining])
    func isntUndoneByWhereItHadGotToAsItOpened(_ decision: MediaRequestReviewViewModel.Decision) async throws {
        let server = makeSeerr()
        let profile = try await profile(on: server)
        // Seerr answers where it has got to as the card opens only once it has been decided: pending.
        let answer = Gate()
        var service = profile.movieRequests.managing
        service.status = { _ in
            await answer.wait()
            answer.answered = true
            return .requested
        }
        let section = MediaRequestsViewModel(service: service, serverName: "Living Room", now: { now }, settleDelay: .zero)
        section.filterSelected(.all)
        await section.load()
        let review = section.openReview(of: section.requests[0])

        switch decision {
        case .approving: review.approve()
        case .declining: review.decline()
        }
        await waitUntil { review.decision == nil }
        answer.open()
        await waitUntil { answer.answered }

        let decided: MediaRequest.Status = decision == .approving ? .approved : .declined
        #expect(review.request.status == decided)
        #expect(section.requests[0].status == decided)
    }

    @Test func keepsADownloadingRequestAmongTheApprovedSayingHowFarItsGot() async throws {
        // Dune and Arrival are approved, and Dune is downloading, 40% there.
        let server = makeSeerr(statuses: [2, 1, 2])
        server.movies[0].downloads = [.init(size: 100, sizeLeft: 60)]
        let (_, section) = try await section(on: server)
        section.filterSelected(.approved)
        await section.load()

        #expect(section.requests.map(section.title(of:)) == ["Arrival", "Dune"])
        #expect(section.requests.map(section.status(of:)) == [nil, "Downloading"])
        let review = section.openReview(of: section.requests[1])
        #expect(review.approveTitle == "Approved")
        #expect(review.statusMessage == "Approved, and downloading to Living Room: 40% there.")
        #expect(!review.canDecide)

        // Still approved, so it stays.
        #expect(section.reviewClosed() == nil)
        #expect(section.requests.count == 2)
    }

    @Test func saysWhatSomeoneElseDecidedFirst() async throws {
        let server = makeSeerr()
        let (_, section) = try await section(on: server)
        await section.load()
        let review = section.openReview(of: section.requests[0])
        server.setStatus(3, ofRequest: 3)

        review.approve()
        await waitUntil { review.decision == nil }

        #expect(review.request.status == .declined)
        #expect(review.statusMessage == "Someone declined it first.")
    }

    @Test func findsWhereItsGotToAsItOpens() async throws {
        let server = makeSeerr()
        let (_, section) = try await section(on: server)
        await section.load()
        // Approved elsewhere since the list loaded.
        server.setStatus(2, ofRequest: 3)

        let review = section.openReview(of: section.requests[0])
        await waitUntil { review.request.status != .requested }

        #expect(review.request.status == .approved)
        #expect(!review.canDecide)
        #expect(section.status(of: section.requests[0]) == "Approved")
    }

    @Test func saysWhySeerrWontLetThemDecide() async throws {
        let server = makeSeerr()
        let (_, section) = try await section(on: server)
        await section.load()
        let review = section.openReview(of: section.requests[0])
        server.permissions = ["alex": MockSeerrServer.requestPermission]

        review.approve()
        await waitUntil { review.decision == nil }

        #expect(review.request.status == .requested)
        #expect(review.canDecide)
        #expect(review.statusMessage == "Seerr doesn't allow that for this account.")
        #expect(server.movieRequests.allSatisfy { $0.status == 1 })
    }
}
