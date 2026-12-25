import XCTest

@testable import Pepper

final class NavigationTests: XCTestCase {
  func testCashAndCustody() throws {
    let rows = try JSONDecoder().decode(
      [Wallet].self,
      from: Data(
        """
        [{"id":"a","name":"Casa","kind":"bank","currency":"DOP","balance":"45000","personal_balance":"30000"},
        {"id":"a","name":"Casa","kind":"bank","currency":"USD","balance":"150","personal_balance":"100"},
        {"id":"b","name":"Mano","kind":"cash","currency":"DOP","balance":"250","personal_balance":"250"},
        {"id":"c","name":"Tarjeta","kind":"credit_card","currency":"DOP","balance":"10000","personal_balance":"10000"}]
        """.utf8))
    let pending = CustodyRow(
      party_name: nil, account_id: nil, account_name: "Casa", currency: "DOP", kind: "pending",
      amount: Amount(value: 15000))
    XCTAssertEqual(pending.title, "Por identificar")
    XCTAssertEqual(
      Dashboard(accounts: rows, custody: [pending]).ownTotals, ["DOP": 30250, "USD": 100])
  }
  func testPersonalExpensesOnly() throws {
    let now = try XCTUnwrap(PottsDecision.date("2026-12-24T15:00:00Z"))
    let kinds = ["card_payment", "loan_payment", "transfer", "income", "expense"]
    let rows = try kinds.map { kind in
      try JSONDecoder().decode(
        Movement.self,
        from: Data(
          """
          {"id":"a","account_id":"abc","currency":"DOP","description":"Pago","amount":"900","personal_amount":"\(kind=="income" ? "0":"600")","kind":"\(kind)","occurred_at":"2026-12-20T23:01:00Z","commitment_id":"bill"}
          """.utf8))
    }
    XCTAssertEqual(Movement.expenseTotals(rows, now: now), ["DOP": 600])
    XCTAssertTrue(Movement.personal(rows, kind: "income").isEmpty)
    let bill = try JSONDecoder().decode(
      Payment.self,
      from: Data(
        #"{"id":"bill","description":"TC","due_date":"2026-11-30","currency":"DOP","remaining":"0","paid":"900","overdue":false}"#
          .utf8))
    XCTAssertEqual(
      Dashboard(payments: [bill], monthActivity: rows).paidThisMonth(now: now).count, 1)
  }
  func testExpenseCalendarUsesLocalDatesAcrossMonthBoundaries() throws {
    let now = try XCTUnwrap(PottsDecision.date("2028-02-24T15:00:00Z"))
    let records = """
      [
        {"id":"a","account_id":"bank","currency":"DOP","description":"Café","amount":"40","personal_amount":"20","kind":"expense","occurred_at":"2028-02-08T02:00:00Z"},
        {"id":"b","account_id":"bank","currency":"DOP","description":"Almuerzo","amount":"30","personal_amount":"30","kind":"expense","occurred_at":"2028-02-08T04:00:00Z"},
        {"id":"c","account_id":"bank","currency":"USD","description":"Libro","amount":"5","personal_amount":"5","kind":"expense","occurred_at":"2028-02-08T19:00:00Z"},
        {"id":"d","account_id":"bank","currency":"DOP","description":"Fondos ajenos","amount":"15","personal_amount":"0","kind":"expense","occurred_at":"2028-02-07T20:00:00Z"},
        {"id":"e","account_id":"bank","currency":"DOP","description":"Pago de tarjeta","amount":"90","personal_amount":"90","kind":"card_payment","occurred_at":"2028-02-07T20:00:00Z"},
        {"id":"f","account_id":"bank","currency":"DOP","description":"Mes anterior","amount":"99","personal_amount":"99","kind":"expense","occurred_at":"2028-02-01T02:00:00Z"}
      ]
      """
    let calendar = ExpenseCalendar(now: now)
    let expenses = calendar.month(try JSONDecoder().decode([Movement].self, from: Data(records.utf8)))
    XCTAssertEqual(expenses.map(\.id), ["a", "b", "c"])
    XCTAssertEqual(expenses.map(\.day), ["2028-02-07", "2028-02-08", "2028-02-08"])
    XCTAssertEqual(ProductDraft.day(calendar.endOfMonth), "2028-02-29")
    let early = ExpenseCalendar(now: try XCTUnwrap(PottsDecision.date("2028-03-02T15:00:00Z")))
    XCTAssertEqual(early.week(0).first.map(ProductDraft.day), "2028-02-25")
    XCTAssertEqual(early.week(0).last.map(ProductDraft.day), "2028-03-02")
    XCTAssertEqual(early.week(1).last.map(ProductDraft.day), "2028-02-24")
  }

  @MainActor func testPottsState() {
    let chat = PottsChat()
    XCTAssertFalse(chat.thinking)
    chat.busy = true
    XCTAssertTrue(chat.thinking)
    chat.busy = false
    XCTAssertFalse(chat.thinking)
    chat.error = "Error"
    XCTAssertTrue(chat.thinking)
    XCTAssertTrue(chat.hasError)
    XCTAssertNotEqual(PepperTab.products.suggestions, PepperTab.home.suggestions)
  }
}
