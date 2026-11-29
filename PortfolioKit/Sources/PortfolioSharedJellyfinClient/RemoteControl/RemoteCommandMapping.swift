import Foundation
import JellyfinAPI
import PortfolioShared

extension RemoteCommand {
    /// The command a message from Jellyfin's WebSocket carries, or nil for a message that isn't one, such
    /// as a keepalive or a library change, or for a command this app doesn't take.
    init?(_ message: OutboundWebSocketMessage) {
        switch message {
        case .playstateMessage(let message):
            guard let request = message.data else { return nil }
            self.init(request)
        case .generalCommandMessage(let message):
            guard let command = message.data else { return nil }
            self.init(command)
        case .playMessage(let message):
            guard let request = message.data else { return nil }
            self.init(request)
        default:
            return nil
        }
    }

    /// A `Playstate` message's command: pausing, playing, stopping, seeking (`SeekPositionTicks`), and
    /// moving to the next or previous item. Rewind and Fast Forward aren't taken.
    init?(_ request: PlaystateRequest) {
        switch request.command {
        case .pause: self = .pause
        case .unpause: self = .unpause
        case .playPause: self = .togglePlayPause
        case .stop: self = .stop
        case .seek:
            guard let ticks = request.seekPositionTicks, ticks >= 0 else { return nil }
            self = .seek(to: Duration(ticks: ticks))
        case .nextTrack: self = .next
        case .previousTrack: self = .previous
        case .rewind, .fastForward, nil: return nil
        }
    }

    /// A `GeneralCommand` message's command: one of `JellyfinServerClient.remoteCommands`, with its
    /// arguments, which Jellyfin sends as text. A message's header is the server's own ("Message from
    /// Server") when the sender gave none; it says how long to show for in milliseconds (`TimeoutMs`),
    /// if at all. Subtitles' stream -1 is none, as Jellyfin numbers them.
    init?(_ command: GeneralCommand) {
        let arguments = command.arguments ?? [:]
        func argument(_ name: String) -> String? {
            arguments.first { $0.key.caseInsensitiveCompare(name) == .orderedSame }?.value
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        switch command.name {
        case .displayMessage:
            guard let text = argument("Text"), !text.isEmpty else { return nil }
            let header = argument("Header").flatMap { $0.isEmpty ? nil : $0 }
            let timeout = argument("TimeoutMs").flatMap(Int.init).flatMap { $0 > 0 ? Duration.milliseconds($0) : nil }
            self = .showMessage(header: header, text: text, duration: timeout)
        case .setAudioStreamIndex:
            guard let index = argument("Index").flatMap(Int.init), index >= 0 else { return nil }
            self = .selectAudioTrack(index)
        case .setSubtitleStreamIndex:
            guard let index = argument("Index").flatMap(Int.init) else { return nil }
            self = .selectSubtitleTrack(index >= 0 ? index : nil)
        default:
            return nil
        }
    }

    /// A `Play` message's command, to play now: its items from `StartIndex` on, the first from
    /// `StartPositionTicks`. The server has already turned a show or a folder into what's in it, and
    /// shuffled what's to be shuffled. Adding to what plays next or last isn't taken, as there's nothing
    /// to add to yet.
    init?(_ request: PlayRequest) {
        switch request.playCommand {
        case .playNow, .playShuffle, .playInstantMix, nil: break
        case .playNext, .playLast: return nil
        }
        let itemIDs = Array((request.itemIDs ?? []).dropFirst(max(request.startIndex ?? 0, 0)))
        guard !itemIDs.isEmpty else { return nil }
        let position = request.startPositionTicks.flatMap { $0 > 0 ? Duration(ticks: $0) : nil }
        self = .play(itemIDs: itemIDs, startPosition: position)
    }
}
