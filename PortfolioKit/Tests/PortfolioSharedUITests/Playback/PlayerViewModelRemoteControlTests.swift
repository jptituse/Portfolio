import Foundation
import PortfolioShared
import PortfolioSharedPlaybackEngine
import Testing

@testable import PortfolioSharedUI

/// What another app, or the server's dashboard, has the player do.
@MainActor
struct PlayerViewModelRemoteControlTests {
    let engine = FakePlaybackEngine()
    let stream = PlaybackSource(url: URL(string: "https://media.test/arrival.mkv")!)
    let reports = Reports()

    func player() -> PlayerViewModel {
        PlayerViewModel(
            title: "Arrival",
            makeEngine: { engine },
            source: { [stream] _ in stream },
            describe: { _ in "Couldn't reach Living Room." },
            reportProgress: { [reports] in reports.progress.append(($0, $1, $2)) },
            progressInterval: .seconds(60)
        )
    }

    func playing() async -> PlayerViewModel {
        let player = player()
        player.start()
        await waitUntil { engine.isPlaying }
        return player
    }

    /// Waits until `condition` holds, for up to 5 seconds.
    func waitUntil(_ condition: () -> Bool) async {
        let deadline = ContinuousClock.now + .seconds(5)
        while !condition(), ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(1))
        }
    }

    @Test func pausesAsPlayPauseDoesWithTheControlsUp() async {
        let player = await playing()

        player.pause()
        await waitUntil { !reports.progress.isEmpty }

        #expect(player.isPaused)
        #expect(!engine.isPlaying)
        #expect(player.showsControls)
        // Menu then leaves playback, as after Play/Pause.
        #expect(player.isPausedUntouched)
        #expect(reports.progress.map(\.isPaused) == [true])
    }

    @Test func pausesOnlyOnceItPlays() async {
        let player = player()

        player.pause()

        #expect(!player.isPaused)
        #expect(!player.showsControls)
    }

    @Test func pausingWhilePausedChangesNothing() async {
        let player = await playing()
        player.pause()
        await waitUntil { reports.progress.count == 1 }

        player.pause()
        try? await Task.sleep(for: .milliseconds(20))

        #expect(reports.progress.count == 1)
    }

    @Test func seeksStraightThereTellingTheServerAtOnce() async {
        let player = await playing()

        player.seek(toPosition: .seconds(754))

        #expect(player.position == .seconds(754))
        #expect(player.showsControls)
        await waitUntil { engine.currentTime == .seconds(754) && !reports.progress.isEmpty }
        #expect(reports.progress.map(\.position) == [.seconds(754)])
        #expect(reports.progress.map(\.isPaused) == [false])
        #expect(engine.isPlaying)
    }

    @Test func seekingWhilePausedStaysPaused() async {
        engine.playsAfterSeeking = true
        let player = await playing()
        player.pause()

        player.seek(toPosition: .seconds(30))
        await waitUntil { engine.currentTime == .seconds(30) }
        try? await Task.sleep(for: .milliseconds(20))

        #expect(player.isPaused)
        #expect(!engine.isPlaying)
    }

    @Test func seeksNoFurtherThanTheMedia() async {
        engine.duration = .seconds(600)
        let player = await playing()

        player.seek(toPosition: .seconds(900))
        await waitUntil { engine.currentTime == .seconds(600) }

        #expect(engine.currentTime == .seconds(600))
    }

    @Test func seekingPutsAwayASpotPickedWhileScrubbing() async {
        engine.duration = .seconds(600)
        let player = await playing()
        player.togglePlayPause()
        player.beginScrubbing()
        player.scrub(to: 0.5)
        #expect(player.isScrubbing)

        player.seek(toPosition: .seconds(60))

        #expect(!player.isScrubbing)
        #expect(player.position == .seconds(60))
    }

    @Test func stoppingAsksItsViewToCloseIt() async {
        let player = await playing()

        player.stop()

        #expect(player.isStopRequested)
        #expect(!player.isClosed)
        player.close()
        #expect(player.isClosed)
    }

    @Test func stoppingOnceClosedDoesNothing() async {
        let player = await playing()
        player.close()

        player.stop()

        #expect(!player.isStopRequested)
    }
}
