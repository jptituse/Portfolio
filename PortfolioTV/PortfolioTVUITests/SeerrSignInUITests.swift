import XCTest

/// Picking the account the open profile signs in to Seerr with, in Settings › Services › Seerr, with the
/// Siri Remote. The sample session has no Seerr, so a debug launch value
/// (`PORTFOLIO_SAMPLE_SEERR_SIGN_IN`) makes one believe: an address connects without asking it, an
/// account signed in here signs in at once, and any password signs in another. Its address is one where
/// nothing listens, so signing out, which tells Seerr best effort, gives up at once.
final class SeerrSignInUITests: PortfolioUITestCase {
    override var launchEnvironment: [String: String] {
        ["PORTFOLIO_SAMPLE_SEERR_SIGN_IN": "1"]
    }

    var pickerTitle: XCUIElement { app.staticTexts["Sign In to Seerr As"] }

    /// Opens Settings › Services › Seerr and types its address, then waits for the account picker.
    func connectSeerr() {
        signInWithSampleSession()
        goToTab("Settings")
        openSettings("Services")
        openSettings("Seerr")
        XCTAssertTrue(waitForFocus(settingsRow("Address")), "Focus didn't land on Seerr's address")
        press(.select)

        let alert = app.alerts["Seerr’s Address"]
        XCTAssertTrue(alert.waitForExistence(timeout: 5), "Selecting the address should ask for it")
        let field = alert.textFields.firstMatch
        focus(field, moving: .up)
        press(.select)
        // Nothing listens on port 9 of this machine.
        app.typeText("127.0.0.1:9")
        press(.menu)
        // Beside Cancel, under the field.
        let save = alert.buttons["Save"].firstMatch
        focus(save, moving: .down, orElse: .right)
        press(.select)

        XCTAssertTrue(pickerTitle.waitForExistence(timeout: 10), "Connecting Seerr should ask who signs in to it. Hierarchy:\n\(app.debugDescription)")
    }

    @MainActor
    func testConnectingSeerrAsksWhoSignsInStartingOnTheProfile() throws {
        connectSeerr()

        XCTAssertTrue(waitForFocus(sampleProfile), "The picker should start on the open profile")
        XCTAssertTrue(app.buttons["Other Account"].exists, "The picker should offer another account")
        press(.select)

        XCTAssertTrue(pickerTitle.waitForNonExistence(timeout: 5), "Signing in should close the picker")
        XCTAssertTrue(waitForFocus(settingsRow("Address"), timeout: 5), "Focus should go back to the address")
        XCTAssertTrue(settingsRow("Sign Out", shows: "Preview User"), "Settings should say who's signed in: \(settingsRow("Sign Out").label)")

        // Signing in again asks who, as connecting did; Menu goes back out of it, signing no one in.
        focus(settingsRow("Sign Out"), moving: .down)
        press(.select)
        XCTAssertTrue(waitForFocus(settingsRow("Sign In"), timeout: 5), "Signing out should leave focus on the same row")
        press(.select)
        XCTAssertTrue(pickerTitle.waitForExistence(timeout: 5), "Sign In should ask who signs in")
        press(.menu)
        XCTAssertTrue(pickerTitle.waitForNonExistence(timeout: 5), "Menu should close the picker")
        XCTAssertTrue(waitForFocus(settingsRow("Sign In"), timeout: 5), "Focus should go back to Sign In")
    }

    @MainActor
    func testAnotherAccountSignsInByItsEmailAddressAndPassword() throws {
        connectSeerr()

        focus(app.buttons["Other Account"], moving: .right)
        press(.select)

        let username = app.textFields["seerrSignIn.username"]
        XCTAssertTrue(username.waitForExistence(timeout: 5), "Another account should ask for its username or email address")
        XCTAssertTrue(app.staticTexts["Other Account"].exists)
        focus(username, moving: .up)
        press(.select)
        app.typeText("kim@example.com")
        press(.menu)

        let password = app.secureTextFields["seerrSignIn.password"]
        focus(password, moving: .down)
        press(.select)
        app.typeText("letmein")
        press(.menu)

        focus(app.buttons["seerrSignIn.signIn"], moving: .down)
        press(.select)

        XCTAssertTrue(pickerTitle.waitForNonExistence(timeout: 5), "Signing in should close the picker")
        XCTAssertTrue(waitForFocus(settingsRow("Address"), timeout: 5), "Focus should go back to the address")
        XCTAssertTrue(settingsRow("Sign Out", shows: "kim@example.com"), "Settings should say who's signed in: \(settingsRow("Sign Out").label)")
    }
}
