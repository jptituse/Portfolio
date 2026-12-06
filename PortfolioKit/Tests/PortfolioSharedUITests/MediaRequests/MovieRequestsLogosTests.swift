import Foundation
import PortfolioShared
import PortfolioSharedJellyfinClient
import PortfolioSharedSeerrClient
import PortfolioSharedTestSupport
import Testing

@testable import PortfolioSharedUI

/// Logos for movies beyond the server, which Seerr's answers leave out, found on TMDb with the key the
/// app ships with as their cards warm up: each asked once, none asked without a key, and none changing a card mid-
/// motion.
@MainActor
struct MovieRequestsLogosTests {
    let client = JellyfinServerClient.mocked
    let sessionManager = SessionManager(store: MediaServerStore(storage: InMemorySecureStorage()), authority: JellyfinServerClient.mocked)
    let tmdb = MockTMDbServer(movieLogos: [
        2: [.init("/dune.png", language: "en", voteAverage: 6), .init("/dune.svg", language: "en", voteAverage: 9), .init("/dune-plain.png", language: nil)],
        3: [],
    ])
    /// Dune (TMDb 2), which TMDb has logos for, and Contact (TMDb 3), which it has none for, as Seerr
    /// suggests them.
    let dune = MediaItem(id: "seerr-movie-2", name: "Dune", kind: .movie, tmdbID: 2, isOnServer: false, requestStatus: .notRequested)
    let contact = MediaItem(id: "seerr-movie-3", name: "Contact", kind: .movie, tmdbID: 3, isOnServer: false, requestStatus: .notRequested)

    /// The app shipping `key`, the one TMDb takes unless a test says; nil for a build without one.
    func accounts(withKey key: String? = MockTMDbServer.sampleAPIKey) -> SeerrAccounts {
        SeerrAccounts.mocked(tmdb: .mocked(tmdb), tmdbKey: key.flatMap(TMDbKey.init))
    }

    func movieRequests(withKey key: String? = MockTMDbServer.sampleAPIKey) throws -> MovieRequests {
        movieRequests(accounts: accounts(withKey: key))
    }

    func movieRequests(accounts: SeerrAccounts) -> MovieRequests {
        MovieRequests(accounts: accounts, client: client, sessionManager: sessionManager, preferences: nil)
    }

    /// A card of `item`, as a row makes one, with its logo fetched at a wide poster's size.
    func card(of item: MediaItem, in requests: MovieRequests) -> MediaCardViewModel {
        let card = MediaCardViewModel(item: item, images: requests.images, requestUpdates: requests.updates)
        card.logoArtworkSize = CGSize(width: 300, height: 100)
        return card
    }

    func waitUntil(_ condition: () -> Bool) async {
        for _ in 0..<200 where !condition() {
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    /// Lets anything asked of TMDb arrive.
    func settle() async {
        try? await Task.sleep(for: .milliseconds(100))
    }

    @Test func findsAWarmCardsLogoOnTMDb() async throws {
        let requests = try movieRequests()
        let card = card(of: dune, in: requests)
        #expect(card.logoArtworkURL == nil)

        card.isWarm = true
        await waitUntil { card.logoArtworkURL != nil }

        // The PNG in English, best rated; the SVG, better rated, is left out.
        #expect(card.logoArtworkURL?.absoluteString == "https://image.tmdb.org/t/p/w300/dune.png")
        #expect(card.detailInfo.logoURL == card.logoArtworkURL)
    }

    @Test func asksNothingUntilACardWarmsUp() async throws {
        let requests = try movieRequests()
        _ = card(of: dune, in: requests)
        _ = card(of: contact, in: requests)

        await settle()

        #expect(tmdb.requests.isEmpty)
    }

    @Test func asksForEachTitleOnceEvenWhenItHasNone() async throws {
        let requests = try movieRequests()
        let first = card(of: dune, in: requests)
        let second = card(of: dune, in: requests)
        let none = card(of: contact, in: requests)

        first.isWarm = true
        second.isWarm = true
        none.isWarm = true
        await waitUntil { first.logoArtworkURL != nil && second.logoArtworkURL != nil && requests.updates.knownLogo(for: contact) != nil }
        #expect(tmdb.imageRequests.count == 2)
        #expect(requests.updates.knownLogo(for: contact) == .some(nil))
        #expect(none.logoArtworkURL == nil)

        // Known now, whether it has one or not: a card made since shows it from the start.
        let later = card(of: dune, in: requests)
        #expect(later.logoArtworkURL?.absoluteString == "https://image.tmdb.org/t/p/w300/dune.png")
        let laterNone = card(of: contact, in: requests)
        laterNone.isWarm = true
        later.isWarm = true
        await settle()
        #expect(tmdb.imageRequests.count == 2)
        #expect(laterNone.logoArtworkURL == nil)
    }

    @Test func asksNothingWithoutAKey() async throws {
        let requests = try movieRequests(withKey: nil)
        let card = card(of: dune, in: requests)

        card.isWarm = true
        await settle()

        #expect(tmdb.requests.isEmpty)
        #expect(card.logoArtworkURL == nil)
        #expect(card.detailInfo.logoURL == nil)
    }

    @Test func asksNothingForMoviesOnTheServer() async throws {
        let requests = try movieRequests()
        let onServer = MediaItem(id: "arrival", name: "Arrival", kind: .movie, tmdbID: 2)
        let card = card(of: onServer, in: requests)

        card.isWarm = true
        await settle()

        #expect(tmdb.requests.isEmpty)
    }

    @Test func showsALogoFoundWhileTheCardMovedOnceItsLabelsAreBack() async throws {
        let requests = try movieRequests()
        let card = card(of: dune, in: requests)
        card.showsLabels = false

        card.isWarm = true
        await waitUntil { card.waitingLogo != nil }
        #expect(card.waitingLogo == "/dune.png")
        #expect(card.logoArtworkURL == nil)
        #expect(card.detailInfo.logoURL == nil)

        card.showsLabels = true

        #expect(card.logoArtworkURL?.absoluteString == "https://image.tmdb.org/t/p/w300/dune.png")
        #expect(card.detailInfo.logoURL == card.logoArtworkURL)
    }

    @Test func keepsTheLogoAsTheCardsItemIsLoadedAgain() async throws {
        let requests = try movieRequests()
        let card = card(of: dune, in: requests)
        card.isWarm = true
        await waitUntil { card.logoArtworkURL != nil }

        card.item = MediaItem(id: dune.id, name: "Dune", kind: .movie, runtime: .seconds(155 * 60), tmdbID: 2, isOnServer: false)

        #expect(card.logoArtworkURL?.absoluteString == "https://image.tmdb.org/t/p/w300/dune.png")
        #expect(card.detailInfo.logoURL == card.logoArtworkURL)
    }

    @Test func stopsAskingWithAKeyTMDbTurnedDown() async throws {
        // As once the key is revoked.
        let seerr = accounts(withKey: "ffffffffffffffffffffffffffffffff")
        let requests = movieRequests(accounts: seerr)
        let first = card(of: dune, in: requests)

        first.isWarm = true
        await waitUntil { seerr.isTMDbKeyTurnedDown }
        #expect(tmdb.imageRequests.count == 1)

        let second = card(of: contact, in: requests)
        second.isWarm = true
        await settle()
        #expect(tmdb.imageRequests.count == 1)
        #expect(first.logoArtworkURL == nil)
    }

    @Test func findsTheLogoAsADetailsAreReadied() async throws {
        let profile = CurrentProfileViewModel(client: client, sessionManager: sessionManager, seerr: accounts(), devicePreferences: DevicePreferences(defaults: .forTesting()), defaults: .forTesting())
        let card = MediaCardViewModel(item: dune, images: profile.movieRequests.images, requestUpdates: profile.movieRequests.updates)
        card.logoArtworkSize = CGSize(width: 300, height: 100)

        profile.prepareDetails(for: card)
        await waitUntil { card.logoArtworkURL != nil }

        #expect(card.logoArtworkURL?.absoluteString == "https://image.tmdb.org/t/p/w300/dune.png")
    }

    @Test func showsTheLogoAtTheTopOfAMoviesPage() async throws {
        let requests = try movieRequests()
        // Its full-screen card, warm, as the one focus is on, its logo drawn as big as a full-screen
        // card's details draw it.
        let card = MediaCardViewModel(item: dune, images: requests.images, requestUpdates: requests.updates)
        card.logoArtworkSize = RemoteImageViewModel.requestSize(for: MediaCardView.Metrics.detailsLogoSize, scale: 2)
        card.isWarm = true
        let page = MovieRequestViewModel(card: card, requests: requests, serverName: "Living Room")

        await waitUntil { page.card.logoArtworkURL != nil }

        // It comes at full size.
        #expect(page.card.logoArtworkURL?.absoluteString == "https://image.tmdb.org/t/p/original/dune.png")
        #expect(page.page.card.detailInfo.logoURL == page.card.logoArtworkURL)
    }
}
