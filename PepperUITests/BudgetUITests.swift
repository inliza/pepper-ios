import XCTest

final class BudgetUITests: XCTestCase {
  @MainActor private func launch() -> XCUIApplication {
    let app = XCUIApplication()
    app.launchArguments = ["-PepperDemoUITest", "-AppleLanguages", "(es)"]
    app.launchEnvironment["PEPPER_TEST_HOME_POSITIONS"] = """
      [{"currency":"DOP","snapshot_date":"2026-12-23","available_balance":"34000","bank_balance":"34500","third_party_funds":"500","pending_classification":"0","committed_money":"0","missing_payment_accounts":[]},
       {"currency":"USD","snapshot_date":"2026-12-23","available_balance":"100","bank_balance":"100","third_party_funds":"0","pending_classification":"0","committed_money":"0","missing_payment_accounts":[]}]
      """
    app.launchEnvironment["PEPPER_TEST_RATE"] = "60"
    app.launchEnvironment["PEPPER_TEST_ACCOUNTS"] = """
      [{"id":"daily","name":"Cuenta diaria","kind":"bank","currency":"DOP","balance":"34500","personal_balance":"34000"}]
      """
    app.launchEnvironment["PEPPER_TEST_PAYMENTS"] = """
      [{"id":"net","currency":"DOP","description":"Internet","due_date":"2099-01-05","remaining":"2500","paid":"0","amount":"2500","overdue":false,"purpose":"payment","source":"recurring"},
       {"id":"car","currency":"DOP","description":"Préstamo del carro","due_date":"2099-01-06","remaining":"9500","paid":"0","amount":"9500","overdue":false,"purpose":"payment","source":"loan"}]
      """
    app.launchEnvironment["PEPPER_TEST_HOME_GOALS"] = """
      {"goals":[{"name":"Viaje de prueba","currency":"DOP","saved":"4000","amount":"10000","deadline":"2099-12-31"}]}
      """
    app.launchEnvironment["PEPPER_TEST_BUDGET"] = """
      {"as_of":"2026-12-24","month":"2026-12","currency":"DOP","estimated":true,"missing":[],
       "free":{"amount":"12000.00","per_day":"2000.00","days":6,"next_payday":"2026-12-30","through":"2026-12-30","limited_by":"accounts",
         "accounts":{"available":"40000.00","bills":"15000.00","cards":"8000.00","savings":"5000.00","amount":"12000.00"},
         "budget":{"limit":"26000.00","spent":"13500.00","over_assigned":"0.00","amount":"12500.00"}},
       "income":"60000.00","unassigned":"12000.00",
       "groups":{"fixed":{"amount":"4500.00","paid":"2000.00"},"debts":{"amount":"9500.00","paid":"0.00"},"savings":{"amount":"5000.00","paid":"0.00"},"daily":{"amount":"26000.00","paid":"16500.00"}},
       "items":[
         {"id":"gym","group":"fixed","description":"Gimnasio","category":null,"currency":"DOP","amount":"2000.00","paid":"2000.00","remaining":"0.00","due_date":"2026-12-02","overdue":false},
         {"id":"net","group":"fixed","description":"Internet","category":null,"currency":"DOP","amount":"2500.00","paid":"0.00","remaining":"2500.00","due_date":"2026-12-27","overdue":false},
         {"id":"car","group":"debts","description":"Préstamo del carro","category":null,"currency":"DOP","amount":"9500.00","paid":"0.00","remaining":"9500.00","due_date":"2026-12-28","overdue":false},
         {"id":"fund","group":"savings","description":"Fondo de emergencia","category":null,"currency":"DOP","amount":"5000.00","paid":"0.00","remaining":"5000.00","due_date":"2026-12-30","overdue":false}],
       "categories":[
         {"category_id":"super","category":"Supermercado","currency":"DOP","limit":"14000.00","spent":"15000.00","remaining":"-1000.00"},
         {"category_id":"gas","category":"Gasolina","currency":"DOP","limit":"8000.00","spent":"1500.00","remaining":"6500.00"},
         {"category_id":"xyl","category":"Xilófonos","currency":"DOP","limit":"4000.00","spent":"0.00","remaining":"4000.00"},
         {"category_id":"farm","category":"Farmacia","currency":"DOP","limit":null,"spent":"900.00","remaining":null}]}
      """
    app.launchEnvironment["PEPPER_TEST_BUDGET_SUGGESTION"] = """
      {"basis":"months","months":2,"limits":[{"category_id":"farm","category":"Farmacia","currency":"DOP","amount":"1000.00"}]}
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
    wait(for: [shown], timeout: 5)
  }

  @MainActor func testHomeShowsWhatIsFreeAndWhereItComesFrom() {
    let app = launch()
    capture("Inicio", app)
    XCTAssertTrue(app.staticTexts["homeFree"].label.contains("12,000"))
    XCTAssertTrue(app.buttons["homeAvailableBalance"].label.contains("40,000"))
    XCTAssertTrue(app.buttons["homeOwed"].label.contains("23,000"))
    app.buttons["homeFreeDetail"].tap()
    XCTAssertTrue(app.staticTexts["Usamos el menor de los dos: tus cuentas."].waitForExistence(timeout: 3))
    XCTAssertTrue(app.buttons["homeRate"].exists)
    capture("De dónde sale", app)
    app.buttons["Ocultar saldo"].tap()
    XCTAssertFalse(app.buttons["homeAvailableBalance"].label.contains("40,000"))
    app.buttons["Mostrar saldo"].tap()
    app.buttons["homeFreeDetail"].tap()
    let move = app.buttons["homeTipAction"]
    XCTAssertTrue(move.waitForExistence(timeout: 3))
    XCTAssertEqual(move.label, "Mover RD$1,000")
    reach(move, app)
    capture("Inicio al bajar", app)
    move.tap()
    XCTAssertTrue(app.buttons["Decidir para qué"].waitForExistence(timeout: 5))
    let bill = app.buttons["payment-net"]
    reach(bill, app)
    bill.tap()
    XCTAssertTrue(app.buttons["Revisar y registrar"].waitForExistence(timeout: 5))
    app.buttons["Cerrar"].tap()
  }

  @MainActor func testBudgetGroupsAndLimits() {
    let app = launch()
    app.menu.buttons["Presupuesto"].firstMatch.tap()
    XCTAssertTrue(app.staticTexts["screenTitle-Presupuesto"].waitForExistence(timeout: 5))
    capture("Presupuesto", app)
    let market = app.buttons["budgetCategory-superDOP"]
    XCTAssertTrue(market.waitForExistence(timeout: 5))
    XCTAssertTrue(market.label.contains("−RD$1,000"), market.label)
    market.tap()
    XCTAssertTrue(app.buttons["Subir RD$500"].waitForExistence(timeout: 5))
    app.buttons["Subir RD$500"].tap()
    app.buttons["Subir RD$500"].tap()
    capture("Límite", app)
    app.buttons["Guardar límite"].tap()
    XCTAssertTrue(app.buttons["Subir RD$500"].waitForNonExistence(timeout: 5))
    wait(market, contains: "RD$15,000 de RD$15,000")

    app.buttons["budgetGroup-daily"].tap()
    XCTAssertTrue(app.navigationBars["Día a día"].waitForExistence(timeout: 5))
    capture("Día a día", app)
    let propose = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Proponer límites'")).firstMatch
    reach(propose, app)
    propose.tap()
    XCTAssertTrue(app.textFields["Límite de Farmacia"].waitForExistence(timeout: 5))
    capture("Propuesta", app)
    app.buttons["Guardar presupuesto"].tap()
    XCTAssertTrue(app.textFields["Límite de Farmacia"].waitForNonExistence(timeout: 5))
    XCTAssertTrue(app.buttons["budgetCategory-farmDOP"].waitForExistence(timeout: 5))
    app.navigationBars["Día a día"].buttons.firstMatch.tap()

    let savings = app.buttons["budgetGroup-savings"]
    reach(savings, app)
    capture("Presupuesto al bajar", app)
    savings.tap()
    XCTAssertTrue(app.navigationBars["Ahorro y metas"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.buttons["budgetGoal"].waitForExistence(timeout: 5))
    let ask = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Pedírselo a Pepper'")).firstMatch
    reach(ask, app)
    ask.tap()
    XCTAssertTrue(app.textViews.firstMatch.waitForExistence(timeout: 5) || app.textFields.firstMatch.exists)
    capture("Pepper con la frase", app)
  }

  @MainActor func testPepperGreetsOnceAndStepsAside() {
    let app = launch()
    let pepper = app.buttons["Abrir Pepper"]
    XCTAssertTrue(pepper.waitForExistence(timeout: 5))
    // The greeting may already be over when the test takes control.
    let folded = NSPredicate { button, _ in ((button as? XCUIElement)?.frame.width ?? 999) < 60 }
    wait(for: [XCTNSPredicateExpectation(predicate: folded, object: pepper)], timeout: 8)
    XCTAssertTrue(pepper.isHittable)
    // Home may fit in the screen. The budget is always longer.
    app.menu.buttons["Presupuesto"].firstMatch.tap()
    XCTAssertTrue(app.buttons["budgetGroup-daily"].waitForExistence(timeout: 5))
    app.swipeUp()
    let away = NSPredicate { button, _ in (button as? XCUIElement)?.isHittable == false }
    wait(for: [XCTNSPredicateExpectation(predicate: away, object: pepper)], timeout: 5)
    app.swipeDown()
    let back = NSPredicate { button, _ in (button as? XCUIElement)?.isHittable == true }
    wait(for: [XCTNSPredicateExpectation(predicate: back, object: pepper)], timeout: 5)
  }

  /// The end of each tab stays above the menu, also after the keyboard was open in the chat.
  @MainActor func testTabsEndAboveTheMenuAfterTyping() {
    let app = launch()
    let last = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Bandeja al día'")).firstMatch
    func endsAboveMenu(_ moment: String) {
      for _ in 0..<4 { app.swipeUp(velocity: .fast) }
      capture("Final de Inicio " + moment, app)
      XCTAssertLessThanOrEqual(last.frame.maxY, app.menu.frame.minY, moment)
      for _ in 0..<4 { app.swipeDown(velocity: .fast) }
    }
    endsAboveMenu("al abrir")
    for moment in ["tras escribir", "tras escribir otra vez"] {
      app.buttons["Abrir Pepper"].tap()
      let field = app.descendants(matching: .any).matching(
        NSPredicate(format: "elementType IN {49, 52}")
      ).firstMatch
      XCTAssertTrue(field.waitForExistence(timeout: 5))
      field.tap()
      field.typeText("Hola")
      app.buttons["Cerrar Pepper"].tap()
      XCTAssertTrue(app.buttons["Abrir Pepper"].waitForExistence(timeout: 5))
      endsAboveMenu(moment)
    }
    app.menu.buttons["Presupuesto"].firstMatch.tap()
    let goal = app.buttons["budgetGoal"].firstMatch
    for _ in 0..<5 { app.swipeUp(velocity: .fast) }
    capture("Final de Presupuesto", app)
    XCTAssertLessThanOrEqual(goal.frame.maxY, app.menu.frame.minY)
  }

  @MainActor private func reach(_ element: XCUIElement, _ app: XCUIApplication) {
    // The tab bar covers the end of the screen, so an element there cannot be tapped yet.
    let limit = app.menu.frame.minY
    for _ in 0..<6 where !element.isHittable || element.frame.maxY > limit { app.swipeUp(velocity: .slow) }
    XCTAssertTrue(element.isHittable, element.debugDescription)
  }

  @MainActor private func capture(_ name: String, _ app: XCUIApplication) {
    let shot = XCTAttachment(screenshot: app.screenshot())
    shot.name = name
    shot.lifetime = .keepAlways
    add(shot)
  }
}
