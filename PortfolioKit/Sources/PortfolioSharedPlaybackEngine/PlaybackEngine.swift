import Observation
import PortfolioShared
import SwiftUI

/// Plays one source at a time and shows its picture, whichever engine does it. Feature code drives
/// playback through this, so only the engine's own module knows which engine that is.
@MainActor
public protocol PlaybackEngine: AnyObject, Observable {
    /// What it's doing.
    var status: PlaybackStatus { get }
    /// Where playback is in the source.
    var currentTime: Duration { get }
    /// How long the source is: zero until it's known.
    var duration: Duration { get }
    /// The picture, filling the space it's given.
    var surface: AnyView { get }
    /// The subtitles showing, drawn where they go over the picture, filling the same space.
    var subtitles: AnyView { get }
    /// What's playing and how, following every change to it: `.none` while nothing's open.
    var statistics: PlaybackStatistics { get }
    /// How playback is keeping up, about once a second, or nil while nothing's open. It's apart from
    /// `statistics` so only what shows it is drawn again as it changes.
    var liveStatistics: PlaybackStatistics.Live? { get }
    /// How loud it plays, from silent (0) to as loud as the source is (1), in whatever it opens next too.
    var volume: Double { get set }
    /// Picture in Picture for its picture, where the platform and the engine have it, else nil.
    var pictureInPicture: PictureInPicture? { get }

    /// Opens `source`, in place of anything open before, ready to play from `position`, on the source's
    /// `audioTrack` with its `subtitleTrack` showing.
    ///
    /// - Throws: why it couldn't be opened; `CancellationError` if another load or `stop()` took its
    ///   place, or the task was cancelled.
    func load(_ source: PlaybackSource, startingAt position: Duration) async throws
    func play()
    func pause()
    func seek(to position: Duration) async
    /// Switches to `track`, one of the open source's audio tracks in the stream, playing on from where
    /// playback is.
    func selectAudioTrack(_ track: MediaTrack)
    /// Shows `track`, one of the open source's subtitle tracks in the stream or in a file of its own, or
    /// no subtitles.
    func selectSubtitleTrack(_ track: MediaTrack?)
    /// Narrows the audio's range, so loud scenes are quieter and quiet ones louder, from now on and in
    /// whatever opens next, or stops.
    func setReducesLoudSounds(_ reduces: Bool)
    /// Plays as `preferences` say from now on: in what's open, as soon as it can, and in whatever opens
    /// next. A stream the server makes has none of them to change, so it plays on as it is.
    func setPreferences(_ preferences: PlaybackPreferences)
    /// Ends the session and lets go of the source, its connections and the display mode it set.
    func stop()
}

extension PlaybackEngine {
    public var pictureInPicture: PictureInPicture? { nil }
}
