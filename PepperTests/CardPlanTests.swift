import XCTest

@testable import Pepper

final class CardPlanTests: XCTestCase {
  private func plan(_ status: String, needs: String = "", active: Bool = false) throws -> CardPlan {
    try JSONDecoder().decode(
      CardPlan.self,
      from: Data(
        """
        {"as_of":"2026-12-27","through":"2027-01-08","next_payday":"2027-01-08","days":12,"strategy":"avalanche",
         "status":"\(status)","needs":[\(needs)],"available":"60000.00","bills":"30000.00","savings":"0.00","minimums":"4500.00",
         "short":"6500.00","living":{"amount":"12000.00","per_day":"1000.00","basis":"half","max":"25500.00"},
         "cards":[{"account_id":"a","name":"Azul","currency":"DOP","debt":"48000.00","minimum":"3000.00","annual_rate":"60.00","due_date":"2027-01-03","pay":"16500.00","extra":"13500.00","ends_on":"2027-03","paused":false},
                  {"account_id":"a","name":"Azul","currency":"USD","debt":"100.00","minimum":null,"annual_rate":null,"due_date":null,"pay":"0.00","extra":"0.00","ends_on":"2028-02","paused":false}],
         "plan":{"ends_on":"2028-02","interest":"4235.10","tight_on":null,"months":[]},"only_minimums":null,"monthly":null,
         "options":[],"first_missed":{"description":"Alquiler","due_date":"2027-01-01","missing":"2000.00"},"move":null,
         "active":\(active),"pause":true}
        """.utf8))
  }

  func testEachCaseHasItsOwnAdvice() throws {
    XCTAssertEqual(BudgetTip.urgent(try plan("plan"))?.action, .plan("Ver plan"))
    XCTAssertTrue(try XCTUnwrap(BudgetTip.urgent(plan("plan"))).text.contains("abonar RD$13,500 más a Azul"))
    XCTAssertTrue(try XCTUnwrap(BudgetTip.urgent(plan("short"))).text.contains("Alquiler, el 1 ene"))
    let need = #"{"account_id":"a","name":"Azul","currency":"USD","field":"annual_rate"}"#
    XCTAssertEqual(BudgetTip.urgent(try plan("needs", needs: need))?.action, .plan("Completar datos"))
    // The rate of the dollar already has its own step.
    let rate = #"{"account_id":null,"name":null,"currency":"USD","field":"exchange_rate"}"#
    XCTAssertNil(BudgetTip.urgent(try plan("needs", needs: rate)))
    XCTAssertNil(BudgetTip.urgent(try plan("enough")))
    XCTAssertNil(BudgetTip.urgent(try plan("plan", active: true)))
    XCTAssertNil(BudgetTip.urgent(nil))
    XCTAssertEqual(BudgetTip.calm(try plan("enough"))?.action, .due("Ver pagos"))
    XCTAssertTrue(try XCTUnwrap(BudgetTip.calm(plan("plan", active: true))).text.contains("febrero de 2028"))
  }

  func testOnlyTheIncompleteCurrencyIsAsked() throws {
    let need = #"{"account_id":"a","name":"Azul","currency":"USD","field":"annual_rate"}"#
    let plan = try plan("needs", needs: need)
    XCTAssertEqual(plan.incomplete.map(\.id), ["aUSD"])
    XCTAssertEqual(plan.names, "Azul")
    XCTAssertEqual(plan.when("2027-03"), "marzo")
  }

  func testTermsNeedValidFigures() {
    var terms = CardTerms(nil, nil)
    XCTAssertNil(terms.value)
    terms.minimum = "3000"
    terms.rate = "59,9"
    XCTAssertEqual(terms.value?.rate, "59.9")
    terms.rate = "600"
    XCTAssertNil(terms.value)
  }

  func testTheBudgetAddsTheNextInstalmentAndTheCards() throws {
    func due(_ id: String, _ group: String, _ account: String, _ day: String) -> String {
      #"{"id":"\#(id)","group":"\#(group)","description":"\#(id)","currency":"DOP","amount":"10","to_pay":"10","minimum":null,"due_date":"\#(day)","overdue":false,"estimated":false,"account_id":"\#(account)","planned":false}"#
    }
    func debts(month items: String) throws -> [String?] {
      try JSONDecoder().decode(
        MonthBudget.self,
        from: Data(
          """
          {"month":"2026-12","estimated":false,"missing":[],"free":null,"income":"0","unassigned":null,
           "due":{"through":"2027-01-08","next_payday":"2027-01-08","total":"20","items":[\(due("light", "fixed", "x", "2026-12-28")),\(due("now", "debts", "car", "2026-12-31")),\(due("card", "cards", "azul", "2027-01-03"))],
             "later":[\(due("later", "debts", "car", "2027-01-31")),\(due("home", "debts", "house", "2027-01-20")),\(due("home2", "debts", "house", "2027-02-20"))]},
           "groups":{"fixed":{"amount":"0","paid":"0"},"debts":{"amount":"0","paid":"0"},"savings":{"amount":"0","paid":"0"},"daily":{"amount":"0","paid":"0"}},
           "items":[\(items)],"categories":[]}
          """.utf8)
      ).otherDebts.map(\.item_id)
    }
    XCTAssertEqual(try debts(month: ""), ["now", "card", "home"])
    let listed = #"{"id":"now","group":"debts","description":"now","category":null,"currency":"DOP","amount":"10","paid":"0","remaining":"10","due_date":"2026-12-31","overdue":false}"#
    XCTAssertEqual(try debts(month: listed), ["card", "home"])
  }

  func testAnotherAccountIsOfferedOnlyIfItCovers() throws {
    let accounts = try JSONDecoder().decode(
      [Wallet].self,
      from: Data(
        """
        [{"id":"c","name":"Azul","kind":"credit_card","currency":"DOP","balance":"1","credit_limit":"2","paused":true},
         {"id":"d","name":"Diaria","kind":"bank","currency":"DOP","balance":"500","personal_balance":"300"},
         {"id":"s","name":"Ahorro","kind":"bank","currency":"DOP","balance":"9000","personal_balance":"9000","is_savings":true},
         {"id":"u","name":"Dólares","kind":"bank","currency":"USD","balance":"9000","personal_balance":"9000"}]
        """.utf8))
    var draft = ExpenseDraft()
    draft.amount = "300"
    XCTAssertEqual(draft.instead(of: accounts[0], in: accounts)?.id, "d")
    draft.amount = "301"
    XCTAssertNil(draft.instead(of: accounts[0], in: accounts))
  }
}
