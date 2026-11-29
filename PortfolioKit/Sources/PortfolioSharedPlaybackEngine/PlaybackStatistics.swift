import PortfolioShared

/// What's playing and how, as the engine has it open: how the server sends it, the stream that arrived,
/// and its picture and sound on their way to the screen and the speakers. It follows the session as it
/// changes (another stream, a reopen at the playhead, a route the engine changes mid-play), not time:
/// how playback is keeping up is `Live`, apart from it, so what shows this isn't drawn again every
/// second. While the engine opens something again, the last values known stay, marked as updating.
public struct PlaybackStatistics: Hashable, Sendable {
    /// How the server sends what's open, as the source playing says: nil while nothing's open.
    public var stream: Stream?
    /// The container the engine opened, in its words, such as "matroska,webm": in a stream the server
    /// makes, the stream's. Nil where the system's player opens the stream itself.
    public var container: String?
    public var video: Video?
    public var audio: Audio?
    /// Whether the engine is opening what's playing again (another stream, or the same one at the
    /// playhead), so the container, picture and sound are the last known, until it's open.
    public var isUpdating: Bool

    public init(stream: Stream? = nil, container: String? = nil, video: Video? = nil, audio: Audio? = nil, isUpdating: Bool = false) {
        self.stream = stream
        self.container = container
        self.video = video
        self.audio = audio
        self.isUpdating = isUpdating
    }

    /// Nothing open.
    public static let none = PlaybackStatistics()

    /// How a server sends what's open.
    public struct Stream: Hashable, Sendable {
        public var method: PlaybackSource.Method
        /// Why the server makes a stream, and how fast: nil for the file as it is.
        public var transcoding: PlaybackSource.Transcoding?
        /// The file as it is on the server, if it says: in a stream it makes, what that was made from.
        public var file: MediaVersion?
        /// The file's audio track playing, as the server describes it, if it says.
        public var fileAudio: MediaVersion.Audio?

        public init(
            method: PlaybackSource.Method = .directPlay,
            transcoding: PlaybackSource.Transcoding? = nil,
            file: MediaVersion? = nil,
            fileAudio: MediaVersion.Audio? = nil
        ) {
            self.method = method
            self.transcoding = transcoding
            self.file = file
            self.fileAudio = fileAudio
        }

        /// As `source` says: the file's audio track playing is the one of the same name, else the one the
        /// file marks default, else its first.
        public init(_ source: PlaybackSource) {
            let audio = source.version?.audio ?? []
            let playing = source.playingAudioTrack.flatMap { track in audio.first { $0.title == track.title } }
            self.init(
                method: source.method,
                transcoding: source.transcoding,
                file: source.version,
                fileAudio: playing ?? audio.first(where: \.isDefault) ?? audio.first
            )
        }

        /// The bitrate the server says it sends, in bits per second: the most a stream it makes is sent
        /// at, picture and sound together, else the file's own, if it says. What actually arrives is
        /// `Live.receivedBitrate`, and the media's own bitrate as it plays `Live.bitrate`.
        public var declaredBitrate: Int? {
            if let transcoding, let video = transcoding.videoBitrate {
                return video + (transcoding.audioBitrate ?? 0)
            }
            return file?.bitrate
        }
    }

    /// The picture, as it arrives and as it reaches the screen.
    public struct Video: Hashable, Sendable {
        /// Such as "hevc", as it arrives.
        public var codec: String?
        /// The codec's profile, such as "Main 10".
        public var profile: String?
        public var width: Int?
        public var height: Int?
        /// Frames a second, as the stream says.
        public var frameRate: Double?
        /// Whether it's interlaced, if that's known.
        public var isInterlaced: Bool?
        public var bitDepth: Int?
        /// As the stream says, in bits per second.
        public var bitrate: Int?
        /// Its color primaries, such as "BT.2020".
        public var colorPrimaries: String?
        /// Its transfer function, such as "PQ" or "HLG".
        public var transfer: String?
        /// As it arrives. A Dolby Vision picture's level and fallback aren't known here.
        public var dynamicRange: MediaVersion.DynamicRange
        /// As the TV shows it: HDR on a TV without it shows as SDR.
        public var displayedRange: MediaVersion.DynamicRange
        /// What became of a Dolby Vision Profile 7 picture's enhancement layer, or nil for any other.
        public var enhancementLayer: EnhancementLayer?
        public var route: Route
        /// What decodes it, in the engine's words, such as "VideoToolbox HEVC (HW)".
        public var decoder: String?
        /// What deinterlaces it, in the engine's words, if anything does.
        public var deinterlacer: String?
        /// How it's made larger for the screen, if it is.
        public var upscaling: Upscaling?

        public init(
            codec: String? = nil,
            profile: String? = nil,
            width: Int? = nil,
            height: Int? = nil,
            frameRate: Double? = nil,
            isInterlaced: Bool? = nil,
            bitDepth: Int? = nil,
            bitrate: Int? = nil,
            colorPrimaries: String? = nil,
            transfer: String? = nil,
            dynamicRange: MediaVersion.DynamicRange = .sdr,
            displayedRange: MediaVersion.DynamicRange = .sdr,
            enhancementLayer: EnhancementLayer? = nil,
            route: Route = .repackaged,
            decoder: String? = nil,
            deinterlacer: String? = nil,
            upscaling: Upscaling? = nil
        ) {
            self.codec = codec
            self.profile = profile
            self.width = width
            self.height = height
            self.frameRate = frameRate
            self.isInterlaced = isInterlaced
            self.bitDepth = bitDepth
            self.bitrate = bitrate
            self.colorPrimaries = colorPrimaries
            self.transfer = transfer
            self.dynamicRange = dynamicRange
            self.displayedRange = displayedRange
            self.enhancementLayer = enhancementLayer
            self.route = route
            self.decoder = decoder
            self.deinterlacer = deinterlacer
            self.upscaling = upscaling
        }

        /// How the picture reaches the screen.
        public enum Route: Hashable, Sendable {
            /// The system's player opens the stream and plays it itself.
            case systemPlayer
            /// The engine reads the stream and hands it to the system's player, packaged as it plays.
            case repackaged
            /// The engine decodes the picture and draws it itself.
            case engine
        }

        /// A Dolby Vision Profile 7 picture's enhancement layer: what it is, and what became of it.
        public struct EnhancementLayer: Hashable, Sendable {
            public var kind: Kind
            public var handling: Handling

            public init(kind: Kind = .unknown, handling: Handling) {
                self.kind = kind
                self.handling = handling
            }

            /// What the layer holds.
            public enum Kind: Hashable, Sendable {
                /// A full enhancement layer (FEL): it changes the picture, and only composing it shows that.
                case full
                /// A minimal enhancement layer (MEL): it holds nothing, so the base layer and the Dolby
                /// Vision metadata are the picture.
                case minimal
                /// Not known yet, or not to be found out, as in a stream the server makes.
                case unknown
            }

            /// What became of the layer.
            public enum Handling: Hashable, Sendable {
                /// Composed with the base layer, as the picture was mastered.
                case composed
                /// Left out, the picture converted to single-layer Profile 8.1.
                case convertedToProfile81
                /// Left out, the base layer showing on its own, as on a TV without Dolby Vision.
                case baseLayerOnly
            }

            /// Whether the picture shows all the layer adds: composed, or a minimal layer, which adds
            /// nothing, converted to Profile 8.1.
            public var losesNothing: Bool {
                handling == .composed || (handling == .convertedToProfile81 && kind == .minimal)
            }
        }

        /// A picture made larger for the screen.
        public struct Upscaling: Hashable, Sendable {
            public var fromWidth: Int
            public var fromHeight: Int
            public var toWidth: Int
            public var toHeight: Int
            /// Whether machine learning adds detail as it does (super resolution), not only scaling.
            public var addsDetail: Bool
            /// Why it switched itself off, if it did: the picture then shows as decoded.
            public var stoppedBecause: String?

            public init(fromWidth: Int, fromHeight: Int, toWidth: Int, toHeight: Int, addsDetail: Bool, stoppedBecause: String? = nil) {
                self.fromWidth = fromWidth
                self.fromHeight = fromHeight
                self.toWidth = toWidth
                self.toHeight = toHeight
                self.addsDetail = addsDetail
                self.stoppedBecause = stoppedBecause
            }
        }
    }

    /// The audio track playing, as it arrives and as it reaches the speakers.
    public struct Audio: Hashable, Sendable {
        /// Such as "truehd".
        public var codec: String?
        /// The codec's profile, such as "Dolby TrueHD + Dolby Atmos".
        public var profile: String?
        public var channels: Int?
        /// Such as "7.1".
        public var channelLayout: String?
        /// In samples a second.
        public var sampleRate: Int?
        public var bitDepth: Int?
        /// In bits per second, if the stream says.
        public var bitrate: Int?
        public var spatialAudio: MediaVersion.SpatialAudio?
        /// As a language code.
        public var language: String?
        public var delivery: Delivery
        /// What carries it, in the engine's words, such as "Stream-copy (EAC3+JOC Atmos)".
        public var pipeline: String?
        /// Whether Reduce Loud Sounds, Enhance Dialogue or Downmix to Stereo shape it.
        public var shaping: Shaping
        /// What's asked to shape it, which shapes it while `shaping` is `applied`.
        public var shapedBy: [ShapingKind]

        public init(
            codec: String? = nil,
            profile: String? = nil,
            channels: Int? = nil,
            channelLayout: String? = nil,
            sampleRate: Int? = nil,
            bitDepth: Int? = nil,
            bitrate: Int? = nil,
            spatialAudio: MediaVersion.SpatialAudio? = nil,
            language: String? = nil,
            delivery: Delivery = .passthrough,
            pipeline: String? = nil,
            shaping: Shaping = .off,
            shapedBy: [ShapingKind] = []
        ) {
            self.codec = codec
            self.profile = profile
            self.channels = channels
            self.channelLayout = channelLayout
            self.sampleRate = sampleRate
            self.bitDepth = bitDepth
            self.bitrate = bitrate
            self.spatialAudio = spatialAudio
            self.language = language
            self.delivery = delivery
            self.pipeline = pipeline
            self.shaping = shaping
            self.shapedBy = shapedBy
        }

        /// How the sound reaches the speakers.
        public enum Delivery: Hashable, Sendable {
            /// As it was made, to the TV or receiver: Dolby Atmos and lossless audio stay as they are.
            case passthrough
            /// Decoded and made again, in a form the system plays: lossless for its channels, or with its
            /// objects rendered for the speakers while object audio is on.
            case reencoded
            /// Decoded by the engine, which plays it itself.
            case decoded
            /// The system's player decodes and plays it, as in a stream the server makes.
            case systemPlayer
            /// The stream has none.
            case none
            /// There's sound in the stream, but nothing could play it: the picture plays alone.
            case failed
        }

        /// What can shape the sound, as Settings and the player's menus ask.
        public enum ShapingKind: Hashable, Sendable, CaseIterable {
            case downmixToStereo
            case enhanceDialogue
            case reduceLoudSounds
        }

        /// Whether the sound is shaped as Settings and the player's menus ask.
        public enum Shaping: Hashable, Sendable {
            /// Nothing asks for it.
            case off
            case applied
            /// Asked for, but this stream can't have it, such as one whose sound the system's player owns.
            case unavailable
        }
    }

    /// How playback is keeping up, sampled about once a second: the last sample while the engine opens
    /// what's playing again. Each is nil where the engine can't measure it, never zero to mean that.
    public struct Live: Hashable, Sendable {
        /// The media's own bitrate over about the last 10 seconds of playback, in bits per second,
        /// measured from the packets played (a pause or a seek charges nothing). Nil where the system's
        /// player opens the stream itself: the engine has only the bitrate the stream declares there.
        public var bitrate: Int?
        /// The same, over everything played so far.
        public var averageBitrate: Int?
        /// What arrived over about the last 10 seconds, in bits per second, measured from the bytes
        /// read from the server over that time. Uneven over a few seconds, since the player fetches
        /// ahead and then waits for room, but over longer it's the bitrate the stream arrives at.
        public var receivedBitrate: Int?
        /// How fast the connection delivers while it's delivering, in bits per second: the room there is
        /// above the bitrate, not the bitrate.
        public var throughput: Int?
        /// How much is ready ahead of where playback is, to play without fetching more.
        public var bufferAhead: Duration?
        /// How far ahead the engine fills toward, about: nil where the system's player keeps its own
        /// buffer, or where the engine draws the picture and fills by bytes rather than time.
        public var bufferTarget: Duration?
        /// Whether the engine has filled toward `bufferTarget` and waits for playback to make room.
        public var isBufferFull: Bool?
        /// Bytes fetched that haven't been read yet.
        public var readAhead: Int?
        /// Frames that didn't show, for the whole session.
        public var droppedFrames: Int?
        /// Frames a second drawn, as measured: only where the engine draws the picture itself.
        public var frameRate: Double?
        /// How late frames have shown, added up for the session: only where the engine draws them.
        public var frameDelay: Duration?
        /// What the object audio renderer is doing, while it renders Dolby Atmos or DTS:X.
        public var objectAudio: ObjectAudio?

        public init(
            bitrate: Int? = nil,
            averageBitrate: Int? = nil,
            receivedBitrate: Int? = nil,
            throughput: Int? = nil,
            bufferAhead: Duration? = nil,
            bufferTarget: Duration? = nil,
            isBufferFull: Bool? = nil,
            readAhead: Int? = nil,
            droppedFrames: Int? = nil,
            frameRate: Double? = nil,
            frameDelay: Duration? = nil,
            objectAudio: ObjectAudio? = nil
        ) {
            self.bitrate = bitrate
            self.averageBitrate = averageBitrate
            self.receivedBitrate = receivedBitrate
            self.throughput = throughput
            self.bufferAhead = bufferAhead
            self.bufferTarget = bufferTarget
            self.isBufferFull = isBufferFull
            self.readAhead = readAhead
            self.droppedFrames = droppedFrames
            self.frameRate = frameRate
            self.frameDelay = frameDelay
            self.objectAudio = objectAudio
        }

        /// Dolby Atmos or DTS:X rendered for the speakers.
        public struct ObjectAudio: Hashable, Sendable {
            /// The speakers it's rendered for.
            public var layout: SpeakerLayout
            /// The sounds placed around the listener that the track has: its channels aren't among them.
            public var objects: Int
            /// The objects sounding now.
            public var activeObjects: Int
            /// The objects sounding now from above.
            public var elevatedObjects: Int
            /// Channels on height speakers: DTS:X carries its heights this way, so it can have no objects
            /// and still sound from above.
            public var heightChannels: Int

            public init(layout: SpeakerLayout, objects: Int, activeObjects: Int, elevatedObjects: Int, heightChannels: Int) {
                self.layout = layout
                self.objects = objects
                self.activeObjects = activeObjects
                self.elevatedObjects = elevatedObjects
                self.heightChannels = heightChannels
            }
        }
    }
}
