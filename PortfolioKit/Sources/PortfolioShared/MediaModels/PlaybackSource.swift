import Foundation

/// Where an item's media plays from: a URL, and the HTTP headers its server needs to send it, with the
/// version's audio and subtitle tracks and which of them are playing.
public struct PlaybackSource: Hashable, Sendable {
    /// How the server sends the media.
    public enum Method: Hashable, Sendable {
        /// The file as it is.
        case directPlay
        /// A stream the server makes from the file: at a lower bitrate, with other tracks, or in a form
        /// the player plays.
        case transcode
    }

    public let url: URL
    /// Sent with every request for the media, such as the server's sign-in header.
    public let httpHeaders: [String: String]
    /// Which of the item's versions it is, as its server names it, for reporting playback.
    public let versionID: String?
    /// The server's name for this playback, for reporting it.
    public let playSessionID: String?
    public let method: Method
    /// The version's audio tracks, in its order.
    public let audioTracks: [MediaTrack]
    /// The version's subtitle tracks, in its order.
    public let subtitleTracks: [MediaTrack]
    /// The audio track playing, or nil if there's none.
    public var audioTrack: MediaTrack.ID?
    /// The subtitles showing, or nil while they're off.
    public var subtitleTrack: MediaTrack.ID?
    /// The version's bitrate as it is, in bits per second, if known.
    public let bitrate: Int?
    /// The version as the file it is: its container, size and bitrate, and the picture, sound and
    /// subtitles in it, if the server says. In a stream the server makes, what it was made from.
    public let version: MediaVersion?
    /// How the server makes the stream, and why: nil for the file as it is.
    public let transcoding: Transcoding?

    public init(
        url: URL,
        httpHeaders: [String: String] = [:],
        versionID: String? = nil,
        playSessionID: String? = nil,
        method: Method = .directPlay,
        audioTracks: [MediaTrack] = [],
        subtitleTracks: [MediaTrack] = [],
        audioTrack: MediaTrack.ID? = nil,
        subtitleTrack: MediaTrack.ID? = nil,
        bitrate: Int? = nil,
        version: MediaVersion? = nil,
        transcoding: Transcoding? = nil
    ) {
        self.url = url
        self.httpHeaders = httpHeaders
        self.versionID = versionID
        self.playSessionID = playSessionID
        self.method = method
        self.audioTracks = audioTracks
        self.subtitleTracks = subtitleTracks
        self.audioTrack = audioTrack
        self.subtitleTrack = subtitleTrack
        self.bitrate = bitrate
        self.version = version
        self.transcoding = transcoding
    }

    /// The audio track playing.
    public var playingAudioTrack: MediaTrack? {
        audioTracks.first { $0.id == audioTrack }
    }

    /// The subtitles showing.
    public var showingSubtitleTrack: MediaTrack? {
        subtitleTracks.first { $0.id == subtitleTrack }
    }

    /// How a server makes a stream from a file, as it says: why it does, and how fast the stream is.
    public struct Transcoding: Hashable, Sendable {
        /// Why the server doesn't send the file as it is.
        public enum Reason: Hashable, Sendable {
            /// The file's format, which the player doesn't take.
            case container
            /// More bits a second than allowed: the quality chosen, or the server's limit for the user.
            case bitrate
            case videoCodec
            /// The video codec's profile, such as "Main 10".
            case videoProfile
            case videoLevel
            case videoResolution
            case videoBitDepth
            case videoFrameRate
            /// The picture's dynamic range, such as a kind of Dolby Vision.
            case videoDynamicRange
            /// Another of the picture's properties: its reference frames, shape, interlacing or rotation,
            /// or that it can't be told.
            case video
            case audioCodec
            case audioChannels
            /// Another of the sound's properties: its profile, sample rate, bit depth or bitrate, or that
            /// it can't be told.
            case audio
            /// Audio from a file of its own, or a second audio track, which only a stream carries.
            case audioTrack
            /// Subtitles the server draws into the picture.
            case subtitles
            /// Anything else, such as the file having failed to play as it is, or holding too many streams.
            case other

            /// Whether it can mean making the picture again, rather than passing it on as it is.
            public var concernsPicture: Bool {
                switch self {
                case .bitrate, .videoCodec, .videoProfile, .videoLevel, .videoResolution, .videoBitDepth,
                    .videoFrameRate, .videoDynamicRange, .video, .subtitles, .other:
                    true
                case .container, .audioCodec, .audioChannels, .audio, .audioTrack:
                    false
                }
            }
        }

        /// Why it makes a stream, as the server says.
        public let reasons: Set<Reason>
        /// The stream's container, such as "mp4", if the server says.
        public let container: String?
        /// The most the stream's picture is sent at, in bits per second, if the server says.
        public let videoBitrate: Int?
        /// The most the stream's sound is sent at, in bits per second, if the server says.
        public let audioBitrate: Int?
        /// The sound codecs the stream can carry, as the server's address lists them: it copies the file's
        /// sound if it's one of them, else makes it in the first.
        public let audioCodecs: [String]

        public init(
            reasons: Set<Reason> = [],
            container: String? = nil,
            videoBitrate: Int? = nil,
            audioBitrate: Int? = nil,
            audioCodecs: [String] = []
        ) {
            self.reasons = reasons
            self.container = container
            self.videoBitrate = videoBitrate
            self.audioBitrate = audioBitrate
            self.audioCodecs = audioCodecs
        }

        /// The codec the stream's sound is in, made from a file's sound in `fileCodec`: the file's own if the
        /// stream can carry it and nothing about the sound asks the server to make it again, else the first
        /// the stream can carry. Nil if the server doesn't list them.
        public func audioCodec(from fileCodec: String?) -> String? {
            guard let first = audioCodecs.first else { return nil }
            let concernsSound = reasons.contains { [.audioCodec, .audioChannels, .audio, .audioTrack].contains($0) }
            if let fileCodec, !concernsSound, audioCodecs.contains(fileCodec.lowercased()) { return fileCodec.lowercased() }
            return first
        }

        /// Whether the stream carries the file's picture as it is, in another container or with other
        /// sound (a remux): the server gave its reasons, and none of them is the picture's.
        public var keepsPicture: Bool {
            !reasons.isEmpty && !reasons.contains(where: \.concernsPicture)
        }
    }
}
