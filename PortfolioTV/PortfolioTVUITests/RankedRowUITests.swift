import XCTest

/// A ranking's row, drawn as Home's Top 10s are, with the Siri Remote. The sample session's server
/// doesn't exist, so the app shows the sample row on Home, then a sample ranking of the same movies.
final class RankedRowUITests: PortfolioUITestCase {
    override var launchEnvironment: [String: String] {
        ["PORTFOLIO_SAMPLE_ROW": "1", "PORTFOLIO_SAMPLE_RANKED_ROW": "1"]
    }

    override var home: XCUIElement {
        poster("Sample Movie 1")
    }

    @MainActor
    func testARankingsPostersAreBiggerSayTheirPlaceAndWiden() throws {
        focusFirstPoster()
        press(.down)
        let first = poster("Number 1, Sample Movie 1")
        XCTAssertTrue(waitForFocus(first), "Down didn't land on the ranking, labelled with each poster's place")

        // Twice as tall as a row's poster, neither of them focused.
        let ranked = poster("Number 2, Sample Movie 2").frame
        let row = poster("Sample Movie 2").frame
        XCTAssertEqual(ranked.height / row.height, 2, accuracy: 0.05, "A ranking's poster isn't twice a row's")
        XCTAssertEqual(ranked.width / row.width, 2, accuracy: 0.05)

        // Focus staying on it widens it to a 16:9 thumbnail at its height, as a row's poster widens.
        let resting = first.frame
        XCTAssertTrue(waitForWidth(of: first, toExceed: resting.width * 2), "A ranking's poster didn't widen")
        XCTAssertEqual(first.frame.height / resting.height, 1, accuracy: 0.15)

        // It opens, and closes back onto it, still wide.
        press(.select)
        XCTAssertTrue(waitForFocus(platter("Sample Movie 1")), "The ranking's poster didn't open")
        closePreview(onto: "Number 1, Sample Movie 1")
        XCTAssertGreaterThan(first.frame.width, resting.width * 2, "Closing didn't land on the wide poster")
    }
}
