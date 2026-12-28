import XCTest

@testable import Pepper

/// Invented payments.
final class ReminderTests: XCTestCase {
  private typealias Line = ReminderPlan.Line
  private let now = ISO8601DateFormatter().date(from: "2026-12-28T12:00:00-04:00")!
  private func plan(_ lines: [Line], _ change: (inout ReminderSettings) -> Void = { _ in }) -> [Reminder] {
    var settings = ReminderSettings(on: true)
    change(&settings)
    return ReminderPlan.reminders(lines, settings: settings, now: now)
  }
  private func line(_ day: String, _ name: String, _ amount: Decimal = 1000, _ code: String = "DOP") -> Line {
    Line(day: day, name: name, currency: code, amount: amount)
  }

  func testOnePaymentNamesItAndItsAmount() throws {
    let one = try XCTUnwrap(plan([line("2026-12-30", "Internet", 2500)]).first)
    XCTAssertEqual(one.title, "Hoy toca pagar Internet")
    XCTAssertEqual(one.body, Amount(value: 2500).text("DOP") + ". Cuando lo pagues, regístralo en Popps.")
    XCTAssertEqual(one.shows, "2026-12-30")
  }

  func testSeveralPaymentsOfADayShareOneNotice() {
    let day = "2026-12-30"
    let three = plan([line(day, "Internet"), line(day, "Alquiler", 2000), line(day, "Azul", 50, "USD")])
    XCTAssertEqual(three.count, 1)
    XCTAssertEqual(three[0].title, "Hoy tienes 3 pagos")
    // Currencies are not added together.
    XCTAssertEqual(
      three[0].body, "Internet, Alquiler y Azul. En total, " + Amount(value: 3000).text("DOP") + " y "
        + Amount(value: 50).text("USD") + ".")
    let many = plan(["Uno", "Dos", "Tres", "Cuatro"].map { line(day, $0) }) { $0.amounts = false }
    XCTAssertEqual(many[0].body, "Uno, Dos y 2 más.")
  }

  func testACardInTwoCurrenciesIsOnePayment() {
    let card = plan([line("2026-12-30", "Azul", 900), line("2026-12-30", "Azul", 20, "USD")])
    XCTAssertEqual(card[0].title, "Hoy toca pagar Azul")
  }

  func testAmountsCanBeHidden() {
    let hidden = plan([line("2026-12-30", "Internet", 2500)]) { $0.amounts = false }
    XCTAssertEqual(hidden[0].body, "Cuando lo pagues, regístralo en Popps.")
  }

  func testTheDayBeforeIsOptionalAndCrossesTheYear() {
    let lines = [line("2027-01-01", "Alquiler")]
    XCTAssertEqual(plan(lines).map(\.shows), ["2027-01-01"])
    let both = plan(lines) { $0.dayBefore = true }
    XCTAssertEqual(both.map(\.shows), ["2026-12-31", "2027-01-01"])
    XCTAssertEqual(both[0].title, "Mañana toca pagar Alquiler")
    XCTAssertEqual(Set(both.map(\.id)).count, 2)
  }

  func testWhatAlreadyPassedIsNotAnnounced() {
    // It is noon: the notice of nine is late, the one of six in the afternoon is not.
    let today = [line("2026-12-28", "Internet"), line("2026-12-20", "Vencido")]
    XCTAssertTrue(plan(today).isEmpty)
    XCTAssertEqual(plan(today) { $0.minutes = 18 * 60 }.map(\.shows), ["2026-12-28"])
    XCTAssertTrue(plan(today) { $0.on = false }.isEmpty)
  }

  func testKeepsTheNearestWithinTheLimitOfThePhone() {
    let lines = (0..<80).map { (index: Int) -> Line in
      let month = 1 + index / 28, day = 1 + index % 28
      return line(String(format: "2027-%02d-%02d", month, day), "Pago")
    }
    let all = plan(lines)
    XCTAssertEqual(all.count, ReminderPlan.limit)
    XCTAssertEqual(all.first?.shows, "2027-01-01")
  }

  func testTheHourIsTheOneOfTheCountry() throws {
    let moment = try XCTUnwrap(ReminderPlan.moment("2026-12-30", minutes: 9 * 60 + 30)?.date)
    XCTAssertEqual(moment, ISO8601DateFormatter().date(from: "2026-12-30T09:30:00-04:00"))
  }

  func testUnknownPaymentsAreNotTakenAsNone() {
    XCTAssertNil(ReminderPlan.lines(Dashboard()))
  }

  func testOnlyWhatIsStillToPayIsAnnounced() throws {
    func item(_ id: String, _ pay: String, _ day: String) -> String {
      """
      {"id":"\(id)","group":"fixed","description":"\(id)","currency":"DOP","amount":"900.00","to_pay":"\(pay)","minimum":null,"due_date":"\(day)","overdue":false,"estimated":true,"account_id":null,"planned":false}
      """
    }
    let total = #"{"amount":"0.00","paid":"0.00"}"#
    let budget = try JSONDecoder().decode(
      MonthBudget.self,
      from: Data(
        """
        {"month":"2026-12","currency":"DOP","estimated":false,"missing":[],"free":null,"card_plan":null,"income":"0.00","unassigned":null,
         "due":{"through":"2026-12-31","next_payday":null,"total":null,"items":[\(item("Nada", "0.00", "2026-12-30")),\(item("Luz", "900.00", "2026-12-30"))],"later":[\(item("Agua", "400.00", "2027-01-05"))]},
         "groups":{"fixed":\(total),"debts":\(total),"savings":\(total),"daily":\(total)},"items":[],"categories":[]}
        """.utf8))
    let lines = try XCTUnwrap(ReminderPlan.lines(Dashboard(budget: budget)))
    XCTAssertEqual(lines.map(\.name), ["Luz", "Agua"])
    XCTAssertTrue(plan(lines)[0].body.hasPrefix("≈"))
  }
}
