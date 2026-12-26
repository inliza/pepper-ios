import XCTest

@testable import Pepper

final class HeldMoneyTests: XCTestCase {
  private func draft(
    balance: String = "100", custody: String = "[]", parties: String = "[]"
  ) throws -> HeldMoney {
    let decoder = JSONDecoder()
    let account = try decoder.decode(
      Wallet.self,
      from: Data(#"{"id":"a","name":"Ahorro","kind":"bank","currency":"DOP","balance":"\#(balance)"}"#.utf8))
    var data = Dashboard()
    data.custody = try decoder.decode([CustodyRow].self, from: Data(custody.utf8))
    data.parties = try decoder.decode([Party].self, from: Data(parties.utf8))
    return HeldMoney(account: account, data: data)
  }

  func testBalanceAndOwnerAreSavedTogether() throws {
    var money = try draft()
    XCTAssertEqual(money.ownerID, HeldMoney.other)
    XCTAssertNil(money.arguments)
    money.balance = "50000"
    money.whole = true
    XCTAssertEqual(money.amount, "50000")
    XCTAssertNil(money.arguments, "it needs a name")
    money.name = "  La  clínica "
    XCTAssertEqual(money.own, 0)
    XCTAssertEqual(money.arguments?["party_name"], "La clínica")
    XCTAssertEqual(money.arguments?["actual_balance"].flatMap { Decimal(string: $0) }, 50000)
    money.balance = "60000"
    XCTAssertEqual(money.amount, "60000", "it follows the balance")
    money.amount = "45000"
    XCTAssertFalse(money.whole)
    XCTAssertEqual(money.own, 15000)
  }

  func testChangesOneOwnerAndKeepsTheRest() throws {
    let custody = """
      [{"party_id":"1","party_name":"Clínica","account_id":"a","account_name":"Ahorro","currency":"DOP","kind":"third_party","amount":"500"},
       {"party_id":"2","party_name":"Ana","account_id":"a","account_name":"Ahorro","currency":"DOP","kind":"third_party","amount":"200"},
       {"party_id":"2","party_name":"Ana","account_id":"b","account_name":"Otra","currency":"DOP","kind":"third_party","amount":"900"},
       {"party_id":null,"party_name":null,"account_id":"a","account_name":"Ahorro","currency":"DOP","kind":"pending","amount":"100"}]
      """
    var money = try draft(
      balance: "1000", custody: custody,
      parties: #"[{"id":"2","name":"Ana","active":true},{"id":"3","name":"Luis","active":true},{"id":"4","name":"Eva","active":false}]"#)
    XCTAssertEqual(money.owners.map(\.id), ["1", "2", "3"])
    XCTAssertEqual(money.amount, "500")
    XCTAssertNil(money.arguments, "nothing changed")
    XCTAssertEqual(money.own, 200)
    money.amount = "0"
    XCTAssertEqual(money.own, 700)
    XCTAssertEqual(money.arguments?["party_id"], "1")
    XCTAssertNil(money.arguments?["actual_balance"])
    money.amount = "750"
    XCTAssertEqual(money.unknown, 50)
    XCTAssertEqual(money.own, 0)
    money.amount = "801"
    XCTAssertNotNil(money.problem)
    XCTAssertNil(money.arguments)
    money.ownerID = "2"
    XCTAssertEqual(money.amount, "200")
    money.ownerID = "3"
    XCTAssertEqual(money.amount, "")
  }
}
