import XCTest

@testable import Pepper

private actor Writer: PartyWriter {
  private(set) var names: [String] = []
  let failure: (any Error)?
  init(_ failure: (any Error)? = nil) { self.failure = failure }
  func createParty(_ name: String) async throws -> Party {
    names.append(name)
    if let failure { throw failure }
    return Party(id: "1", name: name, active: true)
  }
}

@MainActor
final class PartyTests: XCTestCase {
  func testNameIsRequiredAndCleaned() async {
    let api = Writer()
    let draft = PartyDraft()
    for text in ["", "   ", String(repeating: "a", count: 101)] {
      draft.name = text
      XCTAssertNil(draft.valid)
      let saved = await draft.save(to: api)
      XCTAssertNil(saved)
    }
    draft.name = "  Consultorio   de Lourdes "
    let saved = await draft.save(to: api)
    XCTAssertEqual(saved?.name, "Consultorio de Lourdes")
    let names = await api.names
    XCTAssertEqual(names, ["Consultorio de Lourdes"])
  }

  func testFailuresKeepTheNameAndNeverConfirm() async {
    for (error, text) in [
      (APIClient.APIError.conflict as any Error, "Ya tienes un tercero con ese nombre."),
      (URLError(.notConnectedToInternet), "No pudimos guardarlo."),
    ] {
      let draft = PartyDraft()
      draft.name = "Consultorio"
      let saved = await draft.save(to: Writer(error))
      XCTAssertNil(saved)
      XCTAssertEqual(draft.name, "Consultorio")
      XCTAssertTrue(draft.message?.hasPrefix(text) == true)
      XCTAssertFalse(draft.saving)
      draft.name = "Otro"
      XCTAssertNil(draft.message)
    }
  }

  func testBalancesGroupByPartyCurrencyAndAccount() throws {
    let rows = try JSONDecoder().decode(
      [CustodyRow].self,
      from: Data(
        """
        [
          {"party_id":"1","account_id":"a","account_name":"BHD","currency":"DOP","kind":"third_party","amount":"30.10"},
          {"party_id":"1","account_id":"a","account_name":"BHD","currency":"DOP","kind":"third_party","amount":"20.20"},
          {"party_id":"1","account_id":"b","account_name":"BHD","currency":"DOP","kind":"third_party","amount":"10.00"},
          {"party_id":"1","account_id":"a","account_name":"BHD","currency":"USD","kind":"third_party","amount":"5.00"},
          {"party_id":"2","account_id":"a","account_name":"BHD","currency":"DOP","kind":"third_party","amount":"0.00"},
          {"party_id":null,"account_id":"a","account_name":"BHD","currency":"DOP","kind":"pending","amount":"10.00"}
        ]
        """.utf8))
    let parties = [
      Party(id: "1", name: "Consultorio", active: true),
      Party(id: "2", name: "Lourdes", active: true),
      Party(id: "3", name: "Antiguo", active: false),
    ]
    let groups = Dashboard(custody: rows, parties: parties).partyMoneyGroups
    XCTAssertEqual(groups.map(\.name), ["Consultorio", "Lourdes", "Por identificar"])
    let balances = try XCTUnwrap(groups.first).balances
    XCTAssertEqual(balances.map(\.id.account), ["a", "b", "a"])
    XCTAssertEqual(balances.map(\.id.currency), ["DOP", "DOP", "USD"])
    XCTAssertEqual(balances.map(\.amount.value), [Decimal(string: "50.30")!, 10, 5])
    XCTAssertTrue(try XCTUnwrap(groups.first { $0.id == .party("2") }).balances.isEmpty)
    XCTAssertEqual(groups.first { $0.id == .unidentified }?.balances.first?.amount.value, 10)
  }
}
