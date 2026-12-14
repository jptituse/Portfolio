import PortfolioShared
import PortfolioSharedUI
@testable import PortfolioUniversal
import Testing

@MainActor
struct LibraryViewModelExtrasTests {
    private let drama = Genre(id: "18", name: "Drama")

    @Test func startsOnTheFirstListWithNoGenreChosen() {
        let viewModel = LibraryViewModel.sampleDiscover()

        #expect(viewModel.chosenSidebarItem == .discover(.recommended))
        #expect(viewModel.title(of: viewModel.chosenSidebarItem) == "Recommended for You")
    }

    @Test func showsAGenrePickedAtOnce() async {
        let viewModel = LibraryViewModel.sampleDiscover()
        await viewModel.load()

        viewModel.showList(.genre(drama))

        #expect(viewModel.chosenSidebarItem == .genre(drama))
        #expect(viewModel.title(of: viewModel.chosenSidebarItem) == "Drama")
    }

    @Test func showsAListPickedAtOnceWithItsItems() async {
        let viewModel = LibraryViewModel.sampleDiscover()
        await viewModel.load()

        viewModel.showList(.discover(.trending))

        #expect(viewModel.chosenSidebarItem == .discover(.trending))
        #expect(viewModel.shownSidebarItem == .discover(.trending))
        #expect(!viewModel.items.isEmpty)
    }
}
