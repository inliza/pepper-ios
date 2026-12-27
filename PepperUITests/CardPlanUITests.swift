import XCTest

/// "Por pagar" and the plan of the cards, with invented figures.
final class CardPlanUITests: XCTestCase {
  @MainActor private func launch(needs: Bool = false, short: Bool = false) -> XCUIApplication {
    let app = XCUIApplication()
    app.launchArguments = ["-PepperDemoUITest", "-AppleLanguages", "(es)"]
    app.launchEnvironment["PEPPER_TEST_HOME_POSITIONS"] = """
      [{"currency":"DOP","snapshot_date":"2026-12-27","available_balance":"60000","bank_balance":"60000","third_party_funds":"0","pending_classification":"0","committed_money":"0","missing_payment_accounts":[]}]
      """
    app.launchEnvironment["PEPPER_TEST_ACCOUNTS"] = """
      [{"id":"daily","name":"Diaria","kind":"bank","currency":"DOP","balance":"60000","personal_balance":"60000"},
       {"id":"azul","name":"Azul","kind":"credit_card","currency":"DOP","balance":"42000","credit_limit":"90000","minimum_payment":"3000","annual_rate":"60"},
       {"id":"verde","name":"Verde","kind":"credit_card","currency":"DOP","balance":"28000","credit_limit":"50000","minimum_payment":"1500","annual_rate":"48"},
       {"id":"car","name":"Préstamo del carro","kind":"loan","currency":"DOP","balance":"-200000"}]
      """
    app.launchEnvironment["PEPPER_TEST_CARDS"] = """
      [{"account_id":"azul","closing_day":14,"payment_day":3},{"account_id":"verde","closing_day":15,"payment_day":5}]
      """
    app.launchEnvironment["PEPPER_TEST_PAYMENTS"] = """
      [{"id":"net","currency":"DOP","description":"Internet","due_date":"2098-12-30","remaining":"2500","paid":"0","amount":"2500","overdue":false,"purpose":"payment","source":"recurring"},
       {"id":"car1","currency":"DOP","description":"Préstamo del carro","due_date":"2098-12-31","remaining":"9500","paid":"0","amount":"9500","overdue":false,"purpose":"payment","source":"loan","account_id":"car"},
       {"id":"rent","currency":"DOP","description":"Alquiler","due_date":"2099-01-01","remaining":"18000","paid":"0","amount":"18000","overdue":false,"purpose":"payment","source":"recurring"},
       {"id":"sa","currency":"DOP","description":"TC · Azul","due_date":"2099-01-03","remaining":"48000","paid":"0","amount":"48000","overdue":false,"purpose":"payment","source":"card_statement","account_id":"azul"},
       {"id":"sv","currency":"DOP","description":"TC · Verde","due_date":"2099-01-05","remaining":"22000","paid":"0","amount":"22000","overdue":false,"purpose":"payment","source":"card_statement","account_id":"verde"}]
      """
    func due(_ id: String, _ group: String, _ name: String, _ amount: String, _ day: String, _ account: String? = nil, minimum: String? = nil) -> String {
      """
      {"id":"\(id)","group":"\(group)","description":"\(name)","currency":"DOP","amount":"\(amount)","to_pay":"\(amount)","minimum":\(minimum.map { "\"\($0)\"" } ?? "null"),"due_date":"\(day)","overdue":false,"estimated":false,"account_id":\(account.map { "\"\($0)\"" } ?? "null"),"planned":false}
      """
    }
    app.launchEnvironment["PEPPER_TEST_BUDGET"] = """
      {"as_of":"2098-12-27","month":"2098-12","currency":"DOP","estimated":false,"missing":[],
       "free":{"amount":"-40000.00","per_day":"0.00","days":12,"next_payday":"2099-01-08","through":"2099-01-08","limited_by":"accounts",
         "accounts":{"available":"60000.00","bills":"30000.00","cards":"70000.00","cards_due":"70000.00","cards_later":"0.00","savings":"0.00","amount":"-40000.00"},"budget":null},
       "due":{"through":"2099-01-08","next_payday":"2099-01-08","total":"100000.00","items":[
         \(due("net", "fixed", "Internet", "2500.00", "2098-12-30")),
         \(due("car1", "debts", "Préstamo del carro", "9500.00", "2098-12-31", "car")),
         \(due("rent", "fixed", "Alquiler", "18000.00", "2099-01-01")),
         \(due("sa", "cards", "TC · Azul", "48000.00", "2099-01-03", "azul", minimum: "3000.00")),
         \(due("sv", "cards", "TC · Verde", "22000.00", "2099-01-05", "verde", minimum: "1500.00"))],
         "later":[\(due("net2", "fixed", "Internet", "2500.00", "2099-01-30")),
         \(due("car2", "debts", "Préstamo del carro", "9500.00", "2099-01-31", "car"))]},
       "card_plan":null,"income":"90000.00","unassigned":null,
       "groups":{"fixed":{"amount":"2500.00","paid":"0.00"},"debts":{"amount":"9500.00","paid":"0.00"},"savings":{"amount":"0.00","paid":"0.00"},"daily":{"amount":"0.00","paid":"0.00"}},
       "items":[
         {"id":"net","group":"fixed","description":"Internet","category":null,"currency":"DOP","amount":"2500.00","paid":"0.00","remaining":"2500.00","due_date":"2098-12-30","overdue":false},
         {"id":"car1","group":"debts","description":"Préstamo del carro","category":null,"currency":"DOP","amount":"9500.00","paid":"0.00","remaining":"9500.00","due_date":"2098-12-31","overdue":false}],
       "categories":[]}
      """
    func card(_ id: String, _ name: String, _ debt: String, _ minimum: String, _ rate: String, _ day: String, _ pay: String, _ extra: String, _ ends: String) -> String {
      """
      {"account_id":"\(id)","name":"\(name)","currency":"DOP","debt":"\(debt)","minimum":"\(minimum)","annual_rate":"\(rate)","due_date":"\(day)","pay":"\(pay)","extra":"\(extra)","ends_on":"\(ends)","paused":false}
      """
    }
    let missing = """
      {"account_id":"azul","name":"Azul","currency":"DOP","field":"minimum_payment"},{"account_id":"azul","name":"Azul","currency":"DOP","field":"annual_rate"}
      """
    let cards = short
      ? card("azul", "Azul", "48000.00", "3000.00", "60.00", "2099-01-03", "3000.00", "0.00", "2099-03") + ","
        + card("verde", "Verde", "22000.00", "1500.00", "48.00", "2099-01-05", "1500.00", "0.00", "2099-03")
      : card("azul", "Azul", "48000.00", "3000.00", "60.00", "2099-01-03", "16500.00", "13500.00", "2099-03") + ","
        + card("verde", "Verde", "22000.00", "1500.00", "48.00", "2099-01-05", "1500.00", "0.00", "2099-03")
    app.launchEnvironment["PEPPER_TEST_CARD_PLAN"] = """
      {"as_of":"2098-12-27","currency":"DOP","estimated":true,"through":"2099-01-08","next_payday":"2099-01-08","days":12,"strategy":"avalanche",
       "status":"\(short ? "short" : "plan")","needs":[\(needs ? missing : "")],
       "available":"\(short ? "28000.00" : "60000.00")","bills":"30000.00","savings":"0.00","minimums":"4500.00","short":\(short ? "\"6500.00\"" : "null"),
       "living":\(short ? "null" : #"{"amount":"12000.00","per_day":"1000.00","basis":"budget","max":"25500.00"}"#),
       "cards":[\(cards)],
       "plan":\(short ? "null" : #"{"ends_on":"2099-03","interest":"4235.10","tight_on":null,"months":[{"month":"2099-01","amount":"18000.00"},{"month":"2099-02","amount":"30000.00"},{"month":"2099-03","amount":"26235.10"}]}"#),
       "only_minimums":\(short ? "null" : #"{"ends_on":"2101-06","interest":"51200.00","tight_on":null,"months":[]}"#),
       "monthly":"30000.00",
       "options":[{"strategy":"avalanche","account_id":"azul","name":"Azul","currency":"DOP"},{"strategy":"snowball","account_id":"verde","name":"Verde","currency":"DOP"}],
       "first_missed":\(short ? #"{"description":"Alquiler","due_date":"2099-01-01","missing":"2000.00"}"# : "null"),
       "move":\(short ? #"{"id":"rent","group":"fixed","description":"Alquiler","currency":"DOP","amount":"18000.00","from":"2099-01-01","to":"2099-01-09","left":"11500.00"}"# : "null"),
       "active":false,"pause":true}
      """
    app.launch()
    if app.buttons["googleLogin"].waitForExistence(timeout: 2) { app.buttons["googleLogin"].tap() }
    XCTAssertTrue(app.staticTexts["homeFree"].waitForExistence(timeout: 10))
    if app.buttons["Mostrar saldo"].exists { app.buttons["Mostrar saldo"].tap() }
    return app
  }

  @MainActor private func wait(_ element: XCUIElement, contains text: String) {
    let shown = XCTNSPredicateExpectation(
      predicate: NSPredicate(format: "label CONTAINS %@", text), object: element)
    wait(for: [shown], timeout: 6)
  }

  @MainActor func testWhatIsDueAndThePlanAgree() {
    let app = launch()
    let owed = app.buttons["homeOwed"]
    XCTAssertTrue(owed.label.contains("100,000") && owed.label.contains("Antes del 8 ene"), owed.label)
    XCTAssertEqual(app.buttons["homeTipAction"].label, "Ver plan")
    capture("Inicio", app)
    owed.tap()
    let total = app.staticTexts["dueTotal"]
    XCTAssertTrue(total.waitForExistence(timeout: 5))
    XCTAssertTrue(total.label.contains("100,000"))
    XCTAssertTrue(app.buttons["payment-car1"].exists)
    capture("Por pagar", app)
    let azul = app.buttons["payment-sa"]
    reach(azul, app)
    XCTAssertTrue(azul.label.contains("Mínimo RD$3,000"), azul.label)
    let next = app.buttons["payment-car2"]
    reach(next, app)
    XCTAssertTrue(next.exists)
    capture("Por pagar al bajar", app)
    let open = app.buttons["duePlan"]
    for _ in 0..<4 where !open.isHittable { app.swipeDown() }
    open.tap()

    let figure = app.staticTexts["planFigure"]
    XCTAssertTrue(figure.waitForExistence(timeout: 5))
    XCTAssertEqual(figure.label, "Marzo")
    capture("Plan", app)
    let more = app.buttons["Dejar más para tus gastos"]
    reach(more, app)
    more.tap()
    wait(app.staticTexts["planLiving"], contains: "13,200")
    wait(app.descendants(matching: .any)["planCard-azulDOP"].firstMatch, contains: "15,300")
    // The whole amount has to be readable between its two buttons.
    XCTAssertGreaterThan(app.staticTexts["planLiving"].frame.width, 70)
    let small = app.buttons["planFirst-snowball"]
    reach(small, app)
    small.tap()
    wait(app.descendants(matching: .any)["planCard-verdeDOP"].firstMatch, contains: "13,800")
    let first = app.buttons["planFirst-avalanche"]
    first.tap()
    wait(app.descendants(matching: .any)["planCard-azulDOP"].firstMatch, contains: "15,300")
    let use = app.buttons["Usar este plan"]
    reach(use, app)
    capture("Plan al bajar", app)
    use.tap()
    XCTAssertTrue(app.staticTexts["Tu plan está activo. Nada se ha pagado todavía."].waitForExistence(timeout: 5))
    // 30,000 of bills, 15,300 and 1,500 of the cards.
    wait(total, contains: "46,800")
    capture("Con el plan", app)
    app.navigationBars.buttons.firstMatch.tap()
    wait(owed, contains: "Con tu plan")
    wait(app.staticTexts["homeFree"], contains: "13,200")
    capture("Inicio con el plan", app)

    app.menu.buttons["Productos"].firstMatch.tap()
    let card = app.buttons["product-azulDOP"]
    reach(card, app)
    XCTAssertTrue(card.label.contains("En pausa · terminas en marzo"), card.label)
    capture("Productos", app)
    card.tap()
    let terms = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Pago mínimo y tasa'")).firstMatch
    reach(terms, app)
    XCTAssertTrue(terms.label.contains("60 % anual"), terms.label)
    terms.tap()
    XCTAssertTrue(app.textFields["Pago mínimo de Azul"].waitForExistence(timeout: 5))
    capture("Mínimo y tasa", app)
  }

  @MainActor func testAPausedCardWarnsAndTheBudgetListsTheDebts() {
    let app = launch()
    app.menu.buttons["Presupuesto"].firstMatch.tap()
    let verde = app.buttons["payment-sv"]
    reach(verde, app)
    XCTAssertTrue(app.buttons["payment-car1"].exists)
    capture("Deudas", app)
    let plan = app.buttons["budgetPlan"]
    reach(plan, app)
    plan.tap()
    let use = app.buttons["Usar este plan"]
    XCTAssertTrue(app.staticTexts["planFigure"].waitForExistence(timeout: 5))
    reach(use, app)
    use.tap()
    XCTAssertTrue(use.waitForNonExistence(timeout: 5))

    app.menu.buttons["Inicio"].firstMatch.tap()
    app.buttons["Agregar"].firstMatch.tap()
    let expense = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Gasto'")).firstMatch
    XCTAssertTrue(expense.waitForExistence(timeout: 5))
    expense.tap()
    let amount = app.textFields["Monto gastado"]
    XCTAssertTrue(amount.waitForExistence(timeout: 5))
    amount.tap()
    amount.typeText("2000")
    app.textFields["Almuerzo"].tap()
    app.textFields["Almuerzo"].typeText("Tienda Ejemplo")
    app.buttons.matching(NSPredicate(format: "label CONTAINS 'Pagado con'")).firstMatch.tap()
    app.buttons.matching(NSPredicate(format: "label CONTAINS 'Azul'")).firstMatch.tap()
    let warning = app.staticTexts["pausedCard"]
    XCTAssertTrue(warning.waitForExistence(timeout: 5))
    XCTAssertTrue(warning.label.contains("RD$2,000") && warning.label.contains("60 % anual"), warning.label)
    XCTAssertFalse(app.keyboards.firstMatch.exists)
    capture("Tarjeta en pausa", app)
    app.buttons["Pagar con Diaria"].tap()
    XCTAssertTrue(warning.waitForNonExistence(timeout: 5))
    XCTAssertTrue(app.buttons["Registrar gasto"].isEnabled)
  }

  @MainActor func testMissingDataIsAskedOnce() {
    let app = launch(needs: true)
    XCTAssertEqual(app.buttons["homeTipAction"].label, "Completar datos")
    app.buttons["homeTipAction"].tap()
    XCTAssertTrue(app.navigationBars["Datos de tus tarjetas"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.textFields["Tasa anual de Azul"].waitForExistence(timeout: 5))
    XCTAssertFalse(app.textFields["Tasa anual de Verde"].exists)
    capture("Datos", app)
    app.buttons["Ver mi plan"].tap()
    XCTAssertTrue(app.staticTexts["planFigure"].waitForExistence(timeout: 5))
  }

  @MainActor func testWhenNotEvenTheMinimumsFit() {
    let app = launch(short: true)
    XCTAssertEqual(app.buttons["homeTipAction"].label, "Ver opciones")
    app.buttons["homeTipAction"].tap()
    let figure = app.staticTexts["planFigure"]
    XCTAssertTrue(figure.waitForExistence(timeout: 5))
    XCTAssertTrue(figure.label.contains("6,500"))
    XCTAssertTrue(app.staticTexts["No cabe"].exists)
    capture("Falta dinero", app)
    let move = app.buttons["planMove"]
    reach(move, app)
    XCTAssertEqual(move.label, "Probar con el 9 ene")
    move.tap()
    wait(figure, contains: "11,500")
    XCTAssertFalse(app.staticTexts["No cabe"].exists)
    XCTAssertFalse(app.buttons["Usar este plan"].exists)
    capture("Así alcanza", app)
  }

  @MainActor private func reach(_ element: XCUIElement, _ app: XCUIApplication) {
    let limit = app.menu.frame.minY
    for _ in 0..<8 where !element.isHittable || element.frame.maxY > limit { app.swipeUp(velocity: .slow) }
    XCTAssertTrue(element.isHittable, element.debugDescription)
  }

  @MainActor private func capture(_ name: String, _ app: XCUIApplication) {
    let shot = XCTAttachment(screenshot: app.screenshot())
    shot.name = name
    shot.lifetime = .keepAlways
    add(shot)
  }
}
