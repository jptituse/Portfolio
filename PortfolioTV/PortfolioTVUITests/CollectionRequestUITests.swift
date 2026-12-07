import XCTest

/// A collection of movies beyond the server, with the Siri Remote. The sample session's server doesn't
/// exist and no Seerr is connected, so Home shows the sample row, then a sample row of recommendations
/// ending with a sample collection (`MediaItem.sampleCollectionSuggestion`): a sample movie on the server,
/// then three beyond it, the second asked for (`MediaItem.sampleCollectionMovies`). It moves as a
/// suggested movie does: its poster opens its row, and its platter grows to full screen, its Request
/// asking for more. Its Request goes to a Seerr made believe, which offers an admin's choices
/// (`MovieRequestOffer.sample`) and takes requests, but turns down the collection's last movie, as if a
/// quota ran out partway; its panel always opens, for the movies.
final class CollectionRequestUITests: PortfolioUITestCase {
    override var launchEnvironment: [String: String] {
        ["PORTFOLIO_SAMPLE_ROW": "1", "PORTFOLIO_SAMPLE_REQUESTS": "1"]
    }

    override var home: XCUIElement {
        poster("Sample Movie 1")
    }

    let collection = "Sample Collection"

    /// The Request shown under a suggestion's platter, saying `title`, which doesn't take focus.
    func platterRequest(_ title: String) -> XCUIElement {
        app.buttons.matching(identifier: "platter.request").matching(NSPredicate(format: "label == %@", title)).firstMatch
    }

    /// A poster on a page, in its collection's movies or naming the collection a movie is in.
    func pagePoster(_ title: String) -> XCUIElement {
        app.buttons.matching(identifier: "detail.poster").matching(NSPredicate(format: "label == %@", title)).firstMatch
    }

    /// Opens the collection's row on it, then grows its platter to full screen, with focus on Request.
    func showTheCollectionAtFullScreen() {
        // The last of the row of recommendations, the second row, after the show: a row draws its posters
        // only as far ahead of focus as it goes.
        focus(poster("Sample Show Suggestion"), moving: .down, orElse: .right, .right)
        let poster = poster(collection)
        focus(poster, moving: .right)
        XCTAssertEqual(poster.value as? String, "Request Movies", "The collection isn't labeled to ask for more of it")
        press(.select)
        XCTAssertTrue(waitForFocus(platter(collection), timeout: 5), "The collection's row didn't open")
        XCTAssertTrue(platterRequest("Request More").exists, "The collection's platter doesn't offer to ask for more of it")
        press(.select)
        XCTAssertTrue(requestActions.waitForExistence(timeout: 5), "Selecting the platter didn't grow it to full screen")
        XCTAssertTrue(focusedAction("Request More").waitForExistence(timeout: 5), "Request didn't take focus")
    }

    @MainActor
    func testRequestOpensTheMoviesAndSaysWhatSeerrDidntTake() throws {
        signInWithSampleSession()
        showTheCollectionAtFullScreen()

        // Request opens the panel, on Request, with every movie not asked for yet, and a movie's choices.
        press(.select)
        XCTAssertTrue(requestOptions.waitForExistence(timeout: 5), "Request didn't open its choices")
        XCTAssertTrue(waitForFocus(optionsRequest), "Focus didn't move into the choices, on Request")
        XCTAssertEqual(optionsRequest.label, "Request 2 Movies", "Request doesn't say how many movies it asks for")
        XCTAssertTrue(moviesRow.label.contains("All Movies"), "Movies doesn't say what's picked: \(moviesRow.label)")
        XCTAssertTrue(optionsRow("Quality Profile").exists, "An admin isn't offered a movie's choices")

        // The movies there or asked for say so, and can't be picked.
        focus(moviesRow, moving: .up, orElse: .up)
        press(.select)
        let allMovies = requestOptions.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "All Movies")).firstMatch
        XCTAssertTrue(waitForFocus(allMovies, timeout: 5), "Movies didn't open on All Movies")
        let there = optionsRow("Sample Movie 1")
        XCTAssertTrue(there.label.contains("Available"), "A movie there doesn't say so: \(there.label)")
        XCTAssertFalse(there.isEnabled, "A movie there can be picked")
        let asked = optionsRow("Sample Collection Movie 2")
        XCTAssertTrue(asked.label.contains("Pending"), "A movie asked for doesn't say so: \(asked.label)")
        XCTAssertFalse(asked.isEnabled, "A movie asked for can be picked")

        // Menu goes back to the panel, on Movies; Request asks for both, and the panel closes.
        press(.menu)
        XCTAssertTrue(waitForFocus(moviesRow), "Menu didn't go back out of the movies")
        XCTAssertEqual(optionsRequest.label, "Request 2 Movies", "Request doesn't say how many movies it asks for")
        focus(optionsRequest, moving: .down, orElse: .down)
        press(.select)
        XCTAssertTrue(requestOptions.waitForNonExistence(timeout: 5), "Requesting didn't close the choices")

        // Seerr made believe turned one down: the alert says which, and why, in Seerr's words.
        let alert = app.alerts["Couldn't Request 1 of 2 Movies"].firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 5), "A movie turned down didn't say so in an alert")
        XCTAssertTrue(
            alert.staticTexts["Sample Collection Movie 3 wasn't requested. Movie Quota exceeded."].exists,
            "The alert doesn't say which movie wasn't requested and why"
        )

        // OK closes it, and focus goes back to Request, which can still ask for the one turned down.
        press(.select)
        XCTAssertTrue(alert.waitForNonExistence(timeout: 5), "OK didn't close the alert")
        XCTAssertTrue(focusedAction("Request More").waitForExistence(timeout: 5), "Focus didn't go back to Request")

        // Its page lists its movies, starting on the first, each saying where asking for it has got to.
        press(.down)
        XCTAssertTrue(detailPage.waitForExistence(timeout: 5), "Down didn't open its page")
        XCTAssertTrue(waitForFocus(pagePoster("Sample Movie 1"), timeout: 5), "The page didn't start on its movies")
        XCTAssertEqual(pagePoster("Sample Collection Movie 1").value as? String, "Requested", "The movie asked for isn't labeled so")
        XCTAssertEqual(pagePoster("Sample Collection Movie 3").value as? String, "Request Movie", "The movie turned down isn't offered again")
        press(.menu)
        XCTAssertTrue(detailPage.waitForNonExistence(timeout: 5), "Back didn't go back up to the card")
        XCTAssertTrue(focusedAction("Request More").waitForExistence(timeout: 5), "Back didn't land on Request")
    }

    @MainActor
    func testAMovieUnpickedIsntAskedForAndMenuClosesWithoutAsking() throws {
        signInWithSampleSession()
        showTheCollectionAtFullScreen()
        press(.select)
        XCTAssertTrue(waitForFocus(optionsRequest, timeout: 5), "Request didn't open its choices")

        // Every movie left starts picked, so All Movies does too; it unpicks them all, then picks them
        // all again, in place.
        focus(moviesRow, moving: .up, orElse: .up)
        press(.select)
        let allMovies = requestOptions.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "All Movies")).firstMatch
        XCTAssertTrue(waitForFocus(allMovies, timeout: 5), "Movies didn't open on All Movies")
        let first = optionsRow("Sample Collection Movie 1")
        let last = optionsRow("Sample Collection Movie 3")
        XCTAssertTrue(allMovies.isSelected && first.isSelected && last.isSelected, "Every movie left isn't picked to start with")
        press(.select)
        XCTAssertTrue(waitForSelection(of: last, is: false), "All Movies didn't unpick every movie")
        XCTAssertFalse(allMovies.isSelected || first.isSelected, "All Movies didn't unpick every movie")
        XCTAssertEqual(optionsRequest.label, "Select Movies", "Request doesn't say there's nothing picked")
        press(.select)
        XCTAssertTrue(waitForSelection(of: last, is: true), "All Movies didn't pick every movie")
        XCTAssertTrue(allMovies.isSelected && first.isSelected, "All Movies didn't pick every movie")

        // Unpicked in place: the movies stay open, and they aren't all picked.
        focus(last, moving: .down)
        press(.select)
        XCTAssertTrue(waitForSelection(of: last, is: false), "Unpicking a movie didn't uncheck it")
        XCTAssertTrue(last.hasFocus, "Unpicking a movie left the movies")
        XCTAssertFalse(allMovies.isSelected, "All Movies is checked with a movie unpicked")
        press(.menu)
        XCTAssertTrue(waitForFocus(moviesRow), "Menu didn't go back out of the movies")
        XCTAssertTrue(moviesRow.label.contains("Sample Collection Movie 1"), "Movies doesn't name the one picked: \(moviesRow.label)")
        XCTAssertEqual(optionsRequest.label, "Request 1 Movie", "Request doesn't say how many movies it asks for")

        // Menu closes the panel without asking.
        press(.menu)
        XCTAssertTrue(requestOptions.waitForNonExistence(timeout: 5), "Menu didn't close the choices")
        XCTAssertTrue(focusedAction("Request More").waitForExistence(timeout: 5), "Focus didn't go back to Request")
        press(.down)
        XCTAssertTrue(detailPage.waitForExistence(timeout: 5), "Down didn't open its page")
        XCTAssertTrue(waitForFocus(pagePoster("Sample Movie 1"), timeout: 5), "The page didn't start on its movies")
        XCTAssertEqual(pagePoster("Sample Collection Movie 1").value as? String, "Request Movie", "Closing the choices asked anyway")
    }

    @MainActor
    func testAMoviesPageNamesItsCollectionWhosePosterOpensIt() throws {
        signInWithSampleSession()
        showTheCollectionAtFullScreen()
        press(.down)
        XCTAssertTrue(detailPage.waitForExistence(timeout: 5), "Down didn't open its page")
        let movie = pagePoster("Sample Collection Movie 1")
        focus(movie, moving: .right)

        // A movie of it grows to full screen, as a Related title does, and Down opens its page.
        press(.select)
        XCTAssertTrue(focusedAction("Request for Preview Server").waitForExistence(timeout: 5), "The movie didn't grow to full screen")
        press(.down)

        // Its page names the collection it's in, and lands on its poster, which opens the collection.
        let named = pagePoster(collection)
        XCTAssertTrue(waitForFocus(named, timeout: 5), "The movie's page didn't land on the collection it's in")
        XCTAssertEqual(named.value as? String, "Request Movies", "The collection's poster doesn't say what's left to ask for")
        XCTAssertTrue(app.staticTexts[collection].exists, "The movie's page doesn't name its collection")
        press(.select)
        XCTAssertTrue(focusedAction("Request More").waitForExistence(timeout: 5), "The collection's poster didn't grow to its card")
    }
}
