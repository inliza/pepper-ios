import XCTest

@testable import Pepper

private actor FailingWriter: AccountWriter {
  private(set) var accounts = 0
  private(set) var attempts: [String] = []
  func createAccount(_ body: AccountBody) async throws -> String {
    accounts += 1
    return "loan-1"
  }
  func createSchedule(_ body: LoanBody) async throws {
    attempts.append(body.account_id)
    if attempts.count == 1 { throw URLError(.timedOut) }
  }
}

final class AccountTests: XCTestCase {
  private func payload(_ draft: ProductDraft) throws -> [String: Any] {
    let encoded = try JSONEncoder().encode(XCTUnwrap(draft.account))
    return try XCTUnwrap(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
  }

  func testBankAndCashFields() throws {
    for kind in [ProductKind.bank, .cash] {
      let draft = ProductDraft(
        kind: kind, name: "Cuenta", amount: "80,50", institution: "bank", digits: "0123",
        limit: "300")
      let json = try payload(draft)
      XCTAssertEqual(json["opening_balance"] as? String, "80.50")
      XCTAssertNil(json["credit_limit"])
      XCTAssertNil(json["closing_day"])
      XCTAssertEqual(json["institution_id"] as? String, kind == .cash ? nil : "bank")
      XCTAssertEqual(json["last_four_digits"] as? String, kind == .cash ? nil : "0123")
    }
  }

  func testCardRulesAndTypedDays() throws {
    var card = ProductDraft(
      kind: .card, name: "Visa", amount: "8200", digits: "4411", limit: "50000")
    XCTAssertNil(try payload(card)["closing_day"])
    card.closing = 5
    XCTAssertNil(card.account)
    card.payment = 32
    XCTAssertNil(card.account)
    card.payment = 25
    let json = try payload(card)
    XCTAssertEqual(json["closing_day"] as? Int, 5)
    XCTAssertEqual(json["payment_day"] as? Int, 25)
    XCTAssertEqual(json["opening_balance"] as? String, "-8200")
    XCTAssertEqual(json["credit_limit"] as? String, "50000")
    card.closing = nil
    XCTAssertNil(card.account)
    card.limit = ""
    card.payment = nil
    XCTAssertNil(card.account)
  }

  func testDebtUsesLimitLessAvailable() throws {
    let json = """
      [{"id":"1","name":"Visa","kind":"credit_card","currency":"DOP","balance":"41800","credit_limit":"50000"},
      {"id":"2","name":"Préstamo","kind":"loan","currency":"USD","balance":"-9000"}]
      """
    let accounts = try JSONDecoder().decode([Wallet].self, from: Data(json.utf8))
    XCTAssertEqual(accounts[0].amountLabel, "Debes RD$8,200")
    XCTAssertEqual(accounts[1].amountLabel, "Debes US$9,000")
  }

  private var loan: ProductDraft {
    ProductDraft(
      kind: .loan, name: "Personal", amount: "450000", currency: "DOP", principal: "500000",
      rate: "12,5", installment: "18500",
      next: ISO8601DateFormatter().date(from: "2027-02-01T01:00:00Z"))
  }
  func testLoanRequiresEnteredValuesAndDates() throws {
    var d = loan
    XCTAssertEqual(d.account?.opening_balance, "-450000")
    XCTAssertEqual(d.schedule(for: "id")?.annual_rate, "12.5")
    XCTAssertEqual(d.schedule(for: "id")?.next_due_date, "2027-01-31")
    XCTAssertNil(d.schedule(for: "id")?.last_due_date)
    for key in [\ProductDraft.principal, \.rate, \.installment] {
      var empty = d
      empty[keyPath: key] = ""
      XCTAssertNil(empty.schedule(for: "id"))
    }
    d.rate = "0"
    XCTAssertEqual(d.schedule(for: "id")?.annual_rate, "0")
    d.last = d.next?.addingTimeInterval(-86400)
    XCTAssertNil(d.schedule(for: "id"))
    d.last = nil
    d.next = nil
    XCTAssertNil(d.schedule(for: "id"))
  }
  @MainActor func testLoanRetryAndDetailResume() async {
    for reopen in [false, true] {
      let service = FailingWriter()
      var flow = ProductSubmission()
      await flow.submit(loan, to: service)
      XCTAssertEqual(flow.accountID, "loan-1")
      XCTAssertFalse(flow.completed)
      if reopen { flow = ProductSubmission(existing: flow.accountID) }
      await flow.submit(loan, to: service)
      XCTAssertTrue(flow.completed)
      await flow.submit(loan, to: service)
      let count = await service.accounts
      let calls = await service.attempts
      XCTAssertEqual(count, 1)
      XCTAssertEqual(calls, ["loan-1", "loan-1"])
    }
  }
}
