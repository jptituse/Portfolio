import XCTest

/// Up Next: as an episode's credits start where they run to its end, else 10 seconds before its end, the
/// player offers the next episode as Settings' Credits says, a thumbnail where the skip button shows, and
/// plays it in the same player. It runs in the simulator, which
/// plays no video: the player opens on silence written as it starts, with credits the test names through
/// a debug launch value, and offers more silence as the next episode.
final class PlayerUpNextUITests: PortfolioUITestCase {
    override var launchEnvironment: [String: String] {
        var environment = [
            "PORTFOLIO_PLAYBACK_TEST_URL": Self.media(named: "Up Next Test", seconds: 40).absoluteString,
            "PORTFOLIO_PLAYBACK_TEST_NEXT_URL": Self.media(named: "The Next Episode", seconds: 40).absoluteString,
            // The credits from 8 seconds in to the end, so playback plays into them.
            "PORTFOLIO_PLAYBACK_TEST_SEGMENTS": "credits:8-40:off",
            "PORTFOLIO_UP_NEXT_COUNTDOWN": name.contains("Countdown") ? "3" : "120",
        ]
        if name.contains("Automatic") { environment["PORTFOLIO_PLAYBACK_TEST_CREDITS"] = "automatic" }
        if name.contains("WithCreditsOff") { environment["PORTFOLIO_PLAYBACK_TEST_CREDITS"] = "off" }
        if name.contains("WithoutCredits") { environment["PORTFOLIO_PLAYBACK_TEST_SEGMENTS"] = "" }
        if name.contains("Scene") { environment["PORTFOLIO_PLAYBACK_TEST_SEGMENTS"] = "credits:8-25:off" }
        // Room to reach the Up Next tab before the credits start.
        if name.contains("Tab") { environment["PORTFOLIO_PLAYBACK_TEST_SEGMENTS"] = "credits:30-40:off" }
        if name.contains("ToTheEnd") {
            environment["PORTFOLIO_PLAYBACK_TEST_URL"] = Self.media(named: "Short Up Next Test", seconds: 14).absoluteString
            environment["PORTFOLIO_PLAYBACK_TEST_SEGMENTS"] = "credits:4-14:off"
        }
        return environment
    }

    /// `seconds` of silence, as a WAV, which the simulator plays.
    static func media(named name: String, seconds: Int) -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(name).wav")
        let rate = 8_000
        let samples = rate * seconds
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
    }

    private var player: XCUIElement {
        app.otherElements["player"]
    }

    /// The next episode's thumbnail, at the corner.
    private var thumbnail: XCUIElement {
        app.buttons["player.upNext"]
    }

    /// The transport bar, labeled with what's playing, whose value is the elapsed time, then the time left.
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

    /// Waits until the next episode plays in the player: the transport bar says its name, from its start.
    private func waitForTheNextEpisode(timeout: TimeInterval = 10) -> Bool {
        let next = expectation(for: NSPredicate(format: "label == 'The Next Episode' AND value BEGINSWITH '00:0'"), evaluatedWith: controls)
        return XCTWaiter().wait(for: [next], timeout: timeout) == .completed
    }

    @MainActor
    func testTheThumbnailComesAsTheCreditsStartWithFocusWhereTheSkipButtonShows() {
        openPlayer()
        XCTAssertFalse(thumbnail.exists, "Before the credits, nothing's offered")

        XCTAssertTrue(thumbnail.waitForExistence(timeout: 12), "The credits starting should offer the next episode")
        XCTAssertTrue(waitForFocus(thumbnail), "The thumbnail should take focus once it shows")
        XCTAssertTrue(thumbnail.label.contains("Test Show"), "The thumbnail should name the show, not \(thumbnail.label)")
        XCTAssertTrue(thumbnail.label.contains("S1, E2 · The Next Episode"), "The thumbnail should name the episode, not \(thumbnail.label)")
        let screen = app.windows.firstMatch.frame
        XCTAssertEqual(screen.maxX - thumbnail.frame.maxX, 95, accuracy: 2, "It should sit where the skip button does")
        XCTAssertEqual(screen.maxY - thumbnail.frame.maxY, 60, accuracy: 2, "It should sit where the skip button does")
        XCTAssertLessThanOrEqual(thumbnail.frame.width, 400, "It should be no larger than the scrubbing preview")
        XCTAssertEqual(player.value as? String, "playing", "The credits play on under it")
    }

    @MainActor
    func testSelectPlaysTheNextEpisodeInTheSamePlayer() {
        openPlayer()
        XCTAssertTrue(waitForFocus(thumbnail, timeout: 15))

        press(.select)

        XCTAssertTrue(thumbnail.waitForNonExistence(timeout: 5), "The thumbnail should go as the next episode plays")
        XCTAssertTrue(player.exists, "The next episode plays in the same player")
        XCTAssertTrue(waitForTheNextEpisode(), "The next episode should play, not \(controls.label) at \(controls.value ?? "")")
        XCTAssertTrue(wait(for: player, valueIs: "playing", timeout: 10), "The next episode should play")
    }

    @MainActor
    func testTheCountdownPlaysTheNextEpisode() {
        openPlayer()
        XCTAssertTrue(thumbnail.waitForExistence(timeout: 12))

        XCTAssertTrue(thumbnail.waitForNonExistence(timeout: 10), "The countdown should move on to the next episode")
        XCTAssertTrue(waitForTheNextEpisode(), "The next episode should play, not \(controls.label) at \(controls.value ?? "")")
    }

    @MainActor
    func testAMoveBringsUpTheControlsOverItAndItComesBackAsTheyGo() {
        openPlayer()
        XCTAssertTrue(waitForFocus(thumbnail, timeout: 15))

        press(.up)

        let covered = expectation(for: NSPredicate(format: "isEnabled == false"), evaluatedWith: thumbnail)
        XCTAssertEqual(XCTWaiter().wait(for: [covered], timeout: 3), .completed, "The controls should come over the thumbnail")
        XCTAssertEqual(controls.label, "Up Next Test", "The credits should play on")
        XCTAssertTrue(waitForFocus(thumbnail, timeout: 10), "The thumbnail should come back with focus as the controls go")
    }

    @MainActor
    func testTheInfoPanelsUpNextTabDescribesTheNextEpisodeAndPlaysIt() {
        openPlayer()

        // Down opens the info panel, which has an Up Next tab once the next episode's found.
        press(.down)
        let tab = app.buttons["player.info.upNext"]
        XCTAssertTrue(tab.waitForExistence(timeout: 5), "The info panel should offer the next episode")
        focus(tab, moving: .right)
        let overview = app.buttons["player.info.overview"]
        let described = expectation(for: NSPredicate(format: "label == %@", "The test media's next episode, which the Up Next tab describes."), evaluatedWith: overview)
        XCTAssertEqual(XCTWaiter().wait(for: [described], timeout: 3), .completed, "The tab should describe the next episode")
        XCTAssertTrue(app.staticTexts["S1, E2 · The Next Episode"].exists, "The tab should name the next episode")

        press(.down)
        let play = app.buttons["player.info.playNext"]
        XCTAssertTrue(waitForFocus(play), "Down from the tab should land on Play")
        press(.select)

        XCTAssertTrue(waitForTheNextEpisode(), "The next episode should play, not \(controls.label) at \(controls.value ?? "")")
        XCTAssertFalse(thumbnail.exists, "Played from the tab, nothing's offered")
    }

    @MainActor
    func testMenuLeavesTheThumbnailAndClosesThePlayer() {
        openPlayer()
        XCTAssertTrue(waitForFocus(thumbnail, timeout: 15))

        press(.menu)

        XCTAssertTrue(player.waitForNonExistence(timeout: 5), "Menu should go on as it does without the thumbnail, leaving playback")
    }

    @MainActor
    func testWithoutCreditsTheThumbnailComesTenSecondsBeforeTheEndAndCountsDownToIt() {
        openPlayer()

        XCTAssertTrue(thumbnail.waitForExistence(timeout: 45), "Ten seconds before the end should offer the next episode")
        let elapsed = controls.value as? String ?? ""
        XCTAssertTrue(elapsed.hasPrefix("00:3"), "The thumbnail should come 30 seconds into forty, not at \(elapsed)")
        XCTAssertTrue(waitForTheNextEpisode(timeout: 15), "The next episode should play as this one ends, not \(controls.label) at \(controls.value ?? "")")
    }

    @MainActor
    func testAutomaticPlaysTheNextEpisodeAsTheCreditsStart() {
        openPlayer()

        XCTAssertTrue(waitForTheNextEpisode(timeout: 15), "The next episode should play as the credits start, not \(controls.label) at \(controls.value ?? "")")
        XCTAssertFalse(thumbnail.exists, "Automatic shows no thumbnail")
    }

    @MainActor
    func testWithCreditsOffAShortEpisodePlaysToTheEndAndCloses() {
        openPlayer()

        XCTAssertTrue(player.waitForNonExistence(timeout: 25), "With Credits off, the player should close at the end")
        XCTAssertFalse(thumbnail.exists, "With Credits off, nothing's offered")
    }

    @MainActor
    func testASceneAfterTheCreditsOffersToSkipThemThenTheNextEpisodeNearTheEnd() {
        openPlayer()

        let skip = app.buttons["player.skip"]
        XCTAssertTrue(skip.waitForExistence(timeout: 12), "Credits a scene follows should offer to skip them")
        XCTAssertEqual(skip.label, "Skip Credits")
        XCTAssertFalse(thumbnail.exists, "With a scene to come, the next episode waits for the end")

        XCTAssertTrue(thumbnail.waitForExistence(timeout: 40), "Ten seconds before the end should offer the next episode")
        let elapsed = controls.value as? String ?? ""
        XCTAssertTrue(elapsed.hasPrefix("00:3"), "The thumbnail should come 30 seconds into forty, not at \(elapsed)")
    }
}
