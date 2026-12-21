import XCTest

/// Home's special sections, a Top 10 and a collection's row, scrolling to the screen's middle as focus
/// comes into them. The sample session's server doesn't exist, so the app shows the sample row on Home,
/// then a sample ranking, a sample collection's row and a row of recommendations, which keeps the
/// collection's row from being the last, which stops short of the screen's middle.
final class SpecialSectionsUITests: PortfolioUITestCase {
    override var launchEnvironment: [String: String] {
        [
            "PORTFOLIO_SAMPLE_ROW": "1",
            "PORTFOLIO_SAMPLE_RANKED_ROW": "1",
            "PORTFOLIO_SAMPLE_COLLECTION_ROW": "1",
            "PORTFOLIO_SAMPLE_REQUESTS": "1",
        ]
    }

    override var home: XCUIElement {
        poster("Sample Movie 1")
    }

    var screen: CGRect { app.windows.firstMatch.frame }

    /// The poster that has focus.
    var focusedPoster: XCUIElement {
        app.buttons.matching(identifier: "browse.poster").matching(NSPredicate(format: "hasFocus == true")).firstMatch
    }

    var collectionDescription: XCUIElement {
        app.descendants(matching: .any)["browse.collection"]
    }

    /// Waits for `frame` to stop changing, as the page's scroll settles.
    func settled(_ frame: () -> CGRect, timeout: TimeInterval = 4) -> CGRect {
        var last = frame()
        let end = Date().addingTimeInterval(timeout)
        while Date() < end {
            Thread.sleep(forTimeInterval: 0.25)
            let now = frame()
            if abs(now.midY - last.midY) < 0.5 { return now }
            last = now
        }
        return last
    }

    @MainActor
    func testFocusComingIntoASpecialSectionScrollsItsPostersToTheScreensMiddle() throws {
        focusFirstPoster()

        // Down into the Top 10: its posters' middle at the screen's.
        press(.down)
        XCTAssertTrue(waitForFocus(poster("Number 1, Sample Movie 1")), "Down didn't land on the ranking")
        let ranked = settled { poster("Number 2, Sample Movie 2").frame }
        XCTAssertEqual(ranked.midY, screen.midY, accuracy: 8, "The ranking's posters aren't in the screen's middle")

        // Down into the collection's row: its posters in the middle, its section filling the screen.
        press(.down)
        XCTAssertTrue(waitForFocus(focusedPoster) && focusedPoster.label == "Sample Movie 1", "Down didn't land on the collection's row")
        let collection = settled { focusedPoster.frame }
        XCTAssertEqual(collection.midY, screen.midY, accuracy: 8, "The collection's posters aren't in the screen's middle")
        XCTAssertTrue(collectionDescription.exists)

        // Back up into the Top 10, which goes back to the middle.
        press(.up)
        XCTAssertTrue(waitForFocus(focusedPoster) && focusedPoster.label.hasPrefix("Number"), "Up didn't land on the ranking")
        let rankedAgain = settled { poster("Number 2, Sample Movie 2").frame }
        XCTAssertEqual(rankedAgain.midY, screen.midY, accuracy: 8, "Coming back up, the ranking's posters aren't in the screen's middle")

        // On down past the collection's row, then back up into it from below.
        press(.down, times: 2)
        press(.up)
        XCTAssertTrue(waitForFocus(focusedPoster) && focusedPoster.label == "Sample Movie 1", "Up didn't land on the collection's row")
        let collectionAgain = settled { focusedPoster.frame }
        XCTAssertEqual(collectionAgain.midY, screen.midY, accuracy: 8, "Coming up, the collection's posters aren't in the screen's middle")
    }
}
