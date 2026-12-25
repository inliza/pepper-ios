import XCTest

@testable import Pepper

final class ProductEditTests: XCTestCase {
  private func wallet(_ json: String) throws -> Wallet {
    try JSONDecoder().decode(Wallet.self, from: Data(json.utf8))
  }

  func testCorrectionSendsTheWholeDebtOrBalance() throws {
    let card = try wallet(
      #"{"id":"c","name":"Azul","kind":"credit_card","currency":"DOP","balance":"55000","credit_limit":"60000"}"#)
    var draft = BalanceCorrection(account: card)
    XCTAssertEqual(BalanceCorrection.current(card), 5000)
    XCTAssertNil(draft.arguments, "the same debt is not a change")
    draft.amount = "6500"
    XCTAssertEqual(draft.difference, 1500)
    XCTAssertEqual(draft.operation, "reconcile_card")
    XCTAssertNotNil(draft.arguments?["actual_debt"])
    XCTAssertNil(draft.arguments?["actual_balance"])

    let loan = try wallet(
      #"{"id":"l","name":"Carro","kind":"loan","currency":"DOP","balance":"-300000"}"#)
    draft = BalanceCorrection(account: loan)
    XCTAssertEqual(BalanceCorrection.current(loan), 300_000)
    draft.amount = "0"
    XCTAssertEqual(draft.operation, "reconcile_loan")
    XCTAssertEqual(draft.difference, -300_000)
    XCTAssertNotNil(draft.arguments, "a paid loan can be left at zero")
  }

  func testCorrectionKeepsTheMoneyOfOthers() throws {
    let bank = try wallet(
      #"{"id":"b","name":"Diaria","kind":"bank","currency":"DOP","balance":"30000","personal_balance":"18000"}"#)
    var draft = BalanceCorrection(account: bank)
    XCTAssertEqual(draft.reserved, 12_000)
    draft.amount = "11999"
    XCTAssertNotNil(draft.problem)
    XCTAssertNil(draft.arguments)
    draft.amount = "12000"
    XCTAssertNil(draft.problem)
    XCTAssertEqual(draft.operation, "reconcile_balance")
    XCTAssertNotNil(draft.arguments?["actual_balance"])
  }

  func testCardPaymentUsesAnAccountInTheSameCurrency() throws {
    let card = try wallet(
      #"{"id":"c","name":"Azul","kind":"credit_card","currency":"USD","balance":"900","credit_limit":"1000"}"#)
    let pesos = try wallet(
      #"{"id":"b","name":"Diaria","kind":"bank","currency":"DOP","balance":"30000","personal_balance":"30000"}"#)
    let dollars = try wallet(
      #"{"id":"u","name":"Dólares","kind":"bank","currency":"USD","balance":"300","personal_balance":"300"}"#)
    XCTAssertEqual(CardPayment.sources(for: card, in: [card, pesos, dollars]).map(\.id), ["u"])
    let payment = CardPayment(card: card)
    XCTAssertNil(payment.payload(from: pesos, requestID: "1"))
    let payload = try XCTUnwrap(payment.payload(from: dollars, requestID: "1"))
    XCTAssertEqual(payload["kind"], "card_payment")
    XCTAssertEqual(payload["account_id"], "u")
    XCTAssertEqual(payload["destination_account_id"], "c")
    XCTAssertEqual(payload["external_id"], "pepper-card-payment:1")
  }

  func testMonthsNewestFirstWithoutRepeats() throws {
    let items = try JSONDecoder().decode([Movement].self, from: Data("""
      [{"id":"a","account_id":"b","currency":"DOP","description":"A","amount":"1","kind":"expense","occurred_at":"2027-01-02T12:00:00-04:00"},
       {"id":"b","account_id":"b","currency":"DOP","description":"B","amount":"1","kind":"expense","occurred_at":"2026-12-31T12:00:00-04:00"},
       {"id":"b","account_id":"b","currency":"DOP","description":"B","amount":"1","kind":"expense","occurred_at":"2026-12-31T12:00:00-04:00"}]
      """.utf8))
    let months = MovementMonth.group(items)
    XCTAssertEqual(months.map(\.id), ["2027-01", "2026-12"])
    XCTAssertEqual(months.map(\.items.count), [1, 1])
  }
}
