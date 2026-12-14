import Foundation
import PortfolioShared
import PortfolioSharedUI
@testable import PortfolioUniversal
import Testing

@MainActor
struct MediaDetailEpisodesViewModelTests {
    let show = MediaItem(id: "show", name: "Severance", kind: .series)

    private func episode(_ season: Int, _ number: Int, userData: UserData = UserData()) -> MediaItem {
        MediaItem(
            id: "s\(season)e\(number)",
            name: "Episode \(number)",
            kind: .episode,
            userData: userData,
            episode: EpisodeInfo(seriesName: "Severance", seriesID: "show", seasonNumber: season, episodeNumber: number)
        )
    }

    private func episodes(for page: [MediaItem]) -> MediaDetailEpisodesViewModel {
        let detail = MediaDetailViewModel(
            card: MediaCardViewModel(item: show),
            loadDetails: { MediaItemDetails() },
            details: MediaItemDetails(),
            similar: [],
            episodes: page
        )
        return MediaDetailEpisodesViewModel(page: detail)
    }

    @Test func theRowStartsWhereTheUserIsInTheShow() {
        let partway = UserData(playbackPosition: .seconds(600), lastPlayed: Date(timeIntervalSince1970: 1_000))
        let viewModel = episodes(for: [episode(0, 1), episode(1, 1), episode(1, 2), episode(2, 1, userData: partway), episode(2, 2)])

        viewModel.start()

        #expect(viewModel.scrolledEpisode == "s2e1")
        #expect(viewModel.selectedSeason == 2)
    }

    @Test func aNewShowStartsOnItsFirstEpisodeOutsideTheSpecials() {
        let viewModel = episodes(for: [episode(0, 1), episode(1, 1), episode(1, 2)])

        viewModel.start()

        #expect(viewModel.scrolledEpisode == "s1e1")
        #expect(viewModel.selectedSeason == 1)
    }

    @Test func choosingASeasonScrollsToItsFirstEpisode() {
        let viewModel = episodes(for: [episode(1, 1), episode(1, 2), episode(2, 1), episode(2, 2)])
        viewModel.start()

        viewModel.choose(2)

        #expect(viewModel.selectedSeason == 2)
        #expect(viewModel.scrolledEpisode == "s2e1")
    }

    @Test func choosingTheSeasonTheUserIsInScrollsToWhereTheyAre() {
        let partway = UserData(playbackPosition: .seconds(600), lastPlayed: Date(timeIntervalSince1970: 1_000))
        let viewModel = episodes(for: [episode(1, 1), episode(1, 2), episode(2, 1), episode(2, 2, userData: partway)])
        viewModel.start()
        viewModel.choose(1)

        viewModel.choose(2)

        #expect(viewModel.scrolledEpisode == "s2e2")
    }

    @Test func scrollingByHandIntoAnotherSeasonPicksIt() {
        let viewModel = episodes(for: [episode(1, 1), episode(1, 2), episode(2, 1), episode(2, 2)])
        viewModel.start()

        viewModel.scrolling(byHand: true)
        viewModel.scrolledEpisode = "s2e2"

        #expect(viewModel.selectedSeason == 2)
    }

    @Test func scrollingToAChosenSeasonDoesNotPickAnother() {
        let viewModel = episodes(for: [episode(1, 1), episode(1, 2), episode(2, 1)])
        viewModel.start()
        viewModel.choose(2)

        // The last season's first episode can't reach the row's leading edge, so the row settles on the
        // episode before it.
        viewModel.scrolledEpisode = "s1e2"

        #expect(viewModel.selectedSeason == 2)
    }

    @Test func anEpisodeIsNumberedAndASpecialIsCalledSo() {
        #expect(MediaDetailEpisodesViewModel.number(of: episode(1, 5)) == "Episode 5")
        #expect(MediaDetailEpisodesViewModel.number(of: episode(0, 1)) == "Special")
    }

    @Test func tagsLeaveOutTheLanguagesFirstThenTheFormat() {
        let lines = MediaDetailEpisodesViewModel.tagLines(format: ["4K", "HDR"], languages: ["EN", "JA"])

        #expect(lines == [["4K", "HDR", "EN", "JA"], ["4K", "HDR", "EN"], ["4K", "HDR"], ["4K"]])
    }
}
