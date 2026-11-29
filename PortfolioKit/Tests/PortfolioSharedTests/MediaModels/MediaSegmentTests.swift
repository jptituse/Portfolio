import Foundation
import PortfolioShared
import Testing

struct MediaSegmentTests {
    let intro = MediaSegment(kind: .intro, start: .seconds(60), end: .seconds(90))

    @Test func holdsPlaybackFromItsStartUntilItsEnd() {
        #expect(!intro.contains(.seconds(59.9)))
        #expect(intro.contains(.seconds(60)))
        #expect(intro.contains(.seconds(89.9)))
        #expect(!intro.contains(.seconds(90)))
    }

    @Test func skipButtonsSayWhatHappensAtEveryKindButTheCredits() {
        #expect(MediaSegmentKind.skipButtonKinds == [.intro, .recap, .preview, .commercial])
    }
}
