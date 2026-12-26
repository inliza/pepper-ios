import XCTest

@testable import Pepper

final class ConsolidatedTests: XCTestCase {
  private func data(_ consolidated: String, usd: String = "25") throws -> Dashboard {
    let positions = [("USD", usd), ("DOP", "1000.10")].map {
      #"{"currency":"\#($0.0)","snapshot_date":"2026-12-24","available_balance":"\#($0.1)","bank_balance":"0","third_party_funds":"0","pending_classification":"0","committed_money":"0","missing_payment_accounts":[]}"#
    }.joined(separator: ",")
    let decoder = JSONDecoder()
    return Dashboard(
      positions: try decoder.decode([Position].self, from: Data("[\(positions)]".utf8)),
      consolidated: try decoder.decode(Consolidated.self, from: Data(consolidated.utf8)))
  }

  func testReadsTheTotalAndItsRate() throws {
    let data = try data(
      #"{"currency":"DOP","available_balance":"2506.35","estimated":true,"balances":[],"rates":[{"currency":"USD","rate":"60.25","updated_at":"2026-12-24T14:00:00.000Z"}],"missing":[]}"#)
    XCTAssertEqual(data.balanceCurrencies, ["DOP", "USD"])
    XCTAssertEqual(data.consolidated?.available_balance?.text("DOP"), "RD$2,506.35")
    XCTAssertEqual(data.rate("USD")?.text, "US$1 = RD$60.25")
    XCTAssertEqual(data.foreignCurrency, "USD")
    // The preview in the sheet agrees with what the API returns.
    XCTAssertEqual(data.estimate("USD", rate: Decimal(string: "60.25")!)?.text("DOP"), "RD$2,506.35")
  }

  func testKnowsWhenTheRateIsTheCentralBanks() throws {
    let bank = try data(
      #"{"available_balance":"2506.35","rates":[{"currency":"USD","rate":"60.25","updated_at":"2026-12-24T16:00:00.000Z","source":"bcrd"}],"missing":[],"reference":[{"currency":"USD","rate":"60.25","rate_date":"2026-12-24"}]}"#)
    XCTAssertEqual(bank.rate("USD")?.official, true)
    XCTAssertEqual(bank.rate("USD")?.origin.hasPrefix("Banco Central, 24"), true)
    XCTAssertEqual(bank.reference("USD")?.rate.text("DOP"), "RD$60.25")
    let own = try data(
      #"{"available_balance":"2500.10","rates":[{"currency":"USD","rate":"60","updated_at":"2026-12-24T16:00:00.000Z","source":"user"}],"missing":[],"reference":[]}"#)
    XCTAssertEqual(own.rate("USD")?.official, false)
    XCTAssertEqual(own.rate("USD")?.origin.contains("Banco"), false)
    XCTAssertNil(own.reference("USD"))
  }

  func testWithoutRateThereIsNoTotal() throws {
    let data = try data(#"{"available_balance":null,"rates":[],"missing":["USD"]}"#)
    XCTAssertNil(data.consolidated?.available_balance)
    XCTAssertEqual(data.foreignCurrency, "USD")
    XCTAssertNil(data.estimate("EUR", rate: 70))
  }
}
