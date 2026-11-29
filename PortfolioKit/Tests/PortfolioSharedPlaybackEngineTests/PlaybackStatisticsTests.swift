import Foundation
import PortfolioShared
import PortfolioSharedPlaybackEngine
import Testing

struct PlaybackStatisticsTests {
    typealias EnhancementLayer = PlaybackStatistics.Video.EnhancementLayer

    @Test func declaresTheStreamsBitrateForAStreamTheServerMakes() {
        let source = PlaybackSource(
            url: URL(string: "https://media.test/videos/1/master.m3u8")!,
            method: .transcode,
            version: MediaVersion(bitrate: 48_000_000),
            transcoding: PlaybackSource.Transcoding(reasons: [.bitrate], videoBitrate: 8_000_000, audioBitrate: 384_000)
        )

        #expect(PlaybackStatistics.Stream(source).declaredBitrate == 8_384_000)
    }

    @Test func declaresTheFilesBitrateForTheFileAsItIs() {
        let source = PlaybackSource(url: URL(string: "https://media.test/Videos/1/stream")!, version: MediaVersion(bitrate: 48_000_000))

        #expect(PlaybackStatistics.Stream(source).declaredBitrate == 48_000_000)
    }

    @Test func losesNothingComposedOrWithAMinimalLayerConverted() {
        #expect(EnhancementLayer(kind: .full, handling: .composed).losesNothing)
        #expect(EnhancementLayer(kind: .minimal, handling: .convertedToProfile81).losesNothing)
        #expect(!EnhancementLayer(kind: .full, handling: .convertedToProfile81).losesNothing)
        #expect(!EnhancementLayer(kind: .unknown, handling: .convertedToProfile81).losesNothing)
        #expect(!EnhancementLayer(kind: .minimal, handling: .baseLayerOnly).losesNothing)
    }
}
