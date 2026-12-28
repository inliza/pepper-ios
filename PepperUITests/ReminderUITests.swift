import XCTest

/// Payment notices on the phone, with invented payments.
final class ReminderUITests: XCTestCase {
  @MainActor private var springboard: XCUIApplication { XCUIApplication(bundleIdentifier: "com.apple.springboard") }

  @MainActor private func launch(day: String, arguments: [String] = []) -> XCUIApplication {
    let app = XCUIApplication()
    app.launchArguments = ["-PepperDemoUITest", "-AppleLanguages", "(es)"] + arguments
    app.launchEnvironment["PEPPER_TEST_HOME_POSITIONS"] = """
      [{"currency":"DOP","snapshot_date":"2026-12-27","available_balance":"60000","bank_balance":"60000","third_party_funds":"0","pending_classification":"0","committed_money":"0","missing_payment_accounts":[]}]
      """
    app.launchEnvironment["PEPPER_TEST_ACCOUNTS"] = """
      [{"id":"daily","name":"Diaria","kind":"bank","currency":"DOP","balance":"60000","personal_balance":"60000"},
       {"id":"azul","name":"Azul","kind":"credit_card","currency":"DOP","balance":"4000","credit_limit":"90000"}]
      """
    func due(_ name: String, _ amount: String) -> String {
      """
      {"id":"\(name)","group":"fixed","description":"\(name)","currency":"DOP","amount":"\(amount)","to_pay":"\(amount)","minimum":null,"due_date":"\(day)","overdue":false,"estimated":false,"account_id":null,"planned":false}
      """
    }
    let total = #"{"amount":"0.00","paid":"0.00"}"#
    app.launchEnvironment["PEPPER_TEST_BUDGET"] = """
      {"as_of":"2026-12-27","month":"2026-12","currency":"DOP","estimated":false,"missing":[],
       "free":{"amount":"39500.00","per_day":"0.00","days":12,"next_payday":null,"through":"2099-01-31","limited_by":"accounts",
         "accounts":{"available":"60000.00","bills":"20500.00","cards":"0.00","cards_due":"0.00","cards_later":"0.00","savings":"0.00","amount":"39500.00"},"budget":null},
       "due":{"through":"2099-01-31","next_payday":null,"total":"20500.00","items":[\(due("Internet", "2500.00")),\(due("Alquiler", "18000.00"))],"later":[]},
       "card_plan":null,"income":"90000.00","unassigned":null,
       "groups":{"fixed":\(total),"debts":\(total),"savings":\(total),"daily":\(total)},"items":[],"categories":[]}
      """
    app.launch()
    if app.buttons["googleLogin"].waitForExistence(timeout: 2) { app.buttons["googleLogin"].tap() }
    XCTAssertTrue(app.staticTexts["homeFree"].waitForExistence(timeout: 10))
    return app
  }

  @MainActor private func allow() {
    let button = springboard.alerts.buttons.element(boundBy: 1)
    if button.waitForExistence(timeout: 5) { button.tap() }
  }

  @MainActor private func openDue(_ app: XCUIApplication) {
    app.swipeUp()
    let row = app.buttons["homeUpcoming"].exists ? app.buttons["homeUpcoming"] : app.buttons["Por pagar"]
    if row.exists { row.tap() } else { app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Por pagar'")).firstMatch.tap() }
  }

  @MainActor private func shot(_ name: String) {
    let picture = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    picture.name = name
    picture.lifetime = .keepAlways
    add(picture)
  }

  @MainActor private func flip(_ toggle: XCUIElement) {
    toggle.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap()
  }

  @MainActor func testTurningThemOnFromWhatIsDue() {
    let app = launch(day: "2098-12-30")
    openDue(app)
    XCTAssertTrue(app.buttons["dueReminders"].waitForExistence(timeout: 5))
    shot("1 por pagar")
    app.buttons["dueReminders"].tap()
    let on = app.switches["remindersOn"]
    XCTAssertTrue(on.waitForExistence(timeout: 5))
    flip(on)
    allow()
    let next = app.descendants(matching: .any)["remindersNext"]
    XCTAssertTrue(next.waitForExistence(timeout: 8))
    XCTAssertTrue(next.label.contains("Hoy tienes 2 pagos"), next.label)
    XCTAssertTrue(next.label.contains("20,500"), next.label)
    // A card without a date is said, not left out in silence.
    XCTAssertTrue(app.staticTexts["Sin fecha de pago no hay aviso: Azul."].exists)
    shot("2 avisos")
    flip(app.switches["remindersAmounts"])
    XCTAssertTrue(next.wait(for: \.label, containing: "Internet y Alquiler.", timeout: 4))
    XCTAssertFalse(next.label.contains("20,500"), next.label)
    flip(app.switches["remindersBefore"])
    XCTAssertTrue(next.wait(for: \.label, containing: "Mañana tienes 2 pagos", timeout: 4))
    app.buttons["Cerrar"].tap()
    XCTAssertTrue(app.buttons["Avisos de pago"].waitForExistence(timeout: 4))
    XCTAssertFalse(app.buttons["dueReminders"].exists)
  }

  @MainActor func testANoticeArrivesAndOpensWhatIsDue() {
    let zone = TimeZone(identifier: "America/Santo_Domingo")!
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = zone
    // Two minutes from now, so that there is time to open and leave the app.
    let when = Date.now.addingTimeInterval(120)
    let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: when)
    let day = String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
    let app = launch(
      day: day,
      arguments: ["-pepper.reminders.minutes", String(parts.hour! * 60 + parts.minute!)])
    app.buttons["Perfil"].tap()
    XCTAssertTrue(app.buttons["profileReminders"].waitForExistence(timeout: 5))
    shot("3 perfil")
    app.buttons["profileReminders"].tap()
    let on = app.switches["remindersOn"]
    XCTAssertTrue(on.waitForExistence(timeout: 5))
    if on.value as? String != "1" { flip(on) }
    allow()
    XCTAssertTrue(app.descendants(matching: .any)["remindersNext"].waitForExistence(timeout: 8))
    XCUIDevice.shared.press(.home)
    let notice = springboard.descendants(matching: .any)
      .matching(NSPredicate(format: "label CONTAINS 'Hoy tienes 2 pagos'")).firstMatch
    XCTAssertTrue(notice.waitForExistence(timeout: 130))
    XCTAssertTrue(notice.label.contains("20,500"), notice.label)
    shot("4 llegada")
    notice.tap()
    XCTAssertTrue(app.staticTexts["dueTotal"].waitForExistence(timeout: 10))
    shot("5 abierta")
  }
}

extension XCUIElement {
  @MainActor fileprivate func wait(for key: KeyPath<XCUIElement, String>, containing text: String, timeout: TimeInterval) -> Bool {
    let until = Date.now.addingTimeInterval(timeout)
    while Date.now < until {
      if self[keyPath: key].contains(text) { return true }
      RunLoop.current.run(until: .now.addingTimeInterval(0.2))
    }
    return false
  }
}
