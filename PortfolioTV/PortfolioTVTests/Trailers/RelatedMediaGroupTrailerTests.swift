import PortfolioShared
import PortfolioSharedUI
import Testing

@testable import PortfolioTV

/// A row's posters playing their trailers once they've widened.
@MainActor
struct RelatedMediaGroupTrailerTests {
    let group = RelatedMediaGroup(id: "group", title: "Group", items: Array(MediaItem.samples.prefix(3)))

    func makeViewModel(_ group: RelatedMediaGroup? = nil, trailers: TrailerPreviews) -> RelatedMediaGroupViewModel {
        RelatedMediaGroupViewModel(group: group ?? self.group, trailers: trailers, idleDelay: .milliseconds(50))
    }

    @Test func getsAPostersTrailerReadyThenPlaysItOnceItHasWidened() async {
        let setup = TrailerTestSetup()
        let viewModel = makeViewModel(trailers: setup.trailers)
        let card = viewModel.card(for: group.items[0])

        viewModel.posterFocused(group.items[0].id)
        await waitForTrailer { card.showsTrailer }

        #expect(card.isExtended)
        #expect(card.showsTrailer)
        // Found once, as it got ready.
        #expect(setup.lookups == [group.items[0].id])
    }

    @Test func stopsAsFocusMovesOn() async {
        let setup = TrailerTestSetup()
        let viewModel = makeViewModel(trailers: setup.trailers)
        let card = viewModel.card(for: group.items[0])
        viewModel.posterFocused(group.items[0].id)
        await waitForTrailer { card.showsTrailer }

        viewModel.posterFocused(group.items[1].id)

        #expect(!card.showsTrailer)
        #expect(card.trailerSurface == nil)
        #expect(!setup.trailers.isPlaying(in: card))
    }

    @Test func stopsAsFocusLeavesTheRow() async {
        let setup = TrailerTestSetup()
        let viewModel = makeViewModel(trailers: setup.trailers)
        let card = viewModel.card(for: group.items[0])
        viewModel.posterFocused(group.items[0].id)
        await waitForTrailer { card.showsTrailer }

        viewModel.focusLeft()

        #expect(!card.showsTrailer)
    }

    @Test func aNarrowPosterItsTrailerPlaysOnInWidensAtOnce() async {
        // As a row closes onto a poster that couldn't widen under its open card, with its trailer playing.
        let setup = TrailerTestSetup()
        let viewModel = RelatedMediaGroupViewModel(group: group, trailers: setup.trailers, idleDelay: .seconds(60))
        let card = viewModel.card(for: group.items[0])
        setup.trailers.play(in: card)
        await waitForTrailer { card.showsTrailer }

        viewModel.posterFocused(group.items[0].id)
        await waitForTrailer { card.isExtended }

        #expect(card.isExtended)
        #expect(setup.trailers.isPlaying(in: card))
        #expect(setup.engine.loads == 1)
    }

    @Test func asksForNothingWhileFocusSweepsAlong() async throws {
        let setup = TrailerTestSetup()
        let viewModel = RelatedMediaGroupViewModel(group: group, trailers: setup.trailers, idleDelay: .seconds(5))

        for item in group.items {
            viewModel.posterFocused(item.id)
            try await Task.sleep(for: .milliseconds(100))
        }

        #expect(setup.lookups.isEmpty)
    }

    @Test func aRowOfWhatsInProgressPlaysNone() async throws {
        let setup = TrailerTestSetup()
        let inProgress = RelatedMediaGroup(id: "watching", title: "Continue Watching", items: group.items, style: .inProgress)
        let viewModel = makeViewModel(inProgress, trailers: setup.trailers)

        viewModel.posterFocused(group.items[0].id)
        try await Task.sleep(for: .milliseconds(300))

        #expect(setup.lookups.isEmpty)
        #expect(!viewModel.playsTrailers)
    }
}
