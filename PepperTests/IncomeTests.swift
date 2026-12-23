import XCTest

@testable import Pepper

private actor FakeIncomes: IncomeRepository {
  var rows: [RecurringIncome]
  var links = [String?]()
  init(_ rows: [RecurringIncome]) { self.rows = rows }
  func incomes() async throws -> [RecurringIncome] { rows }
  func linkIncome(_ id: String, account: String?) async throws {
    if account == "fails" { throw URLError(.timedOut) }
    links.append(account)
  }
  func stopIncome(_ id: String) async throws { rows.removeAll { $0.id == id } }
}
final class IncomeTests: XCTestCase {
  private func income(
    _ id: String = "one", day: Int = 13, second: Int? = 26, start: String = "2026-12-22",
    end: String? = nil, stopped: Bool = false
  ) throws -> RecurringIncome {
    var fields: [String: Any] = [
      "id": id, "description": "Nómina", "amount": "50000.00",
      "frequency": second == nil ? "monthly" : "semimonthly", "currency": "DOP", "pay_day": day,
      "starts_on": start,
    ]
    fields["second_day"] = second
    fields["ends_on"] = end
    if stopped { fields["stopped_on"] = "2026-12-22" }
    return try JSONDecoder().decode(
      RecurringIncome.self, from: JSONSerialization.data(withJSONObject: fields))
  }
  func testUpcomingInSantoDomingo() throws {
    let today = try XCTUnwrap(PottsDecision.date("2026-12-22T09:00:00Z"))
    XCTAssertEqual(try income().upcoming(now: today), ["2026-12-26", "2027-01-13", "2027-01-26"])
    let late = try XCTUnwrap(PottsDecision.date("2026-12-27T03:59:00Z"))
    XCTAssertEqual(try income(end: "2026-12-26").upcoming(now: late), ["2026-12-26"])
    XCTAssertTrue(try income(end: "2026-12-25").upcoming(now: today).isEmpty)
    XCTAssertTrue(try income(stopped: true).upcoming(now: today).isEmpty)
    XCTAssertEqual(
      try income(day: 31, second: nil, start: "2027-02-02").upcoming(now: today),
      ["2027-02-28", "2027-03-31", "2027-04-30"])
    XCTAssertEqual(
      try income(day: 31, second: nil, start: "2028-02-01").upcoming(now: today).first, "2028-02-29"
    )
  }
  @MainActor func testLinksAndRoutes() async throws {
    let wallets = try JSONDecoder().decode(
      [Wallet].self,
      from: Data(
        """
        [{"id":"b","name":"APAP","kind":"bank","currency":"DOP"},
        {"id":"c","name":"Efectivo","kind":"cash","currency":"DOP"},
        {"id":"x","name":"USD","kind":"bank","currency":"USD"},
        {"id":"l","name":"Préstamo","kind":"loan","currency":"DOP"},
        {"id":"t","name":"Tarjeta","kind":"credit_card","currency":"DOP"},
        {"id":"fails","name":"Banco","kind":"bank","currency":"DOP"}]
        """.utf8))
    let api = FakeIncomes(
      try [
        income(), income("two"), income("stopped", stopped: true),
        income("ended", start: "2000-01-01", end: "2000-12-31"),
      ])
    let store = IncomeStore(api)
    await store.reload()
    XCTAssertEqual(store.items.map(\.id), ["one", "two"])
    XCTAssertEqual(store.path(for: "two"), [.list, .detail("two")])
    XCTAssertEqual(store.path(for: "missing"), [.list])
    XCTAssertEqual(store.items.first?.choices(wallets).map(\.id), ["b", "c", "fails"])
    _ = await store.assign("one", to: wallets[0])
    XCTAssertEqual(store.items.first?.account_name, "APAP")
    _ = await store.assign("one", to: wallets[1])
    _ = await store.assign("one", to: wallets[5])
    XCTAssertNotNil(store.error)
    XCTAssertEqual(store.items.first?.account_id, "c")
    _ = await store.assign("one", to: nil)
    XCTAssertNil(store.items.first?.account_id)
    let links = await api.links
    XCTAssertEqual(links, ["b", "c", nil])
    let json = try JSONEncoder().encode(IncomeLink(account_id: nil))
    XCTAssertEqual(String(decoding: json, as: UTF8.self), #"{"account_id":null}"#)
    _ = await store.stop("one")
    XCTAssertEqual(store.items.map(\.id), ["two"])
  }
  func testIncomeMessages() throws {
    let choice = try JSONDecoder().decode(
      PottsReply.self,
      from: Data(
        #"{"answer":"Puedes indicar ninguna","needs":"account_id","account_choices":[{"name":"APAP","id":"b","kind":"bank","currency":"DOP","last_four_digits":"1234"}]}"#
          .utf8))
    XCTAssertTrue(choice.allowNone)
    XCTAssertEqual(choice.choices.count, 1)
    for (op, text) in [
      ("recurring_income", "Tu ingreso recurrente está agregado."),
      ("income_account", "La cuenta del ingreso está actualizada."),
      ("stop_income", "El ingreso está detenido."),
    ] {
      let json = """
        {"proposal_id":"\(UUID())","operation":"\(op)","state":"completed","result":{"id":"two","description":"Nómina","amount":"50000","currency":"DOP","frequency":"semimonthly","pay_day":13,"second_day":26,"starts_on":"2026-12-22","account_id":"b"}}
        """
      var p = try JSONDecoder().decode(PottsDecision.self, from: Data(json.utf8))
      let dashboard = Dashboard(accounts: choice.choices)
      let receipt = try XCTUnwrap(p.receipt(name: "Edwin Lizardo", data: dashboard))
      XCTAssertEqual(receipt.message, "Listo, Edwin. " + text)
      XCTAssertEqual(receipt.destination, op == "stop_income" ? nil : .income("two"))
      if op != "stop_income" { XCTAssertEqual(receipt.income?.account, "APAP") }
      p.state = "failed"
      XCTAssertNil(p.receipt(name: "Edwin", data: dashboard))
    }
  }
}
