import XCTest

@testable import Pepper

final class TabPostingTests: XCTestCase {
  func testDepositUsesScheduledOccurrenceAndActualAmount() throws {
    let deposit = try JSONDecoder().decode(ExpectedDeposit.self, from: Data(
      #"{"income_schedule_id":"rule","description":"Nómina","currency":"DOP","expected_on":"2026-12-30","amount":"4000"}"#.utf8))
    let wallet = Wallet(id: "daily", name: "Cuenta", kind: "bank", currency: "DOP",
      balance: nil, credit_limit: nil, personal_balance: nil, institution_id: nil, last_four_digits: nil)
    let payload = deposit.receipt(account: wallet, amount: "3850", requestID: "request", at: Date(timeIntervalSince1970: 0))
    XCTAssertEqual(payload["amount"], "3850")
    XCTAssertEqual(payload["income_schedule_id"], "rule")
    XCTAssertEqual(payload["expected_on"], "2026-12-30")
    XCTAssertEqual(payload["external_id"], "pepper-income:request")
  }

  func testPaymentUsesRemainingAndRequiresLoanPrincipal() throws {
    let bill = try JSONDecoder().decode(Payment.self, from: Data(
      #"{"id":"bill","currency":"DOP","description":"Cuota","due_date":"2026-12-30","remaining":"800","paid":"200","amount":"1000","overdue":false,"purpose":"payment","account_id":"loan"}"#.utf8))
    let accounts = try JSONDecoder().decode([Wallet].self, from: Data(
      #"[{"id":"d","name":"Diaria","kind":"bank","currency":"DOP"},{"id":"loan","name":"Préstamo","kind":"loan","currency":"DOP"},{"id":"usd","name":"Dólares","kind":"bank","currency":"USD"}]"#.utf8))
    let posting = CommitmentPosting(bill: bill, accounts: accounts)
    XCTAssertEqual(posting.sources.map(\.id), ["d"])
    let today = Date()
    XCTAssertNil(posting.payment(source: accounts[0], savingsAccount: nil, amount: "800", principal: "", requestID: "request", at: today))
    XCTAssertNil(posting.payment(source: accounts[0], savingsAccount: nil, amount: "800", principal: "801", requestID: "request", at: today))
    let payload = try XCTUnwrap(posting.payment(source: accounts[0], savingsAccount: nil, amount: "800", principal: "600", requestID: "request", at: today))
    XCTAssertEqual(payload["kind"], "loan_payment")
    XCTAssertEqual(payload["amount"], "800")
    XCTAssertEqual(payload["destination_amount"], "600")
    XCTAssertEqual(payload["destination_account_id"], "loan")
    XCTAssertEqual(payload["external_id"], "pepper-commitment:request")
  }

  func testPartialPaymentNeverExceedsWhatIsDue() throws {
    let bill = try JSONDecoder().decode(Payment.self, from: Data(
      #"{"id":"bill","currency":"DOP","description":"Cuota","due_date":"2026-12-30","remaining":"800.50","paid":"200","amount":"1000.50","overdue":false,"purpose":"payment","account_id":"loan"}"#.utf8))
    let accounts = try JSONDecoder().decode([Wallet].self, from: Data(
      #"[{"id":"d","name":"Diaria","kind":"bank","currency":"DOP"},{"id":"loan","name":"Préstamo","kind":"loan","currency":"DOP"}]"#.utf8))
    let posting = CommitmentPosting(bill: bill, accounts: accounts)
    for invalid in ["", "0", "800.51", "abc"] { XCTAssertNil(posting.paying(invalid)) }
    XCTAssertEqual(posting.paying("800.5"), bill.remaining.value)
    func payload(_ amount: String, _ principal: String) -> [String: String]? {
      posting.payment(source: accounts[0], savingsAccount: nil, amount: amount, principal: principal, requestID: "r", at: .now)
    }
    // Principal is part of this payment, not of the whole installment.
    XCTAssertNil(payload("300", "301"))
    let partial = try XCTUnwrap(payload("300,25", "250"))
    XCTAssertEqual(partial["amount"], "300.25")
    XCTAssertEqual(partial["destination_amount"], "250")
    XCTAssertEqual(partial["commitment_id"], "bill")
  }

  func testCommitmentMonthKeepsArrearsAndSeparatesUpcomingCurrency() throws {
    let payments = try JSONDecoder().decode([Payment].self, from: Data(
      """
      [
        {"id":"arrears","currency":"DOP","description":"Luz","due_date":"2026-11-20","remaining":"400","paid":"100","overdue":true},
        {"id":"current","currency":"DOP","description":"Renta","due_date":"2026-12-28","remaining":"600","paid":"0","overdue":false},
        {"id":"future","currency":"DOP","description":"Renta","due_date":"2027-01-28","remaining":"600","paid":"0","overdue":false},
        {"id":"foreign","currency":"USD","description":"Suscripción","due_date":"2026-12-29","remaining":"8","paid":"0","overdue":false}
      ]
      """.utf8))
    let now = try XCTUnwrap(PottsDecision.date("2026-12-23T15:00:00Z"))
    let month = CommitmentMonth(data: Dashboard(payments: payments), currency: "DOP", now: now)
    XCTAssertEqual(month.pending.map(\.id), ["arrears", "current"])
    XCTAssertEqual(month.remaining, 1000)
    XCTAssertEqual(month.later.map(\.id), ["future"])
    XCTAssertEqual(month.progress, 100 / 1100.0, accuracy: 0.0001)
  }
}
