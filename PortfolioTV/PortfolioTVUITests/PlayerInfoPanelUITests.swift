import XCTest

/// The player's info panel, driven with the remote as the system player's is: Down opens it on its
/// chosen tab, focus resting on another tab chooses it, Down goes into a tab and Up back out, and Up
/// from the tabs or Menu closes it. It runs in the simulator: the player opens on a debug test media
/// file that doesn't exist, so nothing plays, but the controls and the panel work the same, with the
/// test media's made-up info.
final class PlayerInfoPanelUITests: PortfolioUITestCase {
    override var launchEnvironment: [String: String] {
        var environment = ["PORTFOLIO_PLAYBACK_TEST_URL": "file:///nonexistent/Info%20Panel%20Test.mp3"]
        // The panel closes by itself sooner, for the test of what keeps it open.
        if name.contains("StaysOpen") { environment["PORTFOLIO_INFO_TIMEOUT"] = "\(Self.shortInfoTimeout)" }
        return environment
    }

    /// How long the panel stays open without a press, in seconds, where a test shortens it.
    static let shortInfoTimeout = 3.0

    /// The Stats tab's columns, each a button.
    private var statsColumns: XCUIElementQuery {
        app.buttons.matching(identifier: "player.info.statsColumn")
    }

    private var statsPopover: XCUIElement {
        app.descendants(matching: .any)["player.info.statsPopover"]
    }

    /// Opens the panel and moves to the Stats tab, then Down to its first column.
    private func focusFirstStatsColumn() {
        press(.down)
        XCTAssertTrue(waitForFocus(tab("info")))
        press(.right, times: 2)
        XCTAssertTrue(waitForSelection(of: tab("stats")))
        press(.down)
        XCTAssertTrue(waitForFocus(statsColumns.firstMatch), "Down from Stats should land on its first column")
    }

    private var player: XCUIElement {
        app.otherElements["player"]
    }

    private func tab(_ name: String) -> XCUIElement {
        app.buttons["player.info.\(name)"]
    }

    private var startOver: XCUIElement {
        app.buttons["player.info.startOver"]
    }

    /// Signs in, which opens the player on the test media, and waits for it.
    private func openPlayer() {
        let sampleSession = app.buttons["Continue with a Sample Session (Debug)"]
        XCTAssertTrue(sampleSession.waitForExistence(timeout: 10))
        focus(sampleSession, moving: .down)
        press(.select)
        XCTAssertTrue(player.waitForExistence(timeout: 20), "The player didn't open")
    }

    @MainActor
    func testDownOpensThePanelOnInfoAndUpFromTheTabsClosesIt() {
        openPlayer()
        press(.down)
        XCTAssertTrue(waitForFocus(tab("info")), "Down should open the panel with focus on Info")
        XCTAssertTrue(tab("info").isSelected)

        press(.down)
        XCTAssertTrue(waitForFocus(startOver), "Down from Info should land on Start Over")
        press(.up)
        XCTAssertTrue(waitForFocus(tab("info")), "Up from the content should land on the chosen tab")
        // And stay there: the panel closing would take focus away once it had gone down.
        Thread.sleep(forTimeInterval: 1)
        XCTAssertTrue(tab("info").hasFocus, "Up from the content shouldn't close the panel")

        press(.up)
        XCTAssertTrue(waitForNoFocus(in: ["info", "cast", "stats"]), "Up from the tabs should close the panel")
        // Down opens it again, on the tab chosen last.
        press(.down)
        XCTAssertTrue(waitForFocus(tab("info")))
    }

    @MainActor
    func testDownWithTheControlsUpOpensThePanelOnItsTab() {
        openPlayer()
        // Play/Pause twice shows the controls, playing on.
        press(.playPause, times: 2)
        XCTAssertTrue(app.otherElements["player.controls"].waitForExistence(timeout: 3))

        press(.down)
        XCTAssertTrue(waitForFocus(tab("info")), "Down with the controls up should open the panel on its tab")
    }

    @MainActor
    func testDownJustAsTheControlsHideIsntLost() {
        openPlayer()
        remote.press(.playPause)
        remote.press(.playPause)
        // The controls hide 5 s after the last press while it plays, fading over 0.3 s.
        Thread.sleep(forTimeInterval: 5.1)

        remote.press(.down)
        XCTAssertTrue(waitForFocus(tab("info")), "A Down as the controls hide should still open the panel on its tab")
    }

    @MainActor
    func testOpeningAgainQuicklyStillLandsOnTheTab() {
        openPlayer()
        remote.press(.down)
        remote.press(.menu)
        remote.press(.down)
        XCTAssertTrue(waitForFocus(tab("info")), "Opening, closing and opening again quickly should land on the tab")

        remote.press(.up)
        remote.press(.down)
        XCTAssertTrue(waitForFocus(tab("info")), "Closing from the tabs and opening at once should land on the tab")
    }

    @MainActor
    func testFocusRestingOnATabChoosesItAndThePanelRemembersIt() {
        openPlayer()
        press(.down)
        XCTAssertTrue(waitForFocus(tab("info")))

        press(.right)
        XCTAssertTrue(waitForFocus(tab("cast")))
        XCTAssertTrue(waitForSelection(of: tab("cast")), "Resting on Cast should choose it")
        press(.down)
        XCTAssertTrue(waitForFocus(app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Ada Lovelace")).firstMatch), "Down from Cast should land on its first person")

        press(.menu)
        XCTAssertTrue(waitForNoFocus(in: ["info", "cast", "stats"]), "Menu should close the panel")
        press(.down)
        XCTAssertTrue(waitForFocus(tab("cast")), "The panel should open again on the tab chosen last")
    }

    @MainActor
    func testTheOverviewShowsWholeOnSelectAndMenuGoesBackToIt() {
        openPlayer()
        press(.down)
        XCTAssertTrue(waitForFocus(tab("info")))
        press(.down)
        XCTAssertTrue(waitForFocus(startOver))
        press(.left)
        let overview = app.buttons["player.info.overview"]
        XCTAssertTrue(waitForFocus(overview), "Left from the actions should reach the overview")

        press(.select)
        let whole = app.descendants(matching: .any)["player.info.overviewText"]
        XCTAssertTrue(whole.waitForExistence(timeout: 3), "Select should show all of the overview")
        press(.menu)
        XCTAssertTrue(whole.waitForNonExistence(timeout: 3))
        XCTAssertTrue(waitForFocus(overview), "Menu should go back to the overview, the panel still open")
    }

    @MainActor
    func testTheStatsTabShowsItsCard() {
        openPlayer()
        press(.down)
        XCTAssertTrue(waitForFocus(tab("info")))
        press(.right, times: 2)
        XCTAssertTrue(waitForFocus(tab("stats")))
        XCTAssertTrue(waitForSelection(of: tab("stats")))

        XCTAssertTrue(app.descendants(matching: .any)["player.info.statsCard"].waitForExistence(timeout: 3), "Stats should show its card")
    }

    @MainActor
    func testSelectOpensAStatsColumnWholeAndMenuGoesBackToIt() {
        openPlayer()
        focusFirstStatsColumn()
        let column = statsColumns.firstMatch
        let title = column.label

        press(.select)
        XCTAssertTrue(statsPopover.waitForExistence(timeout: 3), "Select should open the column whole")
        XCTAssertTrue(statsPopover.buttons.firstMatch.label.hasPrefix(title), "The open column should show its header")
        press(.menu)
        XCTAssertTrue(statsPopover.waitForNonExistence(timeout: 3), "Menu should close the column")
        XCTAssertTrue(waitForFocus(statsColumns.matching(NSPredicate(format: "label == %@", title)).firstMatch), "Menu should go back to the column")
    }

    @MainActor
    func testThePanelStaysOpenWithFocusOnAStatsColumn() {
        openPlayer()
        focusFirstStatsColumn()
        let column = statsColumns.firstMatch

        // Well past when it would close by itself.
        Thread.sleep(forTimeInterval: Self.shortInfoTimeout * 2)
        XCTAssertTrue(column.hasFocus, "The panel should stay open with focus on a column")

        // Open whole, too.
        press(.select)
        XCTAssertTrue(statsPopover.waitForExistence(timeout: 3))
        Thread.sleep(forTimeInterval: Self.shortInfoTimeout * 2)
        XCTAssertTrue(statsPopover.exists, "The column should stay open")
        press(.menu)
        XCTAssertTrue(waitForFocus(column))

        // Back on the tabs, it closes by itself again.
        press(.up)
        XCTAssertTrue(waitForFocus(tab("stats")))
        XCTAssertTrue(waitForNoFocus(in: ["info", "cast", "stats"], timeout: Self.shortInfoTimeout + 3), "Back on the tabs, the panel should close by itself")
    }

    @MainActor
    func testItClosesByItselfAfterEightSecondsWithoutAPress() {
        openPlayer()
        press(.down)
        XCTAssertTrue(waitForFocus(tab("info")))
        XCTAssertTrue(waitForNoFocus(in: ["info", "cast", "stats"], timeout: 12), "The panel should close by itself")
    }

    /// Waits until none of the panel's tabs has focus.
    private func waitForNoFocus(in tabs: [String], timeout: TimeInterval = 3) -> Bool {
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate { [self] _, _ in
            tabs.allSatisfy { !tab($0).hasFocus }
        }, object: nil)
        return XCTWaiter().wait(for: [gone], timeout: timeout) == .completed
    }

    private func waitForSelection(of element: XCUIElement, timeout: TimeInterval = 3) -> Bool {
        let selected = expectation(for: NSPredicate(format: "isSelected == true"), evaluatedWith: element)
        return XCTWaiter().wait(for: [selected], timeout: timeout) == .completed
    }
}
