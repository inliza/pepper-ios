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
