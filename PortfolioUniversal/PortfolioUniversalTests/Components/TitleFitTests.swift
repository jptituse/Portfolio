import CoreGraphics
@testable import PortfolioUniversal
import Testing

struct TitleFitTests {
    /// Every character half its size wide.
    private static func width(of text: String) -> CGFloat {
        CGFloat(text.count) / 2
    }

    @Test func fillsTheWidthOnOneLine() {
        let fit = TitleFit("Alien", in: 1000, minimumSize: 34, maximumHeight: 1000, width: Self.width(of:))

        #expect(fit.lines == ["Alien"])
        #expect(fit.size == (1000 * TitleFit.Metrics.slack / 2.5).rounded(.down))
        #expect(!fit.wraps)
    }

    @Test func isNeverTallerThanItsRoom() {
        let fit = TitleFit("Alien", in: 1000, minimumSize: 34, maximumHeight: 120, width: Self.width(of:))

        #expect(fit.size == 100)
    }

    @Test func breaksATitleTooLongForOneLineWhereItsLinesAreMostEven() {
        let fit = TitleFit("The Lord of the Rings Collection", in: 400, minimumSize: 34, maximumHeight: 1000, width: Self.width(of:))

        #expect(fit.lines == ["The Lord of the", "Rings Collection"])
        #expect(fit.size == (400 * TitleFit.Metrics.slack / 8).rounded(.down))
        #expect(fit.text == "The Lord of the\nRings Collection")
    }

    @Test func wrapsATitleTooLongForTwoLinesAtItsSmallest() {
        let fit = TitleFit("Supercalifragilisticexpialidocious Collection", in: 200, minimumSize: 34, maximumHeight: 1000, width: Self.width(of:))

        #expect(fit.wraps)
        #expect(fit.size == 34)
        #expect(fit.lines == ["Supercalifragilisticexpialidocious Collection"])
    }
}
