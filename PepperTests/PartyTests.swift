import XCTest

@testable import Pepper

private actor Writer: PartyWriter {
  private(set) var names: [String] = []
  let failure: (any Error)?
  init(_ failure: (any Error)? = nil) { self.failure = failure }
  func createParty(_ name: String) async throws {
    names.append(name)
    if let failure { throw failure }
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
    XCTAssertEqual(saved, "Consultorio de Lourdes")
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

  func testOnlyActivePartiesWithoutMoneyAreIdle() throws {
    let rows = try JSONDecoder().decode(
      [CustodyRow].self,
      from: Data(
        """
        [{"party_id":"1","party_name":"Consultorio","account_name":"BHD","currency":"DOP","kind":"third_party","amount":"5000.00"},
        {"party_id":null,"party_name":null,"account_name":"BHD","currency":"DOP","kind":"pending","amount":"10.00"}]
        """.utf8))
    let parties = [
      Party(id: "1", name: "Consultorio", active: true),
      Party(id: "2", name: "Lourdes", active: true),
      Party(id: "3", name: "Antiguo", active: false),
    ]
    XCTAssertEqual(Dashboard(custody: rows, parties: parties).idleParties.map(\.name), ["Lourdes"])
    XCTAssertEqual(Dashboard(custody: rows).idleParties.count, 0)
  }
}
