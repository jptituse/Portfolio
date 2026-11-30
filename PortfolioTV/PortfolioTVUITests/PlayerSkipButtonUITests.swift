import XCTest

/// Skipping the parts of what plays that the server has marked, such as an intro, as the system
/// player's contextual actions do. It runs in the simulator, which plays no video: the player opens on
/// a minute and a half of silence written as it starts, which it plays, with segments the test names
/// through a debug launch value.
final class PlayerSkipButtonUITests: PortfolioUITestCase {
    override var launchEnvironment: [String: String] {
        let skipping = name.contains("Automatic") ? "automatic" : "button"
        // An intro from the start, or from 8 seconds in, so playback plays into it.
        let start = name.contains("Later") ? 8 : 0
        return [
            "PORTFOLIO_PLAYBACK_TEST_URL": Self.media.absoluteString,
            "PORTFOLIO_PLAYBACK_TEST_SEGMENTS": "intro:\(start)-60:\(skipping)",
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
    func testClicksDoNothingWithTheButtonUp() {
        openPlayer()
        XCTAssertTrue(waitForFocus(skipButton, timeout: 10))

        press(.right)
        press(.down)

        XCTAssertTrue(skipButton.hasFocus, "Focus should stay on the skip button")
        XCTAssertTrue(skipButton.isEnabled, "The controls shouldn't come over it")
        XCTAssertTrue(waitForElapsed(startingWith: "00:"), "Right shouldn't skip, at \(controls.value ?? "")")
        XCTAssertFalse(app.buttons["player.info.info"].hasFocus, "Down shouldn't open the info panel")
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
    func testMenuPutsItAwayAndTheRemoteDrivesThePlayerAgain() {
        openPlayer()
        XCTAssertTrue(waitForFocus(skipButton, timeout: 10))

        press(.menu)

        XCTAssertTrue(player.exists, "Menu should put the button away, not close the player")
        XCTAssertFalse(skipButton.isEnabled, "Menu should put the button away")
        press(.select)
        XCTAssertTrue(wait(for: player, valueIs: "paused"), "Select should pause again once the button's away")
    }

    @MainActor
    func testAnAutomaticIntroIsSkippedAsPlaybackStarts() {
        openPlayer()

        XCTAssertTrue(waitForElapsed(startingWith: "01:0", timeout: 10), "The intro should be skipped, not at \(controls.value ?? "")")
        XCTAssertFalse(skipButton.exists, "Skipping by itself shows no button")
    }
}
