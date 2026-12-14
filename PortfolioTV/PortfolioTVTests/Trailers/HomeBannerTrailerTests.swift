import PortfolioShared
import PortfolioSharedPlaybackEngine
import PortfolioSharedUI
import Testing

@testable import PortfolioTV

/// Home's banner playing each item's trailer over its artwork.
@MainActor
struct HomeBannerTrailerTests {
    let items = Array(MediaItem.samples.prefix(3))

    func banner(interval: Duration = .milliseconds(100)) -> HomeBannerViewModel {
        let banner = HomeBannerViewModel(images: nil, interval: interval, trailerDelay: .milliseconds(10))
        banner.setItems(items)
        return banner
    }

    @Test func playsItsItemsTrailerHoldingTheCountdown() async throws {
        let setup = TrailerTestSetup()
        let banner = banner()
        banner.startAdvancing()

        banner.playTrailers(in: setup.trailers)
        let card = banner.card(for: items[0])
        await waitForTrailer { card.showsTrailer }

        #expect(card.showsTrailer)
        #expect(!banner.isCountingDown)
        // Long past its interval, it stays while the trailer plays.
        try await Task.sleep(for: .milliseconds(300))
        #expect(banner.current == items[0])
        banner.stopAdvancing()
    }

    @Test func movesOnOnceItsTrailerEnds() async {
        let setup = TrailerTestSetup()
        let banner = banner(interval: .seconds(60))
        banner.startAdvancing()
        banner.playTrailers(in: setup.trailers)
        await waitForTrailer { banner.card(for: items[0]).showsTrailer }

        setup.engine.status = .ended
        await waitForTrailer { banner.current == items[1] }

        #expect(banner.current == items[1])
        // Then the next item's plays.
        await waitForTrailer { banner.card(for: items[1]).showsTrailer }
        #expect(setup.trailers.isPlaying(in: banner.card(for: items[1])))
        banner.stopAdvancing()
    }

    @Test func staysOnItsDetailViewOnceItsTrailerEnds() async {
        let setup = TrailerTestSetup()
        let banner = banner(interval: .seconds(60))
        banner.startAdvancing()
        banner.playTrailers(in: setup.trailers)
        await waitForTrailer { banner.card(for: items[0]).showsTrailer }
        banner.showDetailsAtOnce()

        setup.engine.status = .ended
        await waitForTrailer { !banner.card(for: items[0]).showsTrailer }

        #expect(banner.current == items[0])
    }

    @Test func stopsItsTrailerAsHomeTakesItAway() async {
        let setup = TrailerTestSetup()
        let banner = banner(interval: .seconds(60))
        banner.startAdvancing()
        banner.playTrailers(in: setup.trailers)
        let card = banner.card(for: items[0])
        await waitForTrailer { card.showsTrailer }

        // Focus went down into the rows.
        banner.stopAdvancing()
        banner.playTrailers(in: nil)

        #expect(!card.showsTrailer)
        #expect(!setup.trailers.isPlaying(in: card))
    }

    @Test func stopsItsTrailerAsItMovesOnAndPlaysTheNextOnes() async {
        let setup = TrailerTestSetup()
        let banner = banner(interval: .seconds(60))
        banner.playTrailers(in: setup.trailers)
        let first = banner.card(for: items[0])
        await waitForTrailer { first.showsTrailer }

        banner.next()

        #expect(!first.showsTrailer)
        await waitForTrailer { banner.card(for: items[1]).showsTrailer }
        #expect(banner.card(for: items[1]).showsTrailer)
    }

    @Test func countsDownAsUsualForAnItemWithoutATrailer() async {
        let trailers = TrailerPreviews(findSource: { _ in nil }, makeEngine: { StubPlaybackEngine() })
        let banner = banner(interval: .milliseconds(100))
        banner.startAdvancing()

        banner.playTrailers(in: trailers)
        await waitForTrailer { banner.current == items[1] }

        #expect(banner.current == items[1])
        banner.stopAdvancing()
    }
}
