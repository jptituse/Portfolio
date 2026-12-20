import CoreGraphics
import PortfolioShared
import PortfolioSharedPlaybackEngine
import PortfolioSharedUI
@testable import PortfolioUniversal
import Testing

@MainActor
struct MainNavigationViewModelTests {
    let navigation = MainNavigationViewModel(
        currentProfile: .preview(),
        playbackEngine: (name: "Test", version: "1"),
        makePlaybackEngine: { throw CancellationError() }
    )

    @Test func numbersHomeFirstAndLeavesOutSectionsThatArentListed() {
        #expect(navigation.numberedSections.first == .home)
        #expect(!navigation.numberedSections.contains(.search))
        #expect(navigation.numberedSections.contains(.discover) == navigation.listsDiscover)
        #expect(navigation.numberedSections.contains(.requests) == navigation.listsRequests)
    }

    @Test func backGoesBackAPageInTheSectionShowingOnly() {
        let card = MediaCardViewModel(item: MediaItem.samples[0])
        navigation.open(card, in: .home)
        navigation.open(card, in: .home)
        navigation.open(card, in: .search)

        navigation.goBack()

        #expect(navigation.paths[.home]?.count == 1)
        #expect(navigation.paths[.search]?.count == 1)
    }

    @Test func backDoesNothingAtASectionsTop() {
        #expect(!navigation.canGoBack)

        navigation.goBack()

        #expect(navigation.paths[.home, default: []].isEmpty)
    }

    @Test func aPageOpenedFromASectionsTopIsItsOnlyPage() {
        let first = MediaCardViewModel(item: MediaItem.samples[0])
        let second = MediaCardViewModel(item: MediaItem.samples[1])
        navigation.open(first, in: .search, fromTop: true)
        navigation.open(Person(id: "amy", name: "Amy Adams"), in: .search, fromTop: true)

        navigation.open(second, in: .search, fromTop: true)

        #expect(navigation.paths[.search]?.count == 1)
        navigation.selection = .search
        navigation.goBack()
        #expect(!navigation.canGoBack)
    }

    @Test func aPageOpenedFromAPageGoesOverIt() {
        navigation.open(MediaCardViewModel(item: MediaItem.samples[0]), in: .search, fromTop: true)

        navigation.open(MediaCardViewModel(item: MediaItem.samples[1]), in: .search)

        #expect(navigation.paths[.search]?.count == 2)
    }

    @Test func showingTheSectionShowingGoesBackToItsTop() {
        navigation.open(MediaCardViewModel(item: MediaItem.samples[0]), in: .home)

        navigation.show(.home)

        #expect(!navigation.canGoBack)
    }

    @Test func aSectionChosenAsTheWindowChangesSizeIsPutBack() async throws {
        navigation.windowSizeChanging()

        navigation.selection = .search
        try await Task.sleep(for: .milliseconds(50))

        #expect(navigation.selection == .home)
    }

    @Test func aSectionChosenJustBeforeTheWindowChangesSizeIsPutBack() async throws {
        navigation.selection = .search

        navigation.windowSizeChanging()
        try await Task.sleep(for: .milliseconds(50))

        #expect(navigation.selection == .home)
    }

    @Test func aSectionChosenWellBeforeTheWindowChangesSizeStays() async throws {
        navigation.selection = .search
        try await Task.sleep(for: MainNavigationViewModel.Metrics.selectionLead + .milliseconds(100))

        navigation.windowSizeChanging()
        try await Task.sleep(for: .milliseconds(50))

        #expect(navigation.selection == .search)
    }

    @Test func aSectionChosenOnceTheWindowHasSettledStays() async throws {
        navigation.windowSizeChanging()
        try await Task.sleep(for: MainNavigationViewModel.Metrics.selectionHoldSpan + .milliseconds(200))

        navigation.selection = .search
        try await Task.sleep(for: .milliseconds(50))

        #expect(navigation.selection == .search)
    }

    @Test func goingToSearchAsksForItsField() {
        #expect(!navigation.isSearchFieldRequested)

        navigation.show(.search)

        #expect(navigation.isSearchFieldRequested)
    }

    @Test func aPageOpenedToCrossFadeDoesUntilItsGone() async throws {
        let arrival = PageArrival(detailsFrame: CGRect(x: 32, y: 600, width: 700, height: 300))
        navigation.open(MediaCardViewModel(item: MediaItem.samples[0]), in: .home, fromTop: true, arrival: arrival)
        let page = try #require(navigation.paths[.home]?.last)
        navigation.open(MediaCardViewModel(item: MediaItem.samples[1]), in: .home)
        let pushed = try #require(navigation.paths[.home]?.last)

        #expect(navigation.arrival(of: page) == arrival)
        #expect(navigation.arrival(of: pushed) == nil)
        navigation.goBack()
        #expect(navigation.paths[.home] == [page])
        // Back, as ⌘[ and a Mac's back button go, goes back as it came: over the art, then gone.
        navigation.goBack()
        #expect(navigation.leavingPages.contains(page))
        #expect(navigation.paths[.home] == [page])
        for _ in 0..<40 where navigation.paths[.home]?.isEmpty == false {
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(navigation.paths[.home]?.isEmpty == true)
        #expect(navigation.arrival(of: page) == nil)
    }
}
