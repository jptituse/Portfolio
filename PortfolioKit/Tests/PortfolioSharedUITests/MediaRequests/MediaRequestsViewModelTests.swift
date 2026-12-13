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

    /// Presses Approve once what its panel offers is known, as it is long before anyone could press it.
    func approving(_ review: MediaRequestReviewViewModel) async {
        await waitUntil { review.hasFoundChoices }
        review.approve()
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

    // MARK: Its card and page

    @Test func itsDetailsSayTheQualityProfileItGetsOnceApprovedFromSeerrsServers() async throws {
        let server = makeSeerr()
        var radarr = MockSeerrServer.RadarrServer(id: 0, name: "Radarr", isDefault: true, activeProfileId: 4, activeDirectory: "/movies")
        radarr.profiles = [(1, "Any"), (4, "HD-1080p")]
        radarr.rootFolders = [("/movies", 1_000), ("/movies-kids", 1_000)]
        var radarr4K = MockSeerrServer.RadarrServer(id: 2, name: "Radarr 4K", is4k: true, isDefault: true, activeProfileId: 5, activeDirectory: "/movies-4k")
        radarr4K.profiles = [(5, "Ultra-HD")]
        radarr4K.rootFolders = [("/movies-4k", 1_000)]
        server.radarrServers = [radarr, radarr4K]
        // One asked for with a profile and folder of its own, one in 4K with Seerr's defaults.
        server.addRequest(forMovie: 438_631, by: "jo", serverID: 0, profileID: 1, rootFolder: "/movies-kids", at: now)
        server.addRequest(forMovie: 329_865, by: "jo", is4k: true, at: now.addingTimeInterval(1))
        let (_, section) = try await section(on: server)
        await section.load()

        let chosen = section.openReview(of: try #require(section.requests.first { $0.id == "4" }))
        await waitUntil { chosen.destination != nil }
        #expect(chosen.card.detailInfo.requestLines == [
            .init(label: "Requested by", names: "jo · now"),
            .init(label: "Quality Profile", names: "Any"),
        ])

        section.reviewClosed()
        let defaults = section.openReview(of: try #require(section.requests.first { $0.id == "5" }))
        await waitUntil { defaults.destination != nil }
        #expect(defaults.card.detailInfo.requestLines == [
            .init(label: "Requested by", names: "jo · now"),
            .init(label: "Quality Profile", names: "Ultra-HD · 4K"),
        ])
    }

    @Test func itsPageIsFromSeerrAndItsCardKeepsTheRequestsIdentity() async throws {
        let server = makeSeerr()
        let (_, section) = try await section(on: server)
        await section.load()
        let dune = try #require(section.requests.first { section.title(of: $0) == "Dune" })

        let review = section.openReview(of: dune)
        let page = try #require(review.page)
        #expect(page.card === review.card)
        await page.load()

        #expect(page.details != nil)
        #expect(page.failure == nil)
        // Described by Seerr, it's still the request's card, which grew out of the request's poster.
        #expect(review.card.item.id == "request-\(dune.id)")
        #expect(review.card.item.name == "Dune")
        #expect(review.card.item.tmdbID == 438_631)
    }

    @Test func aShowsPageSaysWhereAskingForEachSeasonHasGotTo() async throws {
        let server = makeSeerr()
        var show = MockSeerrServer.Show(id: 95_396, name: "Severance", firstAirDate: "2022-02-17")
        show.seasons = [.init(number: 1, episodeCount: 9), .init(number: 2, episodeCount: 10)]
        server.shows = [show]
        let (_, section) = try await section(on: server)
        await section.load()
        let severance = try #require(section.requests.first { section.title(of: $0) == "Severance" })

        let review = section.openReview(of: severance)
        let page = try #require(review.page)
        await page.load()

        #expect(review.card.item.id == "request-\(severance.id)")
        #expect(page.requestSeasons.map(\.id) == [1, 2])
        #expect(page.requestSeasons.allSatisfy { $0.status == .requested })
    }

    // MARK: Approving and declining

    @Test func decidingOneTurnsItsTitlesPostersElsewhere() async throws {
        let server = makeSeerr()
        let (profile, section) = try await section(on: server)
        await section.load()
        let dune = try #require(section.requests.first { section.title(of: $0) == "Dune" })
        let movie = try #require(dune.item)
        // Requested, as Home's suggestion of it said once it was asked for.
        profile.movieRequests.updates.update(.requested, for: movie.id)

        let review = section.openReview(of: dune)
        await approving(review)
        await waitUntil { review.decision == nil }

        // Every poster of Dune, wherever it shows, says it's approved, without loading again.
        await waitUntil { profile.movieRequests.updates.status(for: movie) == .approved }
        #expect(profile.movieRequests.updates.status(for: movie) == .approved)
    }

    @Test func approvingOneChangesItInPlaceThenItLeavesPending() async throws {
        let server = makeSeerr()
        let (_, section) = try await section(on: server)
        await section.load()
        let severance = section.requests[1]
        let review = section.openReview(of: severance)
        #expect(review.canDecide)
        #expect(review.approveTitle == "Approve")
        #expect(review.requestLines == [
            .init(label: "Requested by", names: "sam · 2 days ago"),
            .init(label: "For", names: "Seasons 1–2"),
        ])
        #expect(review.card.detailInfo.requestLines == review.requestLines)
        // Approve and Decline say it already.
        #expect(review.statusMessage == nil)

        await approving(review)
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

    // MARK: Approve's panel

    /// Seerr's Radarr servers: a default one with two quality profiles and two folders, and another.
    static var radarrServers: [MockSeerrServer.RadarrServer] {
        var radarr = MockSeerrServer.RadarrServer(id: 0, name: "Radarr", isDefault: true, activeProfileId: 4, activeDirectory: "/movies")
        radarr.profiles = [(1, "Any"), (4, "HD-1080p")]
        radarr.rootFolders = [("/movies", 1_000), ("/movies-kids", 1_000)]
        var archive = MockSeerrServer.RadarrServer(id: 1, name: "Radarr Archive", activeProfileId: 1, activeDirectory: "/archive")
        archive.profiles = [(1, "Any")]
        archive.rootFolders = [("/archive", 1_000)]
        return [radarr, archive]
    }

    func item(_ id: String, in menu: PlayerMenu) throws -> PlayerMenu.Item {
        try #require(menu.sections.flatMap(\.items).first { $0.id == id })
    }

    /// Dune's request, open, with Approve's panel open on it.
    func approveOptions(on server: MockSeerrServer) async throws -> (MediaRequestReviewViewModel, MovieRequestOptionsViewModel) {
        let (_, section) = try await section(on: server)
        await section.load()
        let review = section.openReview(of: try #require(section.requests.first { section.title(of: $0) == "Dune" }))
        await approving(review)
        return (review, try #require(review.approveOptions))
    }

    @Test func approveOpensWhereItGoesAndApprovesItAsItIsUnchanged() async throws {
        let server = makeSeerr()
        server.radarrServers = Self.radarrServers
        let (review, options) = try await approveOptions(on: server)

        #expect(review.decision == nil)
        #expect(options.openMenu.title == "Approve")
        // Its version stays as it is: Seerr doesn't let an edit change it.
        #expect(options.menu.sections.map(\.id) == ["advanced"])
        #expect(options.menu.sections[0].items.map(\.title) == ["Server", "Quality Profile", "Root Folder"])
        #expect(options.menu.sections[0].items.map(\.detail) == ["Radarr", "HD-1080p", "/movies"])
        #expect(options.requestButton.title == "Approve")
        #expect(options.focusTarget == MovieRequestOptionsViewModel.Row.request)

        options.choose(options.requestButton)
        #expect(review.approveOptions == nil)
        await waitUntil { review.request.status == .approved }

        #expect(server.movieRequests.first { $0.tmdbID == 438_631 }?.status == 2)
        // Nothing changed, so it's approved as it is, Seerr's defaults still applying.
        #expect(server.requestEdits.isEmpty)
        #expect(server.movieRequests.first { $0.tmdbID == 438_631 }?.profileID == nil)
    }

    @Test func approvingWithAnotherQualityProfileChangesItFirstKeepingItsTags() async throws {
        let server = makeSeerr(statuses: [3, 1, 1])
        server.radarrServers = Self.radarrServers
        server.addRequest(forMovie: 438_631, by: "jo", serverID: 0, profileID: 4, rootFolder: "/movies-kids", tags: [7], at: now)
        let (review, options) = try await approveOptions(on: server)
        // Starting on what it named.
        #expect(options.menu.sections[0].items.map(\.detail) == ["Radarr", "HD-1080p", "/movies-kids"])

        options.choose(try item(MovieRequestOptionsViewModel.Row.profile, in: options.openMenu))
        options.choose(try item("profile.1", in: options.openMenu))
        #expect(options.menu.sections[0].items.map(\.detail) == ["Radarr", "Any", "/movies-kids"])
        options.choose(options.requestButton)
        await waitUntil { review.request.status == .approved }

        let edit = try #require(server.requestEdits.first)
        #expect(edit["mediaType"] as? String == "movie")
        #expect(edit["serverId"] as? Int == 0)
        #expect(edit["profileId"] as? Int == 1)
        #expect(edit["rootFolder"] as? String == "/movies-kids")
        #expect(edit["tags"] as? [Int] == [7])
        #expect(edit["seasons"] == nil)
        let stored = try #require(server.movieRequests.first { $0.id == 4 })
        #expect(stored.profileID == 1)
        #expect(stored.status == 2)
        #expect(review.requestLines.contains(.init(label: "Quality Profile", names: "Any")))
    }

    @Test func approvingAShowWithAnotherLanguageSendsItsSeasonsAsTheyAre() async throws {
        let server = makeSeerr()
        var sonarr = MockSeerrServer.SonarrServer(id: 0, name: "Sonarr", isDefault: true, activeProfileId: 4, activeDirectory: "/tv")
        sonarr.activeLanguageProfileId = 1
        sonarr.profiles = [(4, "HD-1080p")]
        sonarr.rootFolders = [("/tv", 1_000)]
        sonarr.languageProfiles = [(1, "English"), (2, "Japanese")]
        server.sonarrServers = [sonarr]
        let (_, section) = try await section(on: server)
        await section.load()
        let review = section.openReview(of: try #require(section.requests.first { section.title(of: $0) == "Severance" }))
        await approving(review)
        let options = try #require(review.approveOptions)
        #expect(options.menu.sections[0].items.map(\.title) == ["Quality Profile", "Root Folder", "Language Profile"])

        options.choose(try item(MovieRequestOptionsViewModel.Row.language, in: options.openMenu))
        options.choose(try item("language.2", in: options.openMenu))
        options.choose(options.requestButton)
        await waitUntil { review.request.status == .approved }

        let edit = try #require(server.requestEdits.first)
        #expect(edit["mediaType"] as? String == "tv")
        #expect(edit["seasons"] as? [Int] == [1, 2])
        #expect(edit["languageProfileId"] as? Int == 2)
        #expect(edit["profileId"] as? Int == 4)
        #expect(review.requestLines.contains(.init(label: "Language", names: "Japanese")))
    }

    @Test func menuClosesApprovesPanelWithoutApproving() async throws {
        let server = makeSeerr()
        server.radarrServers = Self.radarrServers
        let (review, options) = try await approveOptions(on: server)

        options.back()

        #expect(review.approveOptions == nil)
        #expect(review.canDecide)
        try await Task.sleep(for: .milliseconds(50))
        #expect(server.movieRequests.first { $0.tmdbID == 438_631 }?.status == 1)
        #expect(!server.requests.contains { $0.url?.path.hasSuffix("/approve") == true })
    }

    @Test func approvesAtOnceWhereSeerrCantListItsServers() async throws {
        let server = makeSeerr()
        server.failsToListServers = true
        let (_, section) = try await section(on: server)
        await section.load()
        let review = section.openReview(of: try #require(section.requests.first { section.title(of: $0) == "Dune" }))

        await approving(review)

        #expect(review.approveOptions == nil)
        #expect(review.decision == .approving)
        await waitUntil { review.decision == nil }
        #expect(review.request.status == .approved)
    }

    @Test func approveWaitsForWhatItsPanelOffersIfPressedBeforeItsKnown() async throws {
        let server = makeSeerr()
        server.radarrServers = Self.radarrServers
        let (_, section) = try await section(on: server)
        await section.load()
        let review = section.openReview(of: try #require(section.requests.first { section.title(of: $0) == "Dune" }))

        // At once, as the card opens.
        review.approve()
        #expect(review.approveTitle == "Approving…")
        await waitUntil { review.approveOptions != nil }

        #expect(review.approveTitle == "Approve")
        #expect(review.decision == nil)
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

        await approving(review)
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

        await approving(review)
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
        case .approving: await approving(review)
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
        await waitUntil { review.hasFoundChoices && !review.isRefreshing }
        // Declined elsewhere after the card asked where it had got to.
        server.setStatus(3, ofRequest: 3)

        await approving(review)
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

        await approving(review)
        await waitUntil { review.decision == nil }

        #expect(review.request.status == .requested)
        #expect(review.canDecide)
        #expect(review.statusMessage == "Seerr doesn't allow that for this account.")
        #expect(server.movieRequests.allSatisfy { $0.status == 1 })
    }
}
