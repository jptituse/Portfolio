import XCTest

/// Signing the open profile's account in to Seerr, in Settings › Profile & Accounts › the account ›
/// Seerr, with the Siri Remote. The sample session has no Seerr, so a debug launch value
/// (`PORTFOLIO_SAMPLE_SEERR_SIGN_IN`) makes one believe: an address connects without asking it, the
/// account signs in at once with no password, and any password signs in another. Its address is one
/// where nothing listens, so signing out, which tells Seerr best effort, gives up at once.
final class SeerrSignInUITests: PortfolioUITestCase {
    override var launchEnvironment: [String: String] {
        ["PORTFOLIO_SAMPLE_SEERR_SIGN_IN": "1"]
    }

    var formTitle: XCUIElement { app.staticTexts["Sign In to Seerr"] }

    /// Opens Settings › Profile & Accounts › the sample profile's server › Seerr, then its form to sign in
    /// with, and types Seerr's address there.
    func openSignIn() {
        signInWithSampleSession()
        goToTab("Settings")
        openSettings("Profile & Accounts")
        // The profile's server, under Servers.
        focus(settingsRow("Preview Server"), moving: .down)
        press(.select)
        focus(settingsRow("Seerr"), moving: .down)
        press(.select)
        XCTAssertTrue(waitForFocus(settingsRow("Sign In")), "Focus didn't land on Seerr's Sign In")
        press(.select)
        XCTAssertTrue(formTitle.waitForExistence(timeout: 5), "Sign In should open the form. Hierarchy:\n\(app.debugDescription)")

        let address = app.textFields["seerrSignIn.address"]
        focus(address, moving: .up)
        press(.select)
        // Nothing listens on port 9 of this machine.
        app.typeText("127.0.0.1:9")
        press(.menu)
    }

    func pressSignIn() {
        focus(app.buttons["seerrSignIn.signIn"], moving: .down)
        press(.select)
        XCTAssertTrue(formTitle.waitForNonExistence(timeout: 5), "Signing in should close the form")
        XCTAssertTrue(waitForFocus(settingsRow("Sign Out"), timeout: 5), "Focus should go back to the row it opened from")
    }

    @MainActor
    func testSigningInConnectsSeerrAndSignsInAsTheAccountWithNoPassword() throws {
        openSignIn()
        XCTAssertEqual(app.textFields["seerrSignIn.username"].placeholderValue, "Preview User", "The username's placeholder should name the account")

        pressSignIn()
        XCTAssertTrue(settingsRow("Sign Out", shows: "Preview User"), "Settings should say who's signed in: \(settingsRow("Sign Out").label)")
        XCTAssertTrue(settingsRow("Address").exists, "Seerr's address should show once it's connected")

        // Signing in again opens the form on the Seerr connected; Menu goes back out of it, signing no one in.
        press(.select)
        XCTAssertTrue(waitForFocus(settingsRow("Sign In"), timeout: 5), "Signing out should leave focus on the same row")
        press(.select)
        XCTAssertTrue(formTitle.waitForExistence(timeout: 5), "Sign In should open the form")
        XCTAssertEqual(app.textFields["seerrSignIn.address"].value as? String, "127.0.0.1:9", "The form should start on the Seerr connected")
        press(.menu)
        XCTAssertTrue(formTitle.waitForNonExistence(timeout: 5), "Menu should close the form")
        XCTAssertTrue(waitForFocus(settingsRow("Sign In"), timeout: 5), "Focus should go back to Sign In")

        press(.menu)
        XCTAssertTrue(waitForFocus(settingsRow("Seerr")), "Menu didn't go back to the row the menu opened from")
    }

    @MainActor
    func testAnotherAccountSignsInByItsEmailAddressAndPassword() throws {
        openSignIn()

        let username = app.textFields["seerrSignIn.username"]
        focus(username, moving: .down)
        press(.select)
        app.typeText("kim@example.com")
        press(.menu)

        let password = app.secureTextFields["seerrSignIn.password"]
        focus(password, moving: .down)
        press(.select)
        app.typeText("letmein")
        press(.menu)

        pressSignIn()
        XCTAssertTrue(settingsRow("Sign Out", shows: "kim@example.com"), "Settings should say who's signed in: \(settingsRow("Sign Out").label)")
    }
}
