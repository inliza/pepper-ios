import XCTest

final class OfflineUITests: XCTestCase {
  @MainActor func testOfflineStartKeepsSessionAndRetries() {
    let app = XCUIApplication()
    app.launchArguments = ["-PepperDemoUITest", "-PepperOfflineUITest", "-AppleLanguages", "(es)"]
    app.launch()
    let retry = app.buttons["retrySession"]
    XCTAssertTrue(retry.waitForExistence(timeout: 10))
    XCTAssertFalse(app.buttons["googleLogin"].exists)
    add(XCTAttachment(screenshot: app.screenshot()))
    retry.tap()
    // Coming back to the app also retries, so the session may already be open.
    if retry.waitForExistence(timeout: 3) { retry.tap() }
    XCTAssertTrue(app.images["homePepperLogo"].waitForExistence(timeout: 10))
  }
}
