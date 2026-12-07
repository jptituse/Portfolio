import XCTest

/// Search's titles beyond the server, with the Siri Remote. The sample session's server doesn't exist and
/// no Seerr is connected, so a debug launch value has Search find sample movies, a sample show and a
/// sample collection beyond the server for anything typed, as Seerr would, and sample movies on the server
/// its own search missed, which make up the grid, beside why the server couldn't be searched. A title
/// beyond the server grows to full screen as any, with Request and Information in place of a card's
/// actions; another has Request go to a Seerr made believe, which offers an admin's choices, a show's
/// seasons and a collection's movies among them.
final class SearchRequestsUITests: PortfolioUITestCase {
    override var launchEnvironment: [String: String] {
        ["PORTFOLIO_SAMPLE_SEERR_SEARCH": "1", "PORTFOLIO_SAMPLE_REQUESTS": "1"]
    }

    /// The title of one of the rows below Top Results' grid, apart from a filter's, which can read the same.
    func rowTitle(_ title: String) -> XCUIElement {
        app.staticTexts.matching(identifier: "search.rowTitle").matching(NSPredicate(format: "label == %@", title)).firstMatch
    }

    func searchPoster(_ title: String) -> XCUIElement {
        app.buttons.matching(identifier: "search.poster").matching(NSPredicate(format: "label == %@", title)).firstMatch
    }

    /// Signs in, opens Search and types `text`, then waits for the server's answer: that it can't be
    /// reached.
    func search(for text: String) {
        signInWithSampleSession()
        goToTab("Search")
        XCTAssertTrue(waitForFocus(app.keyboards.firstMatch), "Search didn't open on its keyboard")
        app.searchFields.firstMatch.typeText(text)
        let message = app.staticTexts["Couldn't reach Preview Server. Check that it's still running, and try again."]
        XCTAssertTrue(message.waitForExistence(timeout: 10), "The server's answer didn't show")
    }

    @MainActor
    func testTopResultsHasARowOfMoviesBeyondTheServerAndTheirFilter() throws {
        search(for: "dune")

        XCTAssertTrue(searchFilter("Not in Library").waitForExistence(timeout: 5), "Their filter didn't show")
        XCTAssertTrue(searchFilter("Top Results").isSelected)
        XCTAssertTrue(rowTitle("Not in Library").exists, "Their row in Top Results isn't titled")
        let movie = searchPoster("Sample Suggestion 1")
        XCTAssertTrue(movie.exists, "Their row didn't show")
        XCTAssertEqual(movie.value as? String, "Request Movie", "The movie isn't labeled to be requested")
        XCTAssertEqual(searchPoster("Sample Suggestion 2").value as? String, "Requested", "A movie asked for isn't labeled so")
        XCTAssertFalse(searchPoster("Sample Suggestion 5").exists, "A movie on the server showed in their row")
        // Right under the grid of what's on the server.
        let onServer = searchPoster("Sample Movie 1")
        XCTAssertTrue(onServer.exists, "The movies on the server Seerr found didn't join the grid")
        XCTAssertEqual(onServer.value as? String ?? "", "", "A movie on the server is labeled to be requested")
        XCTAssertLessThan(onServer.frame.maxY, rowTitle("Not in Library").frame.minY, "Their row isn't under the grid")

        // Their filter is a grid of them, with no row. Down from the keyboard lands on Top Results.
        focus(searchFilter("Top Results"), moving: .down)
        focus(searchFilter("Not in Library"), moving: .right)
        press(.select)
        XCTAssertTrue(searchFilter("Not in Library").isSelected, "Selecting their filter didn't show it")
        XCTAssertTrue(searchPoster("Sample Suggestion 4").waitForExistence(timeout: 5), "Their filter showed none of them")
        XCTAssertFalse(rowTitle("Not in Library").exists, "Their filter shouldn't have a row of them too")
    }

    @MainActor
    func testSelectingOneGrowsItToFullScreenThenBackLandsOnIt() throws {
        search(for: "dune")
        let movie = searchPoster("Sample Suggestion 2")
        focus(movie, moving: .down, orElse: .right)

        press(.select)
        XCTAssertTrue(requestActions.waitForExistence(timeout: 5), "Selecting the movie didn't grow it to full screen")
        // Asked for, Request can't take focus, so it starts on Information.
        XCTAssertTrue(focusedAction("Information").waitForExistence(timeout: 5), "Focus didn't start on Information")
        XCTAssertEqual(requestButton.label, "Requested", "Request doesn't say it's asked for")
        XCTAssertFalse(fullScreenDetail.exists, "The poster grew to full screen with a card's actions")

        press(.menu)
        XCTAssertTrue(requestActions.waitForNonExistence(timeout: 5), "Back didn't shrink it")
        XCTAssertTrue(waitForFocus(movie), "Back didn't land on the movie")
    }

    @MainActor
    func testAShowGrowsToFullScreenAndItsRequestOffersItsSeasons() throws {
        search(for: "sample")
        let show = searchPoster("Sample Show Suggestion")
        XCTAssertTrue(show.waitForExistence(timeout: 5), "The show didn't join their row")
        XCTAssertEqual(show.value as? String, "Request Episodes", "The show isn't labeled to ask for more of it")
        // Among the movies, as Seerr found them.
        XCTAssertLessThan(searchPoster("Sample Suggestion 1").frame.maxX, show.frame.minX, "The show isn't where Seerr found it")
        XCTAssertLessThan(show.frame.maxX, searchPoster("Sample Suggestion 2").frame.minX, "The show isn't where Seerr found it")
        focus(show, moving: .down, orElse: .right)

        // It grows to full screen, as a movie beyond the server does, Request asking for more of it.
        press(.select)
        XCTAssertTrue(requestActions.waitForExistence(timeout: 5), "Selecting the show didn't grow it to full screen")
        XCTAssertTrue(focusedAction("Request More").waitForExistence(timeout: 5), "Request didn't take focus")
        XCTAssertFalse(fullScreenDetail.exists, "The poster grew to full screen with a card's actions")

        // Request opens its choices, on Request, with every season not asked for yet but the specials.
        press(.select)
        XCTAssertTrue(requestOptions.waitForExistence(timeout: 5), "Request didn't open its choices")
        XCTAssertTrue(waitForFocus(optionsRequest), "Focus didn't move into the choices, on Request")
        XCTAssertEqual(optionsRequest.label, "Request 1 Season", "Request doesn't say how many seasons it asks for")
        XCTAssertTrue(seasonsRow.exists, "The show's choices don't offer its seasons")
        XCTAssertTrue(seasonsRow.label.contains("Season 3"), "Seasons doesn't say what's picked: \(seasonsRow.label)")

        // Menu closes them without asking, then shrinks the card back onto the show's poster.
        press(.menu)
        XCTAssertTrue(requestOptions.waitForNonExistence(timeout: 5), "Menu didn't close the choices")
        XCTAssertTrue(focusedAction("Request More").waitForExistence(timeout: 5), "Focus didn't go back to Request")
        press(.menu)
        XCTAssertTrue(requestActions.waitForNonExistence(timeout: 5), "Back didn't shrink it")
        XCTAssertTrue(waitForFocus(show), "Back didn't land on the show")
    }

    @MainActor
    func testACollectionGrowsToFullScreenAndItsRequestOffersItsMovies() throws {
        search(for: "sample")
        let collection = searchPoster("Sample Collection")
        XCTAssertTrue(collection.waitForExistence(timeout: 5), "The collection didn't join their row")
        XCTAssertEqual(collection.value as? String, "Request Movies", "The collection isn't labeled to ask for the rest of it")
        // Among the movies and the show, as Seerr found them.
        XCTAssertLessThan(searchPoster("Sample Show Suggestion").frame.maxX, collection.frame.minX, "The collection isn't where Seerr found it")
        XCTAssertLessThan(collection.frame.maxX, searchPoster("Sample Suggestion 2").frame.minX, "The collection isn't where Seerr found it")
        focus(collection, moving: .down, orElse: .right)

        // It grows to full screen, as a movie beyond the server does, Request asking for more of it.
        press(.select)
        XCTAssertTrue(requestActions.waitForExistence(timeout: 5), "Selecting the collection didn't grow it to full screen")
        XCTAssertTrue(focusedAction("Request More").waitForExistence(timeout: 5), "Request didn't take focus")
        XCTAssertFalse(fullScreenDetail.exists, "The poster grew to full screen with a card's actions")

        // Request opens its choices, on Request, with every movie not asked for yet.
        press(.select)
        XCTAssertTrue(requestOptions.waitForExistence(timeout: 5), "Request didn't open its choices")
        XCTAssertTrue(waitForFocus(optionsRequest), "Focus didn't move into the choices, on Request")
        XCTAssertEqual(optionsRequest.label, "Request 2 Movies", "Request doesn't say how many movies it asks for")
        XCTAssertTrue(moviesRow.exists, "The collection's choices don't offer its movies")
        XCTAssertTrue(moviesRow.label.contains("All Movies"), "Movies doesn't say what's picked: \(moviesRow.label)")

        // Menu closes them without asking, then shrinks the card back onto the collection's poster.
        press(.menu)
        XCTAssertTrue(requestOptions.waitForNonExistence(timeout: 5), "Menu didn't close the choices")
        XCTAssertTrue(focusedAction("Request More").waitForExistence(timeout: 5), "Focus didn't go back to Request")
        press(.menu)
        XCTAssertTrue(requestActions.waitForNonExistence(timeout: 5), "Back didn't shrink it")
        XCTAssertTrue(waitForFocus(collection), "Back didn't land on the collection")
    }
}
