import XCTest

@testable import Pepper

final class BudgetTests: XCTestCase {
  private func budget(
    _ categories: String = "", unassigned: String? = "0", limitedBy: String = "accounts"
  ) throws -> MonthBudget {
    let json = """
      {"as_of":"2026-12-24","month":"2026-12","currency":"DOP","estimated":false,"missing":[],
       "free":{"amount":"12000.00","per_day":"2000.00","days":6,"next_payday":"2026-12-30","through":"2026-12-30","limited_by":"\(limitedBy)",
         "accounts":{"available":"40000.00","bills":"15000.00","cards":"8000.00","savings":"5000.00","amount":"12000.00"},"budget":null},
       "income":"60000.00","unassigned":\(unassigned.map { "\"\($0)\"" } ?? "null"),
       "groups":{"fixed":{"amount":"3000.00","paid":"1000.00"},"debts":{"amount":"0.00","paid":"0.00"},"savings":{"amount":"0.00","paid":"0.00"},"daily":{"amount":"0.00","paid":"0.00"}},
       "items":[
         {"id":"a","group":"fixed","description":"Internet","category":null,"currency":"DOP","amount":"1000.00","paid":"1000.00","remaining":"0.00","due_date":"2026-12-02","status":"paid","overdue":false,"estimated":false,"account_id":null},
         {"id":"b","group":"fixed","description":"Luz","category":null,"currency":"DOP","amount":"2000.00","paid":"0.00","remaining":"2000.00","due_date":"2026-12-28","status":"pending","overdue":false,"estimated":false,"account_id":null}],
       "categories":[\(categories)]}
      """
    return try JSONDecoder().decode(MonthBudget.self, from: Data(json.utf8))
  }
  private func category(_ id: String, _ limit: String?, _ spent: String, _ left: String?, _ code: String = "DOP") -> String {
    let text = { (value: String?) in value.map { "\"\($0)\"" } ?? "null" }
    return """
      {"category_id":"\(id)","category":"\(id)","currency":"\(code)","limit":\(text(limit)),"spent":"\(spent)","remaining":\(text(left))}
      """
  }

  func testPendingPaymentsComeFirst() throws {
    let budget = try budget()
    XCTAssertEqual(budget.rows(.fixed).map(\.id), ["b", "a"])
    XCTAssertTrue(budget.rows(.debts).isEmpty)
  }

  func testSuggestsMovingFromTheCategoryWithMostRoom() throws {
    let tip = BudgetTip(try budget([
      category("Super", "14000", "15500", "-1500"), category("Gasolina", "8000", "3000", "5000"),
      category("Salidas", "4000", "3000", "1000"), category("Hosting", "900", "10", "890", "USD"),
    ].joined(separator: ",")))
    XCTAssertEqual(tip?.action, .move(
      [BudgetLimit(category_id: "Super", currency: "DOP", amount: "15500"),
       BudgetLimit(category_id: "Gasolina", currency: "DOP", amount: "6500")], "Mover RD$1,500"))
  }

  func testMovesOnlyWhatIsLeftAndNeverLeavesALimitAtZero() throws {
    let part = BudgetTip(try budget([
      category("Super", "14000", "15500", "-1500"), category("Salidas", "4000", "3000", "1000"),
    ].joined(separator: ",")))
    XCTAssertEqual(part?.action, .move(
      [BudgetLimit(category_id: "Super", currency: "DOP", amount: "15000"),
       BudgetLimit(category_id: "Salidas", currency: "DOP", amount: "3000")], "Mover RD$1,000"))
    let untouched = BudgetTip(try budget([
      category("Super", "14000", "15500", "-1500"), category("Salidas", "1000", "0", "1000"),
    ].joined(separator: ",")))
    XCTAssertEqual(untouched?.action, .openBudget("Revisar límites"))
  }

  func testOtherSuggestions() throws {
    XCTAssertEqual(BudgetTip(try budget())?.action, .openBudget("Armar mi presupuesto"))
    let fine = category("Super", "14000", "1000", "13000")
    XCTAssertEqual(BudgetTip(try budget(fine, unassigned: "7000"))?.action, .openBudget("Decidir para qué"))
    XCTAssertEqual(BudgetTip(try budget(fine, unassigned: "-7000"))?.action, .openBudget("Ajustar"))
    XCTAssertNil(BudgetTip(try budget(fine)))
    XCTAssertNil(BudgetTip(try budget(fine, unassigned: nil)))
  }

  /// Spent over the limits by 6,000, while the accounts still have 12,000 left.
  private func overspent(
    _ categories: [String], unassigned: String? = "20000", accounts: String = "12000"
  ) throws -> MonthBudget {
    var budget = try budget(
      categories.joined(separator: ","), unassigned: unassigned, limitedBy: "budget")
    let amount = { Amount(value: $0) }
    budget.free?.accounts.amount = try JSONDecoder().decode(Amount.self, from: Data("\"\(accounts)\"".utf8))
    budget.free?.amount = amount(-6000)
    budget.free?.budget = .init(
      limit: amount(19000), spent: amount(25000), over_assigned: amount(0), amount: amount(-6000))
    return budget
  }
  private let loose = """
    {"category_id":null,"category":"Sin categoría","currency":"DOP","limit":null,"spent":"20000","remaining":null}
    """

  func testOffersToCoverWhatWasSpentOverTheLimits() throws {
    let budget = try overspent([category("Super", "14000", "5000", "9000"), loose])
    let cover = try XCTUnwrap(LimitCover(budget))
    XCTAssertEqual(cover.amount, 6000)
    // Most of it has no category, so none is proposed.
    XCTAssertNil(cover.category_id)
    let tip = try XCTUnwrap(BudgetTip(budget))
    XCTAssertEqual(tip.action, .cover(cover))
    XCTAssertEqual(tip.text, "Gastaste RD$6,000 más que tus límites. Tienes RD$20,000 sin asignar para cubrirlo.")
  }

  func testCoverGoesToTheCategoryThatExplainsIt() throws {
    let over = category("Super", "14000", "20000", "-6000")
    XCTAssertEqual(LimitCover(try overspent([over, category("Carro", nil, "3000", nil)]))?.category_id, "Super")
    XCTAssertEqual(
      LimitCover(try overspent([category("Super", "19000", "17000", "2000"), category("Carro", nil, "8000", nil)]))?
        .category_id, "Carro")
    // It never proposes more than what is left.
    XCTAssertEqual(LimitCover(try overspent([over], unassigned: "2500"))?.amount, 2500)
  }

  func testNothingToCoverWithoutMoney() throws {
    let rows = [category("Super", "14000", "5000", "9000"), loose]
    let assigned = try overspent(rows, unassigned: "0")
    XCTAssertNil(LimitCover(assigned))
    XCTAssertEqual(BudgetTip(assigned)?.action, .openBudget("Revisar límites"))
    XCTAssertNil(LimitCover(try overspent(rows, accounts: "-500")))
    XCTAssertNil(LimitCover(try budget(rows.joined(separator: ","), unassigned: "20000")))
  }

  func testALimitOfThisMonthStaysThatWayWhenMoving() throws {
    let once = category("Super", "14000", "15500", "-1500").replacing("}", with: #","this_month":true}"#)
    let tip = BudgetTip(try budget([once, category("Gasolina", "8000", "3000", "5000")].joined(separator: ",")))
    XCTAssertEqual(tip?.action, .move(
      [BudgetLimit(category_id: "Super", currency: "DOP", amount: "15500", this_month: true),
       BudgetLimit(category_id: "Gasolina", currency: "DOP", amount: "6500")], "Mover RD$1,500"))
    let sent = try JSONEncoder().encode(BudgetLimit(category_id: "a", currency: "DOP", amount: "1"))
    XCTAssertFalse(String(decoding: sent, as: UTF8.self).contains("this_month"))
  }

  func testPurchasesWithoutCategory() throws {
    let row = { (id: String, more: String) in
      """
      {"id":"\(id)","account_id":"a","currency":"DOP","description":"Compra","amount":"300","personal_amount":"300","kind":"expense","occurred_at":"2026-12-20T12:00:00-04:00"\(more)}
      """
    }
    let items = try JSONDecoder().decode([Movement].self, from: Data(("[" + [
      row("a", ""), row("b", #","category_id":"x""#), row("c", #","commitment_id":"y""#),
    ].joined(separator: ",") + "]").utf8))
    XCTAssertEqual(Movement.uncategorized(items, month: "2026-12", currency: "DOP").map(\.id), ["a"])
    XCTAssertTrue(Movement.uncategorized(items, month: "2026-11", currency: "DOP").isEmpty)
    XCTAssertTrue(Movement.uncategorized(items, month: "2026-12", currency: "USD").isEmpty)
  }

  func testNegativeAmountsPutTheSignFirst() {
    XCTAssertEqual(Amount(value: -500).signedText("DOP"), "−RD$500")
    XCTAssertEqual(Amount(value: 500).signedText("DOP"), "RD$500")
  }

  @MainActor func testSuggestionSkipsEmptyAmountsAndRejectsInvalidOnes() throws {
    let rows = try JSONDecoder().decode(LimitSuggestion.self, from: Data("""
      {"basis":"months","months":3,"limits":[
        {"category_id":"a","category":"Super","currency":"DOP","amount":"14000.00"},
        {"category_id":"b","category":"Hosting","currency":"USD","amount":"20.00"}]}
      """.utf8)).limits
    XCTAssertEqual(SuggestionSheet.limits(rows, amounts: ["aDOP": "14000", "bUSD": ""]),
      [BudgetLimit(category_id: "a", currency: "DOP", amount: "14000")])
    XCTAssertNil(SuggestionSheet.limits(rows, amounts: ["aDOP": "0", "bUSD": "20"]))
  }
}
