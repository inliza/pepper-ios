import XCTest

@testable import Pepper

final class MoneyMoveTests: XCTestCase {
  private func alert(_ kind: String, amount: String, account: String = "bank", category: String? = nil) throws -> BankAlert {
    let category = category.map { #","category_id":"\#($0)""# } ?? ""
    return try JSONDecoder().decode(
      BankAlert.self,
      from: Data(
        """
        {"code":"A","bank":"BPD","version":1,"status":"pending","extraction":"rules",
        "draft":{"kind":"\(kind)","amount":"\(amount)","currency":"DOP","description":"Comercio Ejemplo","account_id":"a","occurred_at":"2026-12-20T10:00:00-04:00"\(category)},
        "account":{"id":"a","name":"Diaria","kind":"\(account)","last_four_digits":"0001"},
        "missing":[],"pending_matches":[],"possible_duplicates":[]}
        """.utf8))
  }
  private func link(_ amount: String, settles: Bool) throws -> NoticeLink {
    try JSONDecoder().decode(
      NoticeLink.self,
      from: Data(
        #"{"ref":{"commitment_id":"i"},"description":"Internet","due_on":"2026-12-20","currency":"DOP","amount":"\#(amount)","likely":true,"settles":\#(settles)}"#.utf8))
  }
  private func data(_ kind: String, balance: String, own: String? = nil, limit: String? = nil) throws -> Dashboard {
    let own = own.map { #","personal_balance":"\#($0)""# } ?? ""
    let limit = limit.map { #","credit_limit":"\#($0)""# } ?? ""
    let wallet = try JSONDecoder().decode(
      Wallet.self,
      from: Data(#"{"id":"a","name":"Diaria","kind":"\#(kind)","currency":"DOP","balance":"\#(balance)"\#(own)\#(limit)}"#.utf8))
    return Dashboard(accounts: [wallet])
  }

  func testAccountShowsOwnMoneyFromTheServer() throws {
    let move = try XCTUnwrap(MoneyMove(alert("expense", amount: "850"), link: nil, data: nil))
    XCTAssertEqual(move.title, "Gasto registrado")
    XCTAssertEqual(move.from.name, "Diaria")
    XCTAssertEqual(move.to.name, "Comercio Ejemplo")
    let before = try data("bank", balance: "9000", own: "5000")
    XCTAssertNil(move.accountFact(before: before, after: nil)?.after)
    // An older movement may leave the balance as it was: it is not calculated here.
    let fact = try XCTUnwrap(move.accountFact(before: before, after: before))
    XCTAssertEqual(fact.before, "RD$5,000")
    XCTAssertEqual(fact.after, "RD$5,000")
    XCTAssertNil(move.accountFact(before: nil, after: before))
    XCTAssertNil(move.otherFact(before: before, after: before))
  }

  func testCardShowsWhatIsOwed() throws {
    let move = try XCTUnwrap(MoneyMove(alert("expense", amount: "300", account: "credit_card"), link: nil, data: nil))
    XCTAssertEqual(move.from.mark, .letters("TC"))
    let fact = try XCTUnwrap(
      move.accountFact(
        before: data("credit_card", balance: "18000", limit: "20000"),
        after: data("credit_card", balance: "17700", limit: "20000")))
    XCTAssertEqual(fact.label, "Debes en Diaria")
    XCTAssertEqual(fact.before, "RD$2,000")
    XCTAssertEqual(fact.after, "RD$2,300")
  }

  func testIncomeGoesToTheAccountAndSettlesItsDeposit() throws {
    let alert = try alert("income", amount: "1800")
    let move = try XCTUnwrap(MoneyMove(alert, link: link("2000", settles: true), data: nil))
    XCTAssertEqual(move.title, "Ingreso registrado")
    XCTAssertEqual(move.from.name, "Internet")
    XCTAssertEqual(move.to.name, "Diaria")
    XCTAssertEqual(move.otherFact(before: nil, after: nil)?.after, "Recibido")
  }

  func testPartialPaymentSaysWhatIsLeft() throws {
    let alert = try alert("expense", amount: "1800")
    let part = try XCTUnwrap(MoneyMove(alert, link: link("2000", settles: false), data: nil))
    XCTAssertEqual(part.title, "Pago registrado")
    XCTAssertEqual(part.otherFact(before: nil, after: nil)?.before, "Por pagar")
    XCTAssertEqual(part.otherFact(before: nil, after: nil)?.after, "Quedan RD$200")
    let whole = try XCTUnwrap(MoneyMove(alert, link: link("2000", settles: true), data: nil))
    XCTAssertEqual(whole.otherFact(before: nil, after: nil)?.after, "Pagado")
  }

  func testTheSceneEndsAsTheLogo() {
    XCTAssertEqual(MoneyScene.pose(MoneyScene.rests), .rest)
    XCTAssertFalse(MoneyScene.pose(MoneyScene.lands - 0.01).coin)
    XCTAssertTrue(MoneyScene.pose(MoneyScene.lands).coin)
    for curve in [MoneyScene.size, MoneyScene.wide, MoneyScene.tall, MoneyScene.pulse, MoneyScene.tick] {
      XCTAssertEqual(curve(MoneyScene.rests), 1)
    }
    XCTAssertEqual(MoneyScene.rise(MoneyScene.rests), 0)
    XCTAssertNil(MoneyScene.flight(MoneyScene.rests))
    XCTAssertEqual(MoneyScene.flight(MoneyScene.goes)?.outbound, true)
  }

  func testCurveStaysInsideItsPoints() {
    let curve = Curve((1, 0), (2, 10), (3, 4))
    XCTAssertEqual(curve(0), 0)
    XCTAssertEqual(curve(1.5), 5)
    XCTAssertEqual(curve(2), 10)
    XCTAssertEqual(curve(9), 4)
  }
}
