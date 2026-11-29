import Foundation
import PortfolioShared
import PortfolioSharedJellyfinClient
import PortfolioSharedTestSupport
import SwiftUI
import Testing

@testable import PortfolioSharedUI

@MainActor
struct RemoteControlViewModelTests {
    let source = FakeRemoteCommandSource()
    let sessionManager = SessionManager(store: MediaServerStore(storage: InMemorySecureStorage()), authority: JellyfinServerClient.mocked)
    let engine = FakePlaybackEngine()
    let reports = Reports()
    /// The items asked for, each time.
    let askedItems = Recorded<[MediaItem.ID]>()

    let arrival = MediaItem(id: "arrival", name: "Arrival", kind: .movie)
    let episodes = (1...3).map { (number: Int) in
        MediaItem(
            id: "andor-\(number)",
            name: "Episode \(number)",
            kind: .episode,
            episode: EpisodeInfo(seriesName: "Andor", seriesID: "andor", seasonNumber: 1, episodeNumber: number)
        )
    }
    let stream = PlaybackSource(
        url: URL(string: "https://media.test/arrival.mkv")!,
        audioTracks: [
            MediaTrack(id: 3, title: "English - Dolby Digital+ - 5.1", language: "eng", isText: false),
            MediaTrack(id: 4, title: "Spanish - AAC - Stereo", language: "spa", isText: false),
        ],
        subtitleTracks: [
            MediaTrack(id: 5, title: "English - SUBRIP", language: "eng"),
            MediaTrack(id: 6, title: "Spanish - SUBRIP", language: "spa"),
        ],
        audioTrack: 3
    )

    init() throws {
        try sessionManager.signIn(.sample())
    }

    func remoteControl(
        userData: @escaping @MainActor (MediaItem) -> UserData = { $0.userData },
        messageDuration: Duration = RemoteControlViewModel.messageDuration
    ) -> RemoteControlViewModel {
        RemoteControlViewModel(
            sessionManager: sessionManager,
            source: source,
            items: { [askedItems, arrival] ids in
                askedItems.values.append(ids)
                return ids.compactMap { $0 == arrival.id ? arrival : nil }
            },
            episodes: { [episodes] show in show == "andor" ? episodes : [] },
            userData: userData,
            messageDuration: messageDuration
        )
    }

    /// A remote control connected for the open profile.
    func connected(
        userData: @escaping @MainActor (MediaItem) -> UserData = { $0.userData },
        messageDuration: Duration = RemoteControlViewModel.messageDuration
    ) async throws -> (RemoteControlViewModel, FakeRemoteCommandSource.Connection) {
        let remote = remoteControl(userData: userData, messageDuration: messageDuration)
        remote.start()
        await waitUntil { !source.connections.isEmpty }
        return (remote, try #require(source.connections.last))
    }

    /// A player playing `stream`, from where playback is, with what's playing, followed by `remote`.
    func playing(_ item: MediaItem, followedBy remote: RemoteControlViewModel) async -> PlayerViewModel {
        let player = PlayerViewModel(
            title: item.name,
            makeEngine: { engine },
            source: { [stream] _ in stream },
            describe: { _ in "Couldn't reach Living Room." },
            reportProgress: { [reports] in reports.progress.append(($0, $1, $2)) },
            progressInterval: .seconds(60)
        )
        player.start()
        await waitUntil { engine.isPlaying }
        remote.follow(player, playing: item)
        return player
    }

    /// Waits until `condition` holds, for up to 5 seconds.
    func waitUntil(_ condition: () -> Bool) async {
        let deadline = ContinuousClock.now + .seconds(5)
        while !condition(), ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(1))
        }
    }

    /// Lets what's under way go on a little, for checking that something doesn't happen.
    func settle() async {
        try? await Task.sleep(for: .milliseconds(50))
    }

    // MARK: Connection

    @Test func connectsForTheOpenProfileOnceStarted() async throws {
        let remote = remoteControl()
        await settle()
        #expect(source.connections.isEmpty)

        remote.start()
        remote.start()
        await waitUntil { !source.connections.isEmpty }
        await settle()

        #expect(source.connections.map(\.session) == [.sample()])
    }

    @Test func closesForGoodOnceTheProfileCloses() async throws {
        let (remote, connection) = try await connected()

        sessionManager.closeProfile()
        await waitUntil { connection.isClosed }
        remote.scenePhaseChanged(to: .background)
        remote.scenePhaseChanged(to: .active)
        remote.start()
        await settle()

        #expect(connection.isClosed)
        #expect(source.connections.count == 1)
    }

    @Test func closesOnceTheProfileIsSignedOut() async throws {
        let (remote, connection) = try await connected()
        await settle()
        #expect(!connection.isClosed)

        await sessionManager.signOut()
        await waitUntil { connection.isClosed }

        #expect(connection.isClosed)
        withExtendedLifetime(remote) {}
    }

    @Test func closesOnceItsOwnerLetsItGo() async throws {
        var remote: RemoteControlViewModel? = remoteControl()
        remote?.start()
        await waitUntil { !source.connections.isEmpty }
        let connection = try #require(source.connections.last)

        remote = nil
        await waitUntil { connection.isClosed }

        #expect(connection.isClosed)
    }

    @Test func connectsAgainWhenTheServerMovesButNotWhenTheProfileIsRenamed() async throws {
        let (remote, first) = try await connected()

        sessionManager.updateUser(User(id: "user-1", name: "Alex Rivera", serverID: "server-1", primaryImageTag: nil), on: "server-1")
        await settle()
        #expect(source.connections.count == 1)
        #expect(!first.isClosed)

        let moved = ServerInfo.sample(url: "https://living-room.example.com")
        try sessionManager.updateAddress(of: moved)
        await waitUntil { source.connections.count == 2 }

        #expect(first.isClosed)
        #expect(source.connections.last?.session.server.url == moved.url)
        #expect(source.connections.last?.isClosed == false)
        withExtendedLifetime(remote) {}
    }

    @Test func closesInTheBackgroundAndConnectsAgainOnTheWayBack() async throws {
        let (remote, first) = try await connected()

        remote.scenePhaseChanged(to: .inactive)
        remote.scenePhaseChanged(to: .background)
        await waitUntil { first.isClosed }
        #expect(first.isClosed)
        #expect(source.connections.count == 1)

        remote.scenePhaseChanged(to: .inactive)
        remote.scenePhaseChanged(to: .active)
        await waitUntil { source.connections.count == 2 }

        #expect(source.connections.last?.isClosed == false)
    }

    @Test func staysConnectedThroughAMomentsInterruption() async throws {
        let (remote, connection) = try await connected()

        remote.scenePhaseChanged(to: .inactive)
        remote.scenePhaseChanged(to: .active)
        await settle()

        #expect(!connection.isClosed)
        #expect(source.connections.count == 1)
    }

    // MARK: Playback

    @Test func pausesPlaysAndSeeksThePlayerThatsUp() async throws {
        let (remote, connection) = try await connected()
        let player = await playing(arrival, followedBy: remote)

        connection.send(.pause)
        await waitUntil { player.isPaused && reports.progress.count == 1 }
        #expect(!engine.isPlaying)
        #expect(player.showsControls)
        #expect(reports.progress.last?.isPaused == true)

        connection.send(.unpause)
        await waitUntil { !player.isPaused }
        #expect(engine.isPlaying)

        connection.send(.togglePlayPause)
        await waitUntil { player.isPaused }
        connection.send(.togglePlayPause)
        await waitUntil { !player.isPaused && reports.progress.count == 4 }
        #expect(engine.isPlaying)

        connection.send(.seek(to: .seconds(90)))
        await waitUntil { engine.currentTime == .seconds(90) && reports.progress.count == 5 }
        #expect(player.position == .seconds(90))
        #expect(reports.progress.last?.position == .seconds(90))
        #expect(engine.isPlaying)
        withExtendedLifetime(remote) {}
    }

    @Test func stopsThePlayerAsBackDoes() async throws {
        let (remote, connection) = try await connected()
        let player = await playing(arrival, followedBy: remote)

        connection.send(.stop)
        await waitUntil { player.isStopRequested }
        connection.send(.pause)
        await settle()

        #expect(player.isStopRequested)
        // Stopping, it's no longer the player that's up.
        #expect(!player.isPaused)
        withExtendedLifetime(remote) {}
    }

    @Test func leavesAPlayerThatHasClosedAlone() async throws {
        let (remote, connection) = try await connected()
        let player = await playing(arrival, followedBy: remote)
        player.close()

        connection.send(.pause)
        connection.send(.seek(to: .seconds(90)))
        await settle()

        #expect(!player.isPaused)
        #expect(engine.currentTime == .zero)
        withExtendedLifetime(remote) {}
    }

    @Test func choosesTracksByTheServersNumberingOfTheStreams() async throws {
        let (remote, connection) = try await connected()
        let player = await playing(arrival, followedBy: remote)

        connection.send(.selectAudioTrack(4))
        await waitUntil { player.audioTrack == 4 }
        connection.send(.selectSubtitleTrack(6))
        await waitUntil { player.showsSubtitles }

        #expect(engine.audioTrackChoices == [4])
        #expect(engine.subtitleTrackChoices == [6])
        #expect(player.subtitleTrack == 6)

        // Subtitles the version doesn't have change nothing.
        connection.send(.selectSubtitleTrack(9))
        connection.send(.selectSubtitleTrack(nil))
        await waitUntil { !player.showsSubtitles }

        #expect(engine.subtitleTrackChoices == [6, nil])
        withExtendedLifetime(remote) {}
    }

    // MARK: Messages

    @Test func showsAMessageForAsLongAsItsSenderSays() async throws {
        let (remote, connection) = try await connected()

        connection.send(.showMessage(header: "Dinner", text: "It's on the table.", duration: .milliseconds(100)))
        await waitUntil { remote.message != nil }

        #expect(remote.message?.header == "Dinner")
        #expect(remote.message?.text == "It's on the table.")
        #expect(remote.message?.announcement == "Dinner. It's on the table.")

        await waitUntil { remote.message == nil }
        #expect(remote.message == nil)
    }

    @Test func showsAMessageForAWhileWhenItsSenderDoesntSay() async throws {
        let (remote, connection) = try await connected(messageDuration: .milliseconds(100))

        connection.send(.showMessage(header: nil, text: "Hello", duration: nil))
        await waitUntil { remote.message != nil }
        #expect(remote.message?.announcement == "Hello")

        await waitUntil { remote.message == nil }
        #expect(remote.message == nil)
    }

    @Test func showsANewerMessageInPlaceOfTheOneShowingForItsOwnTime() async throws {
        let (remote, connection) = try await connected()

        connection.send(.showMessage(header: nil, text: "First", duration: .milliseconds(100)))
        connection.send(.showMessage(header: nil, text: "Second", duration: .seconds(60)))
        await waitUntil { remote.message?.text == "Second" }
        try await Task.sleep(for: .milliseconds(200))

        #expect(remote.message?.text == "Second")
    }

    // MARK: Play

    @Test func asksToPlayTheFirstItemFromThePositionGiven() async throws {
        let (remote, connection) = try await connected()

        connection.send(.play(itemIDs: [arrival.id, "dune"], startPosition: .seconds(600)))
        await waitUntil { remote.playRequest != nil }

        #expect(askedItems.values == [[arrival.id]])
        #expect(remote.playRequest?.item == arrival)
        #expect(remote.playRequest?.start == .at(.seconds(600)))
    }

    @Test func asksToPlayFromTheBeginningWithoutAPositionAndEachTimeItsAsked() async throws {
        let (remote, connection) = try await connected()

        connection.send(.play(itemIDs: [arrival.id], startPosition: nil))
        await waitUntil { remote.playRequest != nil }
        let first = try #require(remote.playRequest)
        #expect(first.start == .beginning)

        connection.send(.play(itemIDs: [arrival.id], startPosition: nil))
        await waitUntil { remote.playRequest?.id != first.id }

        #expect(remote.playRequest?.item == arrival)
    }

    @Test func playsNothingTheServerDoesntHave() async throws {
        let (remote, connection) = try await connected()

        connection.send(.play(itemIDs: ["gone"], startPosition: nil))
        await waitUntil { !askedItems.values.isEmpty }
        await settle()

        #expect(remote.playRequest == nil)
    }

    @Test func playsTheNextAndPreviousEpisodeOfTheShowPlaying() async throws {
        let partway = UserData(playbackPosition: .seconds(300))
        let (remote, connection) = try await connected(userData: { $0.id == "andor-1" ? partway : $0.userData })
        let player = await playing(episodes[1], followedBy: remote)

        connection.send(.next)
        await waitUntil { remote.playRequest != nil }
        #expect(remote.playRequest?.item == episodes[2])
        #expect(remote.playRequest?.start == .beginning)

        connection.send(.previous)
        await waitUntil { remote.playRequest?.item == episodes[0] }
        // Partway through, it resumes, as Play on a show does.
        #expect(remote.playRequest?.start == .resuming)
        withExtendedLifetime(player) {}
    }

    @Test func goesNowherePastTheLastEpisode() async throws {
        let (remote, connection) = try await connected()
        let player = await playing(episodes[2], followedBy: remote)

        connection.send(.next)
        await settle()
        #expect(remote.playRequest == nil)

        // The one before, there is.
        connection.send(.previous)
        await waitUntil { remote.playRequest != nil }
        #expect(remote.playRequest?.item == episodes[1])
        withExtendedLifetime(player) {}
    }

    @Test func goesNowhereFromAMovie() async throws {
        let (remote, connection) = try await connected()
        let player = await playing(arrival, followedBy: remote)

        connection.send(.next)
        connection.send(.previous)
        connection.send(.pause)
        await waitUntil { player.isPaused }

        #expect(remote.playRequest == nil)
        #expect(player.isPaused)
    }

    @Test func goesNowhereWithNothingPlaying() async throws {
        let (remote, connection) = try await connected()

        connection.send(.next)
        connection.send(.pause)
        await settle()

        #expect(remote.playRequest == nil)
    }

    // MARK: Where Play plays

    func request(_ item: MediaItem) -> RemoteControlViewModel.PlayRequest {
        RemoteControlViewModel.PlayRequest(item: item, start: .beginning)
    }

    @Test func playsAtOnceWithNothingUp() {
        let remote = remoteControl()

        #expect(remote.handling(of: request(arrival), isPlayerUp: false, isCovered: false) == .play)
        #expect(remote.takeWaitingPlay() == nil)
    }

    @Test func leavesAPlayWhileSomethingElseIsPresentedOverTheMainUI() {
        let remote = remoteControl()

        // Such as Settings' Add Server, which the player's cover can't present over.
        #expect(remote.handling(of: request(arrival), isPlayerUp: false, isCovered: true) == .ignore)

        // Nothing is left waiting, to play once it has gone or with the next player.
        #expect(remote.takeWaitingPlay() == nil)
    }

    @Test func playsOnceThePlayerUpHasGoneOnce() {
        let remote = remoteControl()
        let asked = request(arrival)

        // The player's cover is presented, so the window reads as covered too.
        #expect(remote.handling(of: asked, isPlayerUp: true, isCovered: true) == .playOnceThePlayerHasGone)

        #expect(remote.takeWaitingPlay() == asked)
        #expect(remote.takeWaitingPlay() == nil)
    }

    @Test func waitsForAPlayerStillFadingAwayAndPlaysTheNewestAskedMeanwhile() {
        let remote = remoteControl()
        let first = request(arrival)
        let second = request(episodes[0])

        // Closing, the player's cover fades for a moment: it's still up until it has gone.
        #expect(remote.handling(of: first, isPlayerUp: true, isCovered: true) == .playOnceThePlayerHasGone)
        #expect(remote.handling(of: second, isPlayerUp: true, isCovered: true) == .playOnceThePlayerHasGone)

        #expect(remote.takeWaitingPlay() == second)
    }

    @Test func forgetsAPlayLeftWaitingWhenTheNextIsHandledWithThePlayerGone() {
        let remote = remoteControl()
        _ = remote.handling(of: request(arrival), isPlayerUp: true, isCovered: true)

        #expect(remote.handling(of: request(episodes[0]), isPlayerUp: false, isCovered: true) == .ignore)

        #expect(remote.takeWaitingPlay() == nil)
    }

    @Test func stopDropsAPlayWaitingForThePlayerToGo() async throws {
        let (remote, connection) = try await connected()
        let player = await playing(arrival, followedBy: remote)
        _ = remote.handling(of: request(episodes[0]), isPlayerUp: true, isCovered: true)

        connection.send(.stop)
        await waitUntil { player.isStopRequested }

        #expect(remote.takeWaitingPlay() == nil)
    }

    @Test func forgetsAPlayWaitingOnceTheProfileCloses() async throws {
        let (remote, connection) = try await connected()
        _ = remote.handling(of: request(arrival), isPlayerUp: true, isCovered: true)

        sessionManager.closeProfile()
        await waitUntil { connection.isClosed }

        #expect(remote.takeWaitingPlay() == nil)
    }
}
