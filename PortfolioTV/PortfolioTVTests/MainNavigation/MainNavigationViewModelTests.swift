import PortfolioShared
import PortfolioSharedUI
import SwiftUI
import Testing

@testable import PortfolioTV

@MainActor
struct MainNavigationViewModelTests {
    func viewModel(libraries: [Library] = []) -> MainNavigationViewModel {
        MainNavigationViewModel(libraries: .preview(libraries: libraries))
    }

    @Test func opensOnHomeWithTheSidebarHidden() {
        let viewModel = viewModel()
        // Home, though Search comes first in the sidebar.
        #expect(viewModel.mainSections.first == .search)
        #expect(viewModel.selection == .home)
        #expect(viewModel.columnVisibility == .detailOnly)
    }

    @Test func listsSearchHomeAndSettingsBeforeAnyLibrariesHaveLoaded() {
        let viewModel = viewModel()
        #expect(viewModel.mainSections == [.search, .home])
        #expect(viewModel.otherSections == [.settings])
    }

    @Test func listsTheStandardKindsAboveTheSeparatorAndOtherLibrariesBelowItBeforeSettings() {
        let movies = Library(id: "movies", name: "Movies", kind: .movies)
        let movies4K = Library(id: "4k", name: "4K Movies", kind: .movies)
        let shows = Library(id: "shows", name: "Shows", kind: .tvShows)
        let music = Library(id: "music", name: "Music", kind: .music)

        let viewModel = viewModel(libraries: [movies, music, shows, movies4K])

        #expect(viewModel.mainSections == [.search, .home, .library(.kind(.movies)), .library(.kind(.tvShows))])
        #expect(viewModel.otherSections == [.library(.library(movies)), .library(.library(music)), .library(.library(movies4K)), .settings])
    }

    // MARK: Discover

    /// Whether Seerr is available to the profile, as a test sets it.
    final class Seerr {
        var isAvailable = false
    }

    @Test func listsDiscoverBelowTheSeparatorBeforeSettingsOnlyWhileSeerrIsAvailable() {
        let seerr = Seerr()
        let music = Library(id: "music", name: "Music", kind: .music)
        let viewModel = MainNavigationViewModel(libraries: .preview(libraries: [music]), seerrIsAvailable: { seerr.isAvailable })
        #expect(viewModel.otherSections == [.library(.library(music)), .settings])

        seerr.isAvailable = true

        #expect(viewModel.listsDiscover)
        #expect(viewModel.otherSections == [.library(.library(music)), .discover, .settings])
        #expect(!viewModel.mainSections.contains(.discover))
    }

    @Test func goesHomeAndLetsDiscoverGoOnceSeerrIsntAvailable() {
        let seerr = Seerr()
        seerr.isAvailable = true
        let viewModel = MainNavigationViewModel(libraries: .preview(), seerrIsAvailable: { seerr.isAvailable })
        viewModel.selection = .discover
        #expect(viewModel.sectionsToKeep == [.home, .discover])

        seerr.isAvailable = false
        viewModel.discoverListingChanged()

        #expect(viewModel.selection == .home)
        #expect(viewModel.sectionsToKeep == [.home])
        #expect(viewModel.otherSections == [.settings])
    }

    @Test func keepsTheSectionShowingWhenDiscoverIsListedAgain() {
        let seerr = Seerr()
        let viewModel = MainNavigationViewModel(libraries: .preview(), seerrIsAvailable: { seerr.isAvailable })
        viewModel.selection = .settings

        seerr.isAvailable = true
        viewModel.discoverListingChanged()

        #expect(viewModel.selection == .settings)
        #expect(viewModel.otherSections == [.discover, .settings])
    }

    @Test func keepsOnlyTheSectionsThatHaveBeenOpened() {
        let viewModel = viewModel()
        #expect(viewModel.sectionsToKeep == [.home])

        viewModel.selection = .settings
        #expect(viewModel.sectionsToKeep == [.home, .settings])
    }

    @Test func keepsAnOpenedSectionAfterMovingAway() {
        let viewModel = viewModel()
        viewModel.selection = .search
        viewModel.selection = .home
        #expect(viewModel.sectionsToKeep == [.home, .search])
    }

    // MARK: Requests

    @Test func listsRequestsBelowTheSeparatorBeforeSettingsForAProfileWhoManagesThem() async throws {
        let music = Library(id: "music", name: "Music", kind: .music)
        let requests = MediaRequestsViewModel.sample()
        let viewModel = MainNavigationViewModel(libraries: .preview(libraries: [music]), requests: requests)
        #expect(viewModel.otherSections == [.library(.library(music)), .settings])

        requests.start()
        for _ in 0..<200 where !viewModel.listsRequests {
            try await Task.sleep(for: .milliseconds(10))
        }

        #expect(viewModel.listsRequests)
        #expect(viewModel.otherSections == [.library(.library(music)), .requests, .settings])
        #expect(viewModel.mainSections == [.search, .home])
    }

    @Test func doesntListRequestsWithoutThem() {
        #expect(!viewModel().listsRequests)
        #expect(viewModel().otherSections == [.settings])
    }

    @Test func listsDiscoverThenRequestsBeforeSettingsEachByItsOwnRule() async throws {
        let seerr = Seerr()
        let music = Library(id: "music", name: "Music", kind: .music)
        let requests = MediaRequestsViewModel.sample()
        let viewModel = MainNavigationViewModel(libraries: .preview(libraries: [music]), seerrIsAvailable: { seerr.isAvailable }, requests: requests)
        requests.start()
        for _ in 0..<200 where !viewModel.listsRequests {
            try await Task.sleep(for: .milliseconds(10))
        }
        // Requests with the permission, though Seerr isn't available for Discover.
        #expect(viewModel.otherSections == [.library(.library(music)), .requests, .settings])

        seerr.isAvailable = true

        #expect(viewModel.otherSections == [.library(.library(music)), .discover, .requests, .settings])
    }

    @Test func goesHomeOnceRequestsIsntListedAnyMore() {
        let viewModel = viewModel()
        viewModel.selection = .requests
        #expect(viewModel.sectionsToKeep == [.home, .requests])

        viewModel.requestsListingChanged()

        #expect(viewModel.selection == .home)
        #expect(viewModel.sectionsToKeep == [.home])
    }

    // MARK: Item pages

    func page(of card: MediaCardViewModel) -> MediaDetailViewModel {
        MediaDetailViewModel(card: card, loadDetails: { throw CancellationError() })
    }

    @Test func opensThePageBuiltAheadForACardWhereItWasToOpen() {
        let viewModel = viewModel()
        let episode = MediaCardViewModel(item: MediaItem(id: "episode", name: "Episode", kind: .episode))
        var built = 0

        viewModel.prepareDetails(of: episode, opensAt: .card) { built += 1; return page(of: episode) }
        #expect(viewModel.detailPages.map(\.destination) == [.card])
        #expect(viewModel.detailPages.map(\.isRevealed) == [false])

        viewModel.openDetails(of: episode, at: .card, from: .play, making: { built += 1; return page(of: episode) }) { _ in }
        #expect(built == 1)
        #expect(viewModel.detailPages.map(\.isRevealed) == [true])
    }

    @Test func buildsAnEpisodesPageAgainOnceItsClosed() throws {
        let viewModel = viewModel()
        let episode = MediaCardViewModel(item: MediaItem(id: "episode", name: "Episode", kind: .episode))
        viewModel.openDetails(of: episode, at: .card, from: .play, making: { page(of: episode) }) { _ in }
        let closed = try #require(viewModel.detailPages.first?.id)
        viewModel.closeDetails(closed, focusing: .play)

        viewModel.prepareDetails(of: episode, opensAt: .card) { page(of: episode) }
        viewModel.openDetails(of: episode, at: .card, from: .play, making: { page(of: episode) }) { _ in }

        // A page with no card under it goes once it has faded out; the next is built ahead again.
        #expect(viewModel.detailPages.map(\.isRevealed) == [true])
        #expect(viewModel.detailPages.first?.id != closed)
    }

    @Test func buildsAndOpensNoPageAsAnItemsForAMovieBeyondTheServer() {
        let viewModel = viewModel()
        let suggestion = MediaCardViewModel(item: MediaItem(id: "seerr-movie-3", name: "Contact", kind: .movie, tmdbID: 3, isOnServer: false))
        var built = 0

        viewModel.prepareDetails(of: suggestion) { built += 1; return page(of: suggestion) }
        viewModel.openDetails(of: suggestion, at: .facts, from: .information, making: { built += 1; return page(of: suggestion) }) { _ in }

        #expect(built == 0)
        #expect(viewModel.detailPages.isEmpty)
        #expect(!viewModel.showsDetailPage)
    }

    @Test func buildsAndOpensAMovieBeyondTheServersPageFromItsRequest() throws {
        let viewModel = viewModel()
        let suggestion = MediaCardViewModel(item: MediaItem(id: "seerr-movie-3", name: "Contact", kind: .movie, tmdbID: 3, isOnServer: false))
        let request = CurrentProfileViewModel.preview().makeMovieRequest(for: suggestion)
        var built = 0

        // Once its full-screen card has settled.
        viewModel.prepareDetails(of: suggestion, request: request) { built += 1; return page(of: suggestion) }
        #expect(viewModel.detailPages.map(\.isRevealed) == [false])
        viewModel.openDetails(of: suggestion, at: .facts, from: .information, request: request, making: { built += 1; return page(of: suggestion) }) { _ in }

        // Its Request's page, filled from Seerr, which the page offers Request from: never one made as an
        // item's is, which would ask the server.
        #expect(built == 0)
        let page = try #require(viewModel.detailPages.first)
        #expect(viewModel.detailPages.count == 1)
        #expect(page.viewModel === request.page)
        #expect(page.request === request)
        #expect(page.isRevealed)
        #expect(page.destination == .facts)
    }

    @Test func letsGoOfAPageBuiltAheadButNotOneShowing() {
        let viewModel = viewModel()
        let show = MediaCardViewModel(item: MediaItem(id: "show", name: "Show", kind: .series))
        let episode = MediaCardViewModel(item: MediaItem(id: "episode", name: "Episode", kind: .episode))
        viewModel.openDetails(of: show, at: .sections, from: .information, making: { page(of: show) }) { _ in }
        viewModel.prepareDetails(of: episode, opensAt: .card) { page(of: episode) }

        viewModel.discardDetails(of: episode)
        viewModel.discardDetails(of: show)

        #expect(viewModel.detailPages.map(\.viewModel?.card.item.id) == ["show"])
    }

    // MARK: People's pages

    let margot = Person(id: "margot", name: "Margot Ellery")

    func page(of person: Person) -> PersonDetailViewModel {
        PersonDetailViewModel(person: person, loadDetails: { throw CancellationError() }, loadMovies: { [] }, loadShows: { [] })
    }

    @Test func opensThePageBuiltAheadForAPersonOverWhatsShowing() {
        let viewModel = viewModel()
        var built = 0

        viewModel.preparePage(of: margot) { built += 1; return page(of: margot) }
        viewModel.preparePage(of: margot) { built += 1; return page(of: margot) }
        #expect(viewModel.detailPages.map(\.isRevealed) == [false])
        #expect(!viewModel.showsDetailPage)

        viewModel.openPage(of: margot, making: { built += 1; return page(of: margot) }) {}

        #expect(built == 1)
        #expect(viewModel.detailPages.map(\.isRevealed) == [true])
        #expect(viewModel.detailPages.first?.person?.person == margot)
        #expect(viewModel.showsDetailPage)
    }

    @Test func givesFocusBackToThePersonAndLetsTheirPageGo() throws {
        let viewModel = viewModel()
        var focusedPerson = false
        viewModel.openPage(of: margot, making: { page(of: margot) }) { focusedPerson = true }
        let opened = try #require(viewModel.detailPages.first?.id)

        viewModel.closeDetails(opened, focusing: nil)

        #expect(focusedPerson)
        #expect(!viewModel.showsDetailPage)
        // It fades out over what's there, and nothing reveals it again: their next page is built anew.
        viewModel.openPage(of: margot, making: { page(of: margot) }) {}
        #expect(viewModel.detailPages.last?.id != opened)
        #expect(viewModel.detailPages.last?.isRevealed == true)
    }

    @Test func opensAPersonsPageOverAnotherOfTheirsFurtherDown() {
        let viewModel = viewModel()
        let arrival = MediaCardViewModel(item: MediaItem(id: "arrival", name: "Arrival", kind: .movie))
        // Their page, then a movie's from it, whose Cast & Crew has them again.
        viewModel.openPage(of: margot, making: { page(of: margot) }) {}
        viewModel.openDetails(of: arrival, at: .sections, from: .information, making: { page(of: arrival) }) { _ in }

        viewModel.openPage(of: margot, making: { page(of: margot) }) {}

        #expect(viewModel.detailPages.count == 3)
        #expect(viewModel.detailPages.map(\.isRevealed) == [true, true, true])
        #expect(viewModel.detailPages.map { $0.person?.person.id } == ["margot", nil, "margot"])
    }

    @Test func letsGoOfAPersonsPageBuiltAheadButNotOneShowing() {
        let viewModel = viewModel()
        let noor = Person(id: "noor", name: "Noor Halvorsen")
        viewModel.openPage(of: margot, making: { page(of: margot) }) {}
        viewModel.preparePage(of: noor) { page(of: noor) }

        viewModel.discardPage(of: noor)
        viewModel.discardPage(of: margot)

        #expect(viewModel.detailPages.map { $0.person?.person.id } == ["margot"])
    }

    // MARK: Choosing another section

    @Test func closesEveryPageShowingAsAnotherSectionIsChosen() {
        let viewModel = viewModel()
        let arrival = MediaCardViewModel(item: MediaItem(id: "arrival", name: "Arrival", kind: .movie))
        var focusesGivenBack = 0
        // A movie's page, then a person's from its Cast & Crew.
        viewModel.openDetails(of: arrival, at: .sections, from: .information, making: { page(of: arrival) }) { _ in focusesGivenBack += 1 }
        viewModel.openPage(of: margot, making: { page(of: margot) }) { focusesGivenBack += 1 }

        viewModel.selection = .search

        // They fade out over Search and go, taking no focus, which goes into Search, not back to what they
        // opened from. (With nothing on screen, the fade is over at once.)
        #expect(!viewModel.showsDetailPage)
        #expect(viewModel.detailPages.allSatisfy { !$0.isRevealed })
        #expect(focusesGivenBack == 0)
        // Its card opens a page of its own again.
        viewModel.openDetails(of: arrival, at: .sections, from: .information, making: { page(of: arrival) }) { _ in }
        #expect(viewModel.detailPages.last?.isRevealed == true)
        #expect(viewModel.detailPages.last?.isLeaving == false)
    }

    @Test func keepsPagesBuiltAheadAndPagesAsTheyAreWhenTheSameSectionIsChosenAgain() {
        let viewModel = viewModel()
        let arrival = MediaCardViewModel(item: MediaItem(id: "arrival", name: "Arrival", kind: .movie))
        viewModel.prepareDetails(of: arrival) { page(of: arrival) }
        viewModel.selection = .search
        #expect(viewModel.detailPages.map(\.isRevealed) == [false])
        #expect(viewModel.detailPages.map(\.isLeaving) == [false])

        viewModel.openPage(of: margot, making: { page(of: margot) }) {}
        viewModel.selection = .search
        #expect(viewModel.showsDetailPage)
    }
}
