import XCTest

/// The bell of home, with invented changes and payments.
final class NotificationsUITests: XCTestCase {
  @MainActor private func launch(_ items: String?) -> XCUIApplication {
    let app = XCUIApplication()
    app.launchArguments = ["-PepperDemoUITest", "-AppleLanguages", "(es)"]
    app.launchEnvironment["PEPPER_TEST_ACCOUNTS"] = """
      [{"id":"daily","name":"Diaria","kind":"bank","currency":"DOP","balance":"600","personal_balance":"600"}]
      """
    if let items { app.launchEnvironment["PEPPER_TEST_NOTIFICATIONS"] = #"{"unread":0,"items":[\#(items)]}"# }
    app.launch()
    if app.buttons["googleLogin"].waitForExistence(timeout: 2) { app.buttons["googleLogin"].tap() }
    XCTAssertTrue(app.buttons["homeBell"].waitForExistence(timeout: 10))
    return app
  }

  @MainActor private func shot(_ name: String) {
    let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    picture.name = name
    picture.lifetime = .keepAlways
    add(picture)
  }

  @MainActor func testTheBellClearsOnceOpened() {
    let now = Date.now.formatted(.iso8601)
    let app = launch("""
      {"id":"change:1","kind":"change","title":"ChatGPT hizo un cambio","body":"Gasto · RD$150\\nCuenta · Diaria\\nCategoría · Meriendas\\nFecha · 20 de mayo","at":"\(now)","unread":true},
      {"id":"payment:1","kind":"payment","title":"Hoy toca pagar Internet","body":"RD$2,500","at":"2026-05-20T04:00:00.000Z","unread":true},
      {"id":"payment:2","kind":"payment","title":"Alquiler venció el 18 de mayo","body":"RD$18,000","at":"2026-05-18T04:00:00.000Z","unread":false},
      {"id":"connection:1","kind":"connection","title":"ChatGPT se conectó a Popps","body":"Puede consultar tus datos y hacer cambios que tú apruebes.","at":"2026-05-01T14:00:00.000Z","unread":false}
      """)
    let bell = app.buttons["homeBell"]
    XCTAssertEqual(bell.label, "Notificaciones, 2 nuevas")
    shot("1 inicio")
    bell.tap()
    XCTAssertTrue(app.navigationBars["Notificaciones"].waitForExistence(timeout: 5))
    let change = app.buttons.matching(NSPredicate(format: "label CONTAINS 'ChatGPT hizo un cambio'")).firstMatch
    XCTAssertTrue(change.exists)
    XCTAssertTrue(change.label.contains("Nueva"), change.label)
    shot("2 lista")
    change.tap()
    Thread.sleep(forTimeInterval: 0.8)
    shot("3 cambio abierto")
    app.buttons.matching(NSPredicate(format: "label CONTAINS 'Internet'")).firstMatch.tap()
    XCTAssertTrue(app.navigationBars["Por pagar"].waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    XCTAssertTrue(app.navigationBars["Notificaciones"].waitForExistence(timeout: 5))
    app.navigationBars.buttons.firstMatch.tap()
    XCTAssertTrue(bell.waitForExistence(timeout: 5))
    XCTAssertEqual(bell.label, "Notificaciones")
  }

  @MainActor func testNothingNew() {
    let app = launch(nil)
    XCTAssertEqual(app.buttons["homeBell"].label, "Notificaciones")
    app.buttons["homeBell"].tap()
    XCTAssertTrue(app.staticTexts["No tienes notificaciones."].waitForExistence(timeout: 5))
    shot("4 vacía")
  }
}
