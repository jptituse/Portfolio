import Foundation
import PortfolioShared
import PortfolioSharedPlaybackEngine
import PortfolioSharedUI
@testable import PortfolioUniversal
import SwiftUI
import Testing

@MainActor
struct PlayerControlsViewModelTests {
    let engine = StubPlaybackEngine()
    let stream = PlaybackSource(url: URL(string: "https://media.test/arrival.mkv")!)
    let skips = PlaybackDefaults(skipBack: .seconds(10), skipForward: .seconds(30))

    /// Controls over a player of a two-hour film, playing at 65 s.
    func playingControls(
        info: PlayerInfoViewModel? = nil,
        segments: [MediaSegment] = [],
        playbackDefaults: PlaybackDefaults? = nil,
        preferences: UserDefaults = .standard
    ) async -> PlayerControlsViewModel {
        let player = PlayerViewModel(
            title: "Arrival", source: stream, info: info, playbackDefaults: playbackDefaults ?? skips, segments: segments, preferences: preferences
        ) { engine }
        player.start()
        await waitUntil { engine.status == .playing }
        engine.duration = .seconds(7_200)
        engine.currentTime = .seconds(65)
        await waitUntil { player.position == .seconds(65) }
        return PlayerControlsViewModel(player: player)
    }

    // MARK: Keys

    @Test func kPlaysAndPausesAndJAndLSkipWhateverTheCase() {
        #expect(PlayerControlsViewModel.command(for: "k", modifiers: []) == .playPause)
        #expect(PlayerControlsViewModel.command(for: "J", modifiers: .shift) == .skip(.back))
        #expect(PlayerControlsViewModel.command(for: "l", modifiers: .capsLock) == .skip(.forward))
    }

    @Test func escLeavesWhateverElseIsHeld() {
        #expect(PlayerControlsViewModel.command(for: .escape, modifiers: []) == .exit)
        #expect(PlayerControlsViewModel.command(for: .escape, modifiers: .command) == nil)
    }

    @Test func keysWithCommandOrOptionAreLeftToTheMenus() {
        #expect(PlayerControlsViewModel.command(for: "k", modifiers: .command) == nil)
        #expect(PlayerControlsViewModel.command(for: "l", modifiers: .option) == nil)
        #expect(PlayerControlsViewModel.command(for: "j", modifiers: .control) == nil)
    }

    @Test func spaceAndTheArrowsAreTheMenuBarsNotThePlayers() {
        #expect(PlayerControlsViewModel.command(for: .space, modifiers: []) == nil)
        #expect(PlayerControlsViewModel.command(for: .leftArrow, modifiers: []) == nil)
        #expect(PlayerControlsViewModel.command(for: .rightArrow, modifiers: []) == nil)
    }

    #if os(macOS)
    @Test func fAndCommandReturnToggleFullScreenOnAMac() {
        #expect(PlayerControlsViewModel.command(for: "f", modifiers: []) == .toggleFullScreen)
        #expect(PlayerControlsViewModel.command(for: .return, modifiers: .command) == .toggleFullScreen)
        #expect(PlayerControlsViewModel.command(for: .return, modifiers: []) == nil)
    }
    #else
    @Test func fDoesNothingWhereThePlayerAlwaysFillsTheScreen() {
        #expect(PlayerControlsViewModel.command(for: "f", modifiers: []) == nil)
    }
    #endif

    @Test func kPlaysAndPausesAndJAndLSkipBySettingsAmounts() async {
        let controls = await playingControls()

        #expect(controls.perform(.playPause, isFullScreen: false) == nil)
        #expect(controls.player.isPaused)
        _ = controls.perform(.skip(.forward), isFullScreen: false)
        await waitUntil { engine.currentTime == .seconds(95) }
        _ = controls.perform(.skip(.back), isFullScreen: false)
        await waitUntil { engine.currentTime == .seconds(85) }

        #expect(engine.currentTime == .seconds(85))
        // Skipping while paused stays paused, rather than picking a spot as a click does on the TV.
        #expect(controls.player.isPaused)
        #expect(!controls.player.isScrubbing)
    }

    @Test func fullScreenIsLeftToTheView() async {
        let controls = await playingControls()

        #expect(controls.perform(.toggleFullScreen, isFullScreen: false) == .toggleFullScreen)
    }

    @Test func escPutsAwayTheInfoPanelThenLeavesFullScreenThenCloses() async {
        let controls = await playingControls(info: PlayerInfoViewModel(item: MediaItem.samples[0], images: nil))
        controls.setShowsInfo(true)
        #expect(controls.showsInfo)

        #expect(controls.exit(isFullScreen: true) == nil)
        #expect(!controls.showsInfo)
        #expect(controls.exit(isFullScreen: true) == .leaveFullScreen)
        #expect(controls.exit(isFullScreen: false) == .close)
    }

    @Test func escPutsBackASpotBeingDraggedBeforeAnythingElse() async {
        let controls = await playingControls()
        controls.beginScrubbing(at: 0.5)

        #expect(controls.exit(isFullScreen: true) == nil)

        #expect(!controls.isDragging)
        #expect(!controls.player.isScrubbing)
        #expect(!controls.player.isPaused)
    }

    // MARK: Taps and the pointer

    @Test func aTapShowsTheControlsAndAnotherHidesThem() async {
        let controls = await playingControls()
        #expect(!controls.player.showsControls)

        controls.toggleControls()
        #expect(controls.player.showsControls)
        controls.toggleControls()
        #expect(!controls.player.showsControls)
    }

    @Test func aDoubleTapSkipsBackOnTheFirstHalfAndForwardOnTheSecond() async {
        let controls = await playingControls()

        controls.skip(atFraction: 0.2)
        await waitUntil { engine.currentTime == .seconds(55) }
        #expect(engine.currentTime == .seconds(55))
        controls.skip(atFraction: 0.8)
        await waitUntil { engine.currentTime == .seconds(85) }
        #expect(engine.currentTime == .seconds(85))
        #expect(!controls.player.isPaused)
    }

    @Test func aClickPlaysAndPauses() async {
        let controls = await playingControls()

        controls.playOrPause()
        #expect(controls.player.isPaused)
        #expect(engine.status == .paused)
        controls.playOrPause()
        #expect(!controls.player.isPaused)
    }

    @Test func thePointerMovingShowsTheControlsButNotStandingStill() async {
        let controls = await playingControls()

        // Where it is as it comes in, and again as what's under it changes, isn't a move.
        controls.pointerMoved(to: CGPoint(x: 100, y: 100))
        controls.pointerMoved(to: CGPoint(x: 100, y: 100))
        #expect(!controls.player.showsControls)
        controls.pointerMoved(to: CGPoint(x: 120, y: 100))
        #expect(controls.player.showsControls)
    }

    @Test func thePointerComingBackIsntAMove() async {
        let controls = await playingControls()
        controls.pointerMoved(to: CGPoint(x: 100, y: 100))
        controls.pointerLeft()

        controls.pointerMoved(to: CGPoint(x: 300, y: 100))

        #expect(!controls.player.showsControls)
    }

    @Test func thePointerHidesWithTheControls() async {
        let controls = await playingControls()
        #expect(controls.hidesPointer)

        controls.player.showControls()

        #expect(!controls.hidesPointer)
    }

    @Test func aMenuOpenKeepsTheControlsUpUntilItCloses() async throws {
        let player = PlayerViewModel(title: "Arrival", source: stream, controlsTimeout: .milliseconds(30), playbackDefaults: skips) { engine }
        player.start()
        await waitUntil { engine.status == .playing }
        let controls = PlayerControlsViewModel(player: player)
        player.showControls()

        controls.menuOpened(true)
        try await Task.sleep(for: .milliseconds(200))
        #expect(player.showsControls)

        // The pointer leaving the controls for the menu doesn't let them go while it's open.
        controls.pointerOverControls(true)
        controls.pointerOverControls(false)
        try await Task.sleep(for: .milliseconds(200))
        #expect(player.showsControls)

        controls.menuOpened(false)
        await waitUntil { !player.showsControls }
        #expect(!player.showsControls)
    }

    // MARK: Scrubbing

    // MARK: Volume

    @Test func theSpeakerMutesAndUnmutesToHowLoudItWas() async throws {
        let preferences = try #require(UserDefaults(suiteName: "PlayerControlsViewModelTests.volume"))
        preferences.removePersistentDomain(forName: "PlayerControlsViewModelTests.volume")
        let controls = await playingControls(preferences: preferences)
        controls.player.volume = 0.5
        #expect(controls.volumeSymbol == "speaker.wave.2.fill")

        controls.toggleMute()
        #expect(engine.volume == 0)
        #expect(controls.volumeSymbol == "speaker.slash.fill")

        controls.toggleMute()
        #expect(engine.volume == 0.5)
        // Muted by the slider, it unmutes to full.
        controls.player.volume = 0
        controls.toggleMute()
        #expect(controls.player.volume == 1)
        #expect(controls.volumeSymbol == "speaker.wave.3.fill")
        preferences.removePersistentDomain(forName: "PlayerControlsViewModelTests.volume")
    }

    @Test func draggingWhilePlayingPausesThenPlaysFromTheSpot() async {
        let controls = await playingControls()

        controls.beginScrubbing(at: 0.5)
        #expect(controls.isDragging)
        #expect(controls.player.isPaused)
        #expect(controls.player.position == .seconds(3_600))
        controls.scrub(to: 0.25)
        #expect(controls.player.position == .seconds(1_800))
        controls.endScrubbing()
        await waitUntil { engine.currentTime == .seconds(1_800) }

        #expect(engine.currentTime == .seconds(1_800))
        #expect(!controls.isDragging)
        #expect(!controls.player.isScrubbing)
        #expect(!controls.player.isPaused)
        await waitUntil { engine.status == .playing }
        #expect(engine.status == .playing)
    }

    @Test func draggingWhilePausedMovesPlaybackAndStaysPaused() async {
        let controls = await playingControls()
        controls.player.togglePlayPause()

        controls.beginScrubbing(at: 0.5)
        controls.endScrubbing()
        await waitUntil { engine.currentTime == .seconds(3_600) }

        #expect(engine.currentTime == .seconds(3_600))
        #expect(!controls.player.isScrubbing)
        #expect(controls.player.isPaused)
        #expect(engine.status == .paused)
    }

    @Test func aCancelledDragPutsTheSpotBackAndPlaysOn() async {
        let controls = await playingControls()

        controls.beginScrubbing(at: 0.5)
        controls.cancelScrubbing()

        #expect(!controls.isDragging)
        #expect(!controls.player.isScrubbing)
        #expect(!controls.player.isPaused)
        #expect(controls.player.position == .seconds(65))
    }

    @Test func aCancelledDragWhilePausedStaysPaused() async {
        let controls = await playingControls()
        controls.player.togglePlayPause()

        controls.beginScrubbing(at: 0.5)
        controls.cancelScrubbing()

        #expect(controls.player.isPaused)
        #expect(controls.player.position == .seconds(65))
    }

    @Test func tapsAndKeysWaitWhileTheSpotIsDragged() async {
        let controls = await playingControls()
        controls.beginScrubbing(at: 0.5)

        controls.toggleControls()
        controls.playOrPause()
        _ = controls.perform(.playPause, isFullScreen: false)

        #expect(controls.player.isScrubbing)
        #expect(controls.player.position == .seconds(3_600))
    }

    @Test func nothingCanBeDraggedBeforeTheMediasLengthIsKnown() {
        let player = PlayerViewModel(title: "Arrival", source: stream) { engine }
        let controls = PlayerControlsViewModel(player: player)

        controls.beginScrubbing(at: 0.5)

        #expect(!controls.isDragging)
    }

    // MARK: The corner

    @Test func theCornerHasTheSkipButtonOnItsOwnWhileTheControlsAreHiddenAndWithThemOnceTheyShow() async {
        let defaults = PlaybackDefaults(skipBack: .seconds(10), skipForward: .seconds(30), segmentSkipping: [.intro: .button])
        let controls = await playingControls(segments: [MediaSegment(kind: .intro, start: .seconds(60), end: .seconds(120))], playbackDefaults: defaults)
        await waitUntil { controls.corner != nil }

        #expect(controls.corner == .skip("Skip Intro"))
        controls.player.showControls()
        #expect(controls.corner == .skip("Skip Intro"))
    }

    @Test func theCornerIsEmptyOutsideASegment() async {
        let controls = await playingControls()

        #expect(controls.corner == nil)
    }
}
