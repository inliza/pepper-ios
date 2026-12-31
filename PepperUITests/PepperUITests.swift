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
    XCTAssertTrue(app.images["homePepperLogo"].waitForExistence(timeout: 10))
    app.terminate()
    app.launch()
    XCTAssertTrue(app.images["homePepperLogo"].waitForExistence(timeout: 8))
    app.menu.buttons["Productos"].firstMatch.tap()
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
      XCTAssertFalse(app.buttons["Abrir Pepper"].isHittable)
      XCTAssertEqual(app.staticTexts["Institución"].exists, label != "Efectivo")
      XCTAssertEqual(app.staticTexts["Día de corte"].exists, label == "Tarjeta de crédito")
      XCTAssertEqual(app.staticTexts["Monto original"].exists, label == "Préstamo")
      let shot = XCTAttachment(screenshot: app.screenshot())
      shot.name = title
      shot.lifetime = .keepAlways
      add(shot)
      app.buttons["Cerrar"].firstMatch.tap()
    }
    XCTAssertTrue(app.buttons["Abrir Pepper"].waitForExistence(timeout: 6))
    app.buttons["Abrir Pepper"].tap()
    XCTAssertTrue(app.staticTexts["Pepper"].waitForExistence(timeout: 5))
    app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "mis saldos")).firstMatch.tap()
    XCTAssertTrue(app.buttons["Enviar"].isEnabled)
    app.buttons["Nueva conversación"].tap()
    XCTAssertFalse(app.buttons["Enviar"].isEnabled)
    app.buttons["Cerrar Pepper"].tap()
    app.menu.buttons["Movimientos"].firstMatch.tap()
    XCTAssertTrue(app.staticTexts["screenTitle-Movimientos"].waitForExistence(timeout: 5))
    app.menu.buttons["Inicio"].firstMatch.tap()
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
    XCTAssertTrue(app.buttons["Abrir Pepper"].waitForExistence(timeout: 8))
    XCTAssertTrue(app.buttons["Abrir Pepper"].waitForExistence(timeout: 6))
    app.buttons["Abrir Pepper"].tap()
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
    shot.name = "Resultado Pepper"
    shot.lifetime = .keepAlways
    add(shot)
    view.tap()
    let amount = app.staticTexts["productAmount"]
    XCTAssertTrue(amount.waitForExistence(timeout: 5))
    XCTAssertTrue(amount.label.contains("300"))
    app.menu.buttons["Movimientos"].firstMatch.tap()
    XCTAssertTrue(app.buttons["Abrir Pepper"].waitForExistence(timeout: 6))
    app.buttons["Abrir Pepper"].tap()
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
    XCTAssertTrue(app.buttons["Abrir Pepper"].waitForExistence(timeout: 8))
    XCTAssertTrue(app.buttons["Abrir Pepper"].waitForExistence(timeout: 6))
    app.buttons["Abrir Pepper"].tap()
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
    let options = app.navigationBars["Ingreso recurrente"].buttons["Más opciones"]
    options.tap()
    let menu = XCTAttachment(screenshot: app.screenshot())
    menu.name = "Opciones del ingreso"
    menu.lifetime = .keepAlways
    add(menu)
    app.buttons["Detener"].tap()
    XCTAssertTrue(app.buttons["Detener ingreso"].waitForExistence(timeout: 5))
    let stop = XCTAttachment(screenshot: app.screenshot())
    stop.name = "Confirmar detener"
    stop.lifetime = .keepAlways
    add(stop)
    if app.buttons["Cancelar"].exists {
      app.buttons["Cancelar"].tap()
    } else {
      // Outside the popover, in the half of the screen that it leaves free.
      let above = app.buttons["Detener ingreso"].frame.midY < app.frame.midY
      app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: above ? 0.75 : 0.2)).tap()
    }
    XCTAssertTrue(app.buttons["Detener ingreso"].waitForNonExistence(timeout: 5))
    options.tap()
    let edit = app.buttons["Editar"]
    XCTAssertTrue(edit.waitForExistence(timeout: 5))
    edit.tap()
    XCTAssertTrue(app.buttons["Guardar cambios"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.staticTexts["Primer día"].exists)
    XCTAssertTrue(app.staticTexts["Segundo día"].exists)
    XCTAssertTrue(app.staticTexts["Aplica desde"].exists)
    app.buttons["Cerrar"].tap()
    app.navigationBars.buttons.firstMatch.tap()
    XCTAssertTrue(app.navigationBars["Ingresos recurrentes"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons["Abrir Pepper"].waitForExistence(timeout: 6))
    app.buttons["Abrir Pepper"].tap()
    XCTAssertTrue(app.buttons["Ver ingreso"].waitForExistence(timeout: 5))
  }
}

extension PepperUITests {
  @MainActor func testCompactChat() {
    let app = XCUIApplication()
    app.launchArguments = ["-PepperDemoUITest", "-AppleLanguages", "(es)"]
    app.launch()
    if app.buttons["googleLogin"].waitForExistence(timeout: 3) { app.buttons["googleLogin"].tap() }
    let launcher = app.buttons["Abrir Pepper"]
    XCTAssertTrue(launcher.waitForExistence(timeout: 10))
    XCTAssertTrue(app.menu.buttons["Inicio"].firstMatch.isSelected)
    XCTAssertGreaterThanOrEqual(launcher.frame.height, 50)
    launcher.tap()
    XCTAssertTrue(app.buttons["Cerrar Pepper"].waitForExistence(timeout: 6))
    XCTAssertTrue(app.buttons["¿Cómo voy este mes?"].waitForExistence(timeout: 5))
    let shot = XCTAttachment(screenshot: app.screenshot())
    shot.name = "Chat compacto"
    shot.lifetime = .keepAlways
    add(shot)
    app.buttons["¿Cómo voy este mes?"].tap()
    app.buttons["Enviar"].tap()
    XCTAssertTrue(app.staticTexts["Pensando…"].waitForExistence(timeout: 2))
    XCTAssertTrue(app.staticTexts["Pensando…"].waitForNonExistence(timeout: 8))
    XCTAssertTrue(
      app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'versión de ejemplo'")).firstMatch
        .waitForExistence(timeout: 3))
    app.buttons["Cerrar Pepper"].tap()
    XCTAssertTrue(launcher.waitForExistence(timeout: 5))
  }
}

extension PepperUITests {
  @MainActor func testMenuOutline() {
    let app = XCUIApplication()
    app.launchArguments = ["-PepperDemoUITest", "-AppleLanguages", "(es)"]
    app.launch()
    if app.buttons["googleLogin"].waitForExistence(timeout: 5) { app.buttons["googleLogin"].tap() }
    let bar = app.menu
    XCTAssertTrue(bar.waitForExistence(timeout: 10))
    let original = XCUIDevice.shared.appearance
    defer { XCUIDevice.shared.appearance = original }
    for style in [XCUIDevice.Appearance.light, .dark] {
      XCUIDevice.shared.appearance = style
      for name in ["Inicio", "Presupuesto", "Movimientos", "Productos"] {
        let button = bar.buttons[name].firstMatch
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
    app.launchEnvironment["PEPPER_TEST_CREATE_PARTY"] =
      #"{"id":"consultorio","name":"Consultorio","active":true}"#
    app.launch()
    if app.buttons["googleLogin"].waitForExistence(timeout: 3) {
      app.buttons["googleLogin"].tap()
    }
    XCTAssertTrue(app.menu.buttons["Productos"].firstMatch.waitForExistence(timeout: 10))
    app.menu.buttons["Productos"].firstMatch.tap()
    app.buttons["Agregar producto"].tap()
    let option = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Tercero"))
      .firstMatch
    XCTAssertTrue(option.waitForExistence(timeout: 5))
    option.tap()
    let name = app.textFields["Nombre del tercero"]
    XCTAssertTrue(name.waitForExistence(timeout: 5))
    let save = app.buttons["Agregar tercero"]
    XCTAssertFalse(save.isEnabled)
    XCTAssertFalse(app.buttons["Abrir Pepper"].isHittable)
    name.tap()
    name.typeText("Consultorio")
    XCTAssertTrue(save.isEnabled)
    save.tap()
    XCTAssertTrue(app.staticTexts["Listo, Lizardo. Consultorio está agregado."].waitForExistence(timeout: 6))
    XCTAssertTrue(app.staticTexts["Consultorio"].waitForExistence(timeout: 6))
    XCTAssertTrue(app.staticTexts["Sin dinero guardado"].exists)
    XCTAssertTrue(app.buttons["Abrir Pepper"].waitForExistence(timeout: 6))
  }
}


extension PepperUITests {
  @MainActor private func openPayments(_ app: XCUIApplication) {
    let link = app.buttons["Todos los pagos"]
    XCTAssertTrue(link.waitForExistence(timeout: 5))
    link.tap()
    XCTAssertTrue(app.navigationBars["Pagos"].waitForExistence(timeout: 5))
  }

  @MainActor func testPayPartOfCommitment() {
    let app = XCUIApplication()
    app.launchArguments = ["-PepperDemoUITest", "-AppleLanguages", "(es)"]
    app.launchEnvironment["PEPPER_TEST_PAYMENTS"] = """
      [{"id":"lights","currency":"DOP","description":"Electricidad","due_date":"2099-01-05","remaining":"500","paid":"100","amount":"600","overdue":false,"purpose":"payment","source":"manual"}]
      """
    app.launchEnvironment["PEPPER_TEST_ACCOUNTS"] = """
      [
        {"id":"daily","name":"Cuenta diaria","kind":"bank","currency":"DOP","balance":"8000","personal_balance":"8000"},
        {"id":"cash","name":"Efectivo en mano","kind":"cash","currency":"DOP","balance":"500","personal_balance":"500"},
        {"id":"card","name":"Tarjeta personal","kind":"credit_card","currency":"DOP","balance":"2000","credit_limit":"3000"}
      ]
      """
    app.launchEnvironment["PEPPER_TEST_TRANSACTION"] =
      #"{"id":"t1","created_at":"\#(Date.now.ISO8601Format())"}"#
    app.launch()
    if app.buttons["googleLogin"].waitForExistence(timeout: 3) { app.buttons["googleLogin"].tap() }
    let tab = app.menu.buttons["Presupuesto"].firstMatch
    XCTAssertTrue(tab.waitForExistence(timeout: 10))
    tab.tap()
    openPayments(app)
    let bill = app.buttons["payment-lights"]
    XCTAssertTrue(bill.waitForExistence(timeout: 5))
    bill.tap()
    let amount = app.textFields["Monto a pagar"]
    XCTAssertTrue(amount.waitForExistence(timeout: 5))
    XCTAssertEqual(amount.value as? String, "500")
    XCTAssertFalse(app.buttons["Pagar todo"].exists)
    // Typing replaces the suggested amount.
    amount.tap()
    XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
    amount.typeText("501")
    XCTAssertTrue(
      app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Escribe un monto de hasta"))
        .firstMatch.waitForExistence(timeout: 5))
    amount.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 3) + "200")
    XCTAssertTrue(app.buttons["Pagar todo"].waitForExistence(timeout: 5))
    let account = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Sale de")).firstMatch
    account.tap()
    app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Cuenta diaria")).firstMatch.tap()
    let sheet = XCTAttachment(screenshot: app.screenshot())
    sheet.name = "Pago parcial"
    sheet.lifetime = .keepAlways
    add(sheet)
    app.swipeUp()
    app.buttons["Revisar y registrar"].tap()
    XCTAssertTrue(app.buttons["Registrar pago"].waitForExistence(timeout: 5))
    app.buttons["Registrar pago"].tap()
    XCTAssertTrue(
      app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Pago registrado. Quedan"))
        .firstMatch.waitForExistence(timeout: 6))
    XCTAssertTrue(app.buttons["Deshacer"].exists)
    let notice = XCTAttachment(screenshot: app.screenshot())
    notice.name = "Pago registrado"
    notice.lifetime = .keepAlways
    add(notice)
    // It leaves on its own.
    XCTAssertTrue(app.buttons["Deshacer"].waitForNonExistence(timeout: 20))
    XCTAssertFalse(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Pago registrado.")).firstMatch.exists)
  }

  @MainActor func testAddAndCancelCommitment() {
    let app = XCUIApplication()
    app.launchArguments = ["-PepperDemoUITest", "-AppleLanguages", "(es)"]
    app.launchEnvironment["PEPPER_TEST_PAYMENTS"] = """
      [{"id":"net","currency":"DOP","description":"Internet","due_date":"2099-01-05","remaining":"1500","paid":"0","amount":"1500","overdue":false,"purpose":"payment","source":"recurring"},
       {"id":"fee","currency":"DOP","description":"Cuota","due_date":"2099-01-06","remaining":"900","paid":"0","amount":"900","overdue":false,"purpose":"payment","source":"loan","account_id":"l"}]
      """
    app.launch()
    if app.buttons["googleLogin"].waitForExistence(timeout: 3) { app.buttons["googleLogin"].tap() }
    let tab = app.menu.buttons["Presupuesto"].firstMatch
    XCTAssertTrue(tab.waitForExistence(timeout: 10))
    tab.tap()
    openPayments(app)
    let add = app.navigationBars["Pagos"].buttons["Agregar pago"]
    XCTAssertTrue(add.waitForExistence(timeout: 5))
    add.tap()
    let amount = app.textFields["Monto"]
    XCTAssertTrue(amount.waitForExistence(timeout: 5))
    amount.tap()
    amount.typeText("2500")
    let concept = app.textFields["Concepto"]
    concept.tap()
    concept.typeText("Seguro")
    app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Se repite")).firstMatch.tap()
    app.buttons["Mensual"].tap()
    XCTAssertTrue(app.switches["Fecha final"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.switches["Es una suscripción"].exists)
    XCTAssertFalse(app.staticTexts["Tipo"].exists)
    let sheet = XCTAttachment(screenshot: app.screenshot())
    sheet.name = "Agregar gasto recurrente"
    sheet.lifetime = .keepAlways
    self.add(sheet)
    app.buttons.matching(
      NSPredicate(format: "label == %@ AND identifier != %@", "Agregar gasto recurrente", "plus")
    ).firstMatch.tap()
    XCTAssertTrue(app.staticTexts["Agregado a tu presupuesto."].waitForExistence(timeout: 5))

    app.buttons["payment-fee"].tap()
    XCTAssertTrue(app.buttons["Cerrar"].waitForExistence(timeout: 5))
    XCTAssertFalse(app.buttons["Más opciones"].exists)
    app.buttons["Cerrar"].tap()
    XCTAssertTrue(app.buttons["Cerrar"].waitForNonExistence(timeout: 5))
    app.buttons["payment-net"].tap()
    let options = app.buttons["Más opciones"]
    XCTAssertTrue(options.waitForExistence(timeout: 5))
    options.tap()
    app.buttons["Omitir pago"].tap()
    XCTAssertTrue(app.alerts["¿Omitir este pago?"].waitForExistence(timeout: 5))
    let alert = XCTAttachment(screenshot: app.screenshot())
    alert.name = "Omitir pago"
    alert.lifetime = .keepAlways
    self.add(alert)
    app.alerts.buttons["Omitir pago"].tap()
    XCTAssertTrue(app.staticTexts["Pago omitido."].waitForExistence(timeout: 5))
  }

  @MainActor func testTransferFromListAndDetail() {
    let app = XCUIApplication()
    app.launchArguments = ["-PepperDemoUITest", "-AppleLanguages", "(es)"]
    app.launchEnvironment["PEPPER_TEST_ACCOUNTS"] =
      #"[{"id":"b","name":"Diaria","currency":"DOP","kind":"bank","balance":"9000","personal_balance":"9000"},{"id":"u","name":"Dólares","currency":"USD","kind":"bank","balance":"100","personal_balance":"100"}]"#
    app.launchEnvironment["PEPPER_TEST_TRANSACTION"] =
      #"{"id":"new","created_at":"2026-12-23T15:00:00.000Z"}"#
    app.launch()
    if app.buttons["googleLogin"].waitForExistence(timeout: 3) { app.buttons["googleLogin"].tap() }
    XCTAssertTrue(app.menu.buttons["Productos"].firstMatch.waitForExistence(timeout: 10))
    app.menu.buttons["Productos"].firstMatch.tap()
    app.buttons["Agregar producto"].tap()
    let transfer = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Transferir'")).firstMatch
    XCTAssertTrue(transfer.waitForExistence(timeout: 5))
    let list = XCTAttachment(screenshot: app.screenshot())
    list.name = "Cuentas con transferir"
    list.lifetime = .keepAlways
    add(list)
    transfer.tap()
    XCTAssertTrue(app.staticTexts["Transferir entre cuentas"].waitForExistence(timeout: 5))
    app.buttons["Cerrar"].tap()

    let account = app.buttons["product-bDOP"]
    XCTAssertTrue(account.waitForExistence(timeout: 5))
    account.tap()
    let option = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Transferir")).firstMatch
    XCTAssertTrue(option.waitForExistence(timeout: 5))
    option.tap()
    let sent = app.textFields["Monto que sale"]
    XCTAssertTrue(sent.waitForExistence(timeout: 5))
    sent.tap()
    sent.typeText("6350")
    let received = app.textFields["Monto que recibes"]
    received.tap()
    received.typeText("100")
    XCTAssertTrue(app.staticTexts["Tasa resultante, RD$63.50 por US$1"].waitForExistence(timeout: 5))
    let sheet = XCTAttachment(screenshot: app.screenshot())
    sheet.name = "Cambio de moneda"
    sheet.lifetime = .keepAlways
    add(sheet)
    app.buttons["Registrar cambio"].tap()
    let confirm = app.buttons["Confirmar cambio"].firstMatch
    XCTAssertTrue(confirm.waitForExistence(timeout: 5))
    confirm.tap()
    XCTAssertTrue(app.staticTexts["Cambio registrado."].waitForExistence(timeout: 5))
    let done = XCTAttachment(screenshot: app.screenshot())
    done.name = "Cambio registrado"
    done.lifetime = .keepAlways
    add(done)
  }

  @MainActor func testRegisterExpense() {
    let app = XCUIApplication()
    app.launchArguments = ["-PepperDemoUITest", "-AppleLanguages", "(es)"]
    app.launchEnvironment["PEPPER_TEST_ACCOUNTS"] =
      #"[{"id":"b","name":"Diaria","currency":"DOP","kind":"bank","balance":"5000","personal_balance":"4000"}]"#
    app.launchEnvironment["PEPPER_TEST_EXPENSE_CATEGORIES"] =
      #"[{"id":"food","name":"Comida","kind":"expense"},{"id":"pay","name":"Sueldo","kind":"income"}]"#
    app.launchEnvironment["PEPPER_TEST_TRANSACTION"] =
      #"{"id":"new","created_at":"2026-12-23T15:00:00.000Z"}"#
    app.launch()
    if app.buttons["googleLogin"].waitForExistence(timeout: 3) { app.buttons["googleLogin"].tap() }
    openMovements("Gastos", app)
    let add = app.buttons["Registrar gasto"].firstMatch
    XCTAssertTrue(add.waitForExistence(timeout: 5))
    add.tap()
    let amount = app.textFields["Monto gastado"]
    XCTAssertTrue(amount.waitForExistence(timeout: 5))
    amount.tap()
    amount.typeText("850")
    let concept = app.textFields["Almuerzo"]
    concept.tap()
    concept.typeText("Cena")
    XCTAssertTrue(app.staticTexts["Saldo propio después, RD$3,150"].waitForExistence(timeout: 5))
    let sheet = XCTAttachment(screenshot: app.screenshot())
    sheet.name = "Registrar gasto"
    sheet.lifetime = .keepAlways
    self.add(sheet)
    app.buttons.matching(
      NSPredicate(format: "label == %@ AND identifier != %@", "Registrar gasto", "plus")
    ).firstMatch.tap()
    let confirm = app.buttons["Confirmar gasto"].firstMatch
    XCTAssertTrue(confirm.waitForExistence(timeout: 5))
    confirm.tap()
    XCTAssertTrue(app.staticTexts["Gasto registrado."].waitForExistence(timeout: 5))
    XCTAssertFalse(app.buttons["Deshacer"].exists)
    let done = XCTAttachment(screenshot: app.screenshot())
    done.name = "Gasto registrado"
    done.lifetime = .keepAlways
    self.add(done)
  }

  @MainActor func testExpenseBarFiltersMovementsAndOpensDetail() {
    let app = XCUIApplication()
    app.launchArguments = ["-PepperDemoUITest", "-AppleLanguages", "(es)"]
    let day = DateFormatter()
    day.calendar = Calendar(identifier: .gregorian)
    day.locale = Locale(identifier: "en_US_POSIX")
    day.timeZone = TimeZone(identifier: "America/Santo_Domingo")
    day.dateFormat = "yyyy-MM-dd"
    let now = Date()
    let today = day.string(from: now)
    let yesterday = day.string(from: now.addingTimeInterval(-86400))
    app.launchEnvironment["PEPPER_TEST_EXPENSE_CATEGORIES"] = """
      [{"id":"food","name":"Salidas"},{"id":"coffee","name":"Café"}]
      """
    app.launchEnvironment["PEPPER_TEST_EXPENSES"] = """
      [
        {"id":"lunch","account_id":"bank","category_id":"food","currency":"DOP","description":"Almuerzo","amount":"300","personal_amount":"300","kind":"expense","occurred_at":"\(today)T12:00:00-04:00"},
        {"id":"coffee","account_id":"bank","category_id":"coffee","currency":"DOP","description":"Café de la mañana","amount":"100","personal_amount":"100","kind":"expense","occurred_at":"\(yesterday)T12:00:00-04:00"}
      ]
      """
    app.launch()
    if app.buttons["googleLogin"].waitForExistence(timeout: 3) {
      app.buttons["googleLogin"].tap()
    }
    openMovements("Gastos", app)
    let bar = app.buttons["expenseDay-" + yesterday]
    XCTAssertTrue(bar.waitForExistence(timeout: 5))
    let total = app.staticTexts["expenseChartTotal"]
    XCTAssertTrue(total.waitForExistence(timeout: 5))
    XCTAssertTrue(total.label.contains("300"))
    let chart = XCTAttachment(screenshot: app.screenshot())
    chart.name = "Gastos — gráfico diario"
    chart.lifetime = .keepAlways
    add(chart)
    bar.tap()
    let coffee = app.descendants(matching: .any).matching(identifier: "expense-coffee").firstMatch
    let lunch = app.descendants(matching: .any).matching(identifier: "expense-lunch").firstMatch
    XCTAssertTrue(coffee.waitForExistence(timeout: 5))
    XCTAssertFalse(lunch.exists)
    XCTAssertTrue(total.label.contains("100"))
    coffee.tap()
    XCTAssertTrue(app.navigationBars["Movimiento"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.staticTexts["Café de la mañana"].exists)
    let receipt = XCTAttachment(screenshot: app.screenshot())
    receipt.name = "Gastos — recibo"
    receipt.lifetime = .keepAlways
    add(receipt)
    app.buttons["Listo"].tap()
    XCTAssertTrue(coffee.waitForExistence(timeout: 5))
    XCTAssertFalse(lunch.exists)
    app.buttons["Semana anterior"].tap()
    XCTAssertFalse(bar.exists)
    app.buttons["Semana siguiente"].tap()
    XCTAssertTrue(lunch.waitForExistence(timeout: 5))
    let todayBar = app.buttons["expenseDay-" + today]
    todayBar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
      .press(forDuration: 0.05, thenDragTo: bar.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)))
    XCTAssertTrue(coffee.waitForExistence(timeout: 5))
    XCTAssertTrue(total.label.contains("100"))
    XCTAssertFalse(lunch.exists)
  }
}

extension PepperUITests {
  @MainActor func testHomeWithoutBudgetShowsTheBalance() {
    let app = XCUIApplication()
    app.launchArguments = ["-PepperDemoUITest", "-AppleLanguages", "(es)"]
    app.launchEnvironment["PEPPER_TEST_HOME_POSITIONS"] = """
      [{"currency":"DOP","snapshot_date":"2026-12-23","available_balance":"8000","bank_balance":"8500","third_party_funds":"500","pending_classification":"0","committed_money":"0","missing_payment_accounts":[]}]
      """
    app.launch()
    if app.buttons["googleLogin"].waitForExistence(timeout: 3) { app.buttons["googleLogin"].tap() }
    XCTAssertTrue(app.images["homePepperLogo"].waitForExistence(timeout: 8))
    let balance = app.buttons["homeAvailableBalance"]
    XCTAssertTrue(balance.waitForExistence(timeout: 5))
    if app.buttons["Mostrar saldo"].exists { app.buttons["Mostrar saldo"].tap() }
    XCTAssertTrue(balance.label.contains("8,000"))
    app.buttons["Ocultar saldo"].tap()
    XCTAssertEqual(balance.label, "Saldo oculto")
    XCTAssertFalse(app.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "de terceros")).firstMatch.exists)
    app.buttons["Mostrar saldo"].tap()
    XCTAssertTrue(balance.label.contains("8,000"))
  }
}

extension PepperUITests {
  @MainActor func testMockupWalletIncomeAndPaymentSheets() {
    let app = XCUIApplication()
    app.launchArguments = ["-PepperDemoUITest", "-AppleLanguages", "(es)"]
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = TimeZone(identifier: "America/Santo_Domingo")
    formatter.dateFormat = "yyyy-MM-dd"
    let day = formatter.string(from: Date())
    app.launchEnvironment["PEPPER_TEST_ACCOUNTS"] = """
      [
        {"id":"daily","name":"Cuenta diaria","kind":"bank","currency":"DOP","balance":"8000","personal_balance":"8000"},
        {"id":"cash","name":"Efectivo en mano","kind":"cash","currency":"DOP","balance":"500","personal_balance":"500"},
        {"id":"card","name":"Tarjeta personal","kind":"credit_card","currency":"DOP","balance":"2000","credit_limit":"3000"}
      ]
      """
    app.launchEnvironment["PEPPER_TEST_DEPOSITS"] = """
      [{"income_schedule_id":"salary","description":"Nómina","currency":"DOP","expected_on":"\(day)","amount":"4000"}]
      """
    app.launchEnvironment["PEPPER_TEST_PAYMENTS"] = """
      [{"id":"lights","currency":"DOP","description":"Electricidad","due_date":"\(day)","remaining":"500","paid":"100","amount":"600","overdue":false,"purpose":"payment"}]
      """
    app.launch()
    if app.buttons["googleLogin"].waitForExistence(timeout: 3) { app.buttons["googleLogin"].tap() }

    let tabs = app.menu
    XCTAssertTrue(tabs.buttons["Productos"].firstMatch.waitForExistence(timeout: 8))
    tabs.buttons["Productos"].firstMatch.tap()
    let account = app.buttons["product-dailyDOP"]
    XCTAssertTrue(account.waitForExistence(timeout: 5))
    XCTAssertTrue(app.staticTexts["Tarjetas"].exists)
    captureTab("Productos", app)
    account.tap()
    XCTAssertTrue(app.staticTexts["productAmount"].waitForExistence(timeout: 5))

    openMovements("Ingresos", app)
    let receive = app.buttons["Ya lo recibí"]
    XCTAssertTrue(receive.waitForExistence(timeout: 5))
    captureTab("Ingresos", app)
    receive.tap()
    XCTAssertTrue(app.buttons["Confirmar ingreso"].waitForExistence(timeout: 5))
    app.buttons["Cerrar"].tap()

    tabs.buttons["Presupuesto"].firstMatch.tap()
    openPayments(app)
    let pay = app.buttons["payment-lights"]
    XCTAssertTrue(pay.waitForExistence(timeout: 5))
    XCTAssertTrue(app.staticTexts["commitmentTotal"].label.contains("500"))
    captureTab("Pagos", app)
    pay.tap()
    XCTAssertTrue(app.sliders.firstMatch.waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons["Revisar y registrar"].exists)
    app.buttons["Cerrar"].tap()
    XCTAssertTrue(pay.waitForExistence(timeout: 5))
  }

  @MainActor private func captureTab(_ name: String, _ app: XCUIApplication) {
    let shot = XCTAttachment(screenshot: app.screenshot())
    shot.name = name + " — nuevo diseño"
    shot.lifetime = .keepAlways
    add(shot)
  }
}

extension PepperUITests {
  @MainActor func testExpenseThatFollowsTheIncome() {
    let app = XCUIApplication()
    app.launchArguments = ["-PepperDemoUITest", "-AppleLanguages", "(es)"]
    app.launchEnvironment["PEPPER_TEST_RECURRING_EXPENSES"] = """
      {"expenses":[{"id":"diezmo","description":"Diezmo","currency":"DOP","frequency":"monthly","starts_on":"2026-12-31","next_due_date":"2027-01-31","amount":"1200.00","purpose":"payment","amount_type":"percent","income_percent":"10.00","amount_known":true,"expense_type":"fixed"}]}
      """
    func shot(_ name: String) {
      let picture = XCTAttachment(screenshot: app.screenshot())
      picture.name = name
      picture.lifetime = .keepAlways
      add(picture)
    }
    app.launch()
    if app.buttons["googleLogin"].waitForExistence(timeout: 3) { app.buttons["googleLogin"].tap() }
    openMovements("Gastos", app)
    app.buttons["Gastos recurrentes"].tap()
    let expense = app.buttons["editExpense-diezmo"]
    XCTAssertTrue(expense.waitForExistence(timeout: 5))
    shot("Lista con porcentaje")
    expense.tap()
    let save = app.buttons["Guardar cambios"]
    XCTAssertTrue(save.waitForExistence(timeout: 5))
    XCTAssertFalse(save.isEnabled)
    let percent = app.textFields["Porcentaje de tus ingresos"]
    XCTAssertEqual(percent.value as? String, "10")
    XCTAssertFalse(app.switches["El monto cambia en cada factura"].exists)
    percent.tap()
    percent.typeText("12.5")
    XCTAssertEqual(percent.value as? String, "12.5")
    XCTAssertTrue(save.isEnabled)
    shot("Editar porcentaje")
    app.buttons["Cerrar"].tap()

    app.buttons["Agregar gasto recurrente"].firstMatch.tap()
    let share = app.switches["Es un % de mis ingresos"]
    XCTAssertTrue(share.waitForExistence(timeout: 5))
    app.textFields["Concepto"].tap()
    app.textFields["Concepto"].typeText("Ofrendas\n")
    if !share.isHittable { app.swipeUp() }
    share.switches.firstMatch.tap()
    XCTAssertFalse(app.switches["El monto cambia en cada factura"].exists)
    XCTAssertTrue(percent.waitForExistence(timeout: 5))
    if !percent.isHittable { app.swipeUp() }
    percent.tap()
    percent.typeText("5")
    XCTAssertTrue(app.buttons.matching(identifier: "Agregar gasto recurrente").allElementsBoundByIndex.last?.isEnabled == true)
    shot("Agregar porcentaje")
    app.terminate()
  }

  @MainActor func testOpenRecurringExpenseEditor() {
    let app = XCUIApplication()
    app.launchArguments = ["-PepperDemoUITest", "-AppleLanguages", "(es)"]
    app.launchEnvironment["PEPPER_TEST_RECURRING_EXPENSES"] = """
      {"expenses":[{"id":"luz","description":"Electricidad","currency":"DOP","frequency":"monthly","starts_on":"2026-12-26","next_due_date":"2027-01-26","amount":"1500","purpose":"payment","amount_type":"variable","expense_type":"utility"}]}
      """
    app.launch()
    if app.buttons["googleLogin"].waitForExistence(timeout: 3) { app.buttons["googleLogin"].tap() }
    openMovements("Gastos", app)
    app.buttons["Gastos recurrentes"].tap()
    let expense = app.buttons["editExpense-luz"]
    XCTAssertTrue(expense.waitForExistence(timeout: 5))
    expense.tap()
    XCTAssertTrue(app.buttons["Guardar cambios"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.switches["Cambiar próximo vencimiento"].exists)
    XCTAssertTrue(app.switches["El monto cambia en cada factura"].exists)
    XCTAssertTrue(app.staticTexts["Aplica desde"].exists)
    XCTAssertFalse(app.buttons["Guardar cambios"].isEnabled)
    let subscription = app.switches["Es una suscripción"]
    XCTAssertEqual(subscription.value as? String, "0")
    subscription.switches.firstMatch.tap()
    XCTAssertEqual(subscription.value as? String, "1")
    XCTAssertTrue(app.buttons["Guardar cambios"].isEnabled)
    let editor = XCTAttachment(screenshot: app.screenshot())
    editor.name = "Editar gasto recurrente"
    editor.lifetime = .keepAlways
    add(editor)
    app.buttons["Cerrar"].tap()
    XCTAssertTrue(expense.waitForExistence(timeout: 5))
    app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Opciones de ")).firstMatch.tap()
    XCTAssertTrue(app.buttons["Editar"].waitForExistence(timeout: 5))
    let options = XCTAttachment(screenshot: app.screenshot())
    options.name = "Opciones del gasto recurrente"
    options.lifetime = .keepAlways
    add(options)
    app.buttons["Detener"].tap()
    XCTAssertTrue(app.buttons["Detener gasto"].waitForExistence(timeout: 5))
  }
}

extension PepperUITests {
  @MainActor func testProgramWeeklyIncomeShowsWeekdayPicker() {
    let app = XCUIApplication()
    app.launchArguments = ["-PepperDemoUITest", "-AppleLanguages", "(es)"]
    app.launch()
    if app.buttons["googleLogin"].waitForExistence(timeout: 3) { app.buttons["googleLogin"].tap() }
    openMovements("Ingresos", app)
    app.buttons["Programar ingreso recurrente"].tap()
    let calendar = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Mensual")).firstMatch
    XCTAssertTrue(calendar.waitForExistence(timeout: 5))
    calendar.tap()
    app.buttons["Semanal"].tap()
    XCTAssertTrue(app.staticTexts["Día de la semana"].waitForExistence(timeout: 5))
    let weekday = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Lunes")).firstMatch
    XCTAssertTrue(weekday.exists)
    weekday.tap()
    XCTAssertTrue(app.buttons["Viernes"].exists)
    app.buttons["Viernes"].tap()
    XCTAssertTrue(app.buttons.containing(NSPredicate(format: "label CONTAINS %@", "Viernes")).firstMatch.exists)
  }
}

extension XCTestCase {
  /// Waits until the rising keyboard stops moving the button.
  @MainActor func save(_ title: String, _ app: XCUIApplication) {
    let button = app.buttons[title]
    let keyboard = app.keyboards.firstMatch
    _ = keyboard.waitForExistence(timeout: 3)
    let settled = expectation(
      for: NSPredicate { _, _ in
        !keyboard.exists || button.frame.maxY <= keyboard.frame.minY
      }, evaluatedWith: nil)
    wait(for: [settled], timeout: 5)
    button.tap()
  }

  @MainActor func openMovements(_ filter: String, _ app: XCUIApplication) {
    let tab = app.menu.buttons["Movimientos"].firstMatch
    XCTAssertTrue(tab.waitForExistence(timeout: 10))
    tab.tap()
    let pill = app.buttons["movementFilter-" + filter]
    XCTAssertTrue(pill.waitForExistence(timeout: 5))
    pill.tap()
    XCTAssertTrue(pill.isSelected)
  }
}

extension XCUIApplication {
  /// The four tabs at the bottom.
  @MainActor var menu: XCUIElement {
    descendants(matching: .any).matching(identifier: "menu").firstMatch
  }
}
