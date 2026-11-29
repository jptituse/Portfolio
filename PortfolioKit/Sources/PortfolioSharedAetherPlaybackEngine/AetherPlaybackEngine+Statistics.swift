import AetherEngine
import Combine
import Foundation
import PortfolioShared
import PortfolioSharedPlaybackEngine

extension AetherPlaybackEngine {
    /// What AetherEngine says of the session, which `statistics` is made from, with the source open.
    struct StatisticsReadings {
        /// What's open, or nil once stopped.
        var source: PlaybackSource?
        /// Whether the engine's session for `source` is open and ready: not while it opens it, nor while
        /// it opens it again at the playhead, nor while the app's in the background.
        var isSessionReady = false
        var hasFailed = false
        var container: String?
        var videoCodec: String?
        var videoStreamFormat: VideoStreamFormat?
        var decodedVideoFormat: DecodedVideoFormat?
        /// From probing the source as it opened: the engine publishes no size of its own.
        var videoSize: (width: Int, height: Int)?
        var frameRate: Double?
        var scan: VideoScan = .unknown
        var videoBitrate: Int64 = 0
        var sourceFormat: VideoFormat = .sdr
        var displayedFormat: VideoFormat = .sdr
        var dolbyVisionProfile: Int?
        var dolbyVisionCompatibility: Int?
        var dolbyVisionConversion: DolbyVisionConversion?
        /// What a Profile 7 file's enhancement layer holds, once probed: the engine publishes nothing of it.
        var enhancementLayerKind: PlaybackStatistics.Video.EnhancementLayer.Kind?
        var route: VideoRoute = .none
        var videoDecoder: String?
        var upscaling: PlaybackStatistics.Video.Upscaling?
        var audioTrack: TrackInfo?
        var audioDelivery: AudioDelivery = .none
        var audioDecoder: String?
        var audioShaping: AudioShapingState = .off
        /// What's asked to shape the sound, from this device's settings and Reduce Loud Sounds.
        var requestedShaping: [PlaybackStatistics.Audio.ShapingKind] = []
    }

    /// What AetherEngine says, once a second, of how playback is keeping up, which `liveStatistics` is
    /// made from.
    struct LiveReadings {
        var telemetry: LiveTelemetry?
        var route: VideoRoute = .none
        /// How far past the playhead the engine has the media.
        var bufferAhead: Duration?
        /// The engine's segment cache, where it fills one.
        var cache = SessionCacheStatus.inactive
        /// Measured from `bytesReceived(from:on:)` over time.
        var receivedBitrate: Int?
    }

    /// Something `StatisticsReadings` reads having changed. The engine publishes each as it's about to
    /// change, so what it says is read once the change has landed, in the task that hears this.
    static func statisticsChanges(of engine: AetherEngine) -> AnyPublisher<Void, Never> {
        let changes: [AnyPublisher<Void, Never>] = [
            engine.$isSessionReady.map(Self.changed).eraseToAnyPublisher(),
            engine.$playbackPhase.map(Self.changed).eraseToAnyPublisher(),
            engine.$sourceContainerFormat.map(Self.changed).eraseToAnyPublisher(),
            engine.$sourceVideoCodecName.map(Self.changed).eraseToAnyPublisher(),
            engine.$sourceVideoStreamFormat.map(Self.changed).eraseToAnyPublisher(),
            engine.$decodedVideoFormat.map(Self.changed).eraseToAnyPublisher(),
            engine.$sourceVideoFrameRate.map(Self.changed).eraseToAnyPublisher(),
            engine.$sourceVideoScan.map(Self.changed).eraseToAnyPublisher(),
            engine.$sourceVideoBitrate.map(Self.changed).eraseToAnyPublisher(),
            engine.$sourceVideoFormat.map(Self.changed).eraseToAnyPublisher(),
            engine.$videoFormat.map(Self.changed).eraseToAnyPublisher(),
            engine.$sourceDVProfile.map(Self.changed).eraseToAnyPublisher(),
            engine.$dolbyVisionConversion.map(Self.changed).eraseToAnyPublisher(),
            engine.$videoRoute.map(Self.changed).eraseToAnyPublisher(),
            engine.$activeVideoDecoder.map(Self.changed).eraseToAnyPublisher(),
            engine.$activeUpscale.map(Self.changed).eraseToAnyPublisher(),
            engine.$audioTracks.map(Self.changed).eraseToAnyPublisher(),
            engine.$activeAudioTrackIndex.map(Self.changed).eraseToAnyPublisher(),
            engine.$audioDelivery.map(Self.changed).eraseToAnyPublisher(),
            engine.$activeAudioDecoder.map(Self.changed).eraseToAnyPublisher(),
            engine.$audioShapingState.map(Self.changed).eraseToAnyPublisher(),
        ]
        return Publishers.MergeMany(changes).eraseToAnyPublisher()
    }

    /// That a published value changed, whatever it is. Nonisolated, as a publisher calls it wherever it
    /// is: written as a closure here, it took the main actor's isolation, and a publisher handing its
    /// current value over as the async sequence first asked for it, off the main thread, trapped.
    private nonisolated static func changed<Value>(_: Value) {}

    /// The statistics `readings` make after `previous`: the stream as the source open now says, and the
    /// rest as the engine's session does, with no picture for sound alone. While the session isn't ready,
    /// as the engine opens the source or opens it again at the playhead (another audio track, Reduce Loud
    /// Sounds, other playback settings, back from the background), the rest stays as it was last known,
    /// marked as updating unless it failed: the engine clears all of it as it starts again.
    nonisolated static func statistics(from readings: StatisticsReadings, following previous: PlaybackStatistics) -> PlaybackStatistics {
        guard let source = readings.source else { return .none }
        let stream = PlaybackStatistics.Stream(source)
        guard readings.isSessionReady else {
            var held = previous
            held.stream = stream
            held.isUpdating = !readings.hasFailed
            return held
        }
        return PlaybackStatistics(
            stream: stream,
            container: readings.container,
            video: route(for: readings.route).map { route in video(from: readings, on: route) },
            audio: delivery(for: readings.audioDelivery).map { delivery in audio(from: readings, delivered: delivery) }
        )
    }

    private nonisolated static func video(from readings: StatisticsReadings, on route: PlaybackStatistics.Video.Route) -> PlaybackStatistics.Video {
        let format = readings.videoStreamFormat
        let profile = readings.dolbyVisionProfile
        let converted = readings.dolbyVisionConversion == .profile7ToProfile81
        return PlaybackStatistics.Video(
            codec: readings.videoCodec,
            profile: format?.profile,
            width: readings.videoSize?.width,
            height: readings.videoSize?.height,
            frameRate: readings.frameRate,
            isInterlaced: readings.scan == .unknown ? nil : readings.scan.isInterlaced,
            bitDepth: format?.bitDepth,
            bitrate: readings.videoBitrate > 0 ? Int(readings.videoBitrate) : nil,
            colorPrimaries: format?.colorPrimariesLabel,
            transfer: format?.transferLabel,
            dynamicRange: dynamicRange(readings.sourceFormat, dolbyVisionProfile: profile, compatibility: readings.dolbyVisionCompatibility),
            // Converted, it's Profile 8.1 on its way to the TV.
            displayedRange: dynamicRange(
                readings.displayedFormat,
                dolbyVisionProfile: converted ? 8 : profile,
                compatibility: converted ? 1 : readings.dolbyVisionCompatibility
            ),
            enhancementLayer: enhancementLayer(
                dolbyVisionProfile: profile,
                kind: readings.enhancementLayerKind,
                conversion: readings.dolbyVisionConversion,
                displayed: readings.displayedFormat
            ),
            route: route,
            decoder: readings.videoDecoder,
            deinterlacer: readings.decodedVideoFormat?.deinterlace?.filter,
            upscaling: readings.upscaling
        )
    }

    private nonisolated static func audio(from readings: StatisticsReadings, delivered delivery: PlaybackStatistics.Audio.Delivery) -> PlaybackStatistics.Audio {
        let track = readings.audioTrack
        let spatialAudio: MediaVersion.SpatialAudio? = if track?.isAtmos == true {
            .dolbyAtmos
        } else if track?.isDTSX == true {
            .dtsX
        } else {
            nil
        }
        return PlaybackStatistics.Audio(
            codec: track?.codec,
            profile: track?.profile,
            // The engine says zero for what it doesn't know.
            channels: track.flatMap { $0.channels > 0 ? $0.channels : nil },
            channelLayout: track?.channelLayout,
            sampleRate: track.flatMap { $0.sampleRate > 0 ? $0.sampleRate : nil },
            bitDepth: track.flatMap { $0.bitsPerSample > 0 ? $0.bitsPerSample : nil },
            bitrate: track.flatMap { $0.bitrate > 0 ? Int($0.bitrate) : nil },
            spatialAudio: spatialAudio,
            language: track?.language,
            delivery: delivery,
            pipeline: readings.audioDecoder,
            shaping: shaping(for: readings.audioShaping),
            shapedBy: readings.requestedShaping
        )
    }

    /// What `preferences` and Reduce Loud Sounds ask to shape the sound with.
    nonisolated static func requestedShaping(_ preferences: PlaybackPreferences, reducesLoudSounds: Bool) -> [PlaybackStatistics.Audio.ShapingKind] {
        var kinds: [PlaybackStatistics.Audio.ShapingKind] = []
        if preferences.downmixesToStereo { kinds.append(.downmixToStereo) }
        if preferences.enhancesDialogue { kinds.append(.enhanceDialogue) }
        if reducesLoudSounds { kinds.append(.reduceLoudSounds) }
        return kinds
    }

    /// `format` as a `MediaVersion` names it: Dolby Vision with `dolbyVisionProfile` and its base
    /// layer's `compatibility`, and an enhancement layer for Profile 7, which always has one.
    nonisolated static func dynamicRange(_ format: VideoFormat, dolbyVisionProfile: Int?, compatibility: Int?) -> MediaVersion.DynamicRange {
        switch format {
        case .sdr: .sdr
        case .hdr10: .hdr10
        case .hdr10Plus: .hdr10Plus
        case .hlg: .hlg
        case .dolbyVision:
            .dolbyVision(profile: dolbyVisionProfile, level: nil, compatibility: compatibility, hasEnhancementLayer: dolbyVisionProfile == 7, fallback: nil)
        }
    }

    /// A Profile 7 picture's enhancement layer: of `kind`, if it's known, and converted to Profile 8.1 if
    /// the engine says so; otherwise composed with its base layer if it shows as Dolby Vision, which only
    /// the dual-layer route (Settings' Dolby Vision FEL) does with it, else its base layer alone.
    nonisolated static func enhancementLayer(
        dolbyVisionProfile: Int?,
        kind: PlaybackStatistics.Video.EnhancementLayer.Kind?,
        conversion: DolbyVisionConversion?,
        displayed: VideoFormat
    ) -> PlaybackStatistics.Video.EnhancementLayer? {
        guard dolbyVisionProfile == 7 else { return nil }
        let handling: PlaybackStatistics.Video.EnhancementLayer.Handling = if conversion == .profile7ToProfile81 {
            .convertedToProfile81
        } else if displayed == .dolbyVision {
            .composed
        } else {
            .baseLayerOnly
        }
        return PlaybackStatistics.Video.EnhancementLayer(kind: kind ?? .unknown, handling: handling)
    }

    /// What AetherEngine's `layer` probe found.
    nonisolated static func enhancementLayerKind(_ layer: DolbyVisionEnhancementLayer?) -> PlaybackStatistics.Video.EnhancementLayer.Kind {
        switch layer {
        case .fel: .full
        case .mel: .minimal
        case nil: .unknown
        }
    }

    /// Which file `source` plays, so a file's enhancement layer is probed once however often it's opened:
    /// its version, the same for every play session.
    nonisolated static func fileKey(for source: PlaybackSource) -> String {
        source.versionID ?? source.url.absoluteString
    }

    /// How the picture reaches the screen on `route`, or nil if there's no picture.
    nonisolated static func route(for route: VideoRoute) -> PlaybackStatistics.Video.Route? {
        switch route {
        case .remoteBypass: .systemPlayer
        case .loopback: .repackaged
        case .software: .engine
        case .none, .audio: nil
        }
    }

    /// How the sound reaches the speakers as `delivery` says, or nil while nothing's open.
    nonisolated static func delivery(for delivery: AudioDelivery) -> PlaybackStatistics.Audio.Delivery? {
        switch delivery {
        case .none: nil
        case .noAudioInSource: PlaybackStatistics.Audio.Delivery.none
        case .streamCopy: .passthrough
        case .bridged: .reencoded
        case .decoded: .decoded
        case .droppedNoPipeline: .failed
        case .playerManaged: .systemPlayer
        }
    }

    nonisolated static func shaping(for state: AudioShapingState) -> PlaybackStatistics.Audio.Shaping {
        switch state {
        case .off: .off
        case .applied: .applied
        case .unavailable: .unavailable
        }
    }

    /// How playback is keeping up, as `readings` say: AetherEngine's telemetry, the bitrate arriving as
    /// measured, and how far ahead it has the media (else what the system's player holds, if that's
    /// known) toward the window its segment cache fills, where it fills one. While something's open
    /// (`isOpen`) without telemetry, as the engine opens it again, the last sample, `previous`, stays;
    /// once stopped, there's none.
    ///
    /// The engine's bitrates are of the media played: where the system's player opens the stream itself
    /// it has only the stream's declared bitrate, which is left out, since the source declares it too.
    nonisolated static func liveStatistics(
        from readings: LiveReadings,
        following previous: PlaybackStatistics.Live?,
        isOpen: Bool
    ) -> PlaybackStatistics.Live? {
        guard isOpen else { return nil }
        guard let telemetry = readings.telemetry else { return previous }
        func bitsPerSecond(_ megabits: Double?) -> Int? {
            megabits.map { Int(($0 * 1_000_000).rounded()) }
        }
        let measuresPlayed = readings.route != .remoteBypass
        let cache = readings.cache
        let fillsWindow = cache.route == .loopbackFMP4 && cache.forwardWindowSegments > 0
        return PlaybackStatistics.Live(
            bitrate: measuresPlayed ? bitsPerSecond(telemetry.instantBitrateMbps) : nil,
            averageBitrate: measuresPlayed ? bitsPerSecond(telemetry.averageBitrateMbps) : nil,
            receivedBitrate: readings.receivedBitrate,
            throughput: bitsPerSecond(telemetry.networkThroughputMbps),
            bufferAhead: readings.bufferAhead ?? telemetry.forwardBufferSeconds.map(Duration.seconds),
            bufferTarget: fillsWindow ? segmentLength * cache.forwardWindowSegments : nil,
            isBufferFull: fillsWindow ? cache.producerParked : nil,
            readAhead: telemetry.readerWindowAheadBytes,
            droppedFrames: telemetry.droppedFrameCount,
            frameRate: telemetry.observedFps,
            frameDelay: telemetry.accumulatedFrameDelaySeconds.map(Duration.seconds),
            objectAudio: telemetry.objectAudio.flatMap(objectAudio)
        )
    }

    /// How long each of the segments AetherEngine packages a stream in for the system's player is, about:
    /// it cuts them at keyframes, near this (`LoadOptions.forwardBufferSegments`).
    nonisolated static let segmentLength = Duration.seconds(4)

    /// The bytes read from the server so far in `telemetry`'s session: the engine's own reads where it
    /// opens the stream, else the system player's.
    nonisolated static func bytesReceived(from telemetry: LiveTelemetry, on route: VideoRoute) -> Int64? {
        switch route {
        case .remoteBypass: telemetry.networkTransferredBytes
        case .loopback, .software, .audio: telemetry.demuxerBytesFetched
        case .none: nil
        }
    }

    /// The renderer's `activity`, or nil for speakers there's no setting for.
    nonisolated static func objectAudio(_ activity: ObjectAudioActivity) -> PlaybackStatistics.Live.ObjectAudio? {
        guard let layout = SpeakerLayout(rawValue: activity.layout.rawValue) else { return nil }
        return PlaybackStatistics.Live.ObjectAudio(
            layout: layout,
            objects: activity.objects,
            activeObjects: activity.activeObjects,
            elevatedObjects: activity.elevatedObjects,
            heightChannels: activity.heightChannels
        )
    }
}

extension PlaybackStatistics.Video.Upscaling {
    init(_ status: UpscaleStatus) {
        self.init(
            fromWidth: Int(status.sourceSize.width),
            fromHeight: Int(status.sourceSize.height),
            toWidth: Int(status.targetSize.width),
            toHeight: Int(status.targetSize.height),
            addsDetail: status.mlScale != nil,
            stoppedBecause: status.disabledReason
        )
    }
}
