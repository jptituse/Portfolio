import XCTest

/// Movies beyond the server that Seerr suggests, in a row of recommendations, with the Siri Remote. The
/// sample session's server doesn't exist and no Seerr is connected, so Home shows the sample row, then a
/// sample row of recommendations mixing sample movies with sample suggestions, one at each stage of
/// asking for it: not asked for, requested, approved, downloading and on the server. A suggestion moves
/// as any card does: its poster opens its row, its platter showing Request and Information, and selecting
/// the platter grows it to full screen, with Request and Information in place of a card's actions; Down
/// or Information goes on to its page. That page can't reach Seerr, so it shows what its card had. Its
/// Request goes to a Seerr made believe, which offers an admin's choices (`MovieRequestOffer.sample`: two
/// standard servers and a 4K one) and takes requests, but turns down the 4K version, as Seerr does once
/// a quota is used up, so a failed request says why in an alert.
final class MovieRequestUITests: PortfolioUITestCase {
    override var launchEnvironment: [String: String] {
        ["PORTFOLIO_SAMPLE_ROW": "1", "PORTFOLIO_SAMPLE_REQUESTS": "1"]
    }

    override var home: XCUIElement {
        poster("Sample Movie 1")
    }

    /// The Request shown under a suggestion's platter, saying `title`, which doesn't take focus.
    func platterRequest(_ title: String) -> XCUIElement {
        app.buttons.matching(identifier: "platter.request").matching(NSPredicate(format: "label == %@", title)).firstMatch
    }

    /// The actions under suggestions' platters, Request and Information.
    var platterRequestActions: XCUIElement {
        app.descendants(matching: .any).matching(identifier: "platter.requestActions").firstMatch
    }

    /// Request's panel of choices.
    var requestOptions: XCUIElement {
        app.descendants(matching: .any)["request.options"]
    }

    /// The row of Request's panel with `title` in its label, which a submenu's row follows with what's
    /// chosen in it.
    func optionsRow(_ title: String) -> XCUIElement {
        requestOptions.buttons.matching(NSPredicate(format: "label CONTAINS %@", title)).firstMatch
    }

    /// Request, the button at the bottom of its panel, under whichever of its menus is open.
    var optionsRequest: XCUIElement {
        requestOptions.buttons["menu.footer"]
    }

    /// Opens `title`'s row on it, then grows its platter to full screen.
    func showSuggestionAtFullScreen(_ title: String = "Sample Suggestion 1") {
        focus(recommendedPoster(title), moving: .down, orElse: .right)
        press(.select)
        XCTAssertTrue(waitForFocus(platter(title), timeout: 5), "The suggestion's row didn't open")
        press(.select)
        XCTAssertTrue(requestActions.waitForExistence(timeout: 5), "Selecting the platter didn't grow it to full screen")
    }

    /// A poster in the row of recommendations, the second row: its first two are the sample row's too.
    func recommendedPoster(_ title: String) -> XCUIElement {
        let posters = app.buttons.matching(identifier: "browse.poster").matching(NSPredicate(format: "label == %@", title))
        return title.hasPrefix("Sample Suggestion") ? posters.firstMatch : posters.element(boundBy: 1)
    }

    @MainActor
    func testASuggestionOpensItsRowGrowsToFullScreenGoesOnToItsPageAndBackRetracesIt() throws {
        signInWithSampleSession()
        let suggestion = recommendedPoster("Sample Suggestion 1")
        focus(suggestion, moving: .down, orElse: .right)

        XCTAssertEqual(suggestion.value as? String, "Request Movie", "The suggestion isn't labeled to be requested")
        XCTAssertEqual(recommendedPoster("Sample Suggestion 2").value as? String, "Requested", "A suggestion asked for isn't labeled so")
        XCTAssertEqual(recommendedPoster("Sample Suggestion 3").value as? String, "Approved", "A suggestion approved isn't labeled so")
        XCTAssertEqual(recommendedPoster("Sample Suggestion 4").value as? String, "Downloading", "A suggestion downloading isn't labeled so")
        XCTAssertEqual(recommendedPoster("Sample Suggestion 5").value as? String, "Available", "A suggestion added since isn't labeled so")
        XCTAssertNotEqual(recommendedPoster("Sample Movie 2").value as? String, "Request Movie", "A movie on the server is labeled")

        // Its row opens on it, as on any poster, its platter showing what its full-screen card offers.
        press(.select)
        let suggestionPlatter = platter("Sample Suggestion 1")
        XCTAssertTrue(waitForFocus(suggestionPlatter, timeout: 5), "Selecting the suggestion didn't open its row on it")
        XCTAssertEqual(suggestionPlatter.value as? String, "Request Movie", "The suggestion's platter isn't labeled to be requested")
        XCTAssertTrue(platterRequest("Request for Preview Server").exists, "The suggestion's platter doesn't show Request for the server")
        XCTAssertTrue(platterRequestActions.buttons["Information"].exists, "The suggestion's platter doesn't show Information")
        XCTAssertFalse(requestButton.exists, "The suggestion's platter's Request is in use")

        // Selecting it grows it to full screen, as any platter, with Request and Information in place of a
        // card's actions.
        press(.select)
        XCTAssertTrue(requestActions.waitForExistence(timeout: 5), "Selecting the platter didn't grow it to full screen")
        XCTAssertTrue(focusedAction("Request for Preview Server").waitForExistence(timeout: 5), "Request didn't take focus")
        XCTAssertTrue(requestActions.buttons["Information"].exists, "The full-screen card doesn't offer Information")
        XCTAssertFalse(fullScreenDetail.exists, "The suggestion's full-screen card has a card's actions")
        XCTAssertFalse(detailPage.exists, "Its page showed with its card")

        // Down goes on to its page, as from an item's card, and Back goes back up to the card.
        press(.down)
        XCTAssertTrue(detailPage.waitForExistence(timeout: 5), "Down didn't open its page")
        XCTAssertFalse(focusedAction("Request for Preview Server").exists, "Down didn't go on into the page")
        press(.menu)
        XCTAssertTrue(detailPage.waitForNonExistence(timeout: 5), "Back didn't go back up to the card")
        XCTAssertTrue(focusedAction("Request for Preview Server").waitForExistence(timeout: 5), "Back didn't land on Request")

        // Back shrinks the card back to its platter, then closes the row onto its poster.
        press(.menu)
        XCTAssertTrue(requestActions.waitForNonExistence(timeout: 5), "Back didn't shrink the card")
        XCTAssertTrue(waitForFocus(suggestionPlatter), "Back didn't land on the suggestion's platter")
        closePreview(onto: "Sample Suggestion 1")
    }

    @MainActor
    func testASuggestionsInformationOpensItsPageAndBackLandsOnIt() throws {
        signInWithSampleSession()
        let neighbor = recommendedPoster("Sample Movie 2")
        focus(neighbor, moving: .down, orElse: .right)
        press(.select)
        XCTAssertTrue(waitForFocus(platter("Sample Movie 2")), "The row didn't open")
        press(.right)
        let suggestion = platter("Sample Suggestion 1")
        XCTAssertTrue(waitForFocus(suggestion), "Right didn't reach the suggestion's platter")
        XCTAssertTrue(platterRequest("Request for Preview Server").exists, "The suggestion's platter doesn't show Request")

        // Down grows it, as Select does.
        press(.down)
        XCTAssertTrue(focusedAction("Request for Preview Server").waitForExistence(timeout: 5), "Down didn't grow the platter to full screen")
        press(.right)
        XCTAssertTrue(focusedAction("Information").waitForExistence(timeout: 3), "Right didn't reach Information")
        press(.select)
        XCTAssertTrue(detailPage.waitForExistence(timeout: 5), "Information didn't open its page")

        // Back goes back up to the card, onto its first action, as from an item's page.
        press(.menu)
        XCTAssertTrue(detailPage.waitForNonExistence(timeout: 5), "Back didn't go back up to the card")
        XCTAssertTrue(focusedAction("Request for Preview Server").waitForExistence(timeout: 5), "Back didn't land on the card's Request")
        press(.menu)
        XCTAssertTrue(requestActions.waitForNonExistence(timeout: 5), "Back didn't shrink the card")
        XCTAssertTrue(waitForFocus(suggestion), "Back didn't land on the suggestion's platter")
        closePreview(onto: "Sample Suggestion 1")
    }

    @MainActor
    func testASuggestionAskedForSaysRequestedWithNothingToPress() throws {
        signInWithSampleSession()
        focus(recommendedPoster("Sample Suggestion 2"), moving: .down, orElse: .right)
        press(.select)
        XCTAssertTrue(waitForFocus(platter("Sample Suggestion 2"), timeout: 5), "The suggestion's row didn't open")
        XCTAssertTrue(platterRequest("Requested").exists, "The platter of a suggestion asked for doesn't say Requested")

        // Request can't take focus, so it starts on Information.
        press(.select)
        XCTAssertTrue(requestActions.waitForExistence(timeout: 5), "Selecting the platter didn't grow it to full screen")
        XCTAssertTrue(focusedAction("Information").waitForExistence(timeout: 5), "Focus didn't start on Information")
        XCTAssertEqual(requestButton.label, "Requested", "Request doesn't say it's asked for")
        XCTAssertFalse(requestButton.isEnabled, "Request can still be pressed")

        press(.menu)
        XCTAssertTrue(waitForFocus(platter("Sample Suggestion 2"), timeout: 5), "Back didn't land on the suggestion's platter")
        closePreview(onto: "Sample Suggestion 2")
    }

    @MainActor
    func testRequestOpensItsChoicesAndAsksWithTheQualityProfileChosen() throws {
        signInWithSampleSession()
        showSuggestionAtFullScreen()
        XCTAssertTrue(focusedAction("Request for Preview Server").waitForExistence(timeout: 5), "Request didn't take focus")

        // Request opens its choices, on Request, the button at their bottom.
        press(.select)
        XCTAssertTrue(requestOptions.waitForExistence(timeout: 5), "Request didn't open its choices")
        XCTAssertTrue(waitForFocus(optionsRequest), "Focus didn't move into the choices, on Request")
        XCTAssertEqual(optionsRequest.label, "Request", "The choices' Request doesn't say Request")
        XCTAssertEqual(requestButton.label, "Request for Preview Server", "Request asked before anything was chosen")

        // Up goes into the rows, onto the last.
        press(.up)
        XCTAssertTrue(waitForFocus(optionsRow("Root Folder")), "Up from Request didn't go into the rows")

        // Quality Profile, then Ultra-HD: back on Quality Profile, which says so. Request stays under the
        // profiles.
        let profile = optionsRow("Quality Profile")
        XCTAssertTrue(profile.label.contains("HD-1080p"), "Quality Profile didn't start on the server's default: \(profile.label)")
        focus(profile, moving: .up)
        press(.select)
        let ultraHD = optionsRow("Ultra-HD")
        XCTAssertTrue(ultraHD.waitForExistence(timeout: 5), "Quality Profile didn't open its profiles")
        XCTAssertTrue(waitForFocus(optionsRow("HD-1080p (Default)")), "The profiles didn't open on the one chosen")
        XCTAssertTrue(optionsRequest.exists, "Request went with the panel's rows")
        focus(ultraHD, moving: .down)
        press(.select)
        XCTAssertTrue(waitForFocus(optionsRow("Quality Profile")), "Choosing a profile didn't go back to Quality Profile")
        XCTAssertTrue(optionsRow("Quality Profile").label.contains("Ultra-HD"), "Quality Profile doesn't say what's chosen: \(optionsRow("Quality Profile").label)")

        // Root Folder, then Down past its folders to Request, still there: it asks from inside the
        // submenu, and the choices close back into the card's Request. Request, asked for, can't keep
        // focus, so it goes to Information.
        focus(optionsRow("Root Folder"), moving: .down)
        press(.select)
        XCTAssertTrue(waitForFocus(optionsRow("/movies (Default)"), timeout: 5), "Root Folder didn't open its folders")
        focus(optionsRequest, moving: .down)
        press(.select)
        XCTAssertTrue(requestOptions.waitForNonExistence(timeout: 5), "Requesting didn't close the choices")
        XCTAssertTrue(focusedAction("Information").waitForExistence(timeout: 5), "Focus didn't go to Information")
        let requested = expectation(for: NSPredicate(format: "label == %@ AND isEnabled == false", "Requested"), evaluatedWith: requestButton)
        XCTAssertEqual(XCTWaiter().wait(for: [requested], timeout: 5), .completed, "Request doesn't say it's asked for, with nothing to press")

        // Down goes on to its page, and Back comes back up to Information, as Request can't take focus.
        press(.down)
        XCTAssertTrue(detailPage.waitForExistence(timeout: 5), "Down didn't open its page")
        press(.menu)
        XCTAssertTrue(detailPage.waitForNonExistence(timeout: 5), "Back didn't go back up to the card")
        XCTAssertTrue(focusedAction("Information").waitForExistence(timeout: 5), "Back didn't land on Information")
    }

    @MainActor
    func testARequestTurnedDownSaysWhyInAnAlertThenFocusGoesBackToRequest() throws {
        signInWithSampleSession()
        showSuggestionAtFullScreen()
        XCTAssertTrue(focusedAction("Request for Preview Server").waitForExistence(timeout: 5), "Request didn't take focus")
        press(.select)
        XCTAssertTrue(waitForFocus(optionsRequest, timeout: 5), "Request didn't open its choices")

        // The 4K version, which the made-believe Seerr turns down.
        focus(optionsRow("4K"), moving: .up)
        press(.select)
        let changed = expectation(for: NSPredicate(format: "label == %@", "Request in 4K"), evaluatedWith: optionsRequest)
        XCTAssertEqual(XCTWaiter().wait(for: [changed], timeout: 5), .completed, "Choosing 4K didn't change Request")
        focus(optionsRequest, moving: .down)
        press(.select)

        // Said in an alert, in Seerr's words, with nothing beside Request.
        let alert = app.alerts["Couldn't Request Sample Suggestion 1"].firstMatch
        XCTAssertTrue(alert.waitForExistence(timeout: 5), "A request turned down didn't say why in an alert")
        XCTAssertTrue(alert.staticTexts["Movie Quota exceeded."].exists, "The alert doesn't give Seerr's reason")
        XCTAssertEqual(requestButton.label, "Request for Preview Server", "Request doesn't offer to ask again")

        // OK closes it, and focus goes back to Request, which can ask again.
        press(.select)
        XCTAssertTrue(alert.waitForNonExistence(timeout: 5), "OK didn't close the alert")
        XCTAssertTrue(focusedAction("Request for Preview Server").waitForExistence(timeout: 5), "Focus didn't go back to Request")
        XCTAssertTrue(requestButton.isEnabled, "Request can't ask again")
    }

    @MainActor
    func testMenuClosesTheChoicesWithoutAsking() throws {
        signInWithSampleSession()
        showSuggestionAtFullScreen()
        XCTAssertTrue(focusedAction("Request for Preview Server").waitForExistence(timeout: 5), "Request didn't take focus")
        press(.select)
        XCTAssertTrue(waitForFocus(optionsRequest, timeout: 5), "Request didn't open its choices")

        // Into a submenu and back out, then closed, the card still showing.
        focus(optionsRow("Root Folder"), moving: .up)
        press(.select)
        XCTAssertTrue(waitForFocus(optionsRow("/movies (Default)"), timeout: 5), "Root Folder didn't open its folders")
        press(.menu)
        XCTAssertTrue(waitForFocus(optionsRow("Root Folder")), "Menu didn't go back out of Root Folder")
        press(.menu)
        XCTAssertTrue(requestOptions.waitForNonExistence(timeout: 5), "Menu didn't close the choices")
        XCTAssertTrue(focusedAction("Request for Preview Server").waitForExistence(timeout: 5), "Focus didn't go back to Request")
        XCTAssertTrue(requestActions.exists, "Closing the choices closed the card")
    }
}
