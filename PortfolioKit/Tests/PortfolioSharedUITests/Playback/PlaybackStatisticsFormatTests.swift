import Foundation
import PortfolioShared
import PortfolioSharedPlaybackEngine
import Testing

@testable import PortfolioSharedUI

struct PlaybackStatisticsFormatTests {
    typealias Format = PlaybackStatisticsFormat
    typealias Layer = PlaybackStatistics.Video.EnhancementLayer

    @Test func saysBitratesInMegabitsToOneDecimal() {
        #expect(Format.bitrate(24_300_000) == "24.3 Mbps")
        #expect(Format.bitrate(66_540_000) == "66.5 Mbps")
        #expect(Format.bitrate(800_000) == "0.8 Mbps")
    }

    @Test func saysTheBufferInWholeSecondsAgainstItsTarget() {
        #expect(Format.buffer(ahead: .seconds(41.6), target: .seconds(60)) == "42 s of 60 s")
        #expect(Format.buffer(ahead: .seconds(12), target: nil) == "12 s")
    }

    @Test func saysFractionalRefreshRatesToThreeDecimals() {
        #expect(Format.refreshRate(23.976) == "23.976 Hz")
        #expect(Format.refreshRate(59.94) == "59.940 Hz")
        #expect(Format.refreshRate(60) == "60 Hz")
        #expect(Format.refreshRate(24.0001) == "24 Hz")
    }

    @Test func saysWhatBecameOfProfile7sEnhancementLayer() {
        #expect(Format.enhancementLayer(Layer(kind: .minimal, handling: .convertedToProfile81)) == "Profile 7 MEL → 8.1, nothing lost")
        #expect(Format.enhancementLayer(Layer(kind: .full, handling: .convertedToProfile81)) == "Profile 7 FEL → 8.1, enhancement layer dropped")
        #expect(Format.enhancementLayer(Layer(kind: .full, handling: .composed)) == "Profile 7 FEL, composed")
        #expect(Format.enhancementLayer(Layer(kind: .unknown, handling: .convertedToProfile81)) == "Profile 7 → 8.1")
        #expect(Format.enhancementLayer(Layer(kind: .full, handling: .baseLayerOnly)) == "Profile 7 FEL, base layer only")
    }

    @Test func namesOtherDolbyVisionByItsProfileAndLevel() {
        let video = PlaybackStatistics.Video(dynamicRange: .dolbyVision(profile: 8, level: 6, compatibility: 1, hasEnhancementLayer: false, fallback: .hdr10))

        #expect(Format.dolbyVision(video) == "Profile 8.1, Level 6")
        #expect(Format.dolbyVision(PlaybackStatistics.Video(dynamicRange: .hdr10)) == nil)
    }

    @Test func namesAStreamThatKeepsThePictureARemux() {
        let remux = PlaybackStatistics.Stream(method: .transcode, transcoding: PlaybackSource.Transcoding(reasons: [.container, .audioCodec]))
        let transcode = PlaybackStatistics.Stream(method: .transcode, transcoding: PlaybackSource.Transcoding(reasons: [.videoCodec, .audioChannels]))

        #expect(Format.playMethod(PlaybackStatistics.Stream(method: .directPlay)) == "Direct Play")
        #expect(Format.playMethod(remux) == "Remux")
        #expect(Format.playMethod(transcode) == "Transcode")
        #expect(Format.reasons([.audioChannels, .videoCodec]) == "Video codec, Audio channels")
        #expect(Format.reasons([]) == nil)
    }

    @Test func leavesOutRowsWhoseValuesArentKnown() {
        let statistics = PlaybackStatistics(stream: PlaybackStatistics.Stream(method: .directPlay))

        let rows = Format.streamRows(statistics)

        #expect(rows.map(\.label) == ["Play Method"])
        #expect(Format.videoRows(nil).isEmpty)
        #expect(Format.playbackRows(nil, display: nil).isEmpty)
    }

    @Test func describesTheStreamThePictureAndTheSound() {
        let statistics = PlaybackStatistics(
            stream: PlaybackStatistics.Stream(
                method: .transcode,
                transcoding: PlaybackSource.Transcoding(reasons: [.bitrate], container: "mp4", videoBitrate: 20_000_000, audioBitrate: 640_000)
            ),
            container: "mov,mp4,m4a,3gp,3g2,mj2",
            video: PlaybackStatistics.Video(
                codec: "hevc",
                profile: "Main 10",
                width: 3840,
                height: 2160,
                frameRate: 23.976,
                dynamicRange: .dolbyVision(profile: 7, level: 6, compatibility: 6, hasEnhancementLayer: true, fallback: .hdr10),
                displayedRange: .dolbyVision(profile: 8, level: 6, compatibility: 1, hasEnhancementLayer: false, fallback: nil),
                enhancementLayer: Layer(kind: .minimal, handling: .convertedToProfile81),
                decoder: "VideoToolbox HEVC (HW)"
            ),
            audio: PlaybackStatistics.Audio(codec: "truehd", channelLayout: "7.1", spatialAudio: .dolbyAtmos, delivery: .reencoded, shaping: .applied)
        )

        #expect(Format.streamRows(statistics).map(\.value) == ["Transcode", "Bitrate limit", "MP4", "20.6 Mbps"])
        #expect(Format.videoRows(statistics.video).map(\.value) == [
            "HEVC Main 10",
            "3840 × 2160 · 23.976 fps",
            "Dolby Vision",
            "Profile 7 MEL → 8.1, nothing lost",
            "VideoToolbox HEVC (HW)",
        ])
        #expect(Format.audioRows(statistics.audio).map(\.value) == ["Dolby TrueHD 7.1 · Dolby Atmos", "Decoded, re-encoded", "On", "Lost: reshaped"])
    }

    @Test func showsTheDynamicRangeTheTVShowsWhereItDiffers() {
        #expect(Format.dynamicRange(from: .hdr10, to: .sdr) == "HDR10 → SDR")
        #expect(Format.dynamicRange(from: .hdr10, to: .hdr10) == "HDR10")
    }

    @Test func describesHowPlaybackIsKeepingUpAndTheTVsMode() {
        let live = PlaybackStatistics.Live(
            bitrate: 31_200_000,
            receivedBitrate: 33_000_000,
            throughput: 210_400_000,
            bufferAhead: .seconds(42),
            bufferTarget: .seconds(60),
            droppedFrames: 3
        )
        let display = DisplayMode(refreshRate: 23.976, headroom: 4, matchesContent: true, isSwitching: true)

        let rows = Format.playbackRows(live, display: display)

        #expect(rows.map(\.label) == ["Media Bitrate", "Received", "Throughput", "Buffer", "Dropped Frames", "Display", "Match Content", "Mode Switch"])
        #expect(rows.map(\.value) == ["31.2 Mbps", "33.0 Mbps", "210.4 Mbps", "42 s of 60 s", "3", "23.976 Hz · HDR", "On", "Under way"])
    }

    @Test func namesTheCodecNotTheDecoder() {
        let audio = PlaybackStatistics.Audio(codec: "mp3float", channelLayout: "mono", delivery: .systemPlayer)

        #expect(Format.audioCodec(audio) == "MP3 Mono")
    }

    // MARK: Lossless

    typealias Audio = PlaybackStatistics.Audio

    func trueHD(atmos: Bool = false) -> MediaVersion.Audio {
        MediaVersion.Audio(title: "English - Dolby TrueHD", codec: "truehd", channelLayout: "7.1", spatialAudio: atmos ? .dolbyAtmos : nil)
    }

    func directPlay(_ fileAudio: MediaVersion.Audio) -> PlaybackStatistics.Stream {
        PlaybackStatistics.Stream(method: .directPlay, fileAudio: fileAudio)
    }

    @Test func saysLosslessSoundPassedThroughIsLossless() {
        let audio = Audio(codec: "truehd", delivery: .passthrough)

        #expect(Format.lossless(audio, stream: directPlay(trueHD())) == "Lossless, passed through")
        #expect(Format.lossless(Audio(codec: "truehd", spatialAudio: .dolbyAtmos, delivery: .passthrough), stream: directPlay(trueHD(atmos: true)))
            == "Lossless, passed through with its Atmos objects")
    }

    @Test func saysLosslessSoundDecodedToPCMIsLosslessAndWhetherItsObjectsWereRendered() {
        let flacBridge = Audio(codec: "truehd", delivery: .reencoded, pipeline: "TRUEHD → FLAC bridge")
        let rendered = Audio(codec: "truehd", delivery: .reencoded, pipeline: "TRUEHD Atmos → PCM 7.1.4")

        #expect(Format.lossless(Audio(codec: "flac", delivery: .decoded), stream: nil) == "Lossless, decoded to PCM")
        #expect(Format.lossless(flacBridge, stream: directPlay(trueHD(atmos: true))) == "Lossless (TrueHD → FLAC), only the bed plays")
        #expect(Format.lossless(rendered, stream: directPlay(trueHD(atmos: true))) == "Lossless, Atmos objects rendered for 7.1.4")
    }

    @Test func saysWhatLosesLosslessSound() {
        let apac = Audio(codec: "truehd", delivery: .reencoded, pipeline: "TRUEHD Atmos → APAC 7.1.4")
        let eac3 = Audio(codec: "truehd", delivery: .reencoded, pipeline: "TRUEHD → EAC3 bridge")
        let downmixed = Audio(codec: "truehd", delivery: .reencoded, pipeline: "TRUEHD → FLAC bridge (shaped)", shaping: .applied, shapedBy: [.downmixToStereo])
        let shaped = Audio(codec: "truehd", delivery: .reencoded, shaping: .applied, shapedBy: [.enhanceDialogue, .reduceLoudSounds])

        #expect(Format.lossless(apac, stream: directPlay(trueHD(atmos: true))) == "Lost: objects rendered to APAC 7.1.4, which is lossy")
        #expect(Format.lossless(eac3, stream: directPlay(trueHD())) == "Lost: TrueHD → E-AC-3 for compatibility")
        #expect(Format.lossless(downmixed, stream: directPlay(trueHD())) == "Lost: Downmix to Stereo reshapes it")
        #expect(Format.lossless(shaped, stream: directPlay(trueHD())) == "Lost: Enhance Dialogue and Reduce Loud Sounds reshape it")
    }

    @Test func saysWhatTheServerMakesOfLosslessSound() {
        let transcoding = PlaybackSource.Transcoding(reasons: [.videoCodec], audioCodecs: ["aac", "ac3", "eac3", "alac", "flac"])
        let fromTrueHD = PlaybackStatistics.Stream(method: .transcode, transcoding: transcoding, fileAudio: trueHD(atmos: true))
        let fromFLAC = PlaybackStatistics.Stream(method: .transcode, transcoding: transcoding, fileAudio: MediaVersion.Audio(title: "FLAC", codec: "flac"))

        #expect(Format.lossless(Audio(delivery: .systemPlayer), stream: fromTrueHD) == "Lost: the server transcodes it, TrueHD → AAC")
        #expect(Format.lossless(Audio(delivery: .systemPlayer), stream: fromFLAC) == "Lossless, the server copies it")
    }

    @Test func callsALossySourceLossy() {
        let eac3 = MediaVersion.Audio(title: "E-AC-3", codec: "eac3", spatialAudio: .dolbyAtmos)
        let dts = MediaVersion.Audio(title: "DTS", codec: "dts", profile: "DTS")
        let dtsMA = MediaVersion.Audio(title: "DTS-HD MA", codec: "dts", profile: "DTS-HD MA")

        #expect(Format.lossless(Audio(codec: "eac3", delivery: .passthrough), stream: directPlay(eac3)) == "Lossy source (E-AC-3 Atmos)")
        #expect(Format.lossless(Audio(codec: "dts", delivery: .reencoded, pipeline: "DTS → FLAC bridge"), stream: directPlay(dts)) == "Lossy source (DTS)")
        #expect(Format.lossless(Audio(codec: "dts", delivery: .reencoded, pipeline: "DTS → FLAC bridge"), stream: directPlay(dtsMA)) == "Lossless (DTS-HD MA → FLAC)")
    }

    /// AetherEngine's audio bridge, as it describes each: `.lossless` carries the decoded sound as FLAC,
    /// `.surroundCompat` as E-AC-3, as Portfolio leaves it.
    @Test func readsAetherEnginesAudioBridgeForDTSHDMA() {
        let dtsMA = MediaVersion.Audio(title: "DTS-HD MA 5.1", codec: "dts", profile: "DTS-HD MA", channelLayout: "5.1(side)")
        let flac = Audio(codec: "dts", profile: "DTS-HD MA", delivery: .reencoded, pipeline: "DTS → FLAC bridge")
        let eac3 = Audio(codec: "dts", profile: "DTS-HD MA", delivery: .reencoded, pipeline: "DTS → EAC3 bridge")

        #expect(Format.lossless(flac, stream: directPlay(dtsMA)) == "Lossless (DTS-HD MA → FLAC)")
        #expect(Format.lossless(eac3, stream: directPlay(dtsMA)) == "Lost: DTS-HD MA → E-AC-3 for compatibility")
        // The engine's own description, without the server's.
        #expect(Format.lossless(eac3, stream: nil) == "Lost: DTS-HD MA → E-AC-3 for compatibility")
    }

    @Test func namesTheFilesCodecNotTheEnginesDecoder() {
        #expect(Format.lossless(Audio(codec: "mp3float", delivery: .systemPlayer), stream: nil) == "Lossy source (MP3)")
    }

    @Test func saysNothingWhereItCantBeTold() {
        #expect(Format.lossless(Audio(codec: "truehd", delivery: .systemPlayer), stream: directPlay(trueHD())) == nil)
        #expect(Format.lossless(Audio(delivery: .passthrough), stream: nil) == nil)
    }

    @Test func namesContainersAsTheyreKnown() {
        #expect(Format.containerName("matroska,webm") == "MKV")
        #expect(Format.containerName("mpegts") == "MPEG-TS")
        #expect(Format.containerName(nil) == nil)
    }
}
