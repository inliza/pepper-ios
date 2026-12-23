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
      party_name: nil, account_name: "Casa", currency: "DOP", kind: "pending",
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
    XCTAssertNotEqual(PepperTab.accounts.suggestions, PepperTab.home.suggestions)
  }
}
