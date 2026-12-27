import XCTest

final class ReopenChatUITests: XCTestCase {
  @MainActor func testPendingProposalIsConfirmedAfterReopening() {
    let app = XCUIApplication()
    app.launchArguments = ["-PepperDemoUITest", "-AppleLanguages", "(es)"]
    let thread = UUID()
    let id = UUID()
    let args =
      #""account_id":"b","currency":"DOP","party_name":"Consultorio","amount":"30000.00","actual_balance":"30000.00","previous_balance":"2000.00","difference":"28000.00","third_party_funds":"30000.00","personal_after":"0.00""#
    app.launchEnvironment["PEPPER_TEST_ACCOUNTS"] =
      #"[{"id":"b","name":"Ahorro","kind":"bank","currency":"DOP","balance":"2000"}]"#
    app.launchEnvironment["PEPPER_CHAT_THREADS"] = """
      [{"conversation_id":"\(thread)","preview":"En Ahorro tengo 30,000 pesos"}]
      """
    app.launchEnvironment["PEPPER_CHAT_TURNS"] = """
      [{"message":"Hola","answer":"¡Hola! ¿En qué te ayudo?"},{"message":"En Ahorro tengo 30,000 pesos y son del consultorio","answer":"Dinero de Consultorio en Ahorro","proposal":{"proposal_id":"\(id)","operation":"hold_funds","state":"pending","args":{\(args)},"references":{"account_id":"Ahorro"}}}]
      """
    app.launchEnvironment["PEPPER_CHAT_DECIDE"] = """
      {"proposal_id":"\(id)","operation":"hold_funds","state":"completed","args":{\(args)},"result":{"amount":"30000.00"}}
      """
    app.launch()
    if app.buttons["googleLogin"].waitForExistence(timeout: 3) { app.buttons["googleLogin"].tap() }
    XCTAssertTrue(app.buttons["Abrir Pepper"].waitForExistence(timeout: 8))
    app.buttons["Abrir Pepper"].tap()
    XCTAssertTrue(app.buttons["Historial"].waitForExistence(timeout: 5))
    app.buttons["Historial"].tap()
    let saved = app.buttons.matching(
      NSPredicate(format: "label CONTAINS %@", "En Ahorro tengo")
    ).firstMatch
    XCTAssertTrue(saved.waitForExistence(timeout: 5))
    saved.tap()
    let confirm = app.buttons["Confirmar"]
    XCTAssertTrue(confirm.waitForExistence(timeout: 5))
    XCTAssertTrue(app.staticTexts["Tuyo en esa cuenta"].exists)
    keep(app, "Conversación reabierta")
    confirm.tap()
    XCTAssertTrue(
      app.buttons.matching(
        NSPredicate(format: "label BEGINSWITH %@", "Ver cuenta")
      ).firstMatch.waitForExistence(timeout: 6))
    keep(app, "Conversación confirmada")
  }
  @MainActor private func keep(_ app: XCUIApplication, _ name: String) {
    let shot = XCTAttachment(screenshot: app.screenshot())
    shot.name = name
    shot.lifetime = .keepAlways
    add(shot)
  }
}
