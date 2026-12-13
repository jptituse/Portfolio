import Foundation
import PortfolioShared
import PortfolioSharedJellyfinClient
import PortfolioSharedPlaybackEngine
import PortfolioSharedTestSupport
import Testing

@testable import PortfolioSharedUI

/// Up Next: as an episode's credits start where they run to its end, else 5 seconds before its end, the
/// player offers the next episode as Settings' Credits says, a thumbnail at the corner, and plays it in
/// the same engine.
@MainActor
struct PlayerViewModelUpNextTests {
    let engine = FakePlaybackEngine()
    let stream = PlaybackSource(url: URL(string: "https://media.test/severance-s1e1.mkv")!)
    let reports = Reports()
    let made = MadePlayers()
    /// Credits that run to the end of a 55-minute episode.
    let credits = MediaSegment(kind: .credits, start: .seconds(3_000), end: .seconds(3_300))
    let nextEpisode = MediaItem(
        id: "severance-s1e2",
        name: "Half Loop",
        kind: .episode,
        runtime: .seconds(3_120),
        episode: EpisodeInfo(seriesName: "Severance", seriesID: "severance", seasonNumber: 1, episodeNumber: 2)
    )

    /// A player of a 55-minute episode with `segments`, playing from `position`, its credits as Settings'
    /// Credits says, with `next` after it, `autoplays` in a row before it.
    func playingPlayer(
        from position: Duration = .seconds(2_900),
        segments: [MediaSegment]? = nil,
        credits setting: CreditsSkipping = .upNext,
        next: MediaItem?? = nil,
        autoplays: Int = 0,
        countdown: Duration = .seconds(60),
        info: PlayerInfoViewModel? = nil
    ) async -> PlayerViewModel {
        let next = next ?? nextEpisode
        let player = PlayerViewModel(
            title: "Good News About Hell",
            makeEngine: { engine },
            startingAt: { position },
            source: { _ in stream },
            describe: { _ in "" },
            reportStopped: { [reports] in reports.stopped.append(($0, $1)) },
            controlsTimeout: .seconds(60),
            progressInterval: .seconds(60),
            playbackDefaults: PlaybackDefaults(credits: setting),
            info: info,
            segments: { [credits] _ in segments ?? [credits] },
            upNext: PlayerViewModel.UpNext(
                autoplays: autoplays,
                countdown: countdown,
                images: nil,
                find: { next.map { ($0, .beginning) } },
                prepare: { [made] in made.prepared.append($0) },
                makePlayer: { [made, stream] episode, start, engine, autoplays in
                    made.players.append((episode, start, engine, autoplays))
                    return PlayerViewModel(title: episode.name, source: stream, makeEngine: { engine })
                }
            )
        )
        engine.duration = .seconds(3_300)
        engine.currentTime = position
        player.start()
        await waitUntil { engine.isPlaying }
        // The segments and the next episode come in a moment later, later still on a busy machine.
        let findsNext = next != nil && setting != .off
        await waitUntil { player.segments.count == (segments ?? [credits]).count && (!findsNext || player.nextEpisode != nil) }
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

    /// Playback reaches the end.
    func end() async {
        engine.currentTime = .seconds(3_300)
        engine.status = .ended
        for _ in 0..<20 { await Task.yield() }
    }

    /// Waits until `condition` holds, for up to 5 seconds.
    func waitUntil(_ condition: () -> Bool) async {
        let deadline = ContinuousClock.now + .seconds(5)
        while !condition(), ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(1))
        }
    }

    /// That `thumbnail` started counting down from `seconds`: a busy machine can take a second to look,
    /// as every test shares the main actor.
    func expectCountdown(of thumbnail: UpNextViewModel, startedAt seconds: Int, sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(thumbnail.secondsLeft.map { (seconds - 1...seconds).contains($0) } == true, "\(String(describing: thumbnail.secondsLeft))", sourceLocation: sourceLocation)
    }

    /// The next episode's thumbnail, once it's offered, counting down as it shows.
    func thumbnail(of player: PlayerViewModel) async throws -> UpNextViewModel {
        let thumbnail = try #require(player.upNext)
        #expect(thumbnail.stage == .shown)
        #expect(player.showsUpNext)
        if !thumbnail.asksFirst { await waitUntil { thumbnail.secondsLeft != nil } }
        return thumbnail
    }

    // MARK: When

    @Test func offersTheNextEpisodeAsTheCreditsStart() async throws {
        let player = await playingPlayer()

        await play(to: .seconds(2_999))
        #expect(player.upNext == nil)

        await play(to: .seconds(3_001))
        let thumbnail = try await thumbnail(of: player)
        #expect(thumbnail.episode == nextEpisode)
        #expect(thumbnail.title == "S1, E2 · Half Loop")
        #expect(thumbnail.showName == "Severance")
        // Where the next episode plays from is asked as it's offered.
        #expect(made.prepared == [nextEpisode])
    }

    @Test func waitsForTheControlsToGoAsTheSkipButtonDoes() async throws {
        let player = await playingPlayer()
        player.showControls()

        await play(to: .seconds(3_001))

        let thumbnail = try #require(player.upNext)
        #expect(player.showsControls)
        #expect(!player.showsUpNext)
        #expect(thumbnail.secondsLeft == nil)
        player.hideControls()
        #expect(player.showsUpNext)
        await waitUntil { thumbnail.secondsLeft != nil }
        expectCountdown(of: thumbnail, startedAt: 60)
    }

    @Test func offersItTenSecondsBeforeTheEndWithoutCredits() async {
        let player = await playingPlayer(segments: [])

        await play(to: .seconds(3_289))
        #expect(player.upNext == nil)

        await play(to: .seconds(3_291))
        #expect(player.upNext?.stage == .shown)
    }

    @Test func offersNothingWithCreditsOff() async {
        var asked = false
        let player = PlayerViewModel(
            title: "Good News About Hell",
            makeEngine: { engine },
            source: { _ in stream },
            describe: { _ in "" },
            playbackDefaults: PlaybackDefaults(credits: .off),
            segments: { [credits] _ in [credits] },
            upNext: PlayerViewModel.UpNext(images: nil, find: { asked = true; return (nextEpisode, .beginning) }) { _, _, _, _ in nil }
        )
        engine.duration = .seconds(3_300)
        engine.currentTime = .seconds(2_990)
        player.start()
        await waitUntil { engine.isPlaying }
        await play(to: .seconds(3_001))
        await end()

        #expect(player.upNext == nil)
        #expect(!asked)
        // It plays to the end and closes, as before.
        #expect(player.hasEnded)
    }

    @Test func offersNothingAfterTheLastEpisode() async {
        let player = await playingPlayer(next: .some(nil))

        await play(to: .seconds(3_001))
        #expect(player.upNext == nil)

        await end()
        #expect(player.upNext == nil)
        #expect(player.hasEnded)
    }

    @Test func doesntCloseAtTheEndWithTheNextEpisodeToCome() async throws {
        let player = await playingPlayer()
        // Landing in the credits by a seek doesn't offer it.
        player.seek(toPosition: .seconds(3_100))
        await waitUntil { engine.currentTime == .seconds(3_100) }
        await play(to: .seconds(3_101))
        #expect(player.upNext == nil)
        // The controls the seek brought up go.
        player.hideControls()

        await end()

        // The end offers it instead, counting down all of the countdown.
        #expect(!player.hasEnded)
        let thumbnail = try await thumbnail(of: player)
        expectCountdown(of: thumbnail, startedAt: 60)
    }

    @Test func goingBackBeforeTheCreditsTakesTheOfferBackUntilPlaybackPlaysPastThemAgain() async throws {
        let player = await playingPlayer()
        await play(to: .seconds(3_001))
        _ = try await thumbnail(of: player)

        player.seek(toPosition: .seconds(2_950))
        await waitUntil { engine.currentTime == .seconds(2_950) }
        await play(to: .seconds(2_960))
        #expect(player.upNext == nil)

        await play(to: .seconds(3_001))
        #expect(player.upNext?.stage == .shown)
    }

    // MARK: Up Next

    @Test func countsDownWhileItShowsThenPlaysTheNextEpisodeInTheSameEngine() async throws {
        let player = await playingPlayer(countdown: .milliseconds(2_500))
        await play(to: .seconds(3_001))

        let thumbnail = try await thumbnail(of: player)

        // Whole seconds, rounded up.
        expectCountdown(of: thumbnail, startedAt: 3)
        #expect(thumbnail.countdownLabel == thumbnail.secondsLeft.map { "00:0\($0)" })
        await waitUntil { thumbnail.stage == .leaving }
        #expect(thumbnail.stage == .leaving)
        // It fades away with the picture.
        #expect(!player.showsUpNext)
        #expect(player.successor == nil)

        // Once the thumbnail and the picture have gone.
        player.playNextEpisode()

        let successor = try #require(player.successor)
        #expect(successor.episode == nextEpisode)
        let made = try #require(made.players.first)
        #expect(made.engine as? FakePlaybackEngine === engine)
        #expect(made.start == .beginning)
        // The engine plays on for the next player, which opens the next episode in it.
        #expect(!engine.isStopped)
        #expect(player.isClosed)
        player.close()
        #expect(!engine.isStopped)
    }

    @Test func countsDownNoFurtherThanTheEnd() async throws {
        let player = await playingPlayer(segments: [])

        await play(to: .seconds(3_296))

        let thumbnail = try await thumbnail(of: player)
        expectCountdown(of: thumbnail, startedAt: 4)
        // Its bar starts as far along as the seconds do: 4 of the whole 60.
        #expect(thumbnail.run.map { abs($0.shareLeft - 4.0 / 60) < 0.001 } == true, "\(String(describing: thumbnail.run))")
    }

    @Test func countsDownOnlyWhileItShowsAndAfreshEachTimeItComesBack() async throws {
        let player = await playingPlayer(countdown: .milliseconds(2_500))
        await play(to: .seconds(3_001))
        let thumbnail = try await thumbnail(of: player)

        // A press brings up the controls over it, and it waits.
        player.showControls()
        #expect(!player.showsUpNext)
        await waitUntil { thumbnail.secondsLeft == nil }
        try await Task.sleep(for: .milliseconds(2_700))
        #expect(thumbnail.stage == .shown)

        player.hideControls()
        await waitUntil { thumbnail.secondsLeft != nil }
        expectCountdown(of: thumbnail, startedAt: 3)
        await waitUntil { thumbnail.stage == .leaving }
        #expect(thumbnail.stage == .leaving)
    }

    @Test func tellsTheServerTheEpisodeEndedSoItsWatched() async throws {
        let player = await playingPlayer()
        await play(to: .seconds(3_001))
        _ = try await thumbnail(of: player)

        player.playUpNextNow()
        player.playNextEpisode()

        await waitUntil { !reports.stopped.isEmpty }
        #expect(reports.stopped.map(\.position) == [.seconds(3_300)])
    }

    @Test func selectPlaysItNow() async throws {
        let player = await playingPlayer()
        await play(to: .seconds(3_001))
        let thumbnail = try await thumbnail(of: player)

        player.playUpNextNow()

        #expect(thumbnail.stage == .leaving)
        #expect(thumbnail.secondsLeft == nil)
    }

    // MARK: The info panel's Up Next tab

    /// The info panel of the episode playing.
    func info() -> PlayerInfoViewModel {
        PlayerInfoViewModel(
            item: MediaItem(
                id: "severance-s1e1",
                name: "Good News About Hell",
                kind: .episode,
                episode: EpisodeInfo(seriesName: "Severance", seriesID: "severance", seasonNumber: 1, episodeNumber: 1)
            ),
            images: nil
        )
    }

    @Test func theInfoPanelShowsTheNextEpisodeOnceItsFound() async {
        let info = info()
        #expect(info.tabs == [.info, .cast, .stats])

        _ = await playingPlayer(info: info)
        await waitUntil { info.nextEpisode != nil }

        #expect(info.tabs == [.info, .upNext, .cast, .stats])
        #expect(info.nextEpisode == nextEpisode)
    }

    @Test func theInfoPanelShowsNoNextEpisodeWithCreditsOff() async {
        let info = info()

        _ = await playingPlayer(credits: .off, info: info)

        #expect(info.tabs == [.info, .cast, .stats])
    }

    @Test func playOnTheUpNextTabMovesOnAtOnceTellingTheServerWherePlaybackStopped() async throws {
        let player = await playingPlayer(info: info())
        player.showInfo()
        #expect(player.showsInfo)

        player.playNextEpisodeNow()

        let leaving = try #require(player.upNext)
        #expect(leaving.stage == .leaving)
        #expect(leaving.episode == nextEpisode)
        #expect(!player.showsInfo)
        #expect(!player.showsControls)
        #expect(!player.showsUpNext)
        // Where the next episode plays from is asked as it moves on.
        #expect(made.prepared == [nextEpisode])

        player.playNextEpisode()

        #expect(player.successor?.episode == nextEpisode)
        #expect(made.players.map(\.autoplays) == [0])
        await waitUntil { !reports.stopped.isEmpty }
        // It hasn't played to the end, so it isn't reported watched.
        #expect(reports.stopped.map(\.position) == [.seconds(2_900)])
    }

    @Test func playOnTheUpNextTabOnceTheThumbnailIsOfferedMovesOnAsSelectDoes() async throws {
        let player = await playingPlayer(info: info())
        await play(to: .seconds(3_001))
        let thumbnail = try await thumbnail(of: player)
        player.showInfo()

        player.playNextEpisodeNow()

        #expect(player.upNext === thumbnail)
        #expect(thumbnail.stage == .leaving)
        #expect(!player.showsInfo)
        player.playNextEpisode()
        await waitUntil { !reports.stopped.isEmpty }
        #expect(reports.stopped.map(\.position) == [.seconds(3_300)])
    }

    @Test func playOnTheUpNextTabDoesNothingAsItMovesOn() async throws {
        let player = await playingPlayer(info: info())
        player.playNextEpisodeNow()
        let leaving = try #require(player.upNext)

        player.playNextEpisodeNow()

        #expect(player.upNext === leaving)
        #expect(made.prepared == [nextEpisode])
    }

    @Test func playPausePausesWithTheControlsComingOverIt() async throws {
        let player = await playingPlayer()
        await play(to: .seconds(3_001))
        let thumbnail = try await thumbnail(of: player)

        player.togglePlayPause()

        #expect(player.isPaused)
        #expect(player.showsControls)
        #expect(!player.showsUpNext)
        await waitUntil { thumbnail.secondsLeft == nil }
        #expect(thumbnail.secondsLeft == nil)
    }

    @Test func pressesDoNothingAsItMovesOn() async throws {
        let player = await playingPlayer()
        await play(to: .seconds(3_001))
        _ = try await thumbnail(of: player)
        player.playUpNextNow()

        player.togglePlayPause()
        player.showInfo()
        player.showControls()

        #expect(!player.isPaused)
        #expect(!player.showsInfo)
        #expect(!player.showsControls)
    }

    @Test func goingToTheBackgroundStopsTheCountdownAndAsksInstead() async throws {
        // Long enough to look before it runs out where the main actor stalls, as on the first run after a
        // build; were it to count on, `asksFirst` and the countdown's label would say so.
        let player = await playingPlayer(countdown: .seconds(2))
        await play(to: .seconds(3_001))
        let thumbnail = try await thumbnail(of: player)

        player.enteredBackground()
        try await Task.sleep(for: .milliseconds(500))
        // Back, and playing again, it asks.
        player.togglePlayPause()
        player.hideControls()
        try await Task.sleep(for: .milliseconds(500))

        #expect(thumbnail.stage == .shown)
        #expect(thumbnail.asksFirst)
        #expect(thumbnail.countdownLabel == nil)
    }

    // MARK: Automatic

    @Test func automaticPlaysTheNextEpisodeAsTheCreditsStart() async throws {
        let player = await playingPlayer(credits: .automatic)

        await play(to: .seconds(3_001))

        // No thumbnail: it moves straight on.
        #expect(player.upNext?.stage == .leaving)
        player.playNextEpisode()
        #expect(player.successor?.episode == nextEpisode)
        #expect(made.players.map(\.autoplays) == [1])
    }

    @Test func automaticWithoutCreditsShowsTheThumbnailSinceWhereTheyStartIsAGuess() async {
        let player = await playingPlayer(segments: [], credits: .automatic)

        await play(to: .seconds(3_296))

        #expect(player.upNext?.stage == .shown)
    }

    // MARK: A scene after the credits

    @Test func aSceneAfterTheCreditsOffersToSkipThemAndTheNextEpisodeNearTheEnd() async throws {
        let credits = MediaSegment(kind: .credits, start: .seconds(2_950), end: .seconds(3_100))
        let player = await playingPlayer(segments: [credits])

        await play(to: .seconds(2_951))
        #expect(player.skipTitle == "Skip Credits")
        #expect(player.upNext == nil)

        player.skipSegment()
        await waitUntil { engine.currentTime == .seconds(3_100) }
        #expect(player.skipTitle == nil)
        await play(to: .seconds(3_101))
        #expect(player.upNext == nil)

        await play(to: .seconds(3_296))
        #expect(player.upNext?.stage == .shown)
    }

    @Test func automaticSkipsCreditsASceneFollowsThenCountsDownToTheEnd() async throws {
        let credits = MediaSegment(kind: .credits, start: .seconds(2_950), end: .seconds(3_100))
        let player = await playingPlayer(segments: [credits], credits: .automatic)

        await play(to: .seconds(2_951))
        await waitUntil { engine.currentTime == .seconds(3_100) }
        #expect(engine.currentTime == .seconds(3_100))
        #expect(player.upNext == nil)

        await play(to: .seconds(3_101))
        await play(to: .seconds(3_296))
        let thumbnail = try await thumbnail(of: player)
        expectCountdown(of: thumbnail, startedAt: 4)
    }

    @Test func aPreviewStraightAfterTheCreditsIsntAScene() async {
        let credits = MediaSegment(kind: .credits, start: .seconds(3_000), end: .seconds(3_200))
        let preview = MediaSegment(kind: .preview, start: .seconds(3_200), end: .seconds(3_298))
        let player = await playingPlayer(segments: [credits, preview])

        await play(to: .seconds(3_001))

        #expect(player.skipTitle == nil)
        #expect(player.upNext?.stage == .shown)
    }

    @Test func creditsOfAnythingButAnEpisodeDoNothing() async {
        let credits = MediaSegment(kind: .credits, start: .seconds(2_950), end: .seconds(3_100))
        let player = PlayerViewModel(
            title: "Arrival",
            makeEngine: { engine },
            startingAt: { .seconds(2_940) },
            source: { _ in stream },
            describe: { _ in "" },
            playbackDefaults: PlaybackDefaults(credits: .upNext),
            segments: { _ in [credits] }
        )
        engine.duration = .seconds(3_300)
        player.start()
        await waitUntil { engine.isPlaying }
        for _ in 0..<20 { await Task.yield() }

        await play(to: .seconds(2_951))

        #expect(player.skipTitle == nil)
        await end()
        #expect(player.hasEnded)
    }

    // MARK: Still watching?

    @Test func asksBeforePlayingAfterThreeInARowWithNothingPressed() async throws {
        let player = await playingPlayer(autoplays: 3, countdown: .milliseconds(50))
        await play(to: .seconds(3_001))

        let thumbnail = try await thumbnail(of: player)

        #expect(thumbnail.asksFirst)
        #expect(thumbnail.heading == "STILL WATCHING?")
        try await Task.sleep(for: .milliseconds(200))
        #expect(thumbnail.stage == .shown)
        #expect(thumbnail.countdownLabel == nil)

        // Select plays it, and starts the count over.
        player.playUpNextNow()
        player.playNextEpisode()
        #expect(made.players.map(\.autoplays) == [0])
    }

    @Test func automaticAsksToo() async {
        let player = await playingPlayer(credits: .automatic, autoplays: 3)

        await play(to: .seconds(3_001))

        #expect(player.upNext?.stage == .shown)
        #expect(player.upNext?.asksFirst == true)
    }

    @Test func countsEpisodesPlayedInARowWithNothingPressed() async throws {
        let player = await playingPlayer(autoplays: 2, countdown: .milliseconds(50))
        await play(to: .seconds(3_001))
        // Its countdown may be over already.
        let thumbnail = try #require(player.upNext)
        #expect(!thumbnail.asksFirst)
        await waitUntil { thumbnail.stage == .leaving }

        player.playNextEpisode()

        #expect(made.players.map(\.autoplays) == [3])
    }

    @Test func aPressStartsTheCountOver() async throws {
        let player = await playingPlayer(autoplays: 3, countdown: .milliseconds(50))
        player.showControls()
        player.hideControls()
        await play(to: .seconds(3_001))

        // Its countdown may be over already.
        let thumbnail = try #require(player.upNext)

        #expect(!thumbnail.asksFirst)
        await waitUntil { thumbnail.stage == .leaving }
        player.playNextEpisode()
        #expect(made.players.map(\.autoplays) == [1])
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

    func episode(_ number: Int, of show: MockJellyfinServer.Item, named name: String) -> MockJellyfinServer.Item {
        var episode = MockJellyfinServer.Item(name: name, type: "Episode")
        episode.seriesID = show.id
        episode.seriesName = show.name
        episode.seasonNumber = 1
        episode.episodeNumber = number
        episode.runtimeMinutes = 55
        episode.segments = [.init(type: "Outro", start: 3_000, end: 3_300)]
        return episode
    }

    @Test func playsTheEpisodeTheServerListsNextResumingIt() async throws {
        let show = MockJellyfinServer.Item(name: "Severance", type: "Series")
        let first = episode(1, of: show, named: "Good News About Hell")
        var second = episode(2, of: show, named: "Half Loop")
        second.watchedMinutes = 5
        let mock = MockJellyfinServer(items: [show, second, first])
        let profile = try await profile(on: mock)
        engine.duration = .seconds(3_300)
        let item = MediaItem(id: first.id, name: first.name, kind: .episode, episode: EpisodeInfo(seriesName: show.name, seriesID: show.id, seasonNumber: 1, episodeNumber: 1))
        let player = profile.makePlayer(for: item, from: .at(.seconds(2_990))) { engine }
        player.start()
        await waitUntil { engine.isPlaying }
        // The credits and the next episode, from the server, before playback reaches them.
        await waitUntil { player.nextEpisode != nil && !player.segments.isEmpty }

        await play(to: .seconds(3_001))
        let thumbnail = try #require(player.upNext)
        #expect(thumbnail.episode.id == second.id)
        #expect(thumbnail.title == "S1, E2 · Half Loop")
        // Where it plays from is asked ahead.
        await waitUntil { mock.playbackInfoRequests.count == 2 }
        #expect(mock.playbackInfoRequests.count == 2)

        player.playUpNextNow()
        player.playNextEpisode()
        let next = try #require(player.successor?.player)
        next.start()

        // The first stops at its end, so it's watched, and the next starts a play session of its own,
        // where the profile left off.
        await waitUntil { mock.playbackReports.count == 3 }
        #expect(mock.playbackReports.map(\.kind) == [.started, .stopped, .started])
        let stopped = try #require(try JSONSerialization.jsonObject(with: mock.playbackReports[1].body) as? [String: Any])
        #expect(stopped["ItemId"] as? String == first.id)
        #expect(stopped["PositionTicks"] as? Int == 33_000_000_000)
        let started = try #require(try JSONSerialization.jsonObject(with: mock.playbackReports[2].body) as? [String: Any])
        #expect(started["ItemId"] as? String == second.id)
        #expect(started["PositionTicks"] as? Int == 3_000_000_000)
        #expect(started["PlaySessionId"] as? String != stopped["PlaySessionId"] as? String)
        #expect(engine.loads.count == 2)
    }

    @Test func offersNothingAfterTheShowsLastEpisode() async throws {
        let show = MockJellyfinServer.Item(name: "Severance", type: "Series")
        let last = episode(1, of: show, named: "Good News About Hell")
        let mock = MockJellyfinServer(items: [show, last])
        let profile = try await profile(on: mock)
        engine.duration = .seconds(3_300)
        let item = MediaItem(id: last.id, name: last.name, kind: .episode, episode: EpisodeInfo(seriesID: show.id))
        let player = profile.makePlayer(for: item, from: .at(.seconds(2_990))) { engine }
        player.start()
        await waitUntil { engine.isPlaying }
        await waitUntil { mock.requests.contains { $0.url?.path == "/Shows/\(show.id)/Episodes" } }
        try await Task.sleep(for: .milliseconds(100))

        await play(to: .seconds(3_001))
        await end()

        #expect(player.upNext == nil)
        #expect(player.hasEnded)
    }
}

/// The next episodes' players made, and the episodes asked ahead, in order.
@MainActor
final class MadePlayers {
    var players: [(episode: MediaItem, start: PlaybackStart, engine: any PlaybackEngine, autoplays: Int)] = []
    var prepared: [MediaItem] = []
}
