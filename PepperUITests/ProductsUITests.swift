import XCTest

final class ProductsUITests: XCTestCase {
  @MainActor private func launch(_ environment: [String: String] = [:]) -> XCUIApplication {
    let app = XCUIApplication()
    app.launchArguments = ["-PepperDemoUITest", "-AppleLanguages", "(es)"]
    app.launchEnvironment["PEPPER_TEST_ACCOUNTS"] = """
      [
        {"id":"daily","name":"Diaria","kind":"bank","currency":"DOP","balance":"30000","personal_balance":"18000","last_four_digits":"0001"},
        {"id":"cash","name":"Efectivo","kind":"cash","currency":"DOP","balance":"500","personal_balance":"500"},
        {"id":"card","name":"Tarjeta Azul","kind":"credit_card","currency":"DOP","balance":"55000","credit_limit":"60000","last_four_digits":"0002"},
        {"id":"car","name":"Préstamo del carro","kind":"loan","currency":"DOP","balance":"-300000"}
      ]
      """
    app.launchEnvironment["PEPPER_TEST_LOANS"] = """
      [{"account_id":"car","principal":"350000","annual_rate":"12","installment":"9500","next_due_date":"2027-01-15"}]
      """
    app.launchEnvironment["PEPPER_TEST_CARDS"] =
      #"[{"account_id":"card","closing_day":15,"payment_day":5}]"#
    for (key, value) in environment { app.launchEnvironment[key] = value }
    app.launch()
    if app.buttons["googleLogin"].waitForExistence(timeout: 2) { app.buttons["googleLogin"].tap() }
    XCTAssertTrue(app.menu.buttons["Productos"].firstMatch.waitForExistence(timeout: 10))
    return app
  }

  @MainActor private func shot(_ name: String, _ app: XCUIApplication) {
    let shot = XCTAttachment(screenshot: app.screenshot())
    shot.name = name
    shot.lifetime = .keepAlways
    add(shot)
  }

  @MainActor private func option(_ title: String, _ app: XCUIApplication) -> XCUIElement {
    app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", title)).firstMatch
  }

  @MainActor private func open(_ title: String, _ app: XCUIApplication) {
    let button = option(title, app)
    XCTAssertTrue(button.waitForExistence(timeout: 5), title)
    if !button.isHittable { app.swipeUp() }
    button.tap()
  }

  @MainActor private func write(_ text: String, in label: String, _ app: XCUIApplication) {
    let field = app.textFields[label]
    XCTAssertTrue(field.waitForExistence(timeout: 5), label)
    // At the end, so that the old text can be deleted.
    field.coordinate(withNormalizedOffset: CGVector(dx: 0.97, dy: 0.5)).tap()
    let old = (field.value as? String ?? "").count
    field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old) + text)
  }

  @MainActor private func waitFor(_ id: String, _ text: String, _ app: XCUIApplication) {
    let element = app.staticTexts[id]
    let match = expectation(
      for: NSPredicate(format: "label CONTAINS %@", text), evaluatedWith: element)
    wait(for: [match], timeout: 6)
  }

  @MainActor func testEveryAccountIsVisible() {
    let names = ["Nómina", "Reserva", "Diaria", "Consultorio", "Ahorro"]
    let app = launch([
      "PEPPER_TEST_ACCOUNTS": "["
        + names.enumerated().map { index, name in
          #"{"id":"w\#(index)","name":"\#(name)","kind":"bank","currency":"DOP","balance":"1000","personal_balance":"1000","last_four_digits":"000\#(index)"}"#
        }.joined(separator: ",") + "]"
    ])
    app.menu.buttons["Productos"].firstMatch.tap()
    for index in names.indices {
      XCTAssertTrue(app.buttons["product-w\(index)DOP"].waitForExistence(timeout: 5))
    }
    XCTAssertTrue(app.staticTexts["productsTotal"].label.contains("5,000"))
  }

  @MainActor func testCardBarsAndLongAmounts() {
    func card(_ id: String, _ name: String, _ left: String, _ currency: String = "DOP") -> String {
      #"{"id":"\#(id)","name":"\#(name)","kind":"credit_card","currency":"\#(currency)","balance":"\#(left)","credit_limit":"100000","last_four_digits":"0002"}"#
    }
    let app = launch([
      "PEPPER_TEST_ACCOUNTS": "[" + [
        card("a", "Azul", "90000"), card("a", "Azul", "50000", "USD"), card("b", "Verde", "15000"),
        card("c", "Roja", "-2500"),
        #"{"id":"car","name":"Préstamo del carro nuevo","kind":"loan","currency":"DOP","balance":"-1234567.89"}"#,
      ].joined(separator: ",") + "]"
    ])
    app.menu.buttons["Productos"].firstMatch.tap()
    let over = app.buttons["product-cDOP"]
    XCTAssertTrue(over.waitForExistence(timeout: 5))
    XCTAssertTrue(over.label.contains("Te pasaste por RD$2,500"), over.label)
    shot("Barras de tarjetas", app)
    let original = XCUIDevice.shared.appearance
    defer { XCUIDevice.shared.appearance = original }
    XCUIDevice.shared.appearance = .dark
    _ = app.staticTexts["no existe"].waitForExistence(timeout: 1.5)
    shot("Barras de tarjetas en oscuro", app)
    for _ in 0..<3 { app.swipeUp() }
    shot("Final de Productos", app)
    XCTAssertLessThanOrEqual(app.buttons["product-carDOP"].frame.maxY, app.menu.frame.minY)
  }

  @MainActor func testMoneyOfOthers() {
    let app = launch([
      "PEPPER_TEST_CUSTODY": """
        [{"party_id":"p1","party_name":"Consultorio","account_id":"daily","account_name":"Diaria","currency":"DOP","kind":"third_party","amount":"12000"}]
        """
    ])
    app.menu.buttons["Productos"].firstMatch.tap()
    let cash = app.buttons["product-cashDOP"]
    XCTAssertTrue(cash.waitForExistence(timeout: 5))
    app.buttons["product-dailyDOP"].tap()
    waitFor("productDetail", "12,000", app)
    shot("Cuenta con dinero de otros", app)
    open("Dinero de otros", app)
    waitFor("heldOwn", "18,000", app)
    shot("Dinero de otros", app)
    let original = XCUIDevice.shared.appearance
    defer { XCUIDevice.shared.appearance = original }
    XCUIDevice.shared.appearance = .dark
    shot("Dinero de otros en oscuro", app)
    write("50000", in: "Saldo total", app)
    waitFor("heldOwn", "38,000", app)
    let all = app.switches["Es todo el saldo"].firstMatch
    all.coordinate(withNormalizedOffset: CGVector(dx: 0.93, dy: 0.5)).tap()
    waitFor("heldOwn", "0", app)
    shot("Todo el saldo es de otros", app)
    save("Guardar", app)
    XCTAssertTrue(app.staticTexts["Dinero de otros actualizado."].waitForExistence(timeout: 5))
    waitFor("productAmount", "RD$0", app)
    waitFor("productDetail", "50,000", app)
    shot("Cuenta separada", app)
  }

  @MainActor func testCardOptions() {
    let app = launch()
    app.menu.buttons["Productos"].firstMatch.tap()
    let card = app.buttons["product-cardDOP"]
    XCTAssertTrue(card.waitForExistence(timeout: 5))
    XCTAssertTrue(app.staticTexts["productsTotal"].label.contains("18,500"))
    XCTAssertTrue(app.staticTexts["productsDebt"].label.contains("305,000"))
    shot("Productos", app)
    card.tap()
    waitFor("productAmount", "5,000", app)
    waitFor("productDetail", "55,000", app)
    shot("Detalle de tarjeta", app)

    open("Corregir lo que debes", app)
    write("6500", in: "Lo que debes hoy", app)
    XCTAssertTrue(
      app.descendants(matching: .any)["correctionDifference"].firstMatch.waitForExistence(timeout: 5))
    shot("Corregir deuda", app)
    save("Guardar", app)
    XCTAssertTrue(app.staticTexts["Deuda corregida."].waitForExistence(timeout: 5))
    waitFor("productAmount", "6,500", app)

    open("Cambiar límite", app)
    write("80000", in: "Límite de crédito", app)
    save("Guardar límite", app)
    waitFor("productDetail", "73,500", app)
    waitFor("productAmount", "6,500", app)

    let dates = option("Corte y pago", app)
    XCTAssertTrue(dates.label.contains("Corta el 15, paga el 5"))
    open("Corte y pago", app)
    XCTAssertTrue(app.staticTexts["Día de corte"].waitForExistence(timeout: 5))
    XCTAssertFalse(app.buttons["Guardar fechas"].isEnabled)
    shot("Corte y pago", app)
    app.buttons["Cerrar"].tap()

    open("Cambiar nombre", app)
    write("Tarjeta Verde", in: "Nombre del producto", app)
    save("Guardar nombre", app)
    XCTAssertTrue(app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Tarjeta Verde"))
        .firstMatch.waitForExistence(timeout: 5))

    open("Marcar como pagada", app)
    XCTAssertTrue(app.textFields["Monto pagado"].waitForExistence(timeout: 5))
    XCTAssertFalse(app.buttons["Registrar pago"].isEnabled)
    app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Elige una cuenta")).firstMatch.tap()
    option("Diaria", app).tap()
    app.buttons["Registrar pago"].tap()
    XCTAssertTrue(app.staticTexts["Pago registrado."].waitForExistence(timeout: 5))
    waitFor("productAmount", "0", app)
    XCTAssertTrue(option("Marcar como pagada", app).waitForNonExistence(timeout: 5))
  }

  @MainActor func testCardWithPesosAndDollars() {
    let app = launch()
    app.menu.buttons["Productos"].firstMatch.tap()
    let card = app.buttons["product-cardDOP"]
    XCTAssertTrue(card.waitForExistence(timeout: 5))
    card.tap()
    waitFor("productAmount", "5,000", app)
    open("Agregar dólares", app)
    XCTAssertFalse(app.buttons["Agregar dólares"].firstMatch.isEnabled)
    write("2000", in: "Límite en dólares", app)
    write("150", in: "Lo que debes en dólares", app)
    shot("Agregar dólares", app)
    save("Agregar dólares", app)
    XCTAssertTrue(app.staticTexts["Tu tarjeta ya tiene dólares."].waitForExistence(timeout: 5))
    waitFor("productAmount", "5,000", app)
    waitFor("productAmountUSD", "150", app)
    waitFor("productDetailUSD", "1,850", app)
    XCTAssertFalse(option("Agregar dólares", app).exists)
    shot("Tarjeta en dos monedas", app)

    // What is done in one currency asks which one.
    open("Corregir lo que debes", app)
    let dollars = option("Dólares", app)
    XCTAssertTrue(dollars.waitForExistence(timeout: 5))
    shot("Elegir moneda", app)
    dollars.tap()
    write("175", in: "Lo que debes hoy", app)
    save("Guardar", app)
    waitFor("productAmountUSD", "175", app)
    waitFor("productAmount", "5,000", app)

    // One product in the list, with both debts.
    app.navigationBars.buttons.firstMatch.tap()
    XCTAssertTrue(card.waitForExistence(timeout: 5))
    XCTAssertFalse(app.buttons["product-cardUSD"].exists)
    XCTAssertTrue(card.label.contains("5,000") && card.label.contains("175"), card.label)
    XCTAssertTrue(card.label.contains("Te quedan RD$55,000 de RD$60,000"), card.label)
    shot("Productos con dos monedas", app)
  }

  @MainActor func testAccountAndLoanOptions() {
    let app = launch()
    app.menu.buttons["Productos"].firstMatch.tap()
    let daily = app.buttons["product-dailyDOP"]
    XCTAssertTrue(daily.waitForExistence(timeout: 5))
    daily.tap()
    waitFor("productAmount", "18,000", app)
    waitFor("productDetail", "12,000", app)
    shot("Detalle de cuenta", app)
    open("Corregir balance", app)
    // The total cannot be less than the money kept for others.
    write("11000", in: "Lo que dice tu banco hoy", app)
    XCTAssertFalse(app.buttons["Guardar"].isEnabled)
    write("31000", in: "Lo que dice tu banco hoy", app)
    save("Guardar", app)
    waitFor("productAmount", "19,000", app)
    app.navigationBars.buttons.firstMatch.tap()

    let loan = app.buttons["product-carDOP"]
    XCTAssertTrue(loan.waitForExistence(timeout: 5))
    if !loan.isHittable { app.swipeUp() }
    loan.tap()
    waitFor("productDetail", "9,500", app)
    shot("Detalle de préstamo", app)
    open("Corregir lo que debes", app)
    write("290000", in: "Lo que debes hoy", app)
    save("Guardar", app)
    waitFor("productAmount", "290,000", app)
    XCTAssertTrue(option("Cambiar día de pago", app).label.contains("El 15 de cada mes"))
    open("Cambiar día de pago", app)
    XCTAssertTrue(app.buttons["Guardar día"].waitForExistence(timeout: 5))
    XCTAssertFalse(app.buttons["Guardar día"].isEnabled)
    app.buttons.matching(NSPredicate(format: "label CONTAINS 'Se paga el día' OR value == '15'")).firstMatch.tap()
    let last = app.buttons["31 o último"]
    for _ in 0..<6 where !last.exists || !last.isHittable { app.swipeUp() }
    last.tap()
    shot("Día de pago del préstamo", app)
    save("Guardar día", app)
    XCTAssertTrue(app.staticTexts["Día de pago cambiado."].waitForExistence(timeout: 5))
    XCTAssertTrue(option("Cambiar día de pago", app).label.contains("El último día de cada mes"))
    shot("Préstamo con otro día", app)
    open("Ver la cuota", app)
    XCTAssertTrue(app.menu.buttons["Presupuesto"].firstMatch.isSelected)
  }

  @MainActor func testAddFromEveryTab() {
    let app = launch()
    let tabs = app.menu
    for (tab, add, choice, title) in [
      ("Inicio", "Agregar", "Gasto recurrente", nil as String?),
      ("Presupuesto", "Agregar al presupuesto", "Préstamo", "Agregar préstamo"),
      ("Movimientos", "Registrar", "Ingreso", nil),
      ("Productos", "Agregar producto", "Tarjeta de crédito", "Agregar tarjeta"),
    ] {
      tabs.buttons[tab].firstMatch.tap()
      let button = app.buttons[add].firstMatch
      XCTAssertTrue(button.waitForExistence(timeout: 5), tab)
      button.tap()
      let pepper = option("Pedírselo a Pepper", app)
      XCTAssertTrue(pepper.waitForExistence(timeout: 5), tab)
      XCTAssertTrue(pepper.isHittable, tab)
      shot("Agregar en " + tab, app)
      app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", choice))
        .allElementsBoundByIndex.last { $0.isHittable }?.tap()
      XCTAssertTrue(pepper.waitForNonExistence(timeout: 5), tab)
      if let title { XCTAssertTrue(app.staticTexts[title].waitForExistence(timeout: 5), tab) }
      let close = app.buttons["Cerrar"].firstMatch
      XCTAssertTrue(close.waitForExistence(timeout: 5), tab)
      close.tap()
      XCTAssertTrue(button.waitForExistence(timeout: 5), tab)
    }
    app.buttons["Agregar producto"].tap()
    let pepper = option("Pedírselo a Pepper", app)
    XCTAssertTrue(pepper.waitForExistence(timeout: 5))
    pepper.tap()
    XCTAssertTrue(app.buttons["Cerrar Pepper"].waitForExistence(timeout: 6))
  }

  @MainActor func testMovementNamesCanBeEdited() {
    let app = launch([
      "PEPPER_TEST_EXPENSES": """
        [{"id":"m","account_id":"daily","currency":"DOP","description":"CAFE NUBE","merchant":"CAFE NUBE","amount":"300","personal_amount":"300","kind":"expense","occurred_at":"2026-12-20T12:00:00-04:00"},
        {"id":"n","account_id":"daily","currency":"DOP","description":"Regalo de Ana","merchant":"TIENDA VERDE","amount":"900","personal_amount":"900","kind":"expense","occurred_at":"2026-12-19T12:00:00-04:00"}]
        """
    ])
    app.menu.buttons["Movimientos"].firstMatch.tap()
    let row = app.buttons["homeMovement-m"]
    XCTAssertTrue(row.waitForExistence(timeout: 5))
    shot("Movimientos con comercio", app)
    row.tap()
    XCTAssertTrue(app.staticTexts["Cafe Nube"].waitForExistence(timeout: 5))
    app.buttons["Editar"].tap()
    let concept = app.textFields["conceptField"]
    XCTAssertTrue(concept.waitForExistence(timeout: 5))
    XCTAssertEqual(app.textFields["merchantField"].value as? String, "CAFE NUBE")
    XCTAssertFalse(app.buttons["Guardar"].isEnabled)
    concept.tap()
    concept.typeText("Desayuno")
    shot("Editar movimiento", app)
    app.buttons["Guardar"].tap()
    XCTAssertTrue(concept.waitForNonExistence(timeout: 8))
    XCTAssertTrue(app.staticTexts["Desayuno"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.staticTexts["Comercio"].exists)
    shot("Movimiento con concepto", app)
  }

  @MainActor func testMovementsTogether() {
    let app = launch([
      "PEPPER_TEST_EXPENSES": """
        [{"id":"lunch","account_id":"daily","currency":"DOP","description":"Almuerzo","amount":"300","personal_amount":"300","kind":"expense","occurred_at":"2026-12-20T12:00:00-04:00"}]
        """
    ])
    app.menu.buttons["Movimientos"].firstMatch.tap()
    XCTAssertTrue(app.buttons["movementFilter-Todos"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons["movementFilter-Todos"].isSelected)
    shot("Movimientos", app)
    openMovements("Gastos", app)
    XCTAssertTrue(app.buttons["Registrar gasto"].firstMatch.waitForExistence(timeout: 5))
    shot("Movimientos, gastos", app)
    openMovements("Ingresos", app)
    XCTAssertTrue(app.buttons["Registrar ingreso"].firstMatch.waitForExistence(timeout: 5))
    shot("Movimientos, ingresos", app)
  }
}
