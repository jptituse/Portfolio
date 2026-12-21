import Foundation
import PortfolioShared
import PortfolioSharedPlaybackEngine
import Testing

@testable import PortfolioSharedUI

/// Trailers playing in cards while browsing, one at a time, in one engine.
@MainActor
struct TrailerPreviewsTests {
    let arrival = MediaItem(id: "arrival", name: "Arrival", kind: .movie)
    let dune = MediaItem(id: "dune", name: "Dune", kind: .movie)
    let source = PlaybackSource(url: URL(string: "http://server.test/Videos/trailer/stream")!)

    /// Trailers that find `source` for every item unless `findSource` says otherwise, counting the
    /// engines made and the lookups.
    @MainActor
    final class Setup {
        let engine = FakePlaybackEngine()
        var enginesMade = 0
        var lookups: [MediaItem.ID] = []
        var isMuted = false
        var trailers: TrailerPreviews!

        init(source: PlaybackSource?, failing: Set<MediaItem.ID> = []) {
            var failing = failing
            trailers = TrailerPreviews(
                findSource: { [unowned self] item in
                    lookups.append(item.id)
                    if failing.remove(item.id) != nil { throw URLError(.timedOut) }
                    return source
                },
                isMuted: { [unowned self] in isMuted },
                setMuted: { [unowned self] in isMuted = $0 },
                makeEngine: { [unowned self] in
                    enginesMade += 1
                    return engine
                }
            )
        }
    }

    func waitUntil(atMost limit: Duration = .seconds(3), _ condition: () -> Bool) async {
        let end = ContinuousClock.now + limit
        while !condition(), ContinuousClock.now < end {
            try? await Task.sleep(for: .milliseconds(10))
        }
    }

    @Test func playsATrailerInItsCardAndShowsItOnceItPlays() async {
        let setup = Setup(source: source)
        let card = MediaCardViewModel(item: arrival)

        setup.trailers.play(in: card)
        await waitUntil { card.showsTrailer }

        #expect(card.showsTrailer)
        #expect(card.trailerSurface != nil)
        // Its subtitles, to draw over the card.
        #expect(card.trailerSubtitles != nil)
        #expect(setup.engine.loads.map(\.source) == [source])
        // 10 s in.
        #expect(setup.engine.loads.map(\.position) == [.seconds(10)])
        #expect(setup.engine.isPlaying)
        // Quieter than it is, so it doesn't startle.
        #expect(setup.engine.volume == TrailerPreviews.Metrics.volume)
        #expect(setup.engine.volume < 1)
        #expect(setup.trailers.isPlaying(in: card))
    }

    @Test func playsWithoutSoundWhilePreviewsAreMuted() async {
        let setup = Setup(source: source)
        setup.isMuted = true
        let card = MediaCardViewModel(item: arrival)

        setup.trailers.play(in: card)
        await waitUntil { card.showsTrailer }

        #expect(setup.engine.volume == 0)
    }

    @Test func mutingChangesTheTrailerPlayingAtOnceAndIsSaved() async {
        let setup = Setup(source: source)
        let card = MediaCardViewModel(item: arrival)
        setup.trailers.play(in: card)
        await waitUntil { card.showsTrailer }

        setup.trailers.setMuted(true)

        #expect(setup.engine.volume == 0)
        #expect(setup.isMuted)
        #expect(setup.trailers.isMuted)

        setup.trailers.setMuted(false)

        #expect(setup.engine.volume == TrailerPreviews.Metrics.volume)
        #expect(!setup.isMuted)
        #expect(!setup.trailers.isMuted)
    }

    @Test func aTrailerPlayingNextFollowsTheMuteButton() async {
        let setup = Setup(source: source)
        setup.trailers.setMuted(true)
        let card = MediaCardViewModel(item: arrival)

        setup.trailers.play(in: card)
        await waitUntil { card.showsTrailer }

        #expect(setup.engine.volume == 0)
    }

    @Test func showsNothingUntilItPlays() async {
        let setup = Setup(source: source)
        setup.engine.holdsLoad = true
        let card = MediaCardViewModel(item: arrival)

        setup.trailers.play(in: card)
        await waitUntil { !setup.engine.loads.isEmpty }

        // There to lay out, but unseen.
        #expect(card.trailerSurface != nil)
        #expect(!card.showsTrailer)
        setup.engine.finishLoading()
        await waitUntil { card.showsTrailer }
        #expect(card.showsTrailer)
    }

    @Test func playsAfterTheDelayAsked() async {
        let setup = Setup(source: source)
        let card = MediaCardViewModel(item: arrival)

        setup.trailers.play(in: card, after: .milliseconds(300))
        try? await Task.sleep(for: .milliseconds(100))

        #expect(setup.lookups.isEmpty)
        await waitUntil { card.showsTrailer }
        #expect(card.showsTrailer)
    }

    @Test func playsOnInTheCardItPlaysInAlready() async {
        let setup = Setup(source: source)
        let card = MediaCardViewModel(item: arrival)
        setup.trailers.play(in: card)
        await waitUntil { card.showsTrailer }

        // Its poster widened, then it became the open card, then went to full screen.
        setup.trailers.play(in: card)

        #expect(card.showsTrailer)
        #expect(setup.engine.loads.count == 1)
    }

    @Test func playsOneAtATime() async {
        let setup = Setup(source: source)
        let first = MediaCardViewModel(item: arrival)
        let second = MediaCardViewModel(item: dune)
        setup.trailers.play(in: first)
        await waitUntil { first.showsTrailer }

        setup.trailers.play(in: second)

        // The first goes at once, with nothing left of it.
        #expect(!first.showsTrailer)
        #expect(first.trailerSurface == nil)
        #expect(first.trailerSubtitles == nil)
        await waitUntil { second.showsTrailer }
        #expect(second.showsTrailer)
        #expect(setup.engine.loads.count == 2)
        // In the same engine.
        #expect(setup.enginesMade == 1)
    }

    @Test func stopsAtOnceInTheCardAsked() async {
        let setup = Setup(source: source)
        let card = MediaCardViewModel(item: arrival)
        let other = MediaCardViewModel(item: dune)
        setup.trailers.play(in: card)
        await waitUntil { card.showsTrailer }

        // Another card's going changes nothing.
        setup.trailers.stop(in: other)
        #expect(card.showsTrailer)
        #expect(!setup.engine.isStopped)

        setup.trailers.stop(in: card)
        #expect(!card.showsTrailer)
        #expect(card.trailerSurface == nil)
        #expect(!setup.trailers.isPlaying(in: card))
        // Paused at once, and stopped once it has rested.
        #expect(!setup.engine.isPlaying)
        #expect(!setup.engine.isStopped)
        await waitUntil { setup.engine.isStopped }
        #expect(setup.engine.isStopped)
    }

    @Test func aTrailerStartingMeanwhileKeepsTheEngineGoing() async {
        let setup = Setup(source: source)
        let first = MediaCardViewModel(item: arrival)
        let second = MediaCardViewModel(item: dune)
        setup.trailers.play(in: first)
        await waitUntil { first.showsTrailer }

        setup.trailers.stop(in: first)
        setup.trailers.play(in: second)
        await waitUntil { second.showsTrailer }
        try? await Task.sleep(for: TrailerPreviews.Metrics.stopDelay + .milliseconds(200))

        #expect(!setup.engine.isStopped)
        #expect(setup.engine.isPlaying)
        #expect(second.showsTrailer)
    }

    @Test func stoppedBeforeItPlaysPlaysNothing() async {
        let setup = Setup(source: source)
        let card = MediaCardViewModel(item: arrival)

        setup.trailers.play(in: card, after: .milliseconds(100))
        setup.trailers.stop(in: card)
        try? await Task.sleep(for: .milliseconds(300))

        #expect(setup.engine.loads.isEmpty)
        #expect(card.trailerSurface == nil)
    }

    @Test func fadesBackToTheArtAtItsEndAndSaysSo() async {
        let setup = Setup(source: source)
        let card = MediaCardViewModel(item: arrival)
        var ends = 0
        setup.trailers.play(in: card, onEnd: { ends += 1 })
        await waitUntil { card.showsTrailer }

        setup.engine.status = .ended
        await waitUntil { !card.showsTrailer }

        #expect(ends == 1)
        #expect(!setup.trailers.isPlaying(in: card))
        await waitUntil { card.trailerSurface == nil }
        #expect(card.trailerSurface == nil)
        #expect(card.trailerSubtitles == nil)
        await waitUntil { setup.engine.isStopped }
        #expect(setup.engine.isStopped)
    }

    @Test func stopsTenSecondsBeforeItsEndAndSaysSo() async {
        let setup = Setup(source: source)
        let card = MediaCardViewModel(item: arrival)
        var ends = 0
        setup.trailers.play(in: card, onEnd: { ends += 1 })
        await waitUntil { card.showsTrailer }
        setup.engine.duration = .seconds(90)
        setup.engine.currentTime = .seconds(30)

        setup.engine.currentTime = .seconds(79)
        try? await Task.sleep(for: .milliseconds(100))
        #expect(card.showsTrailer)
        #expect(ends == 0)

        setup.engine.currentTime = .seconds(80)
        await waitUntil { !card.showsTrailer }

        #expect(!card.showsTrailer)
        #expect(ends == 1)
        #expect(!setup.engine.isPlaying)
        #expect(!setup.trailers.isPlaying(in: card))
    }

    @Test func aTrailerTooShortToStopBeforeItsEndPlaysToItsEnd() async {
        let setup = Setup(source: source)
        let card = MediaCardViewModel(item: arrival)
        var ends = 0
        setup.trailers.play(in: card, onEnd: { ends += 1 })
        await waitUntil { card.showsTrailer }
        setup.engine.duration = .seconds(18)
        setup.engine.currentTime = .seconds(12)

        try? await Task.sleep(for: .milliseconds(100))
        #expect(card.showsTrailer)
        #expect(ends == 0)
        setup.engine.status = .ended
        await waitUntil { !card.showsTrailer }
        #expect(ends == 1)
    }

    @Test func saysItStartedAsItsPictureShows() async {
        let setup = Setup(source: source)
        let card = MediaCardViewModel(item: arrival)
        var started = false
        setup.trailers.play(in: card, onStart: { started = card.showsTrailer })

        await waitUntil { started }

        #expect(started)
    }

    @Test func playsNothingForAnItemWithoutATrailer() async {
        let setup = Setup(source: nil)
        let card = MediaCardViewModel(item: arrival)
        var ends = 0

        setup.trailers.play(in: card, onEnd: { ends += 1 })
        await waitUntil { !setup.trailers.isPlaying(in: card) }

        #expect(setup.lookups == ["arrival"])
        #expect(setup.enginesMade == 0)
        #expect(card.trailerSurface == nil)
        // Nothing started, so nothing ended.
        #expect(ends == 0)
    }

    @Test func findsWhereEachTrailerPlaysFromOnce() async {
        let setup = Setup(source: source)
        let card = MediaCardViewModel(item: arrival)

        setup.trailers.prepare(arrival)
        setup.trailers.play(in: card)
        await waitUntil { card.showsTrailer }
        setup.trailers.stop()
        setup.trailers.play(in: card)
        await waitUntil { card.showsTrailer }

        #expect(setup.lookups == ["arrival"])
        #expect(setup.engine.loads.count == 2)
    }

    @Test func findsWhereTheSameIDOnTwoServersPlaysFromApart() async {
        // Jellyfin makes an item's ID from its file's path, so two servers reading the same folders
        // give it the same ID.
        let setup = Setup(source: source)
        let home = MediaItem(id: "arrival", name: "Arrival", kind: .movie, serverID: "home")
        let office = MediaItem(id: "arrival", name: "Arrival", kind: .movie, serverID: "office")

        setup.trailers.prepare(home)
        setup.trailers.prepare(office)
        await waitUntil { setup.lookups.count == 2 }

        #expect(setup.lookups == ["arrival", "arrival"])
    }

    @Test func asksAgainWhereALookupFailed() async {
        let setup = Setup(source: source, failing: ["arrival"])
        let card = MediaCardViewModel(item: arrival)

        setup.trailers.play(in: card)
        await waitUntil { !setup.trailers.isPlaying(in: card) }
        #expect(!card.showsTrailer)

        setup.trailers.play(in: card)
        await waitUntil { card.showsTrailer }

        #expect(setup.lookups == ["arrival", "arrival"])
        #expect(card.showsTrailer)
    }

    @Test func asksAgainWhereATrailerCouldntPlay() async {
        let setup = Setup(source: source)
        setup.engine.loadFailure = "Not found"
        let card = MediaCardViewModel(item: arrival)

        setup.trailers.play(in: card)
        await waitUntil { !setup.trailers.isPlaying(in: card) }
        setup.engine.loadFailure = nil
        setup.trailers.play(in: card)
        await waitUntil { card.showsTrailer }

        #expect(setup.lookups == ["arrival", "arrival"])
        #expect(card.showsTrailer)
    }

    @Test func heldPlaysNothingAndLetsGoOfItsEngine() async {
        let setup = Setup(source: source)
        let card = MediaCardViewModel(item: arrival)
        setup.trailers.play(in: card)
        await waitUntil { card.showsTrailer }

        // The player comes up.
        setup.trailers.isHeld = true

        #expect(!card.showsTrailer)
        #expect(card.trailerSurface == nil)
        #expect(setup.engine.isStopped)
        setup.trailers.play(in: card)
        try? await Task.sleep(for: .milliseconds(100))
        #expect(setup.engine.loads.count == 1)

        // It has gone: the next trailer plays in a new engine.
        setup.trailers.isHeld = false
        setup.trailers.play(in: card)
        await waitUntil { card.showsTrailer }
        #expect(setup.enginesMade == 2)
    }

    @Test func playsNothingWithoutAnEngine() async {
        let trailers = TrailerPreviews(findSource: { [source] _ in source })
        let card = MediaCardViewModel(item: arrival)

        trailers.play(in: card)
        await waitUntil { !trailers.isPlaying(in: card) }

        #expect(card.trailerSurface == nil)
        #expect(!card.showsTrailer)
    }
}
