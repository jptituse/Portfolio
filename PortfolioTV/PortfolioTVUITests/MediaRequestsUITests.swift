import XCTest

/// Requests, for a profile who manages them in Seerr, with the Siri Remote. The sample session has no
/// Seerr, so a debug launch value (`PORTFOLIO_SAMPLE_MEDIA_REQUESTS`) lists sample requests, which
/// approving and declining change in the app alone: four pending, newest first, then one approved and
/// one declined.
final class MediaRequestsUITests: PortfolioUITestCase {
    override var launchEnvironment: [String: String] {
        ["PORTFOLIO_SAMPLE_MEDIA_REQUESTS": "1"]
    }

    func filter(_ title: String) -> XCUIElement {
        app.buttons.matching(identifier: "requests.filter").matching(NSPredicate(format: "label == %@", title)).firstMatch
    }

    func requestPoster(_ title: String) -> XCUIElement {
        app.buttons.matching(identifier: "requests.poster").matching(NSPredicate(format: "label == %@", title)).firstMatch
    }

    var approve: XCUIElement { app.buttons["request.approve"] }
    var decline: XCUIElement { app.buttons["request.decline"] }

    /// Waits for `element`'s label to read `label`, as a button's does once what it did has happened.
    func waitForLabel(of element: XCUIElement, toBe label: String, timeout: TimeInterval = 5) -> Bool {
        let labeled = expectation(for: NSPredicate(format: "label == %@", label), evaluatedWith: element)
        return XCTWaiter().wait(for: [labeled], timeout: timeout) == .completed
    }

    /// Opens Requests from the sidebar, then moves focus into it, onto its first poster.
    func openRequests() {
        signInWithSampleSession()
        for _ in 0..<3 where !sidebarHasFocus() {
            press(.menu)
        }
        let requests = sidebarTab("Requests")
        XCTAssertTrue(requests.waitForExistence(timeout: 5), "The sidebar doesn't list Requests")
        // Below the separator, before Settings.
        XCTAssertGreaterThan(requests.frame.minY, sidebarTab("Home").frame.maxY)
        XCTAssertLessThan(requests.frame.maxY, sidebarTab("Settings").frame.minY)
        focus(requests, moving: .down, orElse: .up)
        press(.select)
        XCTAssertTrue(filter("Pending").waitForExistence(timeout: 5), "Requests didn't open")
        XCTAssertTrue(filter("Pending").isSelected, "Requests didn't start on Pending")
        XCTAssertFalse(requestPoster("Sample Approved Movie").exists, "Pending listed an approved request")
        // The sidebar goes, and focus lands on the filter chosen.
        XCTAssertTrue(waitForFocus(filter("Pending")), "Opening Requests didn't land on Pending")
        focus(requestPoster("Sample Requested Movie 1"), moving: .down)
    }

    @MainActor
    func testApprovingARequestFromItsCardThenItLeavesPending() throws {
        openRequests()

        press(.select)
        XCTAssertTrue(approve.waitForExistence(timeout: 5), "Selecting the request didn't open its card")
        XCTAssertTrue(waitForFocus(approve), "Approve didn't take focus")
        XCTAssertTrue(decline.exists)

        // Approve opens where it goes, on Approve at the panel's bottom, starting on what it asked for.
        press(.select)
        XCTAssertTrue(requestOptions.waitForExistence(timeout: 5), "Approve didn't open where it goes")
        XCTAssertTrue(waitForFocus(optionsRequest), "Focus didn't move into the panel, on Approve")
        XCTAssertEqual(optionsRequest.label, "Approve")
        let profile = optionsRow("Quality Profile")
        XCTAssertTrue(profile.label.contains("Ultra-HD"), "Quality Profile didn't start on the one asked for: \(profile.label)")

        // Another quality profile, then Approve.
        focus(profile, moving: .up)
        press(.select)
        XCTAssertTrue(waitForFocus(optionsRow("Ultra-HD")), "The profiles didn't open on the one chosen")
        focus(optionsRow("HD-1080p"), moving: .up)
        press(.select)
        XCTAssertTrue(waitForFocus(optionsRow("Quality Profile")), "Choosing a profile didn't go back to Quality Profile")
        XCTAssertTrue(optionsRow("Quality Profile").label.contains("HD-1080p"), "Quality Profile doesn't say what's chosen")
        focus(optionsRequest, moving: .down)
        press(.select)
        XCTAssertTrue(requestOptions.waitForNonExistence(timeout: 5), "Approving didn't close the panel")
        XCTAssertTrue(waitForLabel(of: approve, toBe: "Approved"), "Approve didn't say it was approved")
        // Its details say the profile it was approved with.
        let asked = app.descendants(matching: .any).matching(identifier: "detail.request").firstMatch
        XCTAssertTrue(asked.label.contains("HD-1080p"), "The card's details don't say the profile chosen: \(asked.label)")
        XCTAssertTrue(decline.waitForNonExistence(timeout: 5), "Decline stayed once it was approved")
        XCTAssertTrue(approve.hasFocus, "Approve lost focus")

        press(.menu)
        XCTAssertTrue(approve.waitForNonExistence(timeout: 5), "Back didn't close the card")
        XCTAssertTrue(requestPoster("Sample Requested Movie 1").waitForNonExistence(timeout: 5), "The approved request stayed in Pending")
        XCTAssertTrue(waitForFocus(requestPoster("Sample Requested Show 1")), "Focus didn't go to the request that took its place")

        // It's among the approved ones now.
        press(.menu)
        XCTAssertTrue(waitForFocus(filter("Pending")), "Back from a poster didn't go to the filters")
        focus(filter("Approved"), moving: .right)
        XCTAssertTrue(requestPoster("Sample Requested Movie 1").waitForExistence(timeout: 5), "Approved didn't list it")
        XCTAssertTrue(requestPoster("Sample Approved Movie").exists)
        XCTAssertTrue(filter("Approved").isSelected)
    }

    @MainActor
    func testARequestsCardSaysWhoAskedAndGoesOnToItsPageWithApproveAtItsTop() throws {
        openRequests()

        press(.select)
        XCTAssertTrue(waitForFocus(approve), "Approve didn't take focus")
        // Its details say who asked, and the quality profile it gets once approved, not where it's sent.
        let asked = app.descendants(matching: .any).matching(identifier: "detail.request").firstMatch
        XCTAssertTrue(asked.waitForExistence(timeout: 5), "The card doesn't say who asked for it")
        XCTAssertTrue(asked.label.contains("Requested by"), "The card's request details read \(asked.label)")
        let profile = NSPredicate(format: "label CONTAINS %@", "Quality Profile")
        XCTAssertTrue(XCTWaiter().wait(for: [expectation(for: profile, evaluatedWith: asked)], timeout: 5) == .completed, "The card doesn't say the quality profile it gets")
        XCTAssertFalse(asked.label.contains("Sent To"), "The card still says where it's sent")

        // Down goes on to its page, as from a title beyond the server's card, with Approve at its top.
        XCTAssertFalse(detailPage.exists, "Its page showed with its card")
        press(.down)
        XCTAssertTrue(detailPage.waitForExistence(timeout: 5), "Down didn't open its page")
        XCTAssertFalse(focusedAction("Approve").exists, "Down didn't go on into the page")
        press(.menu)
        XCTAssertTrue(detailPage.waitForNonExistence(timeout: 5), "Back didn't go back up to the card")
        XCTAssertTrue(focusedAction("Approve").waitForExistence(timeout: 5), "Back didn't land on Approve")

        // Information opens it at its facts; Back goes back up to the card, onto its first action, as
        // from a title beyond the server's page.
        press(.right)
        press(.right)
        XCTAssertTrue(focusedAction("Information").waitForExistence(timeout: 3), "Right didn't reach Information")
        press(.select)
        XCTAssertTrue(detailPage.waitForExistence(timeout: 5), "Information didn't open its page")
        press(.menu)
        XCTAssertTrue(detailPage.waitForNonExistence(timeout: 5), "Back didn't go back up to the card")
        XCTAssertTrue(focusedAction("Approve").waitForExistence(timeout: 5), "Back didn't land on Approve")

        press(.menu)
        XCTAssertTrue(approve.waitForNonExistence(timeout: 5), "Back didn't close the card")
        XCTAssertTrue(waitForFocus(requestPoster("Sample Requested Movie 1")), "Back didn't land on the request")
    }

    @MainActor
    func testDecliningARequestAsksFirst() throws {
        openRequests()
        focus(requestPoster("Sample Requested Show 1"), moving: .right)

        press(.select)
        XCTAssertTrue(waitForFocus(approve), "Approve didn't take focus")
        focus(decline, moving: .right)
        press(.select)

        let confirm = app.alerts.buttons["Decline"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), "Declining didn't ask first")
        // Beside Cancel, which has focus.
        focus(confirm, moving: .right, orElse: .left)
        press(.select)

        XCTAssertTrue(waitForLabel(of: decline, toBe: "Declined"), "Decline didn't say it was declined")
        XCTAssertTrue(approve.waitForNonExistence(timeout: 5), "Approve stayed once it was declined")

        press(.menu)
        XCTAssertTrue(decline.waitForNonExistence(timeout: 5), "Back didn't close the card")
        XCTAssertTrue(requestPoster("Sample Requested Show 1").waitForNonExistence(timeout: 5), "The declined request stayed in Pending")
        XCTAssertTrue(waitForFocus(requestPoster("Sample Requested Movie 2")), "Focus didn't go to the request that took its place")
    }

    @MainActor
    func testCancellingTheDeclineLeavesItPending() throws {
        openRequests()

        press(.select)
        XCTAssertTrue(waitForFocus(approve), "Approve didn't take focus")
        focus(decline, moving: .right)
        press(.select)
        let cancel = app.alerts.buttons["Cancel"].firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 5), "Declining didn't ask first")
        XCTAssertTrue(waitForFocus(cancel), "Declining should ask with focus on Cancel")
        press(.select)

        XCTAssertTrue(cancel.waitForNonExistence(timeout: 5))
        XCTAssertEqual(decline.label, "Decline")
        XCTAssertTrue(approve.exists)

        press(.menu)
        XCTAssertTrue(waitForFocus(requestPoster("Sample Requested Movie 1")), "Back didn't land on the request, still pending")
    }
}

/// The sidebar of a profile without a Seerr, which lists no Requests.
final class MediaRequestsUnlistedUITests: PortfolioUITestCase {
    @MainActor
    func testTheSidebarDoesntListRequestsWithoutSeerr() throws {
        signInWithSampleSession()
        for _ in 0..<3 where !sidebarHasFocus() {
            press(.menu)
        }

        XCTAssertTrue(sidebarTab("Settings").waitForExistence(timeout: 5))
        XCTAssertFalse(sidebarTab("Requests").exists, "Requests is listed for a profile without Seerr")
    }
}
