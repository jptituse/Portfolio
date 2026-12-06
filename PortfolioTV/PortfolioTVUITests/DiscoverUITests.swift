import XCTest

/// Discover, laid out as a library, with the Siri Remote. The sample session's server doesn't exist and
/// no Seerr is connected, so a debug launch value lists Discover with sample movies beyond the server in
/// each of its lists and genres. A movie grows to full screen as a library's does, with Request and
/// Information in place of a card's actions; its page can't reach Seerr, so it says so.
final class DiscoverUITests: PortfolioUITestCase {
    override var launchEnvironment: [String: String] {
        ["PORTFOLIO_SAMPLE_DISCOVER": "1"]
    }

    func sidebarItem(_ title: String) -> XCUIElement {
        app.buttons.matching(identifier: "library.sidebarItem").matching(NSPredicate(format: "label == %@", title)).firstMatch
    }

    func gridPoster(_ title: String) -> XCUIElement {
        app.buttons.matching(identifier: "library.poster").matching(NSPredicate(format: "label == %@", title)).firstMatch
    }

    @MainActor
    func testListsItsListsThenSeerrsGenresStartingOnRecommendedForYou() throws {
        signInWithSampleSession()
        goToTab("Discover")

        for title in ["Recommended for You", "Trending", "Popular", "Drama", "Science Fiction"] {
            XCTAssertTrue(sidebarItem(title).waitForExistence(timeout: 5), "\(title) isn't listed")
        }
        // It lists only movies out to watch at home.
        XCTAssertFalse(sidebarItem("Upcoming").exists, "Discover lists what's coming out")
        XCTAssertTrue(sidebarItem("Recommended for You").isSelected, "Discover didn't start on Recommended for You")
        XCTAssertTrue(gridPoster("Sample Suggestion 1").waitForExistence(timeout: 5), "Recommended for You listed nothing")

        focus(sidebarItem("Trending"), moving: .down)
        press(.select)
        XCTAssertTrue(sidebarItem("Trending").isSelected, "Selecting Trending didn't show it")
    }

    @MainActor
    func testSelectingAMovieGrowsItToFullScreenThenDownOpensItsPage() throws {
        signInWithSampleSession()
        goToTab("Discover")
        let movie = gridPoster("Sample Suggestion 1")
        focus(movie, moving: .right, orElse: .down)
        XCTAssertEqual(movie.value as? String, "Request Movie", "A movie no one asked for isn't labeled to be requested")
        XCTAssertEqual(gridPoster("Sample Suggestion 2").value as? String, "Requested", "The movie asked for isn't labeled so")

        press(.select)
        XCTAssertTrue(requestActions.waitForExistence(timeout: 5), "Selecting the movie didn't grow it to full screen")
        XCTAssertTrue(focusedAction("Request for Preview Server").waitForExistence(timeout: 5), "Request didn't take focus")
        XCTAssertFalse(fullScreenDetail.exists, "The poster grew to full screen with a card's actions")

        // Down goes on to its page, and Back comes back up to the card, then shrinks it onto its poster.
        press(.down)
        XCTAssertTrue(detailPage.waitForExistence(timeout: 5), "Down didn't open its page")
        press(.menu)
        XCTAssertTrue(detailPage.waitForNonExistence(timeout: 5), "Back didn't go back up to the card")
        XCTAssertTrue(focusedAction("Request for Preview Server").waitForExistence(timeout: 5), "Back didn't land on Request")
        press(.menu)
        XCTAssertTrue(requestActions.waitForNonExistence(timeout: 5), "Back didn't shrink it")
        XCTAssertTrue(waitForFocus(movie), "Back didn't land on the movie")
    }

    @MainActor
    func testAMovieAskedForStartsOnInformation() throws {
        signInWithSampleSession()
        goToTab("Discover")
        let movie = gridPoster("Sample Suggestion 2")
        focus(movie, moving: .right, orElse: .down)

        press(.select)
        XCTAssertTrue(requestActions.waitForExistence(timeout: 5), "Selecting the movie didn't grow it to full screen")
        XCTAssertTrue(focusedAction("Information").waitForExistence(timeout: 5), "Focus didn't start on Information")
        XCTAssertEqual(requestButton.label, "Requested", "Request doesn't say it's asked for")
        XCTAssertFalse(requestButton.isEnabled, "Request can still be pressed")

        press(.menu)
        XCTAssertTrue(requestActions.waitForNonExistence(timeout: 5), "Back didn't shrink it")
        XCTAssertTrue(waitForFocus(movie), "Back didn't land on the movie")
    }
}
