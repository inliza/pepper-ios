import XCTest

final class ConsolidatedUITests: XCTestCase {
  @MainActor func testHomeShowsBothCurrenciesAndTheTotal() {
    let app = XCUIApplication()
    app.launchArguments = ["-PepperDemoUITest", "-AppleLanguages", "(es)"]
    app.launchEnvironment["PEPPER_TEST_HOME_POSITIONS"] = """
      [{"currency":"DOP","snapshot_date":"2026-12-23","available_balance":"8000","bank_balance":"8500","third_party_funds":"500","pending_classification":"0","committed_money":"0","missing_payment_accounts":[]},
       {"currency":"USD","snapshot_date":"2026-12-23","available_balance":"100","bank_balance":"100","third_party_funds":"0","pending_classification":"0","committed_money":"0","missing_payment_accounts":[]}]
      """
    app.launch()
    if app.buttons["googleLogin"].waitForExistence(timeout: 3) { app.buttons["googleLogin"].tap() }
    let rate = app.buttons["homeRate"]
    XCTAssertTrue(rate.waitForExistence(timeout: 8))
    if app.buttons["Mostrar saldo"].exists { app.buttons["Mostrar saldo"].tap() }
    // Without a rate there are two balances and no total.
    XCTAssertFalse(app.buttons["homeAvailableBalance"].exists)
    XCTAssertTrue(app.buttons["homeBalance-DOP"].label.contains("8,000"))
    XCTAssertTrue(app.buttons["homeBalance-USD"].label.contains("100"))
    capture("Inicio sin tasa", app)
    rate.tap()
    let field = app.textFields["Pesos por unidad"]
    XCTAssertTrue(field.waitForExistence(timeout: 5))
    field.tap()
    field.typeText("60.5")
    let preview = app.staticTexts.containing(NSPredicate(format: "label CONTAINS '14,050'")).firstMatch
    let shown = preview.waitForExistence(timeout: 5)
    capture("Tasa", app)
    XCTAssertTrue(shown, app.debugDescription)
    app.buttons["Guardar tasa"].tap()
    let total = app.buttons["homeAvailableBalance"]
    XCTAssertTrue(total.waitForExistence(timeout: 5))
    XCTAssertTrue(total.label.contains("14,050"))
    capture("Inicio con total", app)
    app.buttons["Ocultar saldo"].tap()
    XCTAssertFalse(app.buttons["homeBalance-USD"].label.contains("100"))
    app.buttons["Mostrar saldo"].tap()
  }

  @MainActor private func capture(_ name: String, _ app: XCUIApplication) {
    let shot = XCTAttachment(screenshot: app.screenshot())
    shot.name = name
    shot.lifetime = .keepAlways
    add(shot)
  }
}
