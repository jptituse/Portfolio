import Foundation
import PortfolioShared
import PortfolioSharedPlaybackEngine
import Testing

@testable import PortfolioSharedUI

/// The player's info panel: when it opens and closes, what it does to the controls, and when it asks
/// for the item's details.
@MainActor
struct PlayerViewModelInfoPanelTests {
    let engine = FakePlaybackEngine()
    let stream = PlaybackSource(url: URL(string: "https://media.test/arrival.mkv")!)
    let item = MediaItem(id: "arrival", name: "Arrival", kind: .movie)

    /// A player already playing, from `position`, with an info panel whose details `loadDetails` gives.
    func playingPlayer(
        at position: Duration = .seconds(65),
        controlsTimeout: Duration = .seconds(60),
        infoTimeout: Duration = .seconds(60),
        loadDetails: (() async -> MediaItemDetails?)? = nil
    ) async -> PlayerViewModel {
        let player = PlayerViewModel(
            title: "Arrival",
            makeEngine: { engine },
            source: { _ in stream },
            describe: { _ in "" },
            controlsTimeout: controlsTimeout,
            info: PlayerInfoViewModel(item: item, images: nil, loadDetails: loadDetails),
            infoTimeout: infoTimeout
        )
        player.start()
        await waitUntil { engine.isPlaying }
        engine.duration = .seconds(7_200)
        engine.currentTime = position
        await waitUntil { player.position == position }
        return player
    }

    /// Waits until `condition` holds, for up to 5 seconds.
    func waitUntil(_ condition: () -> Bool) async {
        let deadline = ContinuousClock.now + .seconds(5)
        while !condition(), ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(1))
        }
    }

    @Test func asksForTheDetailsOnceItPlays() async {
        var asks = 0
        let player = PlayerViewModel(
            title: "Arrival",
            makeEngine: { engine },
            source: { _ in stream },
            describe: { _ in "" },
            info: PlayerInfoViewModel(item: item, images: nil) {
                asks += 1
                return MediaItemDetails()
            }
        )
        #expect(asks == 0)

        player.start()
        await waitUntil { player.info?.cast != nil }

        #expect(engine.isPlaying)
        #expect(asks == 1)
    }

    @Test func opensWithTheControlsUpOrNot() async {
        let player = await playingPlayer()
        #expect(!player.showsControls)

        player.showInfo()

        #expect(player.showsInfo)
        // The darkened bottom shows under it.
        #expect(player.showsControls)
    }

    @Test func closesBackToTheControls() async {
        let player = await playingPlayer()
        player.showInfo()

        player.hideInfo()

        #expect(!player.showsInfo)
        #expect(player.showsControls)
    }

    @Test func keepsTheControlsFromHidingWhileItsOpen() async {
        let player = await playingPlayer(controlsTimeout: .milliseconds(20))
        player.showControls()
        player.showInfo()

        try? await Task.sleep(for: .milliseconds(80))

        #expect(player.showsInfo)
        #expect(player.showsControls)
    }

    @Test func closesByItselfWithTheControlsWhenNothingsPressed() async {
        let player = await playingPlayer(infoTimeout: .milliseconds(30))

        player.showInfo()
        await waitUntil { !player.showsInfo }

        #expect(!player.showsInfo)
        #expect(!player.showsControls)
    }

    @Test func closesByItselfWhilePausedToo() async {
        let player = await playingPlayer(infoTimeout: .milliseconds(30))
        player.togglePlayPause()
        #expect(player.isPaused)

        player.showInfo()
        await waitUntil { !player.showsInfo }

        #expect(!player.showsInfo)
    }

    @Test func staysOpenWhileSomethingsPressed() async {
        let player = await playingPlayer(infoTimeout: .milliseconds(80))
        player.showInfo()

        for _ in 0..<4 {
            try? await Task.sleep(for: .milliseconds(40))
            player.touchInfo()
        }

        #expect(player.showsInfo)
    }

    @Test func staysOpenWhileHeldPlayingOn() async {
        let player = await playingPlayer(infoTimeout: .milliseconds(30))
        player.showInfo()

        player.holdInfo(true)
        player.touchInfo()
        player.showControls()
        try? await Task.sleep(for: .milliseconds(120))

        #expect(player.showsInfo)
        #expect(player.showsControls)
        #expect(engine.isPlaying)
    }

    @Test func closesByItselfAgainOnceLetGo() async {
        let player = await playingPlayer(infoTimeout: .milliseconds(30))
        player.showInfo()
        player.holdInfo(true)
        try? await Task.sleep(for: .milliseconds(60))

        player.holdInfo(false)
        #expect(player.showsInfo)
        await waitUntil { !player.showsInfo }

        #expect(!player.showsInfo)
        #expect(!player.showsControls)
    }

    @Test func aHoldEndsWithThePanel() async {
        let player = await playingPlayer(infoTimeout: .milliseconds(30))
        player.showInfo()
        player.holdInfo(true)
        player.hideInfo()

        // Opened again, nothing holds it.
        player.showInfo()
        await waitUntil { !player.showsInfo }

        #expect(!player.showsInfo)
    }

    @Test func doesntOpenWhileScrubbing() async {
        let player = await playingPlayer()
        player.togglePlayPause()
        player.beginScrubbing()

        player.showInfo()

        #expect(!player.showsInfo)
    }

    @Test func doesntOpenWhileAMenuIsOpen() async {
        let player = await playingPlayer()
        player.openMenu("more")

        player.showInfo()

        #expect(!player.showsInfo)
    }

    @Test func doesntOpenWithoutAnythingToShow() async {
        let player = PlayerViewModel(title: "Arrival", source: stream, makeEngine: { engine })

        player.showInfo()

        #expect(!player.showsInfo)
    }

    @Test func openingCountsAsDoingSomethingAfterPausing() async {
        let player = await playingPlayer()
        player.togglePlayPause()
        #expect(player.isPausedUntouched)

        player.showInfo()

        #expect(!player.isPausedUntouched)
    }

    @Test func startOverPlaysFromTheBeginningAndCloses() async {
        let player = await playingPlayer(at: .seconds(1_800))
        player.togglePlayPause()
        player.showInfo()

        player.startOver()
        await waitUntil { engine.currentTime == .zero }

        #expect(engine.currentTime == .zero)
        #expect(!player.isPaused)
        #expect(!player.showsInfo)
        #expect(player.showsControls)
    }
}
