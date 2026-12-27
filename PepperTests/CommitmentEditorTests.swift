import XCTest

@testable import Pepper

final class CommitmentEditorTests: XCTestCase {
  private let now = Date(timeIntervalSince1970: 1_798_000_000)

  func testSingleCommitmentOnlySendsItsOwnFields() throws {
    let past = now.addingTimeInterval(-5 * 86400)
    let draft = CommitmentDraft(
      amount: "99,90", description: " Seguro ", currency: "USD", date: past, variable: true,
      categoryID: "home")
    let body = try XCTUnwrap(draft.payload(requestID: "r", now: now))
    XCTAssertEqual(draft.path, "overview/commitments")
    XCTAssertEqual(
      body,
      [
        "description": "Seguro", "amount": "99.90", "currency": "USD", "purpose": "payment",
        "external_id": "pepper-bill:r", "due_date": ProductDraft.day(past),
      ])
  }

  func testSubscriptionOfASavedExpense() throws {
    func rule(_ type: String?) throws -> RecurringExpenseRule {
      let kind = type.map { ",\"expense_type\":\"\($0)\"" } ?? ""
      let json = """
        {"id":"x","description":"Música","currency":"DOP","frequency":"monthly","starts_on":"2026-12-26","amount":"300","purpose":"payment","amount_type":"fixed"\(kind)}
        """
      return try JSONDecoder().decode(RecurringExpenseRule.self, from: Data(json.utf8))
    }
    XCTAssertNil(try rule("utility").type(subscription: false), "it stays as it was saved")
    XCTAssertEqual(try rule("utility").type(subscription: true), "subscription")
    XCTAssertEqual(try rule("subscription").type(subscription: false), "fixed")
    XCTAssertNil(try rule("subscription").type(subscription: true))
    XCTAssertEqual(try rule(nil).type(subscription: true), "subscription")
  }

  func testRecurringCommitment() throws {
    var draft = CommitmentDraft(
      amount: "1500", description: "Luz", cadence: .monthly, date: now, subscription: true,
      variable: true, categoryID: "home")
    let body = try XCTUnwrap(draft.payload(requestID: "r", now: now))
    XCTAssertEqual(draft.path, "schedules/expenses")
    XCTAssertEqual(body["frequency"], "monthly")
    XCTAssertEqual(body["starts_on"], ProductDraft.day(now))
    XCTAssertEqual(body["expense_type"], "subscription")
    XCTAssertEqual(body["amount_type"], "variable")
    XCTAssertEqual(body["category_id"], "home")
    XCTAssertNil(body["due_date"])
    draft.subscription = false
    XCTAssertEqual(draft.payload(requestID: "r", now: now)?["expense_type"], "fixed")

    draft.savings = true
    let savings = try XCTUnwrap(draft.payload(requestID: "r", now: now))
    XCTAssertEqual(savings["purpose"], "savings")
    for key in ["expense_type", "amount_type", "category_id"] { XCTAssertNil(savings[key]) }
    draft.end = now.addingTimeInterval(-86400)
    XCTAssertNil(draft.payload(requestID: "r", now: now))
    draft.end = nil
    draft.date = now.addingTimeInterval(-86400)
    XCTAssertNil(draft.payload(requestID: "r", now: now))
  }

  func testShareOfTheIncome() throws {
    var draft = CommitmentDraft(
      amount: "", description: "Diezmo", currency: "USD", cadence: .monthly, date: now,
      variable: true, share: true, percent: "10,5")
    let body = try XCTUnwrap(draft.payload(requestID: "r", now: now))
    XCTAssertEqual(body["amount_type"], "percent")
    XCTAssertEqual(body["income_percent"], "10.5")
    XCTAssertEqual(body["currency"], "DOP", "it is always calculated in pesos")
    XCTAssertNil(body["amount"])
    for wrong in ["", "0", "100.01", "abc"] {
      draft.percent = wrong
      XCTAssertNil(draft.payload(requestID: "r", now: now), wrong)
    }
    // Only a monthly payment can follow the income.
    draft.percent = "10"
    draft.amount = "500"
    draft.cadence = .weekly
    XCTAssertEqual(draft.payload(requestID: "r", now: now)?["amount"], "500")
    XCTAssertNil(draft.payload(requestID: "r", now: now)?["income_percent"])
  }

  func testRuleThatFollowsTheIncome() throws {
    func rule(_ rest: String) throws -> RecurringExpenseRule {
      try JSONDecoder().decode(RecurringExpenseRule.self, from: Data("""
        {"id":"x","description":"Diezmo","currency":"DOP","frequency":"monthly","starts_on":"2026-12-31","purpose":"payment",\(rest)}
        """.utf8))
    }
    let share = try rule(#""amount":"1200.00","amount_type":"percent","income_percent":"10.00","amount_known":true"#)
    XCTAssertEqual(share.amountText, "≈ " + Amount(value: 1200).text("DOP"))
    XCTAssertTrue(share.detail.hasPrefix("10% de tus ingresos · Mensual"))
    XCTAssertEqual(
      try rule(#""amount":"0.00","amount_type":"percent","income_percent":"10.00","amount_known":false"#).amountText,
      "Por calcular")
    let fixed = try rule(#""amount":"1200.00","amount_type":"fixed""#)
    XCTAssertNil(fixed.share)
    XCTAssertEqual(fixed.amountText, Amount(value: 1200).text("DOP"))
  }

  func testOnlyManualAndRecurringPendingPaymentsCanBeCancelled() throws {
    func bill(_ source: String?, _ remaining: Decimal) -> Payment {
      Payment(
        id: "1", currency: "DOP", description: "x", due_date: "2026-12-30",
        remaining: Amount(value: remaining), paid: nil, amount: nil, overdue: false, included: nil,
        purpose: "payment", account_id: nil, source: source)
    }
    XCTAssertTrue(bill("manual", 1).cancellable)
    XCTAssertTrue(bill("recurring", 1).cancellable)
    for item in [bill("manual", 0), bill("loan", 1), bill("card_estimate", 1), bill(nil, 1)] {
      XCTAssertFalse(item.cancellable)
    }
  }
}
