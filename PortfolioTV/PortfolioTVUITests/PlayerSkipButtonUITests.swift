import XCTest

/// Skipping the parts of what plays that the server has marked, such as an intro, as the system
/// player's contextual actions do. It runs in the simulator, which plays no video: the player opens on
/// a minute and a half of silence written as it starts, which it plays, with segments the test names
/// through a debug launch value.
final class PlayerSkipButtonUITests: PortfolioUITestCase {
    override var launchEnvironment: [String: String] {
        let skipping = name.contains("Automatic") ? "automatic" : "button"
        // An intro from the start, or from 8 seconds in, so playback plays into it: for a button that goes
        // by itself, once the test is watching for it.
        let start = name.contains("Later") || name.contains("GoesByItself") ? 8 : 0
        return [
            "PORTFOLIO_PLAYBACK_TEST_URL": Self.media.absoluteString,
            "PORTFOLIO_PLAYBACK_TEST_SEGMENTS": "intro:\(start)-60:\(skipping)",
            // Long enough that the button doesn't go by itself while a test drives it, but where a test
            // waits for it to go.
            "PORTFOLIO_SKIP_BUTTON_TIMEOUT": name.contains("GoesByItself") ? "4" : "60",
        ]
    }

    /// A minute and a half of silence, as a WAV, which the simulator plays.
    static let media: URL = {
        let url = FileManager.default.temporaryDirectory.appending(path: "Skip Test.wav")
        let rate = 8_000
        let samples = rate * 90
        var data = Data()
        func append<Value: FixedWidthInteger>(_ value: Value) {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        data.append(contentsOf: Array("RIFF".utf8))
        append(UInt32(36 + samples * 2))
        data.append(contentsOf: Array("WAVEfmt ".utf8))
        // 16-bit PCM, mono.
        append(UInt32(16))
        append(UInt16(1))
        append(UInt16(1))
        append(UInt32(rate))
        append(UInt32(rate * 2))
        append(UInt16(2))
        append(UInt16(16))
        data.append(contentsOf: Array("data".utf8))
        append(UInt32(samples * 2))
        data.append(Data(count: samples * 2))
        try? data.write(to: url)
        return url
    }()

    private var player: XCUIElement {
        app.otherElements["player"]
    }

    private var skipButton: XCUIElement {
        app.buttons["player.skip"]
    }

    /// The skip button at the end of the info panel's tabs, with the controls up.
    private var skipInControls: XCUIElement {
        app.buttons["player.info.skip"]
    }

    private func tab(_ name: String) -> XCUIElement {
        app.buttons["player.info.\(name)"]
    }

    /// Whether any of the menu buttons beside the title has focus.
    private var menusHaveFocus: Bool {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'player.' AND hasFocus == true"))
            .allElementsBoundByIndex.contains { !$0.identifier.hasPrefix("player.info") && $0.identifier != "player.skip" }
    }

    /// The transport bar, whose value is the elapsed time, then the time left.
    private var controls: XCUIElement {
        app.otherElements["player.controls"]
    }

    /// Signs in, which opens the player on the test media, and waits for it to play.
    private func openPlayer() {
        let sampleSession = app.buttons["Continue with a Sample Session (Debug)"]
        XCTAssertTrue(sampleSession.waitForExistence(timeout: 10))
        focus(sampleSession, moving: .down)
        press(.select)
        XCTAssertTrue(player.waitForExistence(timeout: 20), "The player didn't open")
        XCTAssertTrue(wait(for: player, valueIs: "playing", timeout: 20), "The test media didn't play")
    }

    private func wait(for element: XCUIElement, valueIs value: String, timeout: TimeInterval = 5) -> Bool {
        let matches = expectation(for: NSPredicate(format: "value == %@", value), evaluatedWith: element)
        return XCTWaiter().wait(for: [matches], timeout: timeout) == .completed
    }

    /// Waits until the elapsed time starts with `prefix`, such as "01:0".
    private func waitForElapsed(startingWith prefix: String, timeout: TimeInterval = 5) -> Bool {
        let matches = expectation(for: NSPredicate(format: "value BEGINSWITH %@", prefix), evaluatedWith: controls)
        return XCTWaiter().wait(for: [matches], timeout: timeout) == .completed
    }

    @MainActor
    func testTheButtonTakesFocusAndSelectPlaysFromTheIntrosEnd() {
        openPlayer()
        XCTAssertTrue(skipButton.waitForExistence(timeout: 10), "Playback in the intro should offer to skip it")
        XCTAssertEqual(skipButton.label, "Skip Intro")
        XCTAssertTrue(waitForFocus(skipButton), "The skip button should take focus as it shows")

        press(.select)

        XCTAssertTrue(skipButton.waitForNonExistence(timeout: 3), "Skipping should take the button away")
        XCTAssertTrue(waitForElapsed(startingWith: "01:0"), "Select should play from the intro's end, not \(controls.value ?? "")")
        XCTAssertEqual(player.value as? String, "playing", "Skipping shouldn't pause")
    }

    @MainActor
    func testTheButtonArrivesLaterWithFocus() {
        openPlayer()
        XCTAssertFalse(skipButton.exists, "Before the intro, there's nothing to skip")

        XCTAssertTrue(skipButton.waitForExistence(timeout: 12), "Playing into the intro should offer to skip it")
        XCTAssertTrue(waitForFocus(skipButton), "The skip button should take focus as it shows")
    }

    @MainActor
    func testAMoveBringsUpTheControlsWithTheButtonAtTheEndOfTheTabs() {
        openPlayer()
        XCTAssertTrue(waitForFocus(skipButton, timeout: 10))

        press(.right)

        XCTAssertTrue(skipInControls.waitForExistence(timeout: 3), "The skip button should wait among the tabs with the controls")
        XCTAssertEqual(skipInControls.label, "Skip Intro")
        XCTAssertFalse(skipButton.isEnabled, "The controls should come over the button at the corner")
        XCTAssertTrue(waitForElapsed(startingWith: "00:"), "Right shouldn't skip, at \(controls.value ?? "")")
        XCTAssertGreaterThan(skipInControls.frame.minX, tab("stats").frame.maxX + 500, "It should sit at the trailing end of the tabs' row")
        XCTAssertEqual(skipInControls.frame.midY, tab("info").frame.midY, accuracy: 1, "It should sit in the tabs' row")

        // Down from the transport bar reaches it, before the info panel, and Select skips.
        press(.down)
        XCTAssertTrue(waitForFocus(skipInControls), "Down should move to the skip button")
        XCTAssertFalse(tab("info").hasFocus, "Down shouldn't open the info panel while there's a skip button")
        press(.select)
        XCTAssertTrue(waitForElapsed(startingWith: "01:0"), "Select should play from the intro's end, not \(controls.value ?? "")")
        XCTAssertTrue(skipInControls.waitForNonExistence(timeout: 3), "Skipping should take the button away")
        XCTAssertEqual(player.value as? String, "playing", "Skipping shouldn't pause")
    }

    @MainActor
    func testUpFromTheButtonAmongTheTabsGoesBackToTheTransportBar() {
        openPlayer()
        XCTAssertTrue(waitForFocus(skipButton, timeout: 10))
        press(.up)
        XCTAssertTrue(skipInControls.waitForExistence(timeout: 3))
        press(.down)
        XCTAssertTrue(waitForFocus(skipInControls))

        press(.up)

        let left = expectation(for: NSPredicate(format: "hasFocus == false"), evaluatedWith: skipInControls)
        XCTAssertEqual(XCTWaiter().wait(for: [left], timeout: 3), .completed, "Up should leave the skip button")
        XCTAssertFalse(menusHaveFocus, "Up should land on the transport bar, not the menus")
        press(.select)
        XCTAssertTrue(wait(for: player, valueIs: "paused"), "Select on the transport bar should pause")
    }

    @MainActor
    func testLeftFromTheButtonAmongTheTabsOpensTheInfoPanelOnTheTabBesideIt() {
        openPlayer()
        XCTAssertTrue(waitForFocus(skipButton, timeout: 10))
        press(.up)
        XCTAssertTrue(skipInControls.waitForExistence(timeout: 3))
        press(.down)
        XCTAssertTrue(waitForFocus(skipInControls))

        press(.left)

        XCTAssertTrue(waitForFocus(tab("stats"), timeout: 3), "Left should open the info panel on the tab beside the skip button")
        XCTAssertTrue(skipInControls.exists, "The skip button should still wait at the end of the tabs")
        press(.left)
        XCTAssertTrue(waitForFocus(tab("cast")), "Left should go on along the tabs")
        press(.right, times: 2)
        XCTAssertTrue(waitForFocus(skipInControls), "Right from the last tab should come back to the skip button")
    }

    @MainActor
    func testDownFromTheButtonAtTheCornerOpensTheInfoPanelWithTheButtonAtTheEndOfTheTabs() {
        openPlayer()
        XCTAssertTrue(waitForFocus(skipButton, timeout: 10))

        press(.down)
        XCTAssertTrue(waitForFocus(tab("info")), "Down should open the info panel on its tab")
        press(.right, times: 3)
        XCTAssertTrue(waitForFocus(skipInControls), "Right from the last tab should reach the skip button")

        press(.select)
        XCTAssertTrue(waitForElapsed(startingWith: "01:0"), "Select should play from the intro's end, not \(controls.value ?? "")")
        XCTAssertTrue(skipInControls.waitForNonExistence(timeout: 3), "Skipping should take the button away")
        XCTAssertTrue(waitForFocus(tab("stats")), "Focus should go back to the chosen tab")
    }

    @MainActor
    func testPlayPauseBringsTheControlsBackOverIt() {
        openPlayer()
        XCTAssertTrue(waitForFocus(skipButton, timeout: 10))

        press(.playPause)
        XCTAssertTrue(wait(for: player, valueIs: "paused"), "Play/Pause should pause")
        XCTAssertFalse(skipButton.isEnabled, "The skip button should go as the controls come")

        // Playing, the controls hide again, and the button comes back with focus.
        press(.playPause)
        XCTAssertTrue(wait(for: player, valueIs: "playing"))
        XCTAssertTrue(waitForFocus(skipButton, timeout: 10), "The skip button should come back as the controls hide")
    }

    @MainActor
    func testMenuPutsItAwayUntilTheControlsNextHideAndTheRemoteDrivesThePlayerAgain() {
        openPlayer()
        XCTAssertTrue(waitForFocus(skipButton, timeout: 10))

        press(.menu)

        XCTAssertTrue(player.exists, "Menu should put the button away, not close the player")
        XCTAssertFalse(skipButton.isEnabled, "Menu should put the button away")
        press(.select)
        XCTAssertTrue(wait(for: player, valueIs: "paused"), "Select should pause again once the button's away")

        // Playing, the controls hide again, and the button comes back with them gone.
        press(.playPause)
        XCTAssertTrue(wait(for: player, valueIs: "playing"))
        XCTAssertTrue(waitForFocus(skipButton, timeout: 10), "The button should come back with focus as the controls hide")
    }

    @MainActor
    func testTheButtonGoesByItselfAndWaitsAmongTheTabs() {
        openPlayer()
        XCTAssertTrue(waitForFocus(skipButton, timeout: 15))

        let gone = expectation(for: NSPredicate(format: "isEnabled == false"), evaluatedWith: skipButton)
        XCTAssertEqual(XCTWaiter().wait(for: [gone], timeout: 8), .completed, "The button should go after a while without a press")
        XCTAssertTrue(player.exists)
        XCTAssertEqual(player.value as? String, "playing", "Its going shouldn't touch playback")

        // The controls bring it back among the tabs, where it skips.
        press(.right)
        XCTAssertTrue(skipInControls.waitForExistence(timeout: 3), "The skip button should wait among the tabs with the controls")
        press(.down)
        XCTAssertTrue(waitForFocus(skipInControls), "Down should move to the skip button")
        press(.select)
        XCTAssertTrue(waitForElapsed(startingWith: "01:0"), "Select should play from the intro's end, not \(controls.value ?? "")")
    }

    @MainActor
    func testTheButtonGoesByItselfAndComesBackForAsLongAsTheControlsHide() {
        openPlayer()
        XCTAssertTrue(waitForFocus(skipButton, timeout: 15))
        let gone = expectation(for: NSPredicate(format: "isEnabled == false"), evaluatedWith: skipButton)
        XCTAssertEqual(XCTWaiter().wait(for: [gone], timeout: 8), .completed, "The button should go after a while without a press")

        // The controls come, and as they go it comes back, with focus, for as long again.
        press(.right)
        XCTAssertTrue(skipInControls.waitForExistence(timeout: 3), "The skip button should wait among the tabs with the controls")
        XCTAssertTrue(waitForFocus(skipButton, timeout: 10), "The button should come back with focus as the controls hide")
        let goneAgain = expectation(for: NSPredicate(format: "isEnabled == false"), evaluatedWith: skipButton)
        XCTAssertEqual(XCTWaiter().wait(for: [goneAgain], timeout: 8), .completed, "The button should go again after a while without a press")
    }

    @MainActor
    func testAnAutomaticIntroIsSkippedAsPlaybackStarts() {
        openPlayer()

        XCTAssertTrue(waitForElapsed(startingWith: "01:0", timeout: 10), "The intro should be skipped, not at \(controls.value ?? "")")
        XCTAssertFalse(skipButton.exists, "Skipping by itself shows no button")
    }
}
