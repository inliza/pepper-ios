import XCTest

final class CategoryUITests: XCTestCase {
  /// Spent over the limits with money still without a purpose. Invented numbers.
  @MainActor private func launch(_ more: [String: String] = [:]) -> XCUIApplication {
    let app = XCUIApplication()
    app.launchArguments = ["-PepperDemoUITest", "-AppleLanguages", "(es)"]
    let format = DateFormatter()
    format.locale = Locale(identifier: "en_US_POSIX")
    format.timeZone = TimeZone(identifier: "America/Santo_Domingo")!
    format.dateFormat = "yyyy-MM-dd"
    let today = format.string(from: .now)
    let env = [
      "PEPPER_TEST_CATALOG": #"[{"id":"p","name":"Popular","code":"BPD"}]"#,
      "PEPPER_TEST_ACCOUNTS": """
        [{"id":"daily","name":"Cuenta diaria","kind":"bank","currency":"DOP","balance":"60000","personal_balance":"60000","institution_id":"p","last_four_digits":"1911"}]
        """,
      "PEPPER_TEST_EXPENSE_CATEGORIES": """
        [{"id":"gas","name":"Gasolina","kind":"expense","subcategories":[]},{"id":"extra","name":"Imprevistos","kind":"expense","subcategories":[]}]
        """,
      "PEPPER_TEST_EXPENSES": """
        [{"id":"tire","account_id":"daily","currency":"DOP","description":"Gomas nuevas","amount":"15000","personal_amount":"15000","kind":"expense","occurred_at":"\(today)T10:00:00-04:00"},
         {"id":"fuel","account_id":"daily","currency":"DOP","description":"Bomba Ejemplo","amount":"2000","personal_amount":"2000","kind":"expense","occurred_at":"\(today)T09:00:00-04:00"}]
        """,
      "PEPPER_TEST_BUDGET": """
        {"as_of":"\(today)","month":"\(today.prefix(7))","currency":"DOP","estimated":false,"missing":[],
         "free":{"amount":"-7000.00","per_day":"0.00","days":4,"next_payday":"2099-01-01","through":"2099-01-01","limited_by":"budget",
           "accounts":{"available":"60000.00","bills":"20000.00","cards":"0.00","savings":"0.00","amount":"40000.00"},
           "budget":{"limit":"10000.00","spent":"17000.00","over_assigned":"0.00","amount":"-7000.00"}},
         "income":"80000.00","unassigned":"30000.00",
         "groups":{"fixed":{"amount":"0.00","paid":"0.00"},"debts":{"amount":"0.00","paid":"0.00"},"savings":{"amount":"0.00","paid":"0.00"},"daily":{"amount":"10000.00","paid":"17000.00"}},
         "items":[],
         "categories":[
           {"category_id":"gas","category":"Gasolina","currency":"DOP","limit":"4000.00","spent":"0.00","remaining":"4000.00","this_month":false},
           {"category_id":"extra","category":"Imprevistos","currency":"DOP","limit":"6000.00","spent":"0.00","remaining":"6000.00","this_month":false},
           {"category_id":null,"category":"Sin categoría","currency":"DOP","limit":null,"spent":"17000.00","remaining":null}]}
        """,
      "PEPPER_TEST_INBOX": """
        [{"code":"DDDDDDD1","bank":"BPD","version":1,"status":"pending","extraction":"rules",
          "draft":{"kind":"expense","amount":"500.00","currency":"DOP","description":"GASOLINA EJEMPLO","last_four":"1911","account_id":"daily","occurred_at":"\(today)T00:01:00-04:00"},
          "account":{"id":"daily","name":"Cuenta diaria","kind":"bank","last_four_digits":"1911"},"candidates":[],
          "missing":[],"pending_matches":[],"possible_duplicates":[],"links":[],"suggested_category":{"id":"gas","name":"Gasolina"}}]
        """,
    ]
    app.launchEnvironment.merge(env.merging(more) { $1 }) { $1 }
    app.launch()
    if app.buttons["googleLogin"].waitForExistence(timeout: 2) { app.buttons["googleLogin"].tap() }
    XCTAssertTrue(app.staticTexts["homeFree"].waitForExistence(timeout: 10))
    if app.buttons["Mostrar saldo"].exists { app.buttons["Mostrar saldo"].tap() }
    return app
  }

  @MainActor private func choose(_ option: String, in picker: String, _ app: XCUIApplication) {
    app.descendants(matching: .any).matching(identifier: picker).firstMatch.tap()
    let item = app.buttons[option].firstMatch
    XCTAssertTrue(item.waitForExistence(timeout: 5), option)
    item.tap()
    XCTAssertTrue(item.waitForNonExistence(timeout: 5) || app.buttons[picker].exists)
  }

  @MainActor func testCoversWhatWasSpentOverTheLimits() {
    let app = launch()
    XCTAssertTrue(app.staticTexts["homeFree"].label.contains("7,000"))
    XCTAssertTrue(app.staticTexts.matching(
      NSPredicate(format: "label BEGINSWITH 'Tu dinero alcanza, pero pasaste tus límites'")).firstMatch.exists)
    let cover = app.buttons["homeTipAction"]
    XCTAssertTrue(cover.waitForExistence(timeout: 5))
    XCTAssertEqual(cover.label, "Cubrirlo")
    capture("Inicio pasado de límites", app)
    reach(cover, app)
    cover.tap()
    let save = app.buttons["Subir límite"]
    XCTAssertTrue(save.waitForExistence(timeout: 5))
    XCTAssertFalse(save.isEnabled)
    capture("Cubrir sin categoría", app)
    choose("Imprevistos", in: "coverCategory", app)
    XCTAssertTrue(app.staticTexts["coverNote"].label.contains("de RD$6,000 a RD$13,000"), app.staticTexts["coverNote"].label)
    XCTAssertTrue(app.staticTexts["coverNote"].label.contains("vuelve a como estaba"))
    capture("Cubrir con categoría", app)
    save.tap()
    XCTAssertTrue(save.waitForNonExistence(timeout: 5))
    let free = app.staticTexts["homeFree"]
    wait(for: [XCTNSPredicateExpectation(
      predicate: NSPredicate(format: "label ENDSWITH 'RD$0'"), object: free)], timeout: 5)
    capture("Inicio cubierto", app)
  }

  @MainActor func testAnExpenseGetsItsCategoryFromTheBudget() {
    let app = launch()
    app.menu.buttons["Presupuesto"].firstMatch.tap()
    app.buttons["budgetGroup-daily"].tap()
    let loose = app.buttons["budgetUncategorized-DOP"]
    XCTAssertTrue(loose.waitForExistence(timeout: 5))
    reach(loose, app)
    capture("Día a día sin categoría", app)
    loose.tap()
    let fuel = app.buttons["homeMovement-fuel"]
    XCTAssertTrue(fuel.waitForExistence(timeout: 5))
    capture("Gastos sin categoría", app)
    fuel.tap()
    XCTAssertTrue(app.staticTexts["Sin categoría"].waitForExistence(timeout: 5))
    app.buttons["Editar"].tap()
    let save = app.buttons["Guardar"]
    XCTAssertTrue(save.waitForExistence(timeout: 5))
    XCTAssertFalse(save.isEnabled)
    choose("Gasolina", in: "movementCategory", app)
    XCTAssertTrue(save.isEnabled)
    capture("Editar categoría", app)
    save.tap()
    XCTAssertTrue(save.waitForNonExistence(timeout: 8))
    XCTAssertTrue(app.staticTexts["Gasolina"].firstMatch.waitForExistence(timeout: 5))
    capture("Gasto con categoría", app)
  }

  @MainActor func testANoticeSaysItsCategory() {
    let app = launch()
    app.buttons["homeReviewAlert"].tap()
    XCTAssertTrue(app.buttons["Confirmar gasto"].waitForExistence(timeout: 5))
    Thread.sleep(forTimeInterval: 1)
    let fact = app.buttons["limitFact"]
    XCTAssertTrue(fact.label.contains("Gasolina"), fact.label)
    capture("Aviso con categoría", app)
    // The bank named it, but another one can be chosen.
    XCTAssertTrue(fact.label.contains("quedan RD$4,000"), fact.label)
    fact.tap()
    let extra = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Imprevistos'")).firstMatch
    XCTAssertTrue(extra.waitForExistence(timeout: 5))
    Thread.sleep(forTimeInterval: 1)
    capture("Lista de límites", app)
    extra.tap()
    wait(for: [XCTNSPredicateExpectation(
      predicate: NSPredicate(format: "label CONTAINS 'Imprevistos'"), object: fact)], timeout: 5)
    Thread.sleep(forTimeInterval: 1)
    app.buttons["Confirmar gasto"].tap()
    XCTAssertTrue(app.staticTexts["Gasto registrado"].waitForExistence(timeout: 5))
    let left = app.descendants(matching: .any).matching(
      NSPredicate(format: "label CONTAINS 'Te queda en Imprevistos'")).firstMatch
    XCTAssertTrue(left.waitForExistence(timeout: 8))
    Thread.sleep(forTimeInterval: 2)
    capture("Gasto con su límite", app)
  }

  @MainActor func testPepperAsksAboutALimit() {
    let format = DateFormatter()
    format.locale = Locale(identifier: "en_US_POSIX")
    format.timeZone = TimeZone(identifier: "America/Santo_Domingo")!
    format.dateFormat = "yyyy-MM-dd"
    let today = format.string(from: .now)
    let app = launch(["PEPPER_TEST_INBOX": """
      [{"code":"DDDDDDD2","bank":"BPD","version":1,"status":"pending","extraction":"rules",
        "draft":{"kind":"expense","amount":"700.00","currency":"DOP","description":"ESTACION TEXACO EJEMPLO","last_four":"1911","account_id":"daily","occurred_at":"\(today)T00:01:00-04:00"},
        "account":{"id":"daily","name":"Cuenta diaria","kind":"bank","last_four_digits":"1911"},"candidates":[],
        "missing":[],"pending_matches":[],"possible_duplicates":[],
        "links":[{"ref":{"commitment_id":"net"},"kind":"expense","description":"Internet","due_on":"\(today)","currency":"DOP","amount":"750.00","likely":true,"settles":false}]}]
      """])
    app.buttons["homeReviewAlert"].tap()
    XCTAssertTrue(app.staticTexts["¿Sale de Gasolina?"].waitForExistence(timeout: 5))
    let fact = app.buttons["limitFact"]
    XCTAssertTrue(fact.label.contains("Elegir un límite"), fact.label)
    XCTAssertTrue(app.buttons["Asociar a un pago"].exists)
    Thread.sleep(forTimeInterval: 1.5)
    capture("Pepper pregunta por el límite", app)
    app.buttons["Asociar"].tap()
    wait(for: [XCTNSPredicateExpectation(
      predicate: NSPredicate(format: "label CONTAINS 'Gasolina'"), object: fact)], timeout: 5)
    XCTAssertFalse(app.staticTexts["¿Es tu pago de Internet?"].exists)
    Thread.sleep(forTimeInterval: 1)
    capture("Límite asociado", app)
    // A bill has its own category, so the limit goes away.
    app.buttons["Asociar a un pago"].tap()
    let bill = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Internet'")).firstMatch
    XCTAssertTrue(bill.waitForExistence(timeout: 5))
    bill.tap()
    XCTAssertTrue(app.staticTexts["Va con Internet"].waitForExistence(timeout: 5))
    XCTAssertFalse(fact.exists)
    app.buttons["Quitar"].tap()
    XCTAssertTrue(fact.waitForExistence(timeout: 5))
    app.buttons["Confirmar gasto"].tap()
    XCTAssertTrue(app.staticTexts["Gasto registrado"].waitForExistence(timeout: 5))
    XCTAssertTrue(app.descendants(matching: .any).matching(
      NSPredicate(format: "label CONTAINS 'Te queda en Gasolina'")).firstMatch.waitForExistence(timeout: 8))
  }

  @MainActor private func reach(_ element: XCUIElement, _ app: XCUIApplication) {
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
