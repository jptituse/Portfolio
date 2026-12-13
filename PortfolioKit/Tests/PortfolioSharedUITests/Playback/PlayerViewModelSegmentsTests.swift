import Foundation
import PortfolioShared
import PortfolioSharedJellyfinClient
import PortfolioSharedPlaybackEngine
import PortfolioSharedTestSupport
import Testing

@testable import PortfolioSharedUI

/// Skipping the parts of an episode or film its server has marked, such as its intro: a button while
/// playback is in one set to Button, a skip by itself as playback plays into one set to Automatic, and
/// nothing for Off.
@MainActor
struct PlayerViewModelSegmentsTests {
    let engine = FakePlaybackEngine()
    let stream = PlaybackSource(url: URL(string: "https://media.test/severance-s1e1.mkv")!)
    let reports = Reports()
    let recap = MediaSegment(kind: .recap, start: .zero, end: .seconds(40))
    let intro = MediaSegment(kind: .intro, start: .seconds(60), end: .seconds(90))
    let credits = MediaSegment(kind: .credits, start: .seconds(3_000), end: .seconds(3_300))

    /// A player of a 55-minute episode with `segments`, skipped as `skipping` says, already playing from
    /// `position`, its controls hidden, its skip button showing at the corner as long as `skipButtonTimeout`.
    func playingPlayer(
        from position: Duration = .zero,
        segments: [MediaSegment]? = nil,
        skipping: [MediaSegmentKind: SegmentSkipping],
        skipButtonTimeout: Duration = .seconds(60)
    ) async -> PlayerViewModel {
        let segments = segments ?? [recap, intro, credits]
        let player = PlayerViewModel(
            title: "Good News About Hell",
            makeEngine: { engine },
            startingAt: { position },
            source: { _ in stream },
            describe: { _ in "" },
            reportProgress: { [reports] in reports.progress.append(($0, $1, $2)) },
            controlsTimeout: .seconds(60),
            progressInterval: .seconds(60),
            playbackDefaults: PlaybackDefaults(segmentSkipping: skipping),
            skipButtonTimeout: skipButtonTimeout,
            segments: { _ in segments }
        )
        engine.duration = .seconds(3_300)
        engine.currentTime = position
        player.start()
        await waitUntil { engine.isPlaying }
        // The segments come in a moment later, later still on a busy machine.
        await waitUntil { player.segments.count == segments.count }
        for _ in 0..<20 { await Task.yield() }
        return player
    }

    /// Playback plays on to `time`, as the engine says.
    func play(to time: Duration) async {
        engine.currentTime = time
        // The player hears of it, later on a busy machine, then what follows from it runs.
        await engine.waitUntilTimeIsRead()
        for _ in 0..<20 { await Task.yield() }
    }

    /// Waits until `condition` holds, for up to 5 seconds.
    func waitUntil(_ condition: () -> Bool) async {
        let deadline = ContinuousClock.now + .seconds(5)
        while !condition(), ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(1))
        }
    }

    @Test func asksForTheSegmentsOnlyOnceItPlays() async {
        engine.holdsLoad = true
        var asked: [PlaybackSource] = []
        let player = PlayerViewModel(
            title: "Good News About Hell",
            makeEngine: { engine },
            source: { _ in stream },
            describe: { _ in "" },
            segments: { asked.append($0); return [] }
        )
        player.start()
        await waitUntil { engine.status == .paused }
        for _ in 0..<20 { await Task.yield() }
        #expect(asked.isEmpty)

        engine.finishLoading()
        await waitUntil { !asked.isEmpty }

        #expect(asked == [stream])
    }

    // MARK: Button

    @Test func offersToSkipWhilePlaybackIsInASegmentSetToButton() async {
        let player = await playingPlayer(skipping: [.intro: .button])
        #expect(player.skipTitle == nil)

        await play(to: .seconds(61))
        #expect(player.skipTitle == "Skip Intro")
        #expect(player.showsSkipButton)

        await play(to: .seconds(90))
        #expect(player.skipTitle == nil)
        #expect(!player.showsSkipButton)
    }

    @Test func showsTheButtonOnlyWhileTheControlsAreHidden() async {
        let player = await playingPlayer(skipping: [.intro: .button])
        await play(to: .seconds(61))

        player.showControls()
        #expect(player.skipTitle == "Skip Intro")
        #expect(!player.showsSkipButton)

        player.hideControls()
        #expect(player.showsSkipButton)
    }

    @Test func theButtonWaitsAmongTheTabsWhileTheControlsShowButNotWhileScrubbing() async {
        let player = await playingPlayer(skipping: [.intro: .button])
        await play(to: .seconds(61))
        #expect(!player.showsSkipInControls)

        player.showControls()
        #expect(player.showsSkipInControls)

        // Even once Menu has put the one at the corner away.
        player.hideControls()
        player.putAwaySkipButton()
        player.showControls()
        #expect(player.showsSkipInControls)

        player.pause()
        player.beginScrubbing()
        #expect(!player.showsSkipInControls)
        player.cancelScrubbing()
        #expect(player.showsSkipInControls)

        player.skipSegment()
        #expect(!player.showsSkipInControls)
    }

    @Test func theButtonPlaysFromTheSegmentsEndAndTellsTheServer() async {
        let player = await playingPlayer(skipping: [.intro: .button])
        await play(to: .seconds(61))

        player.skipSegment()

        // Gone at once, not once the seek is over.
        #expect(player.skipTitle == nil)
        await waitUntil { engine.currentTime == .seconds(90) }
        #expect(engine.currentTime == .seconds(90))
        #expect(engine.isPlaying)
        await waitUntil { !reports.progress.isEmpty }
        #expect(reports.progress.map(\.position) == [.seconds(90)])
        #expect(reports.progress.map(\.isPaused) == [false])
    }

    @Test func offersToSkipAgainWhenPlaybackGoesBackIntoIt() async {
        let player = await playingPlayer(skipping: [.intro: .button])
        await play(to: .seconds(61))
        player.skipSegment()
        await waitUntil { engine.currentTime == .seconds(90) }

        // Left skips back 30 seconds, into it again.
        player.click(.back)

        #expect(player.skipTitle == "Skip Intro")
    }

    @Test func menuPutsTheButtonAwayUntilTheControlsNextHide() async {
        let player = await playingPlayer(skipping: [.intro: .button])
        await play(to: .seconds(61))

        player.putAwaySkipButton()
        #expect(!player.showsSkipButton)
        await play(to: .seconds(62))
        #expect(!player.showsSkipButton)

        // It waits among the tabs with the controls, and comes back at the corner as they go.
        player.showControls()
        #expect(player.showsSkipInControls)
        #expect(!player.showsSkipButton)
        player.hideControls()
        #expect(player.showsSkipButton)
    }

    // Each of these times from a lower bound, which a busy machine only makes later: the button mustn't
    // go sooner than `skipButtonTimeout` after it comes back. Each timeout is long enough that the test
    // still looks before it runs out where the main actor stalls, as it does on the first run after a
    // build, when every test shares it.

    @Test func theButtonGoesAfterAWhileWithoutAPressAndComesBackForAsLongAsTheControlsGo() async {
        let timeout = Duration.seconds(1)
        let player = await playingPlayer(skipping: [.intro: .button], skipButtonTimeout: timeout)
        await play(to: .seconds(61))
        #expect(player.showsSkipButton)

        await waitUntil { !player.showsSkipButton }

        #expect(!player.showsSkipButton)
        #expect(player.skipTitle == "Skip Intro")
        // The controls bring it back among the tabs, and it comes back at the corner as they go, for as
        // long again.
        player.showControls()
        #expect(player.showsSkipInControls)
        #expect(!player.showsSkipButton)
        let back = ContinuousClock.now
        player.hideControls()
        #expect(player.showsSkipButton)
        await waitUntil { !player.showsSkipButton }
        #expect(!player.showsSkipButton)
        #expect(ContinuousClock.now - back >= timeout)
        // It still skips from among the tabs.
        player.showControls()
        player.skipSegment()
        await waitUntil { engine.currentTime == .seconds(90) }
        #expect(engine.currentTime == .seconds(90))
    }

    @Test func theButtonShowsAfreshEvenIfTheControlsShowAndHideAtOnce() async throws {
        let timeout = Duration.seconds(1)
        let player = await playingPlayer(skipping: [.intro: .button], skipButtonTimeout: timeout)
        await play(to: .seconds(61))
        #expect(player.showsSkipButton)
        try await Task.sleep(for: .milliseconds(600))

        // Up and down again before anything following the corner hears of it: the button still comes
        // back for as long again.
        let back = ContinuousClock.now
        player.showControls()
        player.hideControls()
        await waitUntil { !player.showsSkipButton }

        #expect(ContinuousClock.now - back >= timeout)
    }

    @Test func theButtonShowsAfreshEachTimeTheControlsGoBeforeItHasGone() async {
        let timeout = Duration.milliseconds(1_200)
        let player = await playingPlayer(skipping: [.intro: .button], skipButtonTimeout: timeout)
        await play(to: .seconds(61))
        try? await Task.sleep(for: .milliseconds(700))
        player.showControls()
        try? await Task.sleep(for: .milliseconds(700))

        let back = ContinuousClock.now
        player.hideControls()

        #expect(player.showsSkipButton)
        await waitUntil { !player.showsSkipButton }
        #expect(!player.showsSkipButton)
        #expect(ContinuousClock.now - back >= timeout)
    }

    @Test func eachSegmentsButtonShowsAWhileOfItsOwn() async {
        let timeout = Duration.milliseconds(1_200)
        let recap = MediaSegment(kind: .recap, start: .zero, end: .seconds(60))
        let player = await playingPlayer(segments: [recap, intro], skipping: [.recap: .button, .intro: .button], skipButtonTimeout: timeout)
        await play(to: .seconds(5))
        #expect(player.skipTitle == "Skip Recap")
        try? await Task.sleep(for: .milliseconds(700))

        let next = ContinuousClock.now
        await play(to: .seconds(61))

        #expect(player.skipTitle == "Skip Intro")
        #expect(player.showsSkipButton)
        await waitUntil { !player.showsSkipButton }
        #expect(!player.showsSkipButton)
        #expect(ContinuousClock.now - next >= timeout)
    }

    @Test func eachKindOffersItsOwnSkip() async {
        let player = await playingPlayer(skipping: [.recap: .button, .intro: .button])

        await play(to: .seconds(5))
        #expect(player.skipTitle == "Skip Recap")
        await play(to: .seconds(65))
        #expect(player.skipTitle == "Skip Intro")
        #expect(PlayerViewModel.skipTitle(for: .preview) == "Skip Preview")
        #expect(PlayerViewModel.skipTitle(for: .commercial) == "Skip Commercial")
    }

    @Test func aNewSegmentsButtonShowsThoughMenuPutTheLastAway() async {
        let player = await playingPlayer(skipping: [.recap: .button, .intro: .button])
        await play(to: .seconds(5))
        player.putAwaySkipButton()

        await play(to: .seconds(65))

        #expect(player.showsSkipButton)
    }

    // MARK: Automatic

    @Test func skipsAnAutomaticSegmentAsPlaybackPlaysIntoIt() async {
        let player = await playingPlayer(skipping: [.intro: .automatic])
        await play(to: .seconds(59))
        #expect(engine.currentTime == .seconds(59))

        await play(to: .seconds(60.4))

        await waitUntil { engine.currentTime == .seconds(90) }
        #expect(engine.currentTime == .seconds(90))
        #expect(player.skipTitle == nil)
        await waitUntil { !reports.progress.isEmpty }
        #expect(reports.progress.map(\.position) == [.seconds(90)])
    }

    @Test func skipsAgainWhenTheEngineLetsGoOfTheSkipAFewTimesAtMost() async {
        engine.ignoresSeeks = true
        let player = await playingPlayer(skipping: [.intro: .automatic])
        await play(to: .seconds(59))
        await play(to: .seconds(61))
        await waitUntil { engine.seeks.count == 1 }

        // Still in the intro: the engine let go of the seek.
        await play(to: .seconds(61.25))
        await waitUntil { engine.seeks.count == 2 }
        await play(to: .seconds(61.5))
        await waitUntil { engine.seeks.count == 3 }
        await play(to: .seconds(61.75))

        #expect(engine.seeks == [.seconds(90), .seconds(90), .seconds(90)])
        // Told once.
        await waitUntil { !reports.progress.isEmpty }
        #expect(reports.progress.map(\.position) == [.seconds(90)])
        withExtendedLifetime(player) {}
    }

    @Test func skipsAnAutomaticSegmentThePlaybackStartsAt() async {
        let player = await playingPlayer(skipping: [.recap: .automatic])

        await waitUntil { engine.currentTime == .seconds(40) }
        #expect(engine.currentTime == .seconds(40))
        withExtendedLifetime(player) {}
    }

    @Test func skipsSegmentsBackToBack() async {
        let player = await playingPlayer(segments: [recap, MediaSegment(kind: .intro, start: .seconds(40), end: .seconds(70))], skipping: [.recap: .automatic, .intro: .automatic])

        await waitUntil { engine.currentTime == .seconds(70) }
        #expect(engine.currentTime == .seconds(70))
        withExtendedLifetime(player) {}
    }

    @Test func doesntSkipASegmentPlaybackResumesIn() async {
        let player = await playingPlayer(from: .seconds(75), skipping: [.intro: .automatic])

        await play(to: .seconds(76))

        #expect(engine.currentTime == .seconds(76))
        #expect(engine.seeks.isEmpty)
        withExtendedLifetime(player) {}
    }

    @Test func doesntSkipASegmentTheUserSkipsBackInto() async {
        let player = await playingPlayer(from: .seconds(100), skipping: [.intro: .automatic])

        // Left skips back 30 seconds, into the intro, which then plays on.
        player.click(.back)
        await waitUntil { engine.currentTime == .seconds(70) }
        await play(to: .seconds(71))

        #expect(engine.currentTime == .seconds(71))
    }

    @Test func doesntSkipASegmentTheUserSkippedIntoBeforeTheServerSaidWhereItWas() async {
        var answer: CheckedContinuation<Void, Never>?
        let player = PlayerViewModel(
            title: "Good News About Hell",
            makeEngine: { engine },
            source: { _ in stream },
            describe: { _ in "" },
            playbackDefaults: PlaybackDefaults(segmentSkipping: [.intro: .automatic]),
            segments: { [intro] _ in
                await withCheckedContinuation { answer = $0 }
                return [intro]
            }
        )
        engine.duration = .seconds(3_300)
        player.start()
        await waitUntil { engine.isPlaying && answer != nil }
        await play(to: .seconds(35))

        // Right skips 30 seconds, into the intro, before the server has said where it is.
        player.click(.forward)
        await waitUntil { engine.currentTime == .seconds(65) }
        answer?.resume()
        for _ in 0..<20 { await Task.yield() }
        await play(to: .seconds(66))

        #expect(engine.currentTime == .seconds(66))
        #expect(engine.seeks == [.seconds(65)])
    }

    @Test func doesntSkipASegmentTheUserScrubsBackInto() async {
        let player = await playingPlayer(from: .seconds(100), skipping: [.intro: .automatic])

        player.togglePlayPause()
        player.beginScrubbing()
        player.scrub(to: 65.0 / 3_300)
        player.togglePlayPause()
        await waitUntil { abs((engine.currentTime - .seconds(65)) / .seconds(1)) < 0.01 }
        await play(to: .seconds(66))

        #expect(engine.currentTime == .seconds(66))
    }

    @Test func skipsASegmentByItselfOnlyOnce() async {
        let player = await playingPlayer(skipping: [.intro: .automatic])
        await play(to: .seconds(59))
        await play(to: .seconds(61))
        await waitUntil { engine.currentTime == .seconds(90) }

        // Back before it, then playing into it again.
        player.click(.back)
        await waitUntil { engine.currentTime == .seconds(60) }
        await play(to: .seconds(62))

        #expect(engine.currentTime == .seconds(62))
    }

    @Test func playsIntoAnAutomaticSegmentFromBeforeItAfterScrubbingBeforeIt() async {
        let player = await playingPlayer(from: .seconds(100), skipping: [.intro: .automatic])

        // Back before the intro, never skipped, then playing into it.
        player.togglePlayPause()
        player.beginScrubbing()
        player.scrub(to: 50.0 / 3_300)
        player.togglePlayPause()
        await waitUntil { abs((engine.currentTime - .seconds(50)) / .seconds(1)) < 0.01 }
        await play(to: .seconds(60.5))

        await waitUntil { engine.currentTime == .seconds(90) }
        #expect(engine.currentTime == .seconds(90))
    }

    // MARK: Off

    @Test func doesNothingAtASegmentSetToOff() async {
        let player = await playingPlayer(skipping: [.recap: .off, .intro: .off])

        await play(to: .seconds(5))
        #expect(player.skipTitle == nil)
        await play(to: .seconds(59))
        await play(to: .seconds(61))

        #expect(player.skipTitle == nil)
        #expect(engine.currentTime == .seconds(61))
    }

    @Test func doesNothingAtTheCredits() async {
        let player = await playingPlayer(skipping: [.credits: .automatic])

        await play(to: .seconds(2_999))
        await play(to: .seconds(3_001))

        #expect(player.skipTitle == nil)
        #expect(engine.currentTime == .seconds(3_001))
    }

    @Test func playsOnWhereTheServerHasNoSegments() async {
        let player = await playingPlayer(segments: [], skipping: [.intro: .automatic])

        await play(to: .seconds(61))

        #expect(player.skipTitle == nil)
        #expect(engine.currentTime == .seconds(61))
    }

    // MARK: From the profile's server

    /// The profile of someone signed in to `mock`.
    func profile(on mock: MockJellyfinServer) async throws -> CurrentProfileViewModel {
        let client = JellyfinServerClient.mocked
        let sessionManager = SessionManager(store: MediaServerStore(storage: InMemorySecureStorage()), authority: client)
        let server = try await client.validateServer(at: mock.url)
        try sessionManager.signIn(try await client.signIn(to: server, username: "alex", password: "hunter2"))
        return CurrentProfileViewModel(client: client, sessionManager: sessionManager, seerr: .mocked(), devicePreferences: DevicePreferences(defaults: .forTesting()), defaults: .forTesting())
    }

    /// An episode whose first 30 seconds Intro Skipper marked as its intro.
    func episodeWithAnIntro() -> MockJellyfinServer.Item {
        var episode = MockJellyfinServer.Item(name: "Good News About Hell", type: "Episode")
        episode.segments = [.init(type: "Intro", start: 0, end: 30)]
        return episode
    }

    @Test func offersToSkipTheIntroTheServerMarkedAsSettingsComeOut() async throws {
        let episode = episodeWithAnIntro()
        let mock = MockJellyfinServer(items: [episode])
        let profile = try await profile(on: mock)
        let player = profile.makePlayer(for: MediaItem(id: episode.id, name: episode.name, kind: .episode)) { engine }

        player.start()

        await waitUntil { player.skipTitle != nil }
        #expect(player.skipTitle == "Skip Intro")
        #expect(mock.requests.contains { $0.url?.path == "/MediaSegments/\(episode.id)" })
    }

    @Test func skipsTheIntroTheServerMarkedWhenSettingsSaySo() async throws {
        let episode = episodeWithAnIntro()
        let mock = MockJellyfinServer(items: [episode])
        let profile = try await profile(on: mock)
        profile.preferences?.setSkipping(.automatic, for: .intro)
        engine.duration = .seconds(3_300)
        let player = profile.makePlayer(for: MediaItem(id: episode.id, name: episode.name, kind: .episode)) { engine }

        player.start()

        await waitUntil { engine.currentTime == .seconds(30) }
        #expect(engine.currentTime == .seconds(30))
        #expect(player.skipTitle == nil)
        // The server hears where playback went.
        await waitUntil { mock.playbackReports.contains { $0.kind == .progress } }
        #expect(mock.playbackReports.map(\.kind) == [.started, .progress])
        let progress = try #require(mock.playbackReports.last.flatMap { try? JSONSerialization.jsonObject(with: $0.body) as? [String: Any] })
        #expect(progress["PositionTicks"] as? Int == 300_000_000)
    }
}
