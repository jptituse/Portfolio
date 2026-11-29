import AetherEngine
import Foundation
import PortfolioShared
import PortfolioSharedPlaybackEngine
import Testing

@testable import PortfolioSharedAetherPlaybackEngine

struct AetherPlaybackEngineStatisticsTests {
    /// The file as it is, from the server.
    let file = PlaybackSource(
        url: URL(string: "https://media.test/Videos/1/stream?static=true")!,
        method: .directPlay,
        version: MediaVersion(container: "mkv", bitrate: 48_000_000)
    )

    /// A stream the server makes of it, at a lower bitrate.
    let stream = PlaybackSource(
        url: URL(string: "https://media.test/videos/1/master.m3u8")!,
        method: .transcode,
        version: MediaVersion(container: "mkv", bitrate: 48_000_000),
        transcoding: PlaybackSource.Transcoding(reasons: [.bitrate], container: "mp4", videoBitrate: 8_000_000, audioBitrate: 384_000)
    )

    /// A 4K HDR10 film with Dolby Atmos, open and played as it is.
    var film: AetherPlaybackEngine.StatisticsReadings {
        var readings = AetherPlaybackEngine.StatisticsReadings()
        readings.source = file
        readings.isSessionReady = true
        readings.container = "matroska,webm"
        readings.videoCodec = "hevc"
        readings.videoStreamFormat = VideoStreamFormat(
            pixelFormat: "yuv420p10le", bitDepth: 10, colorPrimaries: "bt2020", transfer: "smpte2084",
            matrix: "bt2020nc", range: "tv", profile: "Main 10"
        )
        readings.videoSize = (3840, 2160)
        readings.frameRate = 23.976
        readings.scan = .progressive
        readings.videoBitrate = 40_000_000
        readings.sourceFormat = .hdr10
        readings.displayedFormat = .hdr10
        readings.route = .loopback
        readings.videoDecoder = "VideoToolbox HEVC (HW)"
        readings.audioTrack = TrackInfo(
            id: 1, name: "English", codec: "eac3", language: "eng", channels: 6, bitrate: 768_000, isDefault: true,
            isAtmos: true, sampleRate: 48_000, channelLayout: "5.1(side)", profile: "Dolby Digital Plus + Dolby Atmos"
        )
        readings.audioDelivery = .streamCopy
        readings.audioDecoder = "Stream-copy (EAC3+JOC Atmos)"
        return readings
    }

    /// What the engine says as it starts opening something again: it clears its session first.
    var reopening: AetherPlaybackEngine.StatisticsReadings {
        var readings = AetherPlaybackEngine.StatisticsReadings()
        readings.source = file
        return readings
    }

    func made(_ readings: AetherPlaybackEngine.StatisticsReadings, after previous: PlaybackStatistics = .none) -> PlaybackStatistics {
        AetherPlaybackEngine.statistics(from: readings, following: previous)
    }

    @Test func describesThePictureAsItArrivesAndReachesTheScreen() throws {
        let statistics = made(film)

        #expect(statistics.container == "matroska,webm")
        let video = try #require(statistics.video)
        #expect(video.codec == "hevc")
        #expect(video.profile == "Main 10")
        #expect(video.width == 3840 && video.height == 2160)
        #expect(video.frameRate == 23.976)
        #expect(video.isInterlaced == false)
        #expect(video.bitDepth == 10)
        #expect(video.bitrate == 40_000_000)
        #expect(video.colorPrimaries == "BT.2020")
        #expect(video.transfer == "PQ (SMPTE ST 2084)")
        #expect(video.dynamicRange == .hdr10)
        #expect(video.displayedRange == .hdr10)
        #expect(video.enhancementLayer == nil)
        #expect(video.route == .repackaged)
        #expect(video.decoder == "VideoToolbox HEVC (HW)")
        #expect(video.upscaling == nil)
    }

    @Test func describesTheSoundAsItArrivesAndReachesTheSpeakers() throws {
        let audio = try #require(made(film).audio)

        #expect(audio.codec == "eac3")
        #expect(audio.profile == "Dolby Digital Plus + Dolby Atmos")
        #expect(audio.channels == 6)
        #expect(audio.channelLayout == "5.1(side)")
        #expect(audio.sampleRate == 48_000)
        #expect(audio.bitDepth == nil)
        #expect(audio.bitrate == 768_000)
        #expect(audio.spatialAudio == .dolbyAtmos)
        #expect(audio.language == "eng")
        #expect(audio.delivery == .passthrough)
        #expect(audio.pipeline == "Stream-copy (EAC3+JOC Atmos)")
        #expect(audio.shaping == .off)
    }

    @Test func describesNothingWhileNothingsOpen() {
        #expect(made(AetherPlaybackEngine.StatisticsReadings()) == .none)
    }

    @Test func hasNoPictureForSoundAlone() {
        var readings = film
        readings.route = .audio

        let statistics = made(readings)

        #expect(statistics.video == nil)
        #expect(statistics.audio != nil)
    }

    @Test func saysWhenTheresNoSoundOrItCouldntPlay() {
        var silent = film
        silent.audioDelivery = .noAudioInSource
        var dropped = film
        dropped.audioDelivery = .droppedNoPipeline

        #expect(made(silent).audio?.delivery == PlaybackStatistics.Audio.Delivery.none)
        #expect(made(dropped).audio?.delivery == .failed)
    }

    @Test(arguments: [
        (VideoRoute.remoteBypass, PlaybackStatistics.Video.Route.systemPlayer),
        (.loopback, .repackaged),
        (.software, .engine),
    ])
    func saysHowThePictureReachesTheScreen(_ route: VideoRoute, as expected: PlaybackStatistics.Video.Route) {
        #expect(AetherPlaybackEngine.route(for: route) == expected)
    }

    @Test(arguments: [
        (AudioDelivery.streamCopy, PlaybackStatistics.Audio.Delivery.passthrough),
        (.bridged, .reencoded),
        (.decoded, .decoded),
        (.playerManaged, .systemPlayer),
    ])
    func saysHowTheSoundReachesTheSpeakers(_ delivery: AudioDelivery, as expected: PlaybackStatistics.Audio.Delivery) {
        #expect(AetherPlaybackEngine.delivery(for: delivery) == expected)
    }

    // MARK: Dolby Vision

    @Test func showsAProfile7PictureConvertedTo81AsItGoesToTheTV() throws {
        var readings = film
        readings.sourceFormat = .dolbyVision
        readings.displayedFormat = .dolbyVision
        readings.dolbyVisionProfile = 7
        readings.dolbyVisionCompatibility = 6
        readings.dolbyVisionConversion = .profile7ToProfile81

        let video = try #require(made(readings).video)

        #expect(video.dynamicRange == .dolbyVision(profile: 7, level: nil, compatibility: 6, hasEnhancementLayer: true, fallback: nil))
        #expect(video.displayedRange == .dolbyVision(profile: 8, level: nil, compatibility: 1, hasEnhancementLayer: false, fallback: nil))
        #expect(video.enhancementLayer?.handling == .convertedToProfile81)
    }

    @Test func composesTheEnhancementLayerWhereProfile7ShowsAsItIs() throws {
        var readings = film
        readings.sourceFormat = .dolbyVision
        readings.displayedFormat = .dolbyVision
        readings.dolbyVisionProfile = 7
        readings.route = .software

        let video = try #require(made(readings).video)

        #expect(video.enhancementLayer?.handling == .composed)
        #expect(video.route == .engine)
    }

    @Test func showsTheBaseLayerAloneOnATVWithoutDolbyVision() {
        let layer = AetherPlaybackEngine.enhancementLayer(dolbyVisionProfile: 7, kind: .full, conversion: nil, displayed: .hdr10)

        #expect(layer == PlaybackStatistics.Video.EnhancementLayer(kind: .full, handling: .baseLayerOnly))
        #expect(AetherPlaybackEngine.enhancementLayer(dolbyVisionProfile: 8, kind: nil, conversion: nil, displayed: .dolbyVision) == nil)
    }

    @Test func tellsAMinimalLayerConvertedFromAFullOne() throws {
        var mel = film
        mel.sourceFormat = .dolbyVision
        mel.displayedFormat = .dolbyVision
        mel.dolbyVisionProfile = 7
        mel.dolbyVisionConversion = .profile7ToProfile81
        mel.enhancementLayerKind = .minimal
        var fel = mel
        fel.enhancementLayerKind = .full

        let minimal = try #require(made(mel).video?.enhancementLayer)
        let full = try #require(made(fel).video?.enhancementLayer)

        #expect(minimal == PlaybackStatistics.Video.EnhancementLayer(kind: .minimal, handling: .convertedToProfile81))
        #expect(minimal.losesNothing)
        #expect(full == PlaybackStatistics.Video.EnhancementLayer(kind: .full, handling: .convertedToProfile81))
        #expect(!full.losesNothing)
    }

    @Test func doesntKnowTheLayersKindUntilItsProbed() {
        let layer = AetherPlaybackEngine.enhancementLayer(dolbyVisionProfile: 7, kind: nil, conversion: .profile7ToProfile81, displayed: .dolbyVision)

        #expect(layer?.kind == .unknown)
    }

    @Test(arguments: [
        (DolbyVisionEnhancementLayer?.some(.fel), PlaybackStatistics.Video.EnhancementLayer.Kind.full),
        (.some(.mel), .minimal),
        (nil, .unknown),
    ])
    func readsTheProbesAnswer(_ layer: DolbyVisionEnhancementLayer?, as kind: PlaybackStatistics.Video.EnhancementLayer.Kind) {
        #expect(AetherPlaybackEngine.enhancementLayerKind(layer) == kind)
    }

    @Test func probesAFileOnceForEveryPlaySessionOfIt() {
        let first = PlaybackSource(url: URL(string: "https://media.test/Videos/1/stream?playSessionId=a")!, versionID: "v1")
        let again = PlaybackSource(url: URL(string: "https://media.test/Videos/1/stream?playSessionId=b")!, versionID: "v1")

        #expect(AetherPlaybackEngine.fileKey(for: first) == AetherPlaybackEngine.fileKey(for: again))
    }

    // MARK: Following the session

    @Test func describesTheStreamAsTheSourceOpenSays() throws {
        let stream = try #require(made(film).stream)

        #expect(stream.method == .directPlay)
        #expect(stream.transcoding == nil)
        #expect(stream.file?.container == "mkv")
        #expect(stream.file?.bitrate == 48_000_000)
    }

    @Test func keepsWhatItKnewWhileTheEngineOpensItAgain() {
        let before = made(film)

        let during = made(reopening, after: before)

        var held = before
        held.isUpdating = true
        #expect(during == held)
    }

    @Test func followsTheEnginesRouteAndFormatOnceItsOpenAgain() throws {
        // Converted to 8.1, as played without Settings' Dolby Vision FEL.
        var converted = film
        converted.sourceFormat = .dolbyVision
        converted.displayedFormat = .dolbyVision
        converted.dolbyVisionProfile = 7
        converted.dolbyVisionConversion = .profile7ToProfile81
        // Opened again with it on: composed on the engine's own decoder, its sound decoded.
        var composed = converted
        composed.dolbyVisionConversion = nil
        composed.route = .software
        composed.videoDecoder = "VideoToolbox HEVC (HW)"
        composed.audioDelivery = .decoded
        composed.audioDecoder = "libavcodec EAC3 -> CoreAudio"

        let before = made(converted)
        let during = made(reopening, after: before)
        let after = made(composed, after: during)

        #expect(during.video?.enhancementLayer?.handling == .convertedToProfile81)
        #expect(during.isUpdating)
        #expect(after.video?.enhancementLayer?.handling == .composed)
        #expect(after.video?.route == .engine)
        #expect(after.audio?.delivery == .decoded)
        #expect(after.audio?.pipeline == "libavcodec EAC3 -> CoreAudio")
        #expect(!after.isUpdating)
    }

    @Test func followsARouteTheEngineChangesMidPlay() {
        var bypassed = film
        bypassed.route = .remoteBypass
        var caught = film
        caught.route = .loopback
        caught.displayedFormat = .sdr

        let after = made(caught, after: made(bypassed))

        #expect(after.video?.route == .repackaged)
        #expect(after.video?.displayedRange == .sdr)
    }

    @Test func replacesTheStreamWithTheNextSourcesAtOnce() throws {
        let before = made(film)
        var opening = reopening
        opening.source = stream
        var open = film
        open.source = stream
        open.container = "hls,applehttp"
        open.route = .remoteBypass
        open.audioDelivery = .playerManaged

        let during = made(opening, after: before)
        let after = made(open, after: during)

        // The server's side straight away, the engine's as it was until the stream is open.
        #expect(during.stream?.method == .transcode)
        #expect(during.stream?.transcoding?.reasons == [.bitrate])
        #expect(during.stream?.transcoding?.videoBitrate == 8_000_000)
        #expect(during.container == "matroska,webm")
        #expect(during.isUpdating)
        #expect(after.stream == PlaybackStatistics.Stream(stream))
        #expect(after.container == "hls,applehttp")
        #expect(after.video?.route == .systemPlayer)
        #expect(after.audio?.delivery == .systemPlayer)
        #expect(!after.isUpdating)
    }

    @Test func stopsUpdatingWhenOpeningFails() {
        var failed = reopening
        failed.hasFailed = true

        let statistics = made(failed, after: made(film))

        #expect(!statistics.isUpdating)
        #expect(statistics.video != nil)
    }

    @Test func describesNothingOnceStopped() {
        #expect(made(AetherPlaybackEngine.StatisticsReadings(), after: made(film)) == .none)
    }

    // MARK: Live

    var telemetry: LiveTelemetry {
        LiveTelemetry(
            instantBitrateMbps: 38.5, averageBitrateMbps: 41.25, audioBridgeBitrateMbps: nil,
            objectAudio: ObjectAudioActivity(layout: .l714, objects: 14, activeObjects: 9, elevatedObjects: 3, heightChannels: 0),
            observedFps: nil, droppedFrameCount: 2, forwardBufferSeconds: 12, readerWindowAheadBytes: 8_000_000,
            cachedBytes: nil, networkThroughputMbps: 310, networkTransferredBytes: 1_000_000, avSyncGapMs: nil,
            producerRestartCount: 0, muxedBytesLifetime: 0, serverBytesSentLifetime: 0, serverRequestCount: 0,
            demuxerBytesFetched: 0, audioBridgeLiveBytes: 0, rssMb: 0
        )
    }

    /// The engine's segment cache, filling `segments` ahead.
    func cache(segments: Int, isFull: Bool = false) -> SessionCacheStatus {
        SessionCacheStatus(
            route: .loopbackFMP4, capability: .active, requestedBudgetBytes: nil, volumeSafetyLimitBytes: nil,
            baseEffectiveBudgetBytes: 0, playbackSafeFloorBytes: 0, effectiveBudgetBytes: 0, currentResidentBytes: 0,
            currentForwardBytes: 0, forwardWindowSegments: segments, backwardWindowSegments: 2, producerParked: isFull,
            evictionCount: 0, hardWindowFloorExceeded: false, cleanupReason: nil, cleanupResult: .notRun, lastFailure: nil
        )
    }

    /// Played as it is, packaged for the system's player.
    var repackaged: AetherPlaybackEngine.LiveReadings {
        AetherPlaybackEngine.LiveReadings(telemetry: telemetry, route: .loopback, bufferAhead: .seconds(45), cache: cache(segments: 15), receivedBitrate: 52_000_000)
    }

    func live(_ readings: AetherPlaybackEngine.LiveReadings, after previous: PlaybackStatistics.Live? = nil, isOpen: Bool = true) -> PlaybackStatistics.Live? {
        AetherPlaybackEngine.liveStatistics(from: readings, following: previous, isOpen: isOpen)
    }

    @Test func turnsTheEnginesTelemetryIntoBitsAndSeconds() throws {
        let live = try #require(live(repackaged))

        // What's played, what arrives, and how fast the connection is, apart.
        #expect(live.bitrate == 38_500_000)
        #expect(live.averageBitrate == 41_250_000)
        #expect(live.receivedBitrate == 52_000_000)
        #expect(live.throughput == 310_000_000)
        #expect(live.readAhead == 8_000_000)
        #expect(live.droppedFrames == 2)
        #expect(live.frameRate == nil)
        #expect(live.objectAudio == PlaybackStatistics.Live.ObjectAudio(layout: .l714, objects: 14, activeObjects: 9, elevatedObjects: 3, heightChannels: 0))
    }

    @Test func fillsTheBufferTowardTheEnginesWindow() throws {
        var full = repackaged
        full.cache = cache(segments: 15, isFull: true)

        let filling = try #require(live(repackaged))
        let filled = try #require(live(full))

        // How far ahead the engine has it, past what the system's player holds, of about 60 s.
        #expect(filling.bufferAhead == .seconds(45))
        #expect(filling.bufferTarget == .seconds(60))
        #expect(filling.isBufferFull == false)
        #expect(filled.isBufferFull == true)
    }

    @Test func hasNoBufferWindowWhereTheSystemsPlayerKeepsItsOwn() throws {
        var bypassed = repackaged
        bypassed.route = .remoteBypass
        bypassed.bufferAhead = nil
        bypassed.cache = .nativeRemoteHLS(requestedBudgetBytes: nil)

        let live = try #require(live(bypassed))

        // What the system's player holds.
        #expect(live.bufferAhead == .seconds(12))
        #expect(live.bufferTarget == nil)
        #expect(live.isBufferFull == nil)
    }

    @Test func leavesOutTheDeclaredBitrateWhereTheSystemsPlayerOpensTheStream() throws {
        var bypassed = repackaged
        bypassed.route = .remoteBypass

        let live = try #require(live(bypassed))

        #expect(live.bitrate == nil)
        #expect(live.averageBitrate == nil)
        #expect(live.receivedBitrate == 52_000_000)
    }

    @Test func countsTheBytesWhoeverReadsThem() {
        let readByEngine = LiveTelemetry(
            instantBitrateMbps: nil, averageBitrateMbps: nil, audioBridgeBitrateMbps: nil, observedFps: nil,
            droppedFrameCount: nil, forwardBufferSeconds: nil, cachedBytes: nil, networkThroughputMbps: nil,
            networkTransferredBytes: 1_000, avSyncGapMs: nil, producerRestartCount: 0, muxedBytesLifetime: 0,
            serverBytesSentLifetime: 0, serverRequestCount: 0, demuxerBytesFetched: 9_000, audioBridgeLiveBytes: 0, rssMb: 0
        )

        #expect(AetherPlaybackEngine.bytesReceived(from: readByEngine, on: .loopback) == 9_000)
        #expect(AetherPlaybackEngine.bytesReceived(from: readByEngine, on: .software) == 9_000)
        #expect(AetherPlaybackEngine.bytesReceived(from: readByEngine, on: .remoteBypass) == 1_000)
        #expect(AetherPlaybackEngine.bytesReceived(from: readByEngine, on: .none) == nil)
    }

    @Test func keepsTheLastSampleWhileTheEngineOpensItAgain() {
        let last = live(repackaged)

        #expect(live(AetherPlaybackEngine.LiveReadings(), after: last) == last)
        #expect(live(AetherPlaybackEngine.LiveReadings()) == nil)
    }

    @Test func hasNoLiveStatisticsOnceStopped() {
        #expect(live(repackaged, after: live(repackaged), isOpen: false) == nil)
    }
}
