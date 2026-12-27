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
    finish(app, "Gasto registrado", tapping: true)
    XCTAssertTrue(app.staticTexts["Supermercado"].waitForNonExistence(timeout: 5))

    app.buttons["Comparar"].tap()
    XCTAssertTrue(app.staticTexts["Gasolina"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons["Es otro gasto"].exists)
    capture(app, "Comparar movimientos")
    app.buttons["Es el mismo · Descartar aviso"].tap()
    XCTAssertTrue(app.staticTexts["Aviso descartado."].waitForExistence(timeout: 5))

    app.buttons["Revisar"].tap()
    XCTAssertTrue(app.buttons["Confirmar ingreso"].waitForExistence(timeout: 5))
    app.buttons["Cerrar"].firstMatch.tap()

    app.buttons["Aceptados"].tap()
    XCTAssertTrue(app.staticTexts["Supermercado"].waitForExistence(timeout: 5))
    app.buttons["Descartados"].tap()
    XCTAssertTrue(app.staticTexts["TotalEnergies"].waitForExistence(timeout: 5))
    app.navigationBars["Bandeja"].buttons.firstMatch.tap()
    XCTAssertTrue(app.buttons["Bandeja, 1 por revisar"].waitForExistence(timeout: 5))
  }

  /// Invented data: a deposit that came short, a bill that cost more and a purchase like nothing else.
  @MainActor private func launchWithLinks() -> XCUIApplication {
    let app = XCUIApplication()
    app.launchArguments = ["-PepperDemoUITest", "-AppleLanguages", "(es)"]
    let zone = TimeZone(identifier: "America/Santo_Domingo")!
    let format = DateFormatter()
    format.locale = Locale(identifier: "en_US_POSIX")
    format.timeZone = zone
    format.dateFormat = "yyyy-MM-dd"
    let today = format.string(from: .now)
    app.launchEnvironment["PEPPER_TEST_CATALOG"] = #"[{"id":"p","name":"Popular","code":"BPD"}]"#
    app.launchEnvironment["PEPPER_TEST_ACCOUNTS"] =
      #"[{"id":"u","name":"Ahorro","kind":"bank","currency":"USD","balance":"900","personal_balance":"900","institution_id":"p","last_four_digits":"5530"},{"id":"a","name":"Diaria","kind":"bank","currency":"DOP","balance":"9000","personal_balance":"9000","institution_id":"p","last_four_digits":"1911"}]"#
    app.launchEnvironment["PEPPER_TEST_DEPOSITS"] = """
      [{"income_schedule_id":"s","description":"Pago mensual","currency":"USD","expected_on":"\(today)","amount":"2000","transaction_id":null,"account_id":"u"}]
      """
    app.launchEnvironment["PEPPER_TEST_PAYMENTS"] = """
      [{"id":"i","currency":"DOP","description":"Internet","due_date":"\(today)","remaining":"2500","paid":"0","amount":"2500","overdue":false,"included":true,"source":"recurring"}]
      """
    func notice(_ code: String, _ kind: String, _ amount: String, _ currency: String, _ name: String, _ links: String) -> String {
      let (id, account, digits) = currency == "USD" ? ("u", "Ahorro", "5530") : ("a", "Diaria", "1911")
      return """
        {"code":"\(code)","bank":"BPD","version":1,"status":"pending","extraction":"rules",
        "draft":{"kind":"\(kind)","amount":"\(amount)","currency":"\(currency)","description":"\(name)","last_four":"\(digits)","account_id":"\(id)","occurred_at":"\(today)T00:01:00-04:00"},
        "account":{"id":"\(id)","name":"\(account)","kind":"bank","last_four_digits":"\(digits)"},"candidates":[],
        "missing":[],"pending_matches":[],"possible_duplicates":[],"links":[\(links)]}
        """
    }
    func bill(_ likely: Bool) -> String {
      """
      {"ref":{"commitment_id":"i"},"description":"Internet","due_on":"\(today)","amount":"2500.00","currency":"DOP","likely":\(likely),"settles":true,"category_id":null}
      """
    }
    app.launchEnvironment["PEPPER_TEST_INBOX"] =
      "["
      + [
        notice(
          "BBBBBBB1", "income", "1800.00", "USD", "Transferencia de EMPRESA FICTICIA",
          """
          {"ref":{"income_schedule_id":"s","expected_on":"\(today)"},"description":"Pago mensual","due_on":"\(today)","amount":"2000.00","currency":"USD","likely":true,"settles":true,"category_id":null}
          """),
        notice("BBBBBBB2", "expense", "2650.00", "DOP", "FIBRA EJEMPLO", bill(true)),
        notice("BBBBBBB3", "expense", "850.00", "DOP", "Mueblería Ejemplo", bill(false)),
      ].joined(separator: ",") + "]"
    app.launch()
    if app.buttons["googleLogin"].waitForExistence(timeout: 3) { app.buttons["googleLogin"].tap() }
    return app
  }

  /// Popps shows the result and closes by itself, or sooner with "Listo".
  @MainActor private func finish(_ app: XCUIApplication, _ title: String, tapping: Bool = false) {
    XCTAssertTrue(app.staticTexts[title].waitForExistence(timeout: 8))
    let done = app.buttons["Listo"]
    if tapping {
      XCTAssertTrue(done.waitForExistence(timeout: 5))
      let frame = done.frame
      for _ in 0..<20 where done.exists && !done.isEnabled { Thread.sleep(forTimeInterval: 0.1) }
      // By its place: looking for it again could be late if it is already closing.
      app.coordinate(withNormalizedOffset: .zero)
        .withOffset(CGVector(dx: frame.midX, dy: frame.midY)).tap()
    }
    XCTAssertTrue(app.staticTexts[title].waitForNonExistence(timeout: tapping ? 2.5 : 10))
  }

  /// From home, without touching anything after confirming: what moved, what changed and the way back.
  @MainActor func testPoppsShowsWhereTheMoneyGoes() {
    let app = XCUIApplication()
    app.launchArguments = ["-PepperDemoUITest", "-AppleLanguages", "(es)"]
    app.launchEnvironment["PEPPER_TEST_CATALOG"] = #"[{"id":"p","name":"Popular","code":"BPD"}]"#
    app.launchEnvironment["PEPPER_TEST_ACCOUNTS"] =
      #"[{"id":"a","name":"Diaria","kind":"bank","currency":"DOP","balance":"9000","personal_balance":"9000","institution_id":"p","last_four_digits":"0001"},{"id":"v","name":"Visa","kind":"credit_card","currency":"DOP","balance":"18000","credit_limit":"20000","institution_id":"p","last_four_digits":"1234"}]"#
    app.launchEnvironment["PEPPER_TEST_BUDGET"] = """
      {"month":"2026-12","estimated":false,"missing":[],"free":null,"income":"60000.00","unassigned":"0.00",
       "groups":{"fixed":{"amount":"0","paid":"0"},"debts":{"amount":"0","paid":"0"},"savings":{"amount":"0","paid":"0"},"daily":{"amount":"14000","paid":"6000"}},
       "items":[],"categories":[
         {"category_id":"s","category":"Supermercado","currency":"DOP","limit":"10000","spent":"5000","remaining":"5000"},
         {"category_id":"c","category":"Salidas","currency":"DOP","limit":"4000","spent":"1000","remaining":"3000"}]}
      """
    func notice(_ code: String, _ amount: String, _ name: String, _ account: String, _ category: String) -> String {
      let (kind, title, digits) = account == "v" ? ("credit_card", "Visa", "1234") : ("bank", "Diaria", "0001")
      return """
        {"code":"\(code)","bank":"BPD","version":1,"status":"pending","extraction":"rules",
        "draft":{"kind":"expense","amount":"\(amount)","currency":"DOP","description":"\(name)","last_four":"\(digits)","account_id":"\(account)","category_id":"\(category)","occurred_at":"2026-12-20T10:00:00-04:00"},
        "account":{"id":"\(account)","name":"\(title)","kind":"\(kind)","last_four_digits":"\(digits)"},"candidates":[],
        "missing":[],"pending_matches":[],"possible_duplicates":[],"links":[]}
        """
    }
    app.launchEnvironment["PEPPER_TEST_INBOX"] =
      "[" + [notice("DDDDDDD1", "850.00", "Super Ejemplo", "a", "s"), notice("DDDDDDD2", "300.00", "Café Ejemplo", "v", "c")]
      .joined(separator: ",") + "]"
    app.launch()
    if app.buttons["googleLogin"].waitForExistence(timeout: 3) { app.buttons["googleLogin"].tap() }

    let review = app.buttons["homeReviewAlert"]
    XCTAssertTrue(review.waitForExistence(timeout: 8))
    for _ in 0..<5 where !review.isHittable { app.swipeUp() }
    review.tap()
    XCTAssertTrue(app.buttons["Confirmar gasto"].waitForExistence(timeout: 5))
    app.buttons["Confirmar gasto"].tap()
    XCTAssertTrue(app.staticTexts["Gasto registrado"].waitForExistence(timeout: 5))
    XCTAssertTrue(fact(app, "Diaria", "RD$8,150").waitForExistence(timeout: 6))
    XCTAssertTrue(fact(app, "Te queda en Supermercado", "RD$4,150").waitForExistence(timeout: 6))
    capture(app, "Popps con cuenta")
    // It closes by itself and the next notice takes its place.
    XCTAssertTrue(app.staticTexts["Gasto registrado"].waitForNonExistence(timeout: 9))
    XCTAssertTrue(app.staticTexts["Café Ejemplo"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons["Bandeja, 1 por revisar"].exists)

    review.tap()
    app.buttons["Confirmar gasto"].tap()
    XCTAssertTrue(fact(app, "Debes en Visa", "RD$2,300").waitForExistence(timeout: 8))
    XCTAssertTrue(fact(app, "Te queda en Salidas", "RD$2,700").waitForExistence(timeout: 6))
    capture(app, "Popps con tarjeta")
    finish(app, "Gasto registrado")
    let calm = app.buttons["Bandeja al día"]
    XCTAssertTrue(calm.waitForExistence(timeout: 5))
    calm.tap()
    XCTAssertTrue(app.staticTexts["Todo revisado. No tienes avisos pendientes."].waitForExistence(timeout: 5))
    capture(app, "Bandeja al día")
  }

  @MainActor private func fact(_ app: XCUIApplication, _ label: String, _ value: String) -> XCUIElement {
    app.staticTexts.matching(
      NSPredicate(format: "label CONTAINS %@ AND label CONTAINS %@", label, value)).firstMatch
  }

  @MainActor private func openInbox(_ app: XCUIApplication, _ label: String) {
    let link = app.buttons[label]
    XCTAssertTrue(link.waitForExistence(timeout: 8))
    for _ in 0..<6 where !link.isHittable { app.swipeUp() }
    link.tap()
    XCTAssertTrue(app.navigationBars["Bandeja"].waitForExistence(timeout: 5))
  }

  @MainActor func testPepperSuggestsWhatANoticePays() {
    let app = launchWithLinks()
    openInbox(app, "Bandeja, 3 por revisar")
    let income = app.otherElements["alert-BBBBBBB1"].buttons["Revisar"]
    XCTAssertTrue(income.waitForExistence(timeout: 5))
    income.tap()
    XCTAssertTrue(app.staticTexts["¿Es tu Pago mensual?"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.staticTexts["Al confirmar, indicas que el dinero es tuyo."].exists)
    capture(app, "Aviso sugerido")
    app.buttons["Asociar"].tap()
    XCTAssertTrue(app.staticTexts["Va con Pago mensual"].waitForExistence(timeout: 3))
    XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label ENDSWITH '· US$200 menos'")).firstMatch.exists)
    Thread.sleep(forTimeInterval: 1.2)
    capture(app, "Aviso asociado")
    app.buttons["Quitar"].tap()
    XCTAssertTrue(app.staticTexts["¿Es tu Pago mensual?"].waitForExistence(timeout: 3))
    app.buttons["Asociar"].tap()
    XCTAssertTrue(app.buttons["Quitar"].waitForExistence(timeout: 3))
    app.buttons["Confirmar ingreso"].tap()
    finish(app, "Ingreso registrado")

    let other = app.otherElements["alert-BBBBBBB3"].buttons["Revisar"]
    for _ in 0..<4 where !other.isHittable { app.swipeUp() }
    other.tap()
    XCTAssertTrue(app.buttons["Asociar a un pago"].waitForExistence(timeout: 5))
    XCTAssertFalse(app.buttons["Asociar"].exists)
    capture(app, "Aviso sin parecido")
    app.buttons["Asociar a un pago"].tap()
    let row = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Internet'")).firstMatch
    XCTAssertTrue(row.waitForExistence(timeout: 5))
    capture(app, "Lista de pagos")
    row.tap()
    XCTAssertTrue(app.staticTexts["Va con Internet"].waitForExistence(timeout: 5))
    app.buttons["Quitar"].tap()
    XCTAssertTrue(app.buttons["Asociar a un pago"].waitForExistence(timeout: 5))
    app.buttons["Confirmar gasto"].tap()
    finish(app, "Gasto registrado")
  }

  @MainActor func testDepositAndBillUseTheirNotice() {
    let app = launchWithLinks()
    XCTAssertTrue(app.menu.buttons["Movimientos"].firstMatch.waitForExistence(timeout: 8))
    app.menu.buttons["Movimientos"].firstMatch.tap()
    app.buttons["Ingresos"].firstMatch.tap()
    let received = app.buttons["Ya lo recibí"]
    XCTAssertTrue(received.waitForExistence(timeout: 8))
    received.tap()
    let use = app.buttons["Asociar"]
    XCTAssertTrue(use.waitForExistence(timeout: 8))
    XCTAssertTrue(app.staticTexts["¿Es el aviso de US$1,800?"].exists)
    capture(app, "Cobro sugerido")
    use.tap()
    XCTAssertTrue(app.staticTexts["US$1,800"].firstMatch.waitForExistence(timeout: 3))
    XCTAssertFalse(app.textFields["Monto recibido"].exists)
    Thread.sleep(forTimeInterval: 1.2)
    capture(app, "Cobro con aviso")
    app.buttons["Confirmar ingreso"].tap()
    finish(app, "Ingreso registrado")

    app.menu.buttons["Presupuesto"].firstMatch.tap()
    let all = app.buttons["Todos los pagos"]
    XCTAssertTrue(all.waitForExistence(timeout: 8))
    for _ in 0..<6 where !all.isHittable { app.swipeUp() }
    all.tap()
    let bill = app.buttons["payment-i"]
    XCTAssertTrue(bill.waitForExistence(timeout: 8))
    for _ in 0..<6 where !bill.isHittable { app.swipeUp() }
    bill.tap()
    XCTAssertTrue(use.waitForExistence(timeout: 8))
    capture(app, "Pago sugerido")
    for _ in 0..<4 where !use.isHittable { app.swipeUp() }
    use.tap()
    XCTAssertTrue(app.staticTexts["RD$2,650"].firstMatch.waitForExistence(timeout: 3))
    Thread.sleep(forTimeInterval: 1.2)
    capture(app, "Pago con aviso")
    let review = app.buttons["Revisar y registrar"]
    for _ in 0..<4 where !review.isHittable { app.swipeUp() }
    review.tap()
    app.buttons["Registrar pago"].firstMatch.tap()
    finish(app, "Pago registrado")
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

  @MainActor func testActiveMailIsNotOfferedAgain() {
    for received in [true, false] {
      let app = XCUIApplication()
      app.launchArguments = ["-PepperDemoUITest", "-AppleLanguages", "(es)"]
      app.launchEnvironment["PEPPER_TEST_MAIL_ADDRESS"] = "demo7k2mxq4t@popps.app"
      if received { app.launchEnvironment["PEPPER_TEST_MAIL_RECEIVED"] = "2026-12-20T14:30:00Z" }
      app.launch()
      if app.buttons["googleLogin"].waitForExistence(timeout: 3) { app.buttons["googleLogin"].tap() }
      let link = app.buttons["Bandeja al día"]
      XCTAssertTrue(link.waitForExistence(timeout: 8))
      while !link.isHittable { app.swipeUp() }
      link.tap()
      if received {
        XCTAssertTrue(app.staticTexts["mailWorking"].waitForExistence(timeout: 5))
      } else {
        XCTAssertTrue(app.buttons["Terminar de configurar los avisos"].waitForExistence(timeout: 5))
      }
      XCTAssertFalse(app.buttons["Recibir avisos por correo"].exists)
      XCTAssertTrue(app.buttons["Avisos por correo"].exists)
      capture(app, received ? "Avisos activos" : "Avisos a medias")
    }
  }

  /// Invented data: enough purchases to fill the screen and, at the end, a deposit the bank did not describe.
  @MainActor private func launchWithIncomplete() -> XCUIApplication {
    let app = XCUIApplication()
    app.launchArguments = ["-PepperDemoUITest", "-AppleLanguages", "(es)"]
    let format = DateFormatter()
    format.locale = Locale(identifier: "en_US_POSIX")
    format.timeZone = TimeZone(identifier: "America/Santo_Domingo")!
    format.dateFormat = "yyyy-MM-dd"
    let today = format.string(from: .now)
    app.launchEnvironment["PEPPER_TEST_CATALOG"] = #"[{"id":"p","name":"Popular","code":"BPD"}]"#
    app.launchEnvironment["PEPPER_TEST_ACCOUNTS"] =
      #"[{"id":"u","name":"Ahorro","kind":"bank","currency":"USD","balance":"900","personal_balance":"900","institution_id":"p","last_four_digits":"5530"},{"id":"a","name":"Diaria","kind":"bank","currency":"DOP","balance":"9000","personal_balance":"9000","institution_id":"p","last_four_digits":"1911"}]"#
    let purchases = (1...4).map {
      """
      {"code":"CCCCCCC\($0)","bank":"BPD","version":1,"status":"pending","extraction":"rules",
      "draft":{"kind":"expense","amount":"\($0)00.00","currency":"DOP","description":"Comercio Ejemplo \($0)","card":"1234","occurred_at":"\(today)T00:01:00-04:00"},
      "account":null,"candidates":[],"missing":["account_id"],"pending_matches":[],"possible_duplicates":[],"links":[]}
      """
    }
    let deposit = """
      {"code":"CCCCCCC9","bank":"BPD","version":1,"status":"pending","extraction":"manual",
      "draft":{"amount":"1800.00","currency":"USD","occurred_at":"\(today)T00:01:00-04:00"},
      "account":null,"candidates":[],"missing":["kind","description","account_id"],"pending_matches":[],"possible_duplicates":[],
      "links":[{"kind":"income","account_id":"u","ref":{"income_schedule_id":"s","expected_on":"\(today)"},"description":"Pago mensual","due_on":"\(today)","amount":"2000.00","currency":"USD","likely":true,"settles":true,"category_id":null}]}
      """
    app.launchEnvironment["PEPPER_TEST_INBOX"] =
      "[" + (purchases + [deposit]).joined(separator: ",") + "]"
    app.launch()
    if app.buttons["googleLogin"].waitForExistence(timeout: 3) { app.buttons["googleLogin"].tap() }
    return app
  }

  /// The end of the list stays above the menu, also after the keyboard took its place.
  @MainActor private func checkEnd(_ app: XCUIApplication, _ name: String) {
    for _ in 0..<3 { app.swipeUp() }
    Thread.sleep(forTimeInterval: 0.8)
    capture(app, name)
    let last = app.otherElements["alert-CCCCCCC9"]
    XCTAssertTrue(last.exists)
    XCTAssertLessThanOrEqual(last.frame.maxY, app.menu.frame.minY, name)
  }

  @MainActor func testPepperCompletesANotice() {
    let app = launchWithIncomplete()
    openInbox(app, "Bandeja, 5 por revisar")
    let button = app.otherElements["alert-CCCCCCC9"].buttons["Completar datos"]
    XCTAssertTrue(button.waitForExistence(timeout: 5))
    for _ in 0..<4 where !button.isHittable { app.swipeUp() }
    button.tap()
    XCTAssertTrue(app.staticTexts["¿Es tu Pago mensual?"].waitForExistence(timeout: 5))
    XCTAssertFalse(app.buttons["Guardar cambios"].isEnabled)
    capture(app, "Completar sugerido")
    app.buttons["Asociar"].tap()
    XCTAssertTrue(app.staticTexts["Va con Pago mensual"].waitForExistence(timeout: 3))
    XCTAssertEqual(app.textFields["conceptField"].value as? String, "Pago mensual")
    XCTAssertTrue(app.buttons["Continuar"].isEnabled)
    app.buttons["Quitar"].tap()
    XCTAssertTrue(app.buttons["Guardar cambios"].waitForExistence(timeout: 3))
    XCTAssertNotEqual(app.textFields["conceptField"].value as? String, "Pago mensual")
    app.buttons["Asociar"].tap()
    XCTAssertTrue(app.buttons["Continuar"].waitForExistence(timeout: 3))
    capture(app, "Completar asociado")
    app.buttons["Continuar"].tap()
    let confirm = app.buttons["Confirmar ingreso"]
    XCTAssertTrue(confirm.waitForExistence(timeout: 8))
    XCTAssertTrue(app.buttons["Quitar"].waitForExistence(timeout: 3))
    XCTAssertTrue(app.staticTexts["Va con Pago mensual"].exists)
    Thread.sleep(forTimeInterval: 1.2)
    capture(app, "Revisar completado")
    confirm.tap()
    finish(app, "Ingreso registrado")
  }

  @MainActor func testNoticeTakesAConceptBesideItsMerchant() {
    let app = launchWithIncomplete()
    openInbox(app, "Bandeja, 5 por revisar")
    let card = app.otherElements["alert-CCCCCCC1"]
    XCTAssertTrue(card.waitForExistence(timeout: 5))
    card.buttons["Completar datos"].tap()
    XCTAssertEqual(app.textFields["merchantField"].value as? String, "Comercio Ejemplo 1")
    let concept = app.textFields["conceptField"]
    concept.tap()
    concept.typeText("Desayuno")
    capture(app, "Comercio y concepto")
    app.buttons["Continuar"].tap()
    XCTAssertTrue(app.buttons["Confirmar gasto"].waitForExistence(timeout: 8))
    XCTAssertEqual(app.textFields["conceptField"].value as? String, "Desayuno")
    XCTAssertTrue(app.staticTexts.matching(
      NSPredicate(format: "label CONTAINS 'Comercio Ejemplo 1'")).firstMatch.exists)
    Thread.sleep(forTimeInterval: 1)
    capture(app, "Revisar con concepto")
    app.buttons["Cerrar"].firstMatch.tap()
    XCTAssertTrue(card.staticTexts["Desayuno"].waitForExistence(timeout: 5))
    capture(app, "Bandeja con concepto")
  }

  @MainActor func testConceptIsWrittenWhileReviewing() {
    let app = launchWithLinks()
    openInbox(app, "Bandeja, 3 por revisar")
    let review = app.otherElements["alert-BBBBBBB3"].buttons["Revisar"]
    for _ in 0..<4 where !review.isHittable { app.swipeUp() }
    review.tap()
    let concept = app.textFields["conceptField"]
    XCTAssertTrue(concept.waitForExistence(timeout: 5))
    Thread.sleep(forTimeInterval: 1)
    capture(app, "Concepto vacío")
    concept.tap()
    concept.typeText("Sofá de la sala")
    Thread.sleep(forTimeInterval: 1)
    capture(app, "Concepto escribiendo")
    concept.typeText("\n")
    Thread.sleep(forTimeInterval: 1)
    capture(app, "Concepto escrito")
    app.buttons["Confirmar gasto"].tap()
    XCTAssertTrue(app.staticTexts["Gasto registrado"].waitForExistence(timeout: 5))
    finish(app, "Gasto registrado")
  }

  @MainActor func testLastNoticeClearsTheMenu() {
    let app = launchWithIncomplete()
    openInbox(app, "Bandeja, 5 por revisar")
    XCTAssertTrue(app.staticTexts["Comercio Ejemplo 1"].waitForExistence(timeout: 5))
    checkEnd(app, "Final de la Bandeja")
    app.otherElements["alert-CCCCCCC9"].buttons["Completar datos"].tap()
    let concept = app.textFields["merchantField"]
    XCTAssertTrue(concept.waitForExistence(timeout: 5))
    concept.tap()
    Thread.sleep(forTimeInterval: 1)
    app.buttons["Cerrar"].firstMatch.tap()
    XCTAssertTrue(concept.waitForNonExistence(timeout: 5))
    checkEnd(app, "Final tras el teclado")
  }

  @MainActor private func capture(_ app: XCUIApplication, _ name: String) {
    let shot = XCTAttachment(screenshot: app.screenshot())
    shot.name = name
    shot.lifetime = .keepAlways
    add(shot)
  }
}
