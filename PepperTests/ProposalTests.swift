import XCTest

@testable import Pepper

private func decodeProposal(
  _ op: String, _ payload: String, state: String = "completed", args: String = "{}"
) throws -> PottsDecision {
  let json = """
    {"proposal_id":"\(UUID())","state":"\(state)","operation":"\(op)","args":\(args),"result":\(payload)}
    """
  return try JSONDecoder().decode(PottsDecision.self, from: Data(json.utf8))
}
private actor EditAPI: PottsAPI {
  var messages = [String]()
  var ids = [UUID]()
  var reject = false
  func fail() { reject = true }
  func ask(_ message: String, in thread: UUID?) async throws -> PottsReply {
    messages.append(message)
    if reject { throw URLError(.timedOut) }
    let id = UUID()
    let json =
      message == "se llama Incierto"
      ? #"{"answer":"Revisa el nombre"}"#
      : """
      {"proposal_id":"\(id)","answer":"Texto que no se debe usar","proposal":{"proposal_id":"\(id)","state":"pending","operation":"create_account","args":{"name":"Ahorro casa","currency":"DOP","opening_balance":"300","kind":"bank"}}}
      """
    return try JSONDecoder().decode(PottsReply.self, from: Data(json.utf8))
  }
  func decide(_ id: UUID, confirm: Bool) async throws -> PottsDecision {
    ids.append(id)
    if reject { throw URLError(.timedOut) }
    return PottsDecision(proposal_id: id, state: "completed")
  }
}

final class ProposalTests: XCTestCase {
  func testSharesOfTheIncome() throws {
    let args = """
      {"starts_on":"2026-12-31","expenses":[{"description":"Diezmo","income_percent":"10"},{"description":"Ofrendas","income_percent":"5"}],"preview":{"month":"2026-12","income":[],"amounts":["200.00",null]}}
      """
    let rows = try decodeProposal("percent_expenses", "null", state: "pending", args: args).rows(data: nil)
    XCTAssertEqual(rows.map(\.label), ["Diezmo", "Ofrendas", "Primer pago", "Se calcula con"])
    XCTAssertEqual(rows[0].value, "10% · ≈ " + Amount(value: 200).text("DOP"))
    XCTAssertEqual(rows[1].value, "5%")
    let done = try decodeProposal("percent_expenses", #"[{"id":"x","amount":"0.00"}]"#, args: args)
    XCTAssertEqual(done.receipt(name: "Ana", data: nil)?.destination, .commitments)
  }

  func testNameChangeShowsWhatIsRemoved() throws {
    let json = """
      {"proposal_id":"\(UUID())","state":"proposed","operation":"edit_transaction","args":{"target_id":"\(UUID())","merchant":"Tienda Verde","description":null},"references":{"target_id":"Compra · DOP 90"}}
      """
    let change = try JSONDecoder().decode(PottsDecision.self, from: Data(json.utf8))
    XCTAssertEqual(
      change.rows(data: nil).map { $0.label + ": " + $0.value },
      ["Movimiento: Compra · DOP 90", "Comercio: Tienda Verde", "Concepto: Sin concepto"])
  }

  func testReceipts() throws {
    for (kind, text, button) in [
      ("bank", "Tu cuenta está creada.", "Ver cuenta"),
      ("cash", "Tu efectivo está agregado.", "Ver efectivo"),
      ("credit_card", "Tu tarjeta está agregada.", "Ver tarjeta"),
      ("loan", "Tu préstamo está agregado.", "Ver préstamo"),
    ] {
      let p = try decodeProposal(
        "create_account",
        """
        {"id":"a","name":"Actual","kind":"\(kind)","balances":[{"currency":"USD","opening_balance":"-300"},{"currency":"DOP","opening_balance":"50"}]}
        """, args: #"{"name":"Anterior","kind":"bank","currency":"DOP"}"#)
      let receipt = try XCTUnwrap(p.receipt(name: "Edwin Lizardo", data: nil))
      XCTAssertEqual(receipt.title, "Actual")
      XCTAssertEqual(receipt.message, "Listo, Edwin. " + text)
      XCTAssertEqual(receipt.button, button)
      XCTAssertEqual(receipt.destination, .account("a", "USD"))
      if kind == "credit_card" || kind == "loan" { XCTAssertEqual(receipt.amount, "US$300") }
      let accounts = try JSONDecoder().decode(
        [Wallet].self,
        from: Data(
          #"[{"id":"a","name":"Cuenta","kind":"bank","currency":"DOP"},{"id":"a","name":"Cuenta","kind":"bank","currency":"USD"}]"#
            .utf8))
      XCTAssertEqual(receipt.destination?.path(in: Dashboard(accounts: accounts)), ["aUSD"])
      XCTAssertEqual(receipt.destination?.path(in: Dashboard()), [])
    }
    for (kind, text) in [
      ("income", "Tu ingreso está registrado."), ("expense", "Tu gasto está registrado."),
      ("transfer", "Tu transferencia está registrada."),
      ("loan_payment", "Tu pago está registrado."), ("card_payment", "Tu pago está registrado."),
    ] {
      let p = try decodeProposal(
        "transaction",
        """
        {"kind":"\(kind)","id":"x","account_id":"a","amount":"850","currency":"DOP","description":"Real"}
        """)
      let r = p.receipt(name: "Edwin", data: nil)
      XCTAssertEqual(r?.message, "Listo, Edwin. " + text)
      XCTAssertEqual(r?.button, "Ver movimiento")
      XCTAssertEqual(
        r?.destination,
        kind == "income" ? .received : kind == "expense" ? .movements : .account("a", "DOP"))
      XCTAssertEqual(r?.title, "Real")
      XCTAssertEqual(p.receipt(name: "", data: nil)?.message, "Listo.")
    }
  }
  func testAdjustmentsAndFallback() throws {
    for op in ["reconcile_balance", "reconcile_card"] {
      let p = try decodeProposal(
        op,
        #"{"id":"change","actual_balance":"3000","actual_debt":"3000","previous_balance":"300","previous_debt":"300"}"#,
        args: #"{"account_id":"a","currency":"DOP"}"#)
      let r = p.receipt(name: "Edwin", data: nil)
      XCTAssertEqual(r?.amount, "RD$3,000")
      XCTAssertEqual(r?.destination, .account("a", "DOP"))
      XCTAssertEqual(r?.button, "Ver cuenta")
    }
    for op in ["create_commitment", "recurring_expense"] {
      let p = try decodeProposal(
        op, #"{"id":"x","amount":"850","currency":"DOP","description":"Luz"}"#)
      XCTAssertEqual(p.receipt(name: "Edwin", data: nil)?.button, "Ver pagos")
    }
    for op in ["unknown", "transaction", "create_account"] {
      let p = try decodeProposal(op, "{}")
      XCTAssertEqual(
        p.receipt(name: "Edwin Lizardo", data: nil)?.message,
        "Listo, Edwin. Los cambios están guardados.")
      XCTAssertNil(p.receipt(name: "Edwin", data: nil)?.button)
    }
  }
  func testMoneyOfOthersShowsBothChanges() throws {
    let p = try decodeProposal(
      "hold_funds", #"{"amount":"50000.00","actual_balance":"50000.00"}"#,
      args:
        #"{"account_id":"a","currency":"DOP","party_name":"Clínica","amount":"50000.00","previous_balance":"100.00","actual_balance":"50000.00","difference":"49900.00","third_party_funds":"50000.00","pending_classification":"0.00","personal_after":"0.00"}"#)
    XCTAssertEqual(
      p.rows(data: nil).map(\.id),
      ["amount", "account_id", "previous_balance", "actual_balance", "personal_after"])
    XCTAssertEqual(p.rows(data: nil).first?.label, "De Clínica")
    let receipt = p.receipt(name: "", data: nil)
    XCTAssertEqual(receipt?.title, "Clínica")
    XCTAssertEqual(receipt?.amount, "RD$50,000")
    XCTAssertEqual(receipt?.destination, .account("a", "DOP"))
  }
  func testPhrasesAndFields() throws {
    let day = try XCTUnwrap(PottsDecision.date("2020-12-20T12:00:00-04:00"))
    for (field, value, phrase) in [
      (PottsEdit.amount, "3000", "eran RD$3000.00"), (.currency, "DOP", "en pesos"),
      (.currency, "USD", "en dólares"), (.name, "Ahorro casa", "se llama Ahorro casa"),
      (.institution, "BHD", "De la entidad BHD"), (.digits, "4002", "termina en 4002"),
      (.date, "", "fue el 20/12/2020"),
    ] {
      XCTAssertEqual(field.phrase(value, currency: "DOP", date: day), phrase)
    }
    XCTAssertEqual(PottsEdit.amount.phrase("50", currency: "USD"), "eran US$50.00")
    for v in ["0", "-2", "3.456", ""] { XCTAssertNil(PottsEdit.amount.phrase(v, currency: "DOP")) }
    XCTAssertNil(PottsEdit.digits.phrase("123", currency: "DOP"))
    XCTAssertNil(PottsEdit.name.phrase(String(repeating: "a", count: 101), currency: "DOP"))
    XCTAssertNil(
      PottsEdit.date.phrase("", currency: "DOP", date: Date().addingTimeInterval(172800)))
    let cash = try decodeProposal(
      "create_account", "{}", state: "pending",
      args:
        #"{"kind":"cash","currency":"DOP","opening_balance":"300","name":"Caja","external_id":"hidden"}"#
    )
    XCTAssertEqual(cash.rows(data: nil).compactMap(\.edit), [.amount, .currency, .name])
    let loan = try decodeProposal(
      "transaction", "{}", state: "pending",
      args: #"{"kind":"loan_payment","currency":"DOP","amount":"400","destination_amount":"300"}"#)
    XCTAssertEqual(loan.rows(data: nil).compactMap(\.edit), [.currency, .date])
  }
  @MainActor func testEditAndConfirm() async throws {
    let api = EditAPI()
    let chat = PottsChat()
    let p = try decodeProposal(
      "create_account", "{}", state: "pending",
      args: #"{"kind":"bank","name":"Vieja","opening_balance":"300","currency":"DOP"}"#)
    chat.turns = [.init(message: "Crea", proposal: p)]
    chat.thread = UUID()
    _ = await chat.correct(p.proposal_id, field: .amount, value: "0", date: Date(), api: api)
    let empty = await api.messages
    XCTAssertTrue(empty.isEmpty)
    _ = await chat.correct(p.proposal_id, field: .name, value: "Incierto", date: Date(), api: api)
    XCTAssertEqual(chat.turns.last?.notice, "Revisa el nombre")
    XCTAssertEqual(chat.turns.last?.proposal?.proposal_id, p.proposal_id)
    _ = await chat.correct(
      p.proposal_id, field: .name, value: "Ahorro casa", date: Date(), api: api)
    XCTAssertEqual(chat.turns.count, 1)
    XCTAssertEqual(chat.turns.last?.changed, .name)
    let next = try XCTUnwrap(chat.turns.last?.proposal)
    XCTAssertNotEqual(next.proposal_id, p.proposal_id)
    XCTAssertEqual(next.args?.str("opening_balance"), "300")
    for id in [p.proposal_id, next.proposal_id, next.proposal_id] {
      _ = await chat.decide(id, confirm: true, api: api)
    }
    let ids = await api.ids
    XCTAssertEqual(ids, [next.proposal_id])
  }
  @MainActor func testExpiryAndFailedConfirmation() async throws {
    var p = PottsDecision(proposal_id: UUID(), state: "pending")
    p.expires_at = "2020-01-01T00:00:00.000Z"
    let api = EditAPI()
    let chat = PottsChat()
    chat.turns = [.init(message: "Crea", proposal: p)]
    _ = await chat.decide(p.proposal_id, confirm: true, api: api)
    let ids = await api.ids
    XCTAssertTrue(ids.isEmpty)
    chat.turns[0].proposal?.expires_at = nil
    await api.fail()
    _ = await chat.decide(p.proposal_id, confirm: true, api: api)
    XCTAssertNil(chat.turns.last?.proposal?.receipt(name: "Edwin", data: nil))
    XCTAssertNotNil(chat.error)
  }
}

extension ProposalTests {
  @MainActor func testAllCorrectionsStayInThread() async throws {
    let api = EditAPI()
    let chat = PottsChat()
    let day = try XCTUnwrap(PottsDecision.date("2020-12-20T12:00:00-04:00"))
    chat.thread = UUID()
    let bank = try decodeProposal(
      "create_account", "{}", state: "pending",
      args: #"{"kind":"bank","name":"Casa","opening_balance":"300","currency":"DOP"}"#)
    let expense = try decodeProposal(
      "transaction", "{}", state: "pending",
      args: #"{"kind":"expense","amount":"200","currency":"USD"}"#)
    await api.fail()
    for (field, value, p) in [
      (PottsEdit.amount, "3000", bank), (.currency, "USD", bank), (.name, "Ahorro casa", bank),
      (.institution, "BHD", bank), (.digits, "4002", bank), (.date, "", expense),
      (.amount, "50", expense),
    ] {
      chat.turns = [.init(message: "Original", proposal: p)]
      _ = await chat.correct(p.proposal_id, field: field, value: value, date: day, api: api)
      XCTAssertEqual(chat.turns.first?.proposal?.args, p.args)
      XCTAssertEqual(chat.turns.count, 1)
      XCTAssertNotNil(chat.turns.first?.notice)
    }
    let calls = await api.messages
    XCTAssertEqual(
      calls,
      [
        "eran RD$3000.00", "en dólares", "se llama Ahorro casa", "De la entidad BHD",
        "termina en 4002", "fue el 20/12/2020", "eran US$50.00",
      ])
    chat.turns.append(.init(message: "Nuevo mensaje"))
    _ = await chat.correct(expense.proposal_id, field: .amount, value: "100", date: day, api: api)
    let after = await api.messages
    XCTAssertEqual(after, calls)
  }
}
