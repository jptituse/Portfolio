import Foundation
import Observation
import PortfolioShared
import SwiftUI

/// What other apps, and the server's dashboard, ask of this app while a profile is open, through the
/// profile's server (`RemoteCommandSource`).
///
/// - Playback commands go to the player that's up (`follow(_:playing:)`), if any: pausing and playing,
///   seeking and stopping as the remote's own presses would, and choosing the audio track or subtitles
///   by the server's numbering of the version's streams, as the player's menus number them.
/// - Play asks the main UI to play the first item named (`playRequest`), from the position given, in
///   place of whatever's playing, and decides how (`handling(of:isPlayerUp:isCovered:)`). Next and
///   Previous ask it to play the episode after or before the one playing, in its show's order, where
///   there is one.
/// - A message shows over whatever's on screen (`message`, drawn by `RemoteControlMessageView`), for as
///   long as its sender says, else `messageDuration`, and VoiceOver reads it as it arrives.
///
/// The open profile owns it (`CurrentProfileViewModel.remoteControl`), as that lives exactly as long as
/// the profile is open, through a new name or a server's new address, and is what makes its players.
/// Once the main UI starts it, it follows the profile's session: it connects for it, connects again when
/// the server moves or the session changes, and closes for good once the profile closes, is signed out
/// or its server is removed. It closes as the app goes to the background, where the app can't be
/// controlled, and connects again on the way back.
@MainActor
@Observable
public final class RemoteControlViewModel {
    /// A message another app or the server's dashboard sent, as it shows: its header, if it has one,
    /// over its text.
    public struct Message: Hashable, Identifiable, Sendable {
        public let id = UUID()
        public let header: String?
        public let text: String

        /// What VoiceOver says as it arrives: the header, then the text.
        public var announcement: String {
            [header, text].compactMap { $0 }.joined(separator: ". ")
        }
    }

    /// Something another app asked to play here: the item, and where it starts.
    public struct PlayRequest: Hashable, Identifiable {
        public let id = UUID()
        public let item: MediaItem
        public let start: PlaybackStart
    }

    /// What the main UI does with a play request.
    public enum PlayRequestHandling: Hashable, Sendable {
        /// Plays it now.
        case play
        /// Closes the player that's up, as Back closes it, if it isn't going already, and plays it once
        /// it has gone (`takeWaitingPlay()`).
        case playOnceThePlayerHasGone
        /// Leaves it: something else is presented over the main UI.
        case ignore
    }

    /// The message showing, until its time is up or another takes its place.
    public private(set) var message: Message?
    /// What another app asked to play last, for the main UI to play in place of whatever's playing. Each
    /// is new, so asking for the same item twice plays it twice.
    public private(set) var playRequest: PlayRequest?

    @ObservationIgnored private let sessionManager: SessionManager
    @ObservationIgnored private let source: any RemoteCommandSource
    @ObservationIgnored private let findItems: @MainActor ([MediaItem.ID]) async throws -> [MediaItem]
    @ObservationIgnored private let findEpisodes: @MainActor (_ showID: String) async throws -> [MediaItem]
    @ObservationIgnored private let userData: @MainActor (MediaItem) -> UserData
    @ObservationIgnored private let messageDuration: Duration
    /// The profile whose server it listens to: the one open as it's made.
    @ObservationIgnored private let profile: ProfileID?
    /// Following the profile's session, from `start()` until the profile closes.
    @ObservationIgnored private var following: Task<Void, Never>?
    /// Reading what the server hands on, while connected.
    @ObservationIgnored private var reading: Task<Void, Never>?
    /// The session it's connected for, while it is.
    @ObservationIgnored private var connected: UserSession?
    /// Whether the profile has closed, so it never connects again.
    @ObservationIgnored private var hasEnded = false
    @ObservationIgnored private var isInBackground = false
    @ObservationIgnored private var backgroundReturn = BackgroundReturn()
    @ObservationIgnored private var hidingMessage: Task<Void, Never>?
    /// Finding what Play, Next or Previous asked for: a newer ask takes its place.
    @ObservationIgnored private var finding: Task<Void, Never>?
    /// The player up, and what it plays, until it closes.
    @ObservationIgnored private weak var player: PlayerViewModel?
    @ObservationIgnored private var playerItem: MediaItem?
    /// What another app asked to play, waiting for the player it replaces to go.
    @ObservationIgnored private var waitingPlay: PlayRequest?

    /// - Parameters:
    ///   - source: the server's connection for the profile, which hands on what's asked.
    ///   - items: finds items by their identifiers, in that order, on the profile's server.
    ///   - episodes: finds a show's episodes, in the show's order, by its identifier.
    ///   - userData: where the profile got to in an item, as the cards show it.
    ///   - messageDuration: how long a message shows when its sender doesn't say.
    init(
        sessionManager: SessionManager,
        source: any RemoteCommandSource,
        items: @escaping @MainActor ([MediaItem.ID]) async throws -> [MediaItem],
        episodes: @escaping @MainActor (_ showID: String) async throws -> [MediaItem],
        userData: @escaping @MainActor (MediaItem) -> UserData,
        messageDuration: Duration = RemoteControlViewModel.messageDuration
    ) {
        self.sessionManager = sessionManager
        self.source = source
        findItems = items
        findEpisodes = episodes
        self.userData = userData
        self.messageDuration = messageDuration
        profile = sessionManager.state.profile?.id
    }

    isolated deinit {
        following?.cancel()
        reading?.cancel()
        hidingMessage?.cancel()
        finding?.cancel()
    }

    /// How long a message shows when its sender doesn't say: as long as the player's info panel stays
    /// open without a press, long enough to read a few lines across the room.
    public nonisolated static let messageDuration = Duration.seconds(8)

    // MARK: Connection

    /// Connects for the profile's session, and follows it from then on. It starts once; asking again, or
    /// once the profile has closed, does nothing.
    public func start() {
        guard following == nil, !hasEnded else { return }
        let states = Observations { @MainActor [sessionManager] in
            sessionManager.state
        }
        following = Task { [weak self] in
            for await state in states {
                guard let self else { return }
                sessionChanged(to: state.profile)
                if hasEnded { return }
            }
        }
    }

    /// Notes the app's new phase: it closes the connection as the app goes to the background, and
    /// connects again once it's back.
    public func scenePhaseChanged(to phase: ScenePhase) {
        let isBack = backgroundReturn.phaseChanged(to: phase)
        if phase == .background {
            isInBackground = true
            disconnect()
        }
        guard isBack else { return }
        isInBackground = false
        guard following != nil, !hasEnded else { return }
        sessionChanged(to: sessionManager.state.profile)
    }

    /// Connects for the profile's lead session (`OpenProfile.session`) while it's the profile open,
    /// connecting again if it reaches the server elsewhere or signs in otherwise, or another of its
    /// accounts leads now; otherwise the profile has closed, and it ends.
    private func sessionChanged(to open: OpenProfile?) {
        guard let open, open.id == profile else {
            end()
            return
        }
        let session = open.session
        guard !isInBackground else { return }
        if let connected, reading != nil, connected.server.url == session.server.url, connected.accessToken == session.accessToken {
            return
        }
        disconnect()
        connected = session
        let commands = source.commands(for: session)
        reading = Task { [weak self] in
            for await command in commands {
                self?.handle(command)
            }
        }
    }

    private func disconnect() {
        reading?.cancel()
        reading = nil
        connected = nil
    }

    /// The profile has closed: it stops listening for good, and what it showed goes.
    private func end() {
        hasEnded = true
        following?.cancel()
        disconnect()
        finding?.cancel()
        hidingMessage?.cancel()
        if message != nil { message = nil }
        player = nil
        playerItem = nil
        waitingPlay = nil
    }

    // MARK: Commands

    /// `player` is up, playing `item`: playback commands go to it until it closes.
    public func follow(_ player: PlayerViewModel, playing item: MediaItem) {
        self.player = player
        playerItem = item
    }

    /// What the main UI does with `request`, as it shows now:
    ///
    /// - With the player up (`isPlayerUp`, from Play until its cover has gone), it closes it as Back
    ///   does, if it isn't going already, as through its fade, and plays `request` once it has gone. A
    ///   newer request takes the waiting one's place, and Stop drops it.
    /// - With anything else presented over the main UI (`isCovered`), such as Settings' Add Server or
    ///   one of its alerts, it leaves it: the player's cover can't present over another, and wouldn't
    ///   show, and adding a server is a task another app shouldn't interrupt.
    /// - Otherwise it plays it now.
    public func handling(of request: PlayRequest, isPlayerUp: Bool, isCovered: Bool) -> PlayRequestHandling {
        if isPlayerUp {
            waitingPlay = request
            return .playOnceThePlayerHasGone
        }
        waitingPlay = nil
        return isCovered ? .ignore : .play
    }

    /// The play request waiting for the player to go, now that it has, once.
    public func takeWaitingPlay() -> PlayRequest? {
        defer { waitingPlay = nil }
        return waitingPlay
    }

    /// The player up, until it closes or has been asked to.
    private var openPlayer: PlayerViewModel? {
        guard let player, !player.isClosed, !player.isStopRequested else { return nil }
        return player
    }

    /// Does what's asked.
    func handle(_ command: RemoteCommand) {
        switch command {
        case .pause:
            openPlayer?.pause()
        case .unpause:
            openPlayer?.resume()
        case .togglePlayPause:
            guard let player = openPlayer else { return }
            if player.isPaused { player.resume() } else { player.pause() }
        case .stop:
            // A play still on its way, or waiting for the player to go, is dropped too.
            finding?.cancel()
            waitingPlay = nil
            openPlayer?.stop()
        case .seek(let position):
            openPlayer?.seek(toPosition: position)
        case .next:
            playEpisode(after: 1)
        case .previous:
            playEpisode(after: -1)
        case .selectAudioTrack(let id):
            openPlayer?.selectAudioTrack(id)
        case .selectSubtitleTrack(let id):
            guard let player = openPlayer else { return }
            if let id {
                // A track the version doesn't have would show as chosen, with nothing showing.
                guard player.subtitleTracks.contains(where: { $0.id == id }) else { return }
                player.selectSubtitleTrack(id)
            } else {
                player.showSubtitles(false)
            }
        case .showMessage(let header, let text, let duration):
            show(Message(header: header, text: text), for: duration ?? messageDuration)
        case .play(let itemIDs, let position):
            play(itemIDs, from: position)
        }
    }

    /// Asks to play the first of `itemIDs` from `position`, or the beginning, once the server has said
    /// what it is: a show, its next episode, resuming it if the profile is partway through, as Play on its
    /// card does. One the server doesn't have, or won't show the profile, plays nothing.
    private func play(_ itemIDs: [MediaItem.ID], from position: Duration?) {
        guard let first = itemIDs.first else { return }
        finding?.cancel()
        finding = Task { [weak self, findItems] in
            guard let item = try? await findItems([first]).first, !Task.isCancelled, let self, !hasEnded else { return }
            playRequest = PlayRequest(item: item, start: position.map(PlaybackStart.at) ?? (item.kind == .series ? .resuming : .beginning))
        }
    }

    /// Asks to play the episode `offset` from the one playing, in its show's order, as its page's row of
    /// episodes has them: resuming it if the profile is partway through, as Play on a show does. Nothing
    /// playing, a movie, or no episode that way, it does nothing.
    private func playEpisode(after offset: Int) {
        guard let player = openPlayer, let item = playerItem, let show = item.episode?.seriesID else { return }
        finding?.cancel()
        finding = Task { [weak self, findEpisodes] in
            guard let episodes = try? await findEpisodes(show), !Task.isCancelled, let self,
                  openPlayer === player,
                  let next = Self.episode(offset, from: item, in: episodes, userData: userData) else { return }
            playRequest = PlayRequest(item: next.episode, start: next.start)
        }
    }

    /// The episode `offset` from `item` in its show's `episodes`, in the order the server lists them, and
    /// where it plays from: resuming it if the profile is partway through (`userData`), else from the
    /// beginning. Nil past either end, or if `item` isn't among them. Up Next finds the next episode so
    /// too.
    static func episode(
        _ offset: Int,
        from item: MediaItem,
        in episodes: [MediaItem],
        userData: (MediaItem) -> UserData
    ) -> (episode: MediaItem, start: PlaybackStart)? {
        guard let index = episodes.firstIndex(where: { $0.id == item.id }), episodes.indices.contains(index + offset) else { return nil }
        let episode = episodes[index + offset]
        return (episode, userData(episode).canResume ? .resuming : .beginning)
    }

    /// Shows a notice of the app's own in the same place a message shows, for `messageDuration`, in place
    /// of any showing, such as that a title's report was marked fixed (`TrackReports`).
    public func showNotice(header: String?, text: String) {
        show(Message(header: header, text: text), for: messageDuration)
    }

    /// Shows `message` for `duration`, in place of any showing, and has VoiceOver read it.
    private func show(_ message: Message, for duration: Duration) {
        hidingMessage?.cancel()
        self.message = message
        AccessibilityNotification.Announcement(message.announcement).post()
        hidingMessage = Task { [weak self] in
            try? await Task.sleep(for: duration)
            guard !Task.isCancelled, let self, self.message?.id == message.id else { return }
            self.message = nil
        }
    }
}
