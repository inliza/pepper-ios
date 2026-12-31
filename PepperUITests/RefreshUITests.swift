import XCTest

/// Pulling down reads the data again. Every second reading fails here, so each one changes the notice of every tab.
final class RefreshUITests: XCTestCase {
  @MainActor private func pull(_ app: XCUIApplication) {
    app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
      .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.88)))
  }

  @MainActor private func assertChanged(_ before: Bool, _ app: XCUIApplication, _ name: String) {
    let notice = failed(app)
    XCTAssertTrue(before ? notice.waitForNonExistence(timeout: 5) : notice.waitForExistence(timeout: 5), name)
  }

  @MainActor private func failed(_ app: XCUIApplication) -> XCUIElement {
    app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'No pudimos actualizar'")).firstMatch
  }

  @MainActor func testPullingDownOnEveryTab() {
    let app = XCUIApplication()
    app.launchArguments = ["-PepperDemoUITest", "-AppleLanguages", "(es)"]
    app.launchEnvironment["PEPPER_TEST_UNSTEADY"] = "1"
    app.launchEnvironment["PEPPER_TEST_ACCOUNTS"] = """
      [{"id":"daily","name":"Diaria","kind":"bank","currency":"DOP","balance":"600","personal_balance":"600"}]
      """
    app.launch()
    if app.buttons["googleLogin"].waitForExistence(timeout: 2) { app.buttons["googleLogin"].tap() }
    XCTAssertTrue(app.images["homePepperLogo"].waitForExistence(timeout: 10))
    for tab in ["Inicio", "Movimientos", "Productos", "Presupuesto"] {
      let button = app.menu.buttons[tab].firstMatch
      button.tap()
      XCTAssertTrue(button.isSelected, tab)
      let before = failed(app).exists
      pull(app)
      assertChanged(before, app, tab)
    }
    // A screen inside a tab.
    let before = failed(app).exists
    app.buttons["Evolución"].firstMatch.tap()
    XCTAssertTrue(app.navigationBars["Evolución"].waitForExistence(timeout: 5))
    pull(app)
    app.navigationBars.buttons.firstMatch.tap()
    XCTAssertTrue(app.buttons["Evolución"].firstMatch.waitForExistence(timeout: 5))
    assertChanged(before, app, "Evolución")
  }
}
