import XCTest

@testable import Pepper

final class DashboardTests: XCTestCase {
  func testPendingUsesRemainderAndSeparatesCurrencies() throws {
    let json = """
      [
      {"id":"paid","description":"Agua","currency":"DOP","remaining":"0.00","due_date":"2026-12-18","overdue":false},
      {"id":"partial","description":"Luz","currency":"DOP","remaining":"45.50","due_date":"2026-12-22","overdue":false},
      {"id":"usd","description":"Tarjeta","currency":"USD","remaining":"50","due_date":"2026-12-19","overdue":true},
      {"id":"late","description":"Internet","currency":"DOP","remaining":"1900","due_date":"2026-12-20","overdue":true}
      ]
      """
    let data = Dashboard(payments: try JSONDecoder().decode([Payment].self, from: Data(json.utf8)))
    XCTAssertEqual(data.currencies, ["DOP", "USD"])
    XCTAssertEqual(data.pending("DOP").map(\.id), ["late", "partial"])
    XCTAssertEqual(data.pending("DOP").last?.remaining.text("DOP"), "RD$45.50")
    XCTAssertEqual(data.pending("USD").first?.remaining.text("USD"), "US$50")
  }

  func testInvalidAmountsDoNotBecomeZero() {
    XCTAssertThrowsError(try JSONDecoder().decode(Amount.self, from: Data("\"15abc\"".utf8)))
    XCTAssertTrue(Dashboard().positions.isEmpty)
  }

  func testLocalDate() {
    XCTAssertEqual(LocalDay.text("2026-12-23T01:20:00.000Z", format: "yyyy-MM-dd"), "2026-12-22")
    let now = ISO8601DateFormatter().date(from: "2026-12-23T01:20:00Z")!
    XCTAssertEqual(LocalDay.near("2026-12-22T09:00:00-04:00", now: now), "Hoy")
    XCTAssertEqual(LocalDay.near("2026-12-21T23:00:00-04:00", now: now), "Ayer")
    XCTAssertEqual(LocalDay.near("2026-12-20T12:00:00-04:00", now: now), "20 dic")
  }
}
