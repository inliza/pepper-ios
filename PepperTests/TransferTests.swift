import XCTest

@testable import Pepper

final class TransferTests: XCTestCase {
  private let now = Date(timeIntervalSince1970: 1_798_000_000)

  private func wallets() throws -> [Wallet] {
    try JSONDecoder().decode([Wallet].self, from: Data(
      """
      [
        {"id":"daily","name":"Diaria","kind":"bank","currency":"DOP","balance":"5000","personal_balance":"4000"},
        {"id":"daily","name":"Diaria","kind":"bank","currency":"USD","balance":"200","personal_balance":"200"},
        {"id":"cash","name":"Efectivo","kind":"cash","currency":"DOP","balance":"100","personal_balance":"100"},
        {"id":"card","name":"Tarjeta","kind":"credit_card","currency":"DOP","balance":"900","credit_limit":"900"}
      ]
      """.utf8))
  }

  func testTransferKeepsCurrencyAndIdentifier() throws {
    let all = try wallets()
    let draft = TransferDraft(amount: "1500,50", date: now)
    let body = try XCTUnwrap(draft.payload(from: all[0], to: all[2], requestID: "r", now: now))
    XCTAssertEqual(body["kind"], "transfer")
    XCTAssertEqual(body["amount"], "1500.50")
    XCTAssertEqual(body["currency"], "DOP")
    XCTAssertEqual(body["destination_account_id"], "cash")
    XCTAssertEqual(body["description"], "Transferencia a Efectivo")
    XCTAssertEqual(body["external_id"], "pepper-transfer:r")
    XCTAssertNil(body["destination_amount"])
    XCTAssertEqual(draft.remaining(in: all[0]), Decimal(string: "2499.5"))
  }

  func testExchangeRequiresReceivedAmount() throws {
    let all = try wallets()
    var draft = TransferDraft(amount: "3000", date: now)
    XCTAssertNil(draft.payload(from: all[0], to: all[1], requestID: "r", now: now))
    draft.received = "47.25"
    let body = try XCTUnwrap(draft.payload(from: all[0], to: all[1], requestID: "r", now: now))
    XCTAssertEqual(body["kind"], "exchange")
    XCTAssertEqual(body["destination_currency"], "USD")
    XCTAssertEqual(body["destination_amount"], "47.25")
    XCTAssertEqual(draft.rate(from: all[0], to: all[1]), "RD$63.49 por US$1")
    let back = TransferDraft(amount: "100", received: "6300", date: now)
    XCTAssertEqual(back.rate(from: all[1], to: all[0]), "RD$63 por US$1")
  }

  func testThirdPartyFundsAndInvalidAccountsAreBlocked() throws {
    let all = try wallets()
    let draft = TransferDraft(amount: "4000.01", date: now)
    XCTAssertTrue(draft.takesReservedFunds(from: all[0]))
    XCTAssertNil(draft.payload(from: all[0], to: all[2], requestID: "r", now: now))
    let limit = TransferDraft(amount: "4000", date: now)
    XCTAssertNotNil(limit.payload(from: all[0], to: all[2], requestID: "r", now: now))
    XCTAssertNil(limit.payload(from: all[0], to: all[0], requestID: "r", now: now))
    XCTAssertNil(limit.payload(from: all[0], to: all[3], requestID: "r", now: now))
    let future = TransferDraft(amount: "1", date: now.addingTimeInterval(86400))
    XCTAssertNil(future.payload(from: all[0], to: all[2], requestID: "r", now: now))
    XCTAssertEqual(TransferDraft.destinations(from: all[0], in: all).map(\.key), ["dailyUSD", "cashDOP"])
  }
}
