import XCTest

/// Drives the app with the Siri Remote, the way a viewer would. Each test launches it with a Keychain
/// service and settings of its own, so it starts signed out, with Settings as they come.
class PortfolioUITestCase: XCTestCase {
    var app: XCUIApplication!
    let remote = XCUIRemote.shared

    /// What a test class adds to the app's launch environment.
    var launchEnvironment: [String: String] { [:] }

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchEnvironment["PORTFOLIO_KEYCHAIN_SERVICE"] = "ui-tests-\(UUID().uuidString)"
        app.launchEnvironment["PORTFOLIO_DEFAULTS_SUITE"] = "ui-tests-\(UUID().uuidString)"
        app.launchEnvironment.merge(launchEnvironment) { $1 }
        app.launch()
    }


    func signInWithSampleSession() {
        let sampleSession = app.buttons["Continue with a Sample Session (Debug)"]
        XCTAssertTrue(sampleSession.waitForExistence(timeout: 10))
        focus(sampleSession, moving: .down)
        press(.select)
        XCTAssertTrue(home.waitForExistence(timeout: 10), "The signed-in app didn't appear")
    }

    /// What shows once Home has opened: its Try Again button, since the sample session's server
    /// doesn't exist, unless a test class shows the sample row there.
    var home: XCUIElement {
        homeRetry
    }

    /// An item's page, below its full-screen card.
    var detailPage: XCUIElement {
        app.descendants(matching: .any)["detail.page"]
    }

    /// Home's Try Again button. The sample session's server doesn't exist, so Home says it can't reach
    /// it and offers to try again.
    var homeRetry: XCUIElement {
        app.buttons["home.retry"]
    }

    /// The sample session's tile on the profile picker.
    var sampleProfile: XCUIElement {
        app.buttons["Preview User"]
    }

    /// Signs the sample profile out in Settings, back to the profile picker. It's the only account on
    /// its server, so Settings offers to remove the server too; it doesn't.
    func signOut() {
        goToTab("Settings")
        openSettings("Profile & Accounts")
        // The profile's server, which signs its account out.
        openProfileServer()
        focus(settingsRow("Sign Out"), moving: .down)
        press(.select)
        let signOutOnly = app.alerts.buttons["Sign Out Only"].firstMatch
        XCTAssertTrue(signOutOnly.waitForExistence(timeout: 5), "Signing out should ask first")
        focus(signOutOnly, moving: .down, orElse: .up)
        press(.select)
    }

    /// A row of the Settings menu showing, by its title: the list's cell, which is what takes focus,
    /// labeled with the row's title, then its value. Asking for the cell around the row's button
    /// instead (`containing`) took minutes.
    func settingsRow(_ title: String, index: Int = 0) -> XCUIElement {
        app.cells.matching(NSPredicate(format: "label == %@ OR label BEGINSWITH %@", title, "\(title), ")).element(boundBy: index)
    }

    /// Whether a Settings row shows `value`.
    func settingsRow(_ title: String, shows value: String) -> Bool {
        settingsRow(title).label == "\(title), \(value)"
    }

    /// From Profile & Accounts, opens Servers, then the sample profile's server's page.
    func openProfileServer() {
        focus(settingsRow("Servers"), moving: .down)
        press(.select)
        let server = settingsRow("Preview Server")
        XCTAssertTrue(waitForFocus(server), "Focus didn't land on the profile's server in Servers")
        press(.select)
    }

    /// Moves focus to a Settings row, by its title, and selects it, then lets the next menu arrive. Right
    /// first, out of the sidebar, where focus stays as a section opens.
    func openSettings(_ title: String) {
        focus(settingsRow(title), moving: .right, orElse: .down, .up)
        press(.select)
    }

    /// Signs in and moves focus to the sample row's first poster.
    func focusFirstPoster() {
        signInWithSampleSession()
        focus(poster("Sample Movie 1"), moving: .right, orElse: .down)
    }

    var fullScreenDetail: XCUIElement {
        app.descendants(matching: .any)["detail.fullScreen"]
    }

    /// A movie beyond the server's Request, on its full-screen card or at its page's top. Both are there
    /// while the page shows, and say the same.
    var requestButton: XCUIElement {
        app.buttons.matching(identifier: "request.button").firstMatch
    }

    /// A movie beyond the server's full-screen card's Request and Information.
    var requestActions: XCUIElement {
        app.descendants(matching: .any).matching(identifier: "request.actions").firstMatch
    }

    /// Request's panel of choices, for a movie, a show or a collection beyond the server.
    var requestOptions: XCUIElement {
        app.descendants(matching: .any)["request.options"]
    }

    /// The row of Request's panel with `title` in its label, which a submenu's row follows with what's
    /// chosen in it, a season with how many episodes it has or where asking for it has got to, and a
    /// collection's movie with the year it came out or where asking for it has got to.
    func optionsRow(_ title: String) -> XCUIElement {
        requestOptions.buttons.matching(NSPredicate(format: "label CONTAINS %@", title)).firstMatch
    }

    /// Request, the button at the bottom of its panel, under whichever of its menus is open.
    var optionsRequest: XCUIElement {
        requestOptions.buttons["menu.footer"]
    }

    /// Whether a row of Request's panel that can be picked becomes picked, or unpicked, within a few
    /// seconds.
    func waitForSelection(of row: XCUIElement, is selected: Bool) -> Bool {
        let picked = expectation(for: NSPredicate(format: "isSelected == %@", NSNumber(value: selected)), evaluatedWith: row)
        return XCTWaiter.wait(for: [picked], timeout: 5) == .completed
    }

    /// A show's Request panel's Seasons row, labeled with the seasons picked: Request's own label can name
    /// seasons too.
    var seasonsRow: XCUIElement {
        requestOptions.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Seasons")).firstMatch
    }

    /// A collection's Request panel's Movies row, labeled with the movies picked: Request's own label
    /// names movies too.
    var moviesRow: XCUIElement {
        requestOptions.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Movies")).firstMatch
    }

    /// The button with focus, if it's labeled `label`, such as Request's title or Information: there can
    /// be several of each, on a full-screen card and its page and hidden on platters.
    func focusedAction(_ label: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label == %@ AND hasFocus == true", label)).firstMatch
    }

    func platter(_ title: String) -> XCUIElement {
        app.buttons.matching(identifier: "carousel.platter").matching(NSPredicate(format: "label == %@", title)).firstMatch
    }

    /// Focus lands at the end of a transition, so this waits for it rather than checking once.
    func waitForFocus(_ element: XCUIElement, timeout: TimeInterval = 3) -> Bool {
        let focused = expectation(for: NSPredicate(format: "hasFocus == true"), evaluatedWith: element)
        return XCTWaiter().wait(for: [focused], timeout: timeout) == .completed
    }

    /// A poster widens a few seconds after it gets focus.
    func waitForWidth(of element: XCUIElement, toExceed width: CGFloat, timeout: TimeInterval = 9) -> Bool {
        let wider = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in element.frame.width > width }, object: nil)
        return XCTWaiter().wait(for: [wider], timeout: timeout) == .completed
    }

    /// One of Search's filters, by its title.
    func searchFilter(_ title: String) -> XCUIElement {
        app.buttons.matching(identifier: "search.filter").matching(NSPredicate(format: "label == %@", title)).firstMatch
    }

    func poster(_ title: String) -> XCUIElement {
        app.buttons.matching(identifier: "browse.poster").matching(NSPredicate(format: "label == %@", title)).firstMatch
    }

    /// From a tab's browsing view, selects the first poster and checks it opens as a platter.
    func openCarousel() {
        // Down from a header's buttons can land on a later poster.
        focus(poster("Sample Movie 1"), moving: .right, orElse: .down, .left)
        press(.select)
        XCTAssertTrue(platter("Sample Movie 1").waitForExistence(timeout: 5), "The poster didn't open")
        XCTAssertTrue(waitForFocus(platter("Sample Movie 1")), "The preview didn't start on the chosen item")
    }

    /// From the preview, presses Menu and checks the row closes onto `title`'s poster, in view.
    func closePreview(onto title: String) {
        press(.menu)
        XCTAssertTrue(platter(title).waitForNonExistence(timeout: 5), "Menu didn't close the preview")
        XCTAssertTrue(waitForFocus(poster(title)), "Closing didn't land on \(title)")
        XCTAssertTrue(app.frame.contains(poster(title).frame), "\(title) closed off screen")
    }

    func sidebarTab(_ title: String) -> XCUIElement {
        app.cells.containing(NSPredicate(format: "label == %@", title)).firstMatch
    }

    let sidebarSections = ["Search", "Home", "Settings"]

    /// Text only that tab's view shows, to confirm which tab is showing.
    let tabMessages = [
        // Until something's typed.
        "Search": "Search for movies, shows, episodes and people.",
    ]

    /// Opens the sidebar (Menu from a tab's root brings focus back to it), moves to `title` and selects it.
    func goToTab(_ title: String) {
        for _ in 0..<3 where !sidebarHasFocus() {
            press(.menu)
        }
        XCTAssertTrue(sidebarHasFocus(), "Couldn't bring focus to the sidebar")
        focus(sidebarTab(title), moving: .down, orElse: .up)
        press(.select)
        // Settings' first menu, what Home shows, else the message only that tab's view shows.
        let shown = switch title {
        case "Settings": settingsRow("Appearance")
        case "Home": home
        default: app.staticTexts[tabMessages[title] ?? title]
        }
        XCTAssertTrue(shown.waitForExistence(timeout: 5), "\(title) didn't open. Hierarchy:\n\(app.debugDescription)")
    }

    func sidebarHasFocus() -> Bool {
        sidebarSections.contains { sidebarTab($0).hasFocus }
    }

    /// Presses `direction` (then each of `fallbacks` in turn) until `element` has focus.
    func focus(_ element: XCUIElement, moving direction: XCUIRemote.Button, orElse fallbacks: XCUIRemote.Button...) {
        guard element.waitForExistence(timeout: 5) else {
            XCTFail("\(element) doesn't exist. Hierarchy:\n\(app.debugDescription)")
            return
        }
        for button in [direction] + fallbacks {
            for _ in 0..<6 {
                if element.hasFocus { return }
                press(button)
            }
        }
        let focused = app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == true")).firstMatch
        XCTAssertTrue(element.hasFocus, "Couldn't move focus to \(element): it's on \(focused.exists ? focused.debugDescription : "nothing")")
    }

    func press(_ button: XCUIRemote.Button, times: Int = 1) {
        for _ in 0..<times {
            remote.press(button)
            // Let focus and navigation animations settle before the next check.
            Thread.sleep(forTimeInterval: 0.6)
        }
    }
}
