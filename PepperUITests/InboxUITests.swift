import XCTest

final class InboxUITests: XCTestCase {
  @MainActor func testReviewCompareEditAndDiscardNotices() {
    let app = XCUIApplication()
    app.launchArguments = ["-PepperDemoUITest", "-AppleLanguages", "(es)"]
    app.launchEnvironment["PEPPER_TEST_CATALOG"] = #"[{"id":"p","name":"Popular","code":"BPD"}]"#
    app.launchEnvironment["PEPPER_TEST_ACCOUNTS"] =
      #"[{"id":"a","name":"Diaria","kind":"bank","currency":"DOP","balance":"5000","personal_balance":"5000","institution_id":"p","last_four_digits":"1911"}]"#
    func notice(_ code: String, _ name: String, kind: String = "expense", extra: String = "[]")
      -> String
    {
      """
      {"code":"\(code)","bank":"BPD","version":1,"status":"pending","extraction":"rules",
      "draft":{"kind":"\(kind)","amount":"2000.00","currency":"DOP","description":"\(name)","last_four":"1911","account_id":"a","occurred_at":"2025-12-20T22:10:00-04:00"},
      "account":{"id":"a","name":"Diaria","kind":"bank","last_four_digits":"1911"},"candidates":[],
      "missing":[],"pending_matches":[],"possible_duplicates":\(extra)}
      """
    }
    let match =
      #"[{"id":"t","kind":"expense","description":"Gasolina","amount":"2000.00","currency":"DOP","occurred_at":"2025-12-21T02:09:00.000Z"}]"#
    app.launchEnvironment["PEPPER_TEST_INBOX"] =
      "["
      + [
        notice("AAAAAAA1", "Supermercado"), notice("AAAAAAA2", "TotalEnergies", extra: match),
        notice("AAAAAAA3", "Honorarios", kind: "income"),
      ].joined(separator: ",") + "]"
    app.launch()
    if app.buttons["googleLogin"].waitForExistence(timeout: 3) { app.buttons["googleLogin"].tap() }

    let link = app.buttons["Bandeja, 3 por revisar"]
    XCTAssertTrue(link.waitForExistence(timeout: 8))
    while !link.isHittable { app.swipeUp() }
    link.tap()
    XCTAssertTrue(app.navigationBars["Bandeja"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.staticTexts["Supermercado"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.staticTexts["Posible duplicado"].exists)
    capture(app, "Bandeja")

    app.buttons["Más opciones de Supermercado"].tap()
    app.buttons["Editar"].tap()
    XCTAssertTrue(app.staticTexts["Editar aviso"].waitForExistence(timeout: 5))
    XCTAssertFalse(app.buttons["Guardar cambios"].isEnabled)
    capture(app, "Editar aviso")
    app.buttons["Cerrar"].firstMatch.tap()

    app.buttons["Revisar"].firstMatch.tap()
    let accept = app.buttons["Confirmar gasto"]
    XCTAssertTrue(accept.waitForExistence(timeout: 5))
    capture(app, "Revisar gasto")
    accept.tap()
    XCTAssertTrue(app.staticTexts["Gasto registrado."].waitForExistence(timeout: 5))
    XCTAssertTrue(app.staticTexts["Supermercado"].waitForNonExistence(timeout: 5))

    app.buttons["Comparar"].tap()
    XCTAssertTrue(app.staticTexts["Gasolina"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons["Es otro gasto"].exists)
    capture(app, "Comparar movimientos")
    app.buttons["Es el mismo · Descartar aviso"].tap()
    XCTAssertTrue(app.staticTexts["Aviso descartado."].waitForExistence(timeout: 5))

    app.buttons["Revisar"].tap()
    XCTAssertTrue(app.buttons["Confirmar ingreso propio"].waitForExistence(timeout: 5))
    app.buttons["Cerrar"].firstMatch.tap()

    app.buttons["Aceptados"].tap()
    XCTAssertTrue(app.staticTexts["Supermercado"].waitForExistence(timeout: 5))
    app.buttons["Descartados"].tap()
    XCTAssertTrue(app.staticTexts["TotalEnergies"].waitForExistence(timeout: 5))
    app.navigationBars["Bandeja"].buttons.firstMatch.tap()
    XCTAssertTrue(app.buttons["Bandeja, 1 por revisar"].waitForExistence(timeout: 5))
  }

  @MainActor func testSetsUpMailForwarding() {
    let app = XCUIApplication()
    app.launchArguments = ["-PepperDemoUITest", "-AppleLanguages", "(es)"]
    app.launch()
    if app.buttons["googleLogin"].waitForExistence(timeout: 3) { app.buttons["googleLogin"].tap() }
    let link = app.buttons["Bandeja al día"]
    XCTAssertTrue(link.waitForExistence(timeout: 8))
    while !link.isHittable { app.swipeUp() }
    link.tap()
    XCTAssertTrue(app.buttons["Recibir avisos por correo"].waitForExistence(timeout: 5))
    app.buttons["Avisos por correo"].tap()

    let create = app.buttons["Crear mi dirección"]
    XCTAssertTrue(create.waitForExistence(timeout: 5))
    capture(app, "Reenvío inicio")
    create.tap()
    XCTAssertTrue(app.staticTexts["demo7k2mxq4t@popps.app"].waitForExistence(timeout: 5))
    app.buttons["Copiar dirección"].tap()
    XCTAssertTrue(app.buttons["Copiado"].waitForExistence(timeout: 3))
    // It arrives without leaving the screen.
    XCTAssertTrue(app.buttons["Confirmar en Gmail"].waitForExistence(timeout: 15))
    capture(app, "Reenvío pasos")
    app.buttons["Confirmar en Gmail"].tap()
    XCTAssertTrue(app.wait(for: .runningBackground, timeout: 10))
    app.activate()
    XCTAssertTrue(app.buttons["Abrir el enlace otra vez"].waitForExistence(timeout: 5))
    XCTAssertFalse(app.buttons["Confirmar en Gmail"].exists)
    capture(app, "Reenvío abierto")
    app.swipeUp()
    XCTAssertTrue(app.buttons["Copiar filtro"].waitForExistence(timeout: 3))
    capture(app, "Reenvío filtro")

    app.navigationBars["Avisos por correo"].buttons["Más opciones"].tap()
    app.buttons["Desactivar dirección"].tap()
    let confirm = app.buttons["Desactivar"]
    XCTAssertTrue(confirm.waitForExistence(timeout: 5))
    confirm.tap()
    XCTAssertTrue(create.waitForExistence(timeout: 5))
  }

  @MainActor private func capture(_ app: XCUIApplication, _ name: String) {
    let shot = XCTAttachment(screenshot: app.screenshot())
    shot.name = name
    shot.lifetime = .keepAlways
    add(shot)
  }
}
