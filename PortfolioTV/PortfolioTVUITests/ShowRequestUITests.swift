import XCTest

/// A show beyond the server that Seerr suggests, with the Siri Remote. The sample session's server
/// doesn't exist and no Seerr is connected, so Home shows the sample row, then a sample row of
/// recommendations ending with a sample show, some of which is there: its first season, and its second
/// asked for (`MediaItem.sampleShowSuggestion`). It moves as a suggested movie does: its poster opens its
/// row, and its platter grows to full screen, its Request asking for more, as Seerr's own button does.
/// Its Request goes to a Seerr made believe, which offers an admin's choices on Sonarr servers
/// (`MovieRequestOffer.sampleShows`), takes the specials, and marks what's asked for requested; its panel
/// always opens, for the seasons.
final class ShowRequestUITests: PortfolioUITestCase {
    override var launchEnvironment: [String: String] {
        ["PORTFOLIO_SAMPLE_ROW": "1", "PORTFOLIO_SAMPLE_REQUESTS": "1"]
    }

    override var home: XCUIElement {
        poster("Sample Movie 1")
    }

    let show = "Sample Show Suggestion"

    /// The Request shown under a suggestion's platter, saying `title`, which doesn't take focus.
    func platterRequest(_ title: String) -> XCUIElement {
        app.buttons.matching(identifier: "platter.request").matching(NSPredicate(format: "label == %@", title)).firstMatch
    }

    /// One of the show's seasons on its page, by its name, labeled with where asking for it has got to.
    func seasonTile(_ name: String) -> XCUIElement {
        app.buttons.matching(identifier: "detail.requestSeason").matching(NSPredicate(format: "label BEGINSWITH %@", name)).firstMatch
    }

    /// Opens the show's row on it, then grows its platter to full screen, with focus on Request.
    func showTheShowAtFullScreen() {
        // The last of the row of recommendations, the second row.
        let poster = poster(show)
        focus(poster, moving: .down, orElse: .right, .right)
        XCTAssertEqual(poster.value as? String, "Request Episodes", "The show isn't labeled to ask for more of it")
        press(.select)
        XCTAssertTrue(waitForFocus(platter(show), timeout: 5), "The show's row didn't open")
        XCTAssertTrue(platterRequest("Request More").exists, "The show's platter doesn't offer to ask for more of it")
        press(.select)
        XCTAssertTrue(requestActions.waitForExistence(timeout: 5), "Selecting the platter didn't grow it to full screen")
        XCTAssertTrue(focusedAction("Request More").waitForExistence(timeout: 5), "Request didn't take focus")
    }

    @MainActor
    func testRequestOpensTheSeasonsAndAsksForThoseChosen() throws {
        signInWithSampleSession()
        showTheShowAtFullScreen()

        // Request opens the panel, on Request, with every season not asked for yet but the specials.
        press(.select)
        XCTAssertTrue(requestOptions.waitForExistence(timeout: 5), "Request didn't open its choices")
        XCTAssertTrue(waitForFocus(optionsRequest), "Focus didn't move into the choices, on Request")
        XCTAssertEqual(optionsRequest.label, "Request 1 Season", "Request doesn't say how many seasons it asks for")
        XCTAssertTrue(seasonsRow.label.contains("Season 3"), "Seasons doesn't say what's picked: \(seasonsRow.label)")
        XCTAssertTrue(optionsRow("Language Profile").exists, "An admin isn't offered the language profile")

        // The seasons there or asked for say so, and can't be picked. Seasons is the top row, as many as
        // seven above Request for an admin.
        focus(seasonsRow, moving: .up, orElse: .up)
        press(.select)
        let allSeasons = requestOptions.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "All Seasons")).firstMatch
        XCTAssertTrue(waitForFocus(allSeasons, timeout: 5), "Seasons didn't open on All Seasons")
        let first = optionsRow("Season 1")
        XCTAssertTrue(first.label.contains("Available"), "A season there doesn't say so: \(first.label)")
        XCTAssertFalse(first.isEnabled, "A season there can be picked")
        XCTAssertTrue(optionsRow("Season 2").label.contains("Pending"), "A season asked for doesn't say so: \(optionsRow("Season 2").label)")
        XCTAssertFalse(optionsRow("Season 2").isEnabled, "A season asked for can be picked")

        // The specials aren't picked to start with, so neither is All Seasons, which picks every season
        // that can be, the specials too, in place.
        let third = optionsRow("Season 3")
        let specials = optionsRow("Specials")
        XCTAssertFalse(allSeasons.isSelected, "All Seasons is checked without the specials")
        XCTAssertTrue(third.isSelected, "The season not asked for yet isn't picked")
        XCTAssertFalse(specials.isSelected, "The specials are picked to start with")
        press(.select)
        XCTAssertTrue(waitForSelection(of: specials, is: true), "All Seasons didn't pick the specials")
        XCTAssertTrue(allSeasons.isSelected && third.isSelected, "All Seasons didn't pick every season")
        XCTAssertTrue(allSeasons.hasFocus, "Picking every season left the seasons")

        // With every season picked, it unpicks them all, and Request has nothing to ask for.
        press(.select)
        XCTAssertTrue(waitForSelection(of: third, is: false), "All Seasons didn't unpick every season")
        XCTAssertFalse(specials.isSelected || allSeasons.isSelected, "All Seasons didn't unpick every season")
        XCTAssertEqual(optionsRequest.label, "Select Seasons", "Request doesn't say there's nothing picked")
        XCTAssertFalse(optionsRequest.isEnabled, "Request can ask with nothing picked")

        // The specials alone, picked in place, then All Seasons picks the rest.
        focus(specials, moving: .down)
        press(.select)
        XCTAssertTrue(waitForSelection(of: specials, is: true), "Picking the specials didn't check them")
        XCTAssertTrue(specials.hasFocus, "Picking the specials left the seasons")
        XCTAssertFalse(allSeasons.isSelected, "All Seasons is checked with only the specials picked")
        focus(allSeasons, moving: .up)
        press(.select)
        XCTAssertTrue(waitForSelection(of: third, is: true), "All Seasons didn't pick every season")
        XCTAssertTrue(specials.isSelected && allSeasons.isSelected, "All Seasons didn't pick every season")

        // Menu goes back to the panel, on Seasons, which says what's picked.
        press(.menu)
        XCTAssertTrue(waitForFocus(seasonsRow), "Menu didn't go back out of the seasons")
        XCTAssertTrue(seasonsRow.label.contains("All Seasons"), "Seasons doesn't say every season is picked: \(seasonsRow.label)")
        XCTAssertEqual(optionsRequest.label, "Request 2 Seasons", "Request doesn't say how many seasons it asks for")

        // Request asks, and the panel closes. The 4K version has every season left, so an admin can
        // still ask for more.
        focus(optionsRequest, moving: .down, orElse: .down)
        press(.select)
        XCTAssertTrue(requestOptions.waitForNonExistence(timeout: 5), "Requesting didn't close the choices")
        XCTAssertTrue(focusedAction("Request More").waitForExistence(timeout: 5), "Focus didn't go back to Request")

        // Its page lists its seasons, starting on the first, each saying where asking for it has got to.
        press(.down)
        XCTAssertTrue(detailPage.waitForExistence(timeout: 5), "Down didn't open its page")
        XCTAssertTrue(waitForFocus(seasonTile("Season 1"), timeout: 5), "The page didn't start on its seasons")
        XCTAssertTrue(seasonTile("Season 1").label.contains("Available"), "A season there doesn't say so: \(seasonTile("Season 1").label)")
        XCTAssertTrue(seasonTile("Season 3").label.contains("Pending"), "The season asked for doesn't say so: \(seasonTile("Season 3").label)")
        XCTAssertTrue(seasonTile("Specials").label.contains("Pending"), "The specials asked for don't say so: \(seasonTile("Specials").label)")
        press(.menu)
        XCTAssertTrue(detailPage.waitForNonExistence(timeout: 5), "Back didn't go back up to the card")
        XCTAssertTrue(focusedAction("Request More").waitForExistence(timeout: 5), "Back didn't land on Request")
    }

    @MainActor
    func test4KStartsTheSeasonsOverAndMenuClosesWithoutAsking() throws {
        signInWithSampleSession()
        showTheShowAtFullScreen()
        press(.select)
        XCTAssertTrue(waitForFocus(optionsRequest, timeout: 5), "Request didn't open its choices")

        // Nothing of it is asked for in 4K, so every season is picked.
        focus(optionsRow("4K"), moving: .up)
        let changed = expectation(for: NSPredicate(format: "label == %@", "Request 3 Seasons in 4K"), evaluatedWith: optionsRequest)
        press(.select)
        wait(for: [changed], timeout: 5)

        // Menu closes the panel without asking.
        press(.menu)
        XCTAssertTrue(requestOptions.waitForNonExistence(timeout: 5), "Menu didn't close the choices")
        XCTAssertTrue(focusedAction("Request More").waitForExistence(timeout: 5), "Focus didn't go back to Request")
        press(.down)
        XCTAssertTrue(detailPage.waitForExistence(timeout: 5), "Down didn't open its page")
        XCTAssertTrue(seasonTile("Season 3").waitForExistence(timeout: 5), "The page doesn't list its seasons")
        XCTAssertTrue(seasonTile("Season 3").label.contains("Not Requested"), "Closing the choices asked anyway: \(seasonTile("Season 3").label)")
    }
}
