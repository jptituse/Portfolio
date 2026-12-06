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

        press(.select)
        XCTAssertTrue(waitForLabel(of: approve, toBe: "Approved"), "Approve didn't say it was approved")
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
