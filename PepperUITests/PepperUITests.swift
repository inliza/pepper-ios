import XCTest

final class PepperUITests: XCTestCase {
  @MainActor func testOpenExpenses() {
    let app = XCUIApplication()
    app.launchEnvironment["PEPPER_TEST_CATALOG"] =
      #"[{"id":"1","name":"Popular"},{"id":"2","name":"BHD"}]"#
    app.launchArguments = ["-PepperDemoUITest", "-AppleLanguages", "(es)"]
    app.launch()
    if app.buttons["googleLogin"].waitForExistence(timeout: 3) {
      app.buttons["googleLogin"].tap()
    }
    XCTAssertTrue(app.staticTexts["Hola, Lizardo"].waitForExistence(timeout: 10))
    app.terminate()
    app.launch()
    XCTAssertTrue(app.staticTexts["Hola, Lizardo"].waitForExistence(timeout: 8))
    app.tabBars.buttons["Cuentas"].tap()
    for (label, title) in [
      ("Cuenta de banco", "Agregar cuenta"), ("Efectivo", "Agregar efectivo"),
      ("Tarjeta de crédito", "Agregar tarjeta"), ("Préstamo", "Agregar préstamo"),
    ] {
      let button = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", label))
        .firstMatch
      XCTAssertTrue(button.waitForExistence(timeout: 5))
      if label == "Tarjeta de crédito" {
        app.buttons["Agregar producto"].tap()
        let menu = XCTAttachment(screenshot: app.screenshot())
        menu.name = "Menú de productos"
        menu.lifetime = .keepAlways
        add(menu)
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", label))
          .firstMatch.tap()
      } else {
        button.tap()
      }
      XCTAssertTrue(app.staticTexts[title].waitForExistence(timeout: 5))
      XCTAssertFalse(app.staticTexts["Tipo"].exists)
      XCTAssertFalse(app.buttons["Abrir Potts"].isHittable)
      XCTAssertEqual(app.staticTexts["Institución"].exists, label != "Efectivo")
      XCTAssertEqual(app.staticTexts["Día de corte"].exists, label == "Tarjeta de crédito")
      XCTAssertEqual(app.staticTexts["Monto original"].exists, label == "Préstamo")
      let shot = XCTAttachment(screenshot: app.screenshot())
      shot.name = title
      shot.lifetime = .keepAlways
      add(shot)
      app.buttons["Cerrar"].firstMatch.tap()
    }
    XCTAssertTrue(app.buttons["Abrir Potts"].waitForExistence(timeout: 6))
    app.buttons["Abrir Potts"].tap()
    XCTAssertTrue(app.staticTexts["Potts"].waitForExistence(timeout: 5))
    app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "mis saldos")).firstMatch.tap()
    XCTAssertTrue(app.buttons["Enviar"].isEnabled)
    app.buttons["Nueva conversación"].tap()
    XCTAssertFalse(app.buttons["Enviar"].isEnabled)
    app.buttons["Cerrar Potts"].tap()
    app.tabBars.buttons["Gastos"].tap()
    XCTAssertTrue(app.navigationBars["Gastos"].waitForExistence(timeout: 5))
    app.tabBars.buttons["Inicio"].tap()
    app.buttons["Perfil"].tap()
    app.buttons["Cerrar sesión"].tap()
    app.buttons["Sí, cerrar sesión"].tap()
    XCTAssertTrue(app.buttons["googleLogin"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.staticTexts["Ponle orden a tu dinero"].exists)
    XCTAssertEqual(app.buttons["googleLogin"].label, "Continuar con Google")
  }
}

extension PepperUITests {
  @MainActor func testPottsEditAndOpenUSDAccount() {
    let app = XCUIApplication()
    app.launchArguments = ["-PepperDemoUITest", "-AppleLanguages", "(es)"]
    let thread = UUID()
    let first = UUID()
    let next = UUID()
    func reply(_ id: UUID, _ code: String) -> String {
      """
      {"conversation_id":"\(thread)","answer":"texto antiguo","proposal_id":"\(id)","proposal":{"proposal_id":"\(id)","operation":"create_account","state":"pending","args":{"kind":"bank","name":"Casa","opening_balance":"300","currency":"\(code)"}}}
      """
    }
    app.launchEnvironment["PEPPER_CHAT_FIRST"] = reply(first, "DOP")
    app.launchEnvironment["PEPPER_CHAT_EDIT"] = reply(next, "USD")
    app.launchEnvironment["PEPPER_CHAT_DECIDE"] = """
      {"proposal_id":"\(next)","operation":"create_account","state":"completed","result":{"name":"Casa","id":"a","kind":"bank","balances":[{"currency":"USD","opening_balance":"300"},{"currency":"DOP","opening_balance":"500"}]}}
      """
    app.launchEnvironment["PEPPER_TEST_ACCOUNTS"] =
      #"[{"id":"a","name":"Casa","currency":"DOP","kind":"bank","balance":"500"},{"id":"a","name":"Casa","currency":"USD","kind":"bank","balance":"300","personal_balance":"300"}]"#
    app.launch()
    if app.buttons["googleLogin"].waitForExistence(timeout: 3) { app.buttons["googleLogin"].tap() }
    XCTAssertTrue(app.buttons["Abrir Potts"].waitForExistence(timeout: 8))
    XCTAssertTrue(app.buttons["Abrir Potts"].waitForExistence(timeout: 6))
    app.buttons["Abrir Potts"].tap()
    let composer = app.textViews.firstMatch
    if composer.exists {
      composer.tap()
      composer.typeText("Crea una cuenta Casa con 300 pesos")
    } else {
      let field = app.textFields.firstMatch
      field.tap()
      field.typeText("Crea una cuenta Casa con 300 pesos")
    }
    app.buttons["Enviar"].tap()
    let currency = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Moneda, DOP"))
      .firstMatch
    XCTAssertTrue(currency.waitForExistence(timeout: 5))
    currency.tap()
    XCTAssertFalse(app.buttons["Crear cuenta"].exists)
    app.segmentedControls["proposalCurrency"].buttons["USD"].tap()
    app.buttons["Guardar"].tap()
    let action = app.buttons["Crear cuenta"]
    XCTAssertTrue(action.waitForExistence(timeout: 5))
    let before = XCTAttachment(screenshot: app.screenshot())
    before.name = "Propuesta editada"
    before.lifetime = .keepAlways
    add(before)
    action.tap()
    let view = app.buttons["Ver cuenta, Casa"]
    XCTAssertTrue(view.waitForExistence(timeout: 6))
    let shot = XCTAttachment(screenshot: app.screenshot())
    shot.name = "Resultado Potts"
    shot.lifetime = .keepAlways
    add(shot)
    view.tap()
    XCTAssertTrue(app.navigationBars["Detalle"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.staticTexts["US$300"].exists)
    app.tabBars.buttons["Gastos"].tap()
    XCTAssertTrue(app.buttons["Abrir Potts"].waitForExistence(timeout: 6))
    app.buttons["Abrir Potts"].tap()
    XCTAssertTrue(view.waitForExistence(timeout: 5))
  }
}

extension PepperUITests {
  @MainActor func testRecurringIncomeFromPotts() {
    let app = XCUIApplication()
    app.launchArguments = ["-PepperDemoUITest", "-AppleLanguages", "(es)"]
    let thread = UUID()
    let id = UUID()
    let fields =
      #""description":"Nómina","amount":"50000.00","currency":"DOP","pay_day":13,"second_day":26,"frequency":"semimonthly","starts_on":"2026-12-22","account_id":"b""#
    app.launchEnvironment["PEPPER_TEST_ACCOUNTS"] =
      #"[{"id":"b","name":"APAP","kind":"bank","currency":"DOP","balance":"1000"}]"#
    app.launchEnvironment["PEPPER_TEST_INCOMES"] = """
      [{"id":"first","description":"Nómina","amount":"30","currency":"DOP","frequency":"monthly","pay_day":1,"starts_on":"2026-12-22"},{"id":"second",\(fields),"account_name":"APAP"}]
      """
    app.launchEnvironment["PEPPER_CHAT_FIRST"] = """
      {"answer":"¿En qué cuenta? También puedes elegir ninguna.","conversation_id":"\(thread)","needs":"account_id","account_choices":[{"id":"b","name":"APAP","kind":"bank","currency":"DOP","last_four_digits":"1234"}]}
      """
    app.launchEnvironment["PEPPER_CHAT_EDIT"] = """
      {"answer":"Propuesta","conversation_id":"\(thread)","proposal_id":"\(id)","proposal":{"operation":"recurring_income","state":"pending","proposal_id":"\(id)","args":{\(fields)},"references":{"account_id":"APAP"}}}
      """
    app.launchEnvironment["PEPPER_CHAT_DECIDE"] = """
      {"proposal_id":"\(id)","operation":"recurring_income","state":"completed","result":{"id":"second",\(fields)}}
      """
    app.launch()
    if app.buttons["googleLogin"].waitForExistence(timeout: 3) { app.buttons["googleLogin"].tap() }
    XCTAssertTrue(app.buttons["Abrir Potts"].waitForExistence(timeout: 8))
    XCTAssertTrue(app.buttons["Abrir Potts"].waitForExistence(timeout: 6))
    app.buttons["Abrir Potts"].tap()
    let field =
      app.textViews.firstMatch.exists ? app.textViews.firstMatch : app.textFields.firstMatch
    field.tap()
    field.typeText("Cobro 50 mil los días 13 y 26")
    app.buttons["Enviar"].tap()
    XCTAssertTrue(app.buttons["Ninguna en específico"].waitForExistence(timeout: 5))
    app.buttons["APAP · 1234 · DOP"].tap()
    XCTAssertTrue(app.buttons["Agregar ingreso"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.staticTexts["Quincenal"].exists)
    let before = XCTAttachment(screenshot: app.screenshot())
    before.name = "Ingreso propuesta"
    before.lifetime = .keepAlways
    add(before)
    app.buttons["Agregar ingreso"].tap()
    XCTAssertTrue(app.buttons["Ver ingreso"].waitForExistence(timeout: 5))
    let after = XCTAttachment(screenshot: app.screenshot())
    after.name = "Cobro resultado"
    after.lifetime = .keepAlways
    add(after)
    app.buttons["Ver ingreso"].tap()
    XCTAssertTrue(app.navigationBars["Ingreso recurrente"].waitForExistence(timeout: 6))
    XCTAssertTrue(app.staticTexts["Quincenal"].exists)
    let detail = XCTAttachment(screenshot: app.screenshot())
    detail.name = "Detalle recurrente"
    detail.lifetime = .keepAlways
    add(detail)
    app.navigationBars.buttons.firstMatch.tap()
    XCTAssertTrue(app.navigationBars["Ingresos recurrentes"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons["Abrir Potts"].waitForExistence(timeout: 6))
    app.buttons["Abrir Potts"].tap()
    XCTAssertTrue(app.buttons["Ver ingreso"].waitForExistence(timeout: 5))
  }
}

extension PepperUITests {
  @MainActor func testCompactChat() {
    let app = XCUIApplication()
    app.launchArguments = ["-PepperDemoUITest", "-AppleLanguages", "(es)"]
    app.launch()
    if app.buttons["googleLogin"].waitForExistence(timeout: 3) { app.buttons["googleLogin"].tap() }
    let launcher = app.buttons["Abrir Potts"]
    XCTAssertTrue(launcher.waitForExistence(timeout: 10))
    XCTAssertTrue(app.tabBars.buttons["Inicio"].isSelected)
    XCTAssertGreaterThanOrEqual(launcher.frame.height, 58)
    launcher.tap()
    XCTAssertTrue(app.buttons["Cerrar Potts"].waitForExistence(timeout: 6))
    XCTAssertTrue(app.buttons["¿Cómo voy este mes?"].waitForExistence(timeout: 5))
    let shot = XCTAttachment(screenshot: app.screenshot())
    shot.name = "Chat compacto"
    shot.lifetime = .keepAlways
    add(shot)
    app.buttons["Cerrar Potts"].tap()
    XCTAssertTrue(launcher.waitForExistence(timeout: 5))
  }
}

extension PepperUITests {
  @MainActor func testMenuOutline() {
    let app = XCUIApplication()
    app.launchArguments = ["-PepperDemoUITest", "-AppleLanguages", "(es)"]
    app.launch()
    if app.buttons["googleLogin"].waitForExistence(timeout: 5) { app.buttons["googleLogin"].tap() }
    let bar = app.tabBars.firstMatch
    XCTAssertTrue(bar.waitForExistence(timeout: 10))
    let original = XCUIDevice.shared.appearance
    defer { XCUIDevice.shared.appearance = original }
    for style in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = style
      for name in ["Inicio", "Cuentas", "Ingresos", "Gastos", "Compromisos"] {
        let button = bar.buttons[name]
        button.tap()
        XCTAssertTrue(button.isSelected)
        let capture = XCTAttachment(screenshot: bar.screenshot())
        capture.name = "\(style.rawValue)-\(name)"
        capture.lifetime = .keepAlways
        add(capture)
      }
    }
  }
}

extension PepperUITests {
  @MainActor func testAddPartySheet() {
    let app = XCUIApplication()
    app.launchArguments = ["-PepperDemoUITest", "-AppleLanguages", "(es)"]
    app.launch()
    if app.buttons["googleLogin"].waitForExistence(timeout: 3) {
      app.buttons["googleLogin"].tap()
    }
    XCTAssertTrue(app.tabBars.buttons["Cuentas"].waitForExistence(timeout: 10))
    app.tabBars.buttons["Cuentas"].tap()
    app.buttons["Agregar producto"].tap()
    let option = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Tercero"))
      .firstMatch
    XCTAssertTrue(option.waitForExistence(timeout: 5))
    option.tap()
    let name = app.textFields["Nombre del tercero"]
    XCTAssertTrue(name.waitForExistence(timeout: 5))
    let save = app.buttons["Agregar tercero"]
    XCTAssertFalse(save.isEnabled)
    XCTAssertFalse(app.buttons["Abrir Potts"].isHittable)
    name.tap()
    name.typeText("Consultorio")
    XCTAssertTrue(save.isEnabled)
    let shot = XCTAttachment(screenshot: app.screenshot())
    shot.name = "Agregar tercero"
    shot.lifetime = .keepAlways
    add(shot)
    app.buttons["Cerrar"].firstMatch.tap()
    XCTAssertTrue(app.buttons["Abrir Potts"].waitForExistence(timeout: 6))
  }
}
