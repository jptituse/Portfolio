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

    @Test func showingTheSectionShowingGoesBackToItsTop() {
        navigation.open(MediaCardViewModel(item: MediaItem.samples[0]), in: .home)

        navigation.show(.home)

        #expect(!navigation.canGoBack)
    }
}
