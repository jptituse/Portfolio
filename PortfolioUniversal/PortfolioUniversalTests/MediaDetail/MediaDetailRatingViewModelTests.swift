import Foundation
import PortfolioShared
import PortfolioSharedUI
@testable import PortfolioUniversal
import Testing

@MainActor
struct MediaDetailRatingViewModelTests {
    let defaults = UserDefaults(suiteName: "MediaDetailRatingViewModelTests-\(UUID().uuidString)")!
    let item = MediaItem.samples[0]

    private func rating() -> MediaDetailRatingViewModel {
        MediaDetailRatingViewModel(item: item, preferences: ProfilePreferences(profile: ProfileID(serverID: "server", userID: "alex"), defaults: defaults))
    }

    @Test func itOffersFiveStarsDownToHalfAStarInHalves() {
        let options = MediaDetailRatingViewModel.options

        #expect(options.map(\.halves) == Array((1...10).reversed()))
        #expect(options.first?.title == "5 Stars")
        #expect(options.first(where: { $0.halves == 9 })?.title == "4.5 Stars")
        #expect(options.first(where: { $0.halves == 2 })?.title == "1 Star")
        #expect(options.last?.title == "Half a Star")
        #expect(options.last?.symbol == "star.leadinghalf.filled")
    }

    @Test func choosingARatingKeepsItForTheProfile() {
        let viewModel = rating()

        viewModel.halves = 9

        #expect(viewModel.preferences.rating(of: item) == 4.5)
        #expect(rating().halves == 9)
        #expect(viewModel.isRated)
        #expect(viewModel.symbol == "star.fill")
        #expect(viewModel.title == "Your Rating: 4.5 Stars")
    }

    @Test func clearingTheRatingTakesItBack() {
        let viewModel = rating()
        viewModel.halves = 4

        viewModel.clear()

        #expect(viewModel.halves == nil)
        #expect(viewModel.preferences.rating(of: item) == nil)
        #expect(viewModel.symbol == "star")
        #expect(viewModel.title == "Rate")
    }
}
