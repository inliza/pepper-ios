import XCTest

final class WelcomeUITests: XCTestCase {
  @MainActor func testTourCanBeSwipedAndLeavesLoginReady() {
    let app = XCUIApplication()
    app.launchArguments = ["-PepperDemoUITest", "-PepperSignedOutUITest", "-AppleLanguages", "(es)"]
    app.launch()
    let login = app.buttons["googleLogin"]
    XCTAssertTrue(login.waitForExistence(timeout: 5))
    XCTAssertTrue(login.isHittable)
    let dots = app.descendants(matching: .any)["Qué hace Popps"]
    let first = dots.value as? String
    let area = app.staticTexts["Ponle orden a tu dinero"]
    XCTAssertTrue(area.exists)
    area.swipeLeft()
    XCTAssertTrue(app.staticTexts["Tu presupuesto, al día"].waitForExistence(timeout: 3))
    XCTAssertNotEqual(dots.value as? String, first)
    login.tap()
    XCTAssertTrue(app.menu.buttons["Inicio"].firstMatch.waitForExistence(timeout: 10))
  }
}
