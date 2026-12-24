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

  func testRecurringCommitment() throws {
    var draft = CommitmentDraft(
      amount: "1500", description: "Luz", cadence: .monthly, date: now, type: "utility",
      variable: true, categoryID: "home")
    let body = try XCTUnwrap(draft.payload(requestID: "r", now: now))
    XCTAssertEqual(draft.path, "schedules/expenses")
    XCTAssertEqual(body["frequency"], "monthly")
    XCTAssertEqual(body["starts_on"], ProductDraft.day(now))
    XCTAssertEqual(body["expense_type"], "utility")
    XCTAssertEqual(body["amount_type"], "variable")
    XCTAssertEqual(body["category_id"], "home")
    XCTAssertNil(body["due_date"])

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
