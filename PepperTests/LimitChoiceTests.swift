import XCTest

@testable import Pepper

final class LimitChoiceTests: XCTestCase {
  private func budget(_ names: [String], currency: String = "DOP") throws -> MonthBudget {
    let rows = names.map {
      #"{"category_id":"\#($0)","category":"\#($0)","currency":"\#(currency)","limit":"5000.00","spent":"1000.00","remaining":"4000.00"}"#
    } + [#"{"category_id":"Regalos","category":"Regalos","currency":"DOP","limit":null,"spent":"10.00","remaining":null}"#]
    let zero = #"{"amount":"0","paid":"0"}"#
    return try JSONDecoder().decode(
      MonthBudget.self,
      from: Data(
        """
        {"month":"2026-12","currency":"DOP","estimated":false,"missing":[],"income":"0","items":[],
        "groups":{"fixed":\(zero),"debts":\(zero),"savings":\(zero),"daily":\(zero)},"categories":[\(rows.joined(separator: ","))]}
        """.utf8))
  }
  private func hint(_ concept: String?, _ merchant: String? = nil, in names: [String]? = nil) throws -> String? {
    let choice = LimitChoice(try budget(names ?? ["Despensa", "Gasolina", "Barbería", "Imprevistos"]), currency: "DOP")
    return choice.hint(concept: concept, merchant: merchant).map { $0.id + ($0.named ? "" : "?") }
  }

  func testAWholeNameDecides() throws {
    XCTAssertEqual(try hint("Gasolina"), "Gasolina")
    XCTAssertEqual(try hint("despensa del sábado"), "Despensa")
    XCTAssertEqual(try hint(nil, "GASOLINA EJEMPLO"), "Gasolina")
    // As the server does, the name in the merchant wins over a concept that names none.
    XCTAssertEqual(try hint("Regalo", "GASOLINA EJEMPLO"), "Gasolina")
    XCTAssertNil(try hint("Gasolina y barbería"))
  }

  func testWhatLooksAlikeIsOnlyAsked() throws {
    XCTAssertEqual(try hint("Supermercado"), "Despensa?")
    XCTAssertEqual(try hint("Colmado"), "Despensa?")
    XCTAssertEqual(try hint(nil, "Carrefour Ejemplo Centro"), "Despensa?")
    XCTAssertEqual(try hint("Corte", "Peluquería Ejemplo"), "Barbería?")
    // What the user wrote says it is something else.
    XCTAssertNil(try hint("Regalo", "Carrefour Ejemplo"))
    XCTAssertNil(try hint("Varios", "Comercio Ejemplo"))
    XCTAssertNil(try hint(nil, nil))
    // Two limits fit.
    XCTAssertNil(try hint("Colmado", in: ["Despensa", "Mercado"]))
  }

  func testSmallMistakesOfTheUser() throws {
    XCTAssertEqual(try hint("Supermecardo"), "Despensa?")
    XCTAssertEqual(try hint("Gasolna"), "Gasolina?")
    XCTAssertNil(try hint(nil, "GASOLNA"))
    XCTAssertNil(try hint("Casita"))
    XCTAssertEqual(LimitChoice.distance("mercado", "mecrado"), 1)
    XCTAssertEqual(LimitChoice.distance("abc", "abc"), 0)
    XCTAssertEqual(LimitChoice.distance("", "abc"), 3)
  }

  func testOnlyLimitsOfItsCurrency() throws {
    XCTAssertTrue(LimitChoice(try budget(["Gasolina"], currency: "USD"), currency: "DOP").limits.isEmpty)
    XCTAssertTrue(LimitChoice(nil, currency: "DOP").limits.isEmpty)
    let choice = LimitChoice(try budget(["Gasolina"]), currency: "DOP")
    XCTAssertEqual(choice.limits.map(\.category), ["Gasolina"])
    XCTAssertEqual(choice["Gasolina"]?.left, "quedan RD$4,000")
    XCTAssertNil(choice["Regalos"])
  }

  func testTheChoiceGoesWithTheAcceptance() throws {
    let alert = try JSONDecoder().decode(
      BankAlert.self,
      from: Data(
        """
        {"code":"A","bank":"BPD","version":1,"status":"pending","draft":{"kind":"expense","occurred_at":"2026-11-30T23:30:00-04:00"},
        "missing":[],"pending_matches":[],"possible_duplicates":[]}
        """.utf8))
    func changes(_ category: AlertChanges.Field, _ concept: AlertChanges.Field = .keep) throws -> NSDictionary? {
      let data = try JSONEncoder().encode(AlertReview.accept(alert, concept: concept, category: category))
      return (try JSONSerialization.jsonObject(with: data) as? [String: Any])?["changes"] as? NSDictionary
    }
    XCTAssertNil(try changes(.keep))
    XCTAssertEqual(try changes(.set("gas")), ["category_id": "gas"])
    XCTAssertEqual(try changes(.clear, .set("Café")), ["category_id": NSNull(), "concept": "Café"])
    XCTAssertTrue(alert.isOf("2026-11"))
    XCTAssertFalse(alert.isOf("2026-12"))
  }
}
