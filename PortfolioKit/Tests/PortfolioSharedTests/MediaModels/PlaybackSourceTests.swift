import PortfolioShared
import Testing

struct PlaybackSourceTests {
    @Test func keepsThePictureOnlyWhenNoReasonIsThePictures() {
        #expect(PlaybackSource.Transcoding(reasons: [.audioCodec, .audioChannels, .container]).keepsPicture)
        #expect(!PlaybackSource.Transcoding(reasons: [.audioCodec, .bitrate]).keepsPicture)
        // Drawn into the picture, subtitles make it again.
        #expect(!PlaybackSource.Transcoding(reasons: [.subtitles]).keepsPicture)
    }

    @Test func doesntSayAStreamKeepsThePictureWithoutReasons() {
        #expect(!PlaybackSource.Transcoding().keepsPicture)
    }
}
