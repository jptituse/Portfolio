import JellyfinAPI
import PortfolioShared
import Testing

@testable import PortfolioSharedJellyfinClient

struct PlaybackSourceMappingTests {
    @Test func readsTheServersReasonsHoweverTheyreListed() throws {
        let path = "/videos/1/master.m3u8?VideoBitrate=abc&transcodereasons=ContainerNotSupported,AudioIsExternal%2C%20SomethingNew"

        let transcoding = try #require(PlaybackSource.Transcoding(MediaSourceInfo(transcodingContainer: "ts", transcodingURL: path)))

        #expect(transcoding.reasons == [.container, .audioTrack, .other])
        #expect(transcoding.container == "ts")
        #expect(transcoding.videoBitrate == nil)
    }

    @Test func readsTheSoundCodecsTheStreamCarries() throws {
        let path = "/videos/1/master.m3u8?AudioCodec=aac,ac3,FLAC&TranscodeReasons=VideoCodecNotSupported"

        let transcoding = try #require(PlaybackSource.Transcoding(MediaSourceInfo(transcodingURL: path)))

        #expect(transcoding.audioCodecs == ["aac", "ac3", "flac"])
        // The file's sound copied where the stream carries it, else made in the first it carries.
        #expect(transcoding.audioCodec(from: "flac") == "flac")
        #expect(transcoding.audioCodec(from: "truehd") == "aac")
    }

    @Test func makesTheSoundAgainWhereTheServerSaysTheSoundIsWhy() {
        let transcoding = PlaybackSource.Transcoding(reasons: [.audioChannels], audioCodecs: ["aac", "flac"])

        #expect(transcoding.audioCodec(from: "flac") == "aac")
    }

    @Test func makesNoStreamWithoutAnAddressForOne() {
        #expect(PlaybackSource.Transcoding(MediaSourceInfo()) == nil)
    }

    @Test(arguments: [
        (TranscodeReason.containerBitrateExceedsLimit, PlaybackSource.Transcoding.Reason.bitrate),
        (.videoBitrateNotSupported, .bitrate),
        (.videoCodecTagNotSupported, .videoCodec),
        (.videoRangeTypeNotSupported, .videoDynamicRange),
        (.interlacedVideoNotSupported, .video),
        (.audioSampleRateNotSupported, .audio),
        (.secondaryAudioNotSupported, .audioTrack),
        (.subtitleCodecNotSupported, .subtitles),
        (.streamCountExceedsLimit, .other),
    ])
    func groupsTheServersReasons(_ reason: TranscodeReason, as expected: PlaybackSource.Transcoding.Reason) {
        #expect(PlaybackSource.Transcoding.Reason(reason) == expected)
    }
}
