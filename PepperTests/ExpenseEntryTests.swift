import XCTest

@testable import Pepper

final class ExpenseEntryTests: XCTestCase {
  private func wallets() throws -> [Wallet] {
    try JSONDecoder().decode([Wallet].self, from: Data(
      """
      [
        {"id":"bank","name":"Diaria","kind":"bank","currency":"DOP","balance":"5000","personal_balance":"4000"},
        {"id":"card","name":"Tarjeta","kind":"credit_card","currency":"USD","balance":"300","credit_limit":"500"},
        {"id":"loan","name":"Préstamo","kind":"loan","currency":"DOP","balance":"-900"}
      ]
      """.utf8))
  }

  func testPayloadKeepsAccountCurrencyAndExactAmount() throws {
    let card = try wallets()[1]
    let now = try XCTUnwrap(PottsDecision.date("2026-12-24T02:00:00Z"))
    var draft = ExpenseDraft(amount: "24,50", description: "  Libro ", categoryID: "", date: now)
    let payload = try XCTUnwrap(draft.payload(source: card, requestID: "r", now: now))
    XCTAssertEqual(payload["kind"], "expense")
    XCTAssertEqual(payload["account_id"], "card")
    XCTAssertEqual(payload["currency"], "USD")
    XCTAssertEqual(payload["amount"], "24.50")
    XCTAssertEqual(payload["description"], "Libro")
    XCTAssertEqual(payload["external_id"], "pepper-expense:r")
    XCTAssertEqual(payload["occurred_at"], "2026-12-24T02:00:00Z")
    XCTAssertNil(payload["category_id"])

    // 10 p. m. on the 22nd in Santo Domingo is already the 23rd in UTC.
    draft.date = try XCTUnwrap(PottsDecision.date("2026-12-23T02:00:00Z"))
    draft.categoryID = "books"
    let earlier = try XCTUnwrap(draft.payload(source: card, requestID: "r", now: now))
    XCTAssertEqual(earlier["occurred_at"], "2026-12-22T12:00:00-04:00")
    XCTAssertEqual(earlier["category_id"], "books")
  }

  func testInvalidDraftsAreRejected() throws {
    let accounts = try wallets()
    let now = Date()
    let valid = ExpenseDraft(amount: "10", description: "Café", date: now)
    XCTAssertNotNil(valid.payload(source: accounts[0], requestID: "r", now: now))
    XCTAssertNil(valid.payload(source: accounts[2], requestID: "r", now: now))
    for (amount, text, date) in [
      ("0", "Café", now), ("1.234", "Café", now), ("10", "  ", now),
      ("10", String(repeating: "a", count: 251), now),
      ("10", "Café", now.addingTimeInterval(86400)),
    ] {
      let draft = ExpenseDraft(amount: amount, description: text, date: date)
      XCTAssertNil(draft.payload(source: accounts[0], requestID: "r", now: now))
    }
    XCTAssertEqual(ExpenseDraft.sources(accounts).map(\.id), ["bank", "card"])
  }

  func testRemainingSeparatesOwnMoneyFromCredit() throws {
    let accounts = try wallets()
    let draft = ExpenseDraft(amount: "850", description: "Cena")
    let own = try XCTUnwrap(draft.remaining(in: accounts[0]))
    XCTAssertEqual(own.label, "Saldo propio después")
    XCTAssertEqual(own.amount, 3150)
    let credit = try XCTUnwrap(draft.remaining(in: accounts[1]))
    XCTAssertEqual(credit.label, "Crédito disponible después")
    XCTAssertEqual(credit.amount, -550)
  }
}
