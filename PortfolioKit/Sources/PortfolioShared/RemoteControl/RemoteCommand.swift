import Foundation

/// What another app, or the server's own dashboard, asks this app to do, as its server hands it on:
/// control what's playing, show a message, or play something.
public enum RemoteCommand: Hashable, Sendable {
    /// Pause what's playing.
    case pause
    /// Play what's paused.
    case unpause
    /// Pause what's playing, or play what's paused.
    case togglePlayPause
    /// Stop playing, and close the player.
    case stop
    /// Move playback to a position in the media.
    case seek(to: Duration)
    /// Play what comes after what's playing, such as a show's next episode.
    case next
    /// Play what comes before it.
    case previous
    /// Play this audio track of what's playing, as the server numbers the version's streams.
    case selectAudioTrack(MediaTrack.ID)
    /// Show these subtitles, as the server numbers the version's streams, or none for nil.
    case selectSubtitleTrack(MediaTrack.ID?)
    /// Show a message over whatever's on screen for a while: for as long as the sender says, if it does.
    case showMessage(header: String?, text: String, duration: Duration?)
    /// Play the first of these items, from a position if the sender gives one, in place of whatever's
    /// playing.
    case play(itemIDs: [MediaItem.ID], startPosition: Duration?)
}
