import XCTest

@testable import Pepper

private actor ChatStub: PottsAPI {
  let id = UUID()
  var requests: [UUID?] = []
  var decisions: [Bool] = []
  func ask(_ message: String, in thread: UUID?) async throws -> PottsReply {
    requests.append(thread)
    if message == "Me regalaron 10k" {
      let response = """
        {"conversation_id":"\(id)","answer":"¿En qué cuenta?","account_choices":[{"name":"APAP","id":"a","kind":"bank","currency":"DOP","last_four_digits":"5606"}]}
        """
      return try JSONDecoder().decode(PottsReply.self, from: Data(response.utf8))
    }
    if message == "fallo" { throw URLError(.timedOut) }
    let json = """
      {"conversation_id":"\(id)","answer":"Propuesta de gasto","proposal_id":"\(id)","proposal":{"proposal_id":"\(id)","state":"pending"}}
      """
    return try JSONDecoder().decode(PottsReply.self, from: Data(json.utf8))
  }
  func decide(_ id: UUID, confirm: Bool) async throws -> PottsDecision {
    decisions.append(confirm)
    return PottsDecision(proposal_id: id, state: confirm ? "completed" : "cancelled")
  }
}
@MainActor final class PottsTests: XCTestCase {
  func testCoinHopsTwiceAndRests() {
    XCTAssertEqual(PepperBeat.height(at: 0), 0, accuracy: 0.001)
    XCTAssertEqual(PepperBeat.height(at: 0.2), 1, accuracy: 0.001)
    XCTAssertEqual(PepperBeat.height(at: 0.4), 0, accuracy: 0.001)
    XCTAssertEqual(PepperBeat.height(at: 0.57), 0.6, accuracy: 0.001)
    XCTAssertEqual(PepperBeat.height(at: 0.9), 0)
    XCTAssertEqual(PepperBeat.height(at: 3.2), 1, accuracy: 0.001)
  }

  func testConversationAndConfirmation() async {
    let chat = PottsChat()
    let api = ChatStub()
    chat.draft = "Gasto"
    await chat.send(api)
    chat.draft = "¿Y ayer?"
    await chat.send(api)
    let ids = await api.requests
    XCTAssertEqual(ids, [nil, api.id])
    let before = await api.decisions
    XCTAssertTrue(before.isEmpty)
    let success = await chat.decide(api.id, confirm: true, api: api)
    XCTAssertTrue(success)
    _ = await chat.decide(api.id, confirm: true, api: api)
    let after = await api.decisions
    XCTAssertEqual(after, [true])
    chat.reset()
    XCTAssertNil(chat.thread)
    XCTAssertTrue(chat.turns.isEmpty)
  }
  func testCancelAndTimeout() async {
    let chat = PottsChat()
    let api = ChatStub()
    chat.draft = "Registrar pago"
    await chat.send(api)
    _ = await chat.decide(api.id, confirm: false, api: api)
    XCTAssertEqual(chat.turns.last?.proposal?.state, "cancelled")
    chat.draft = "fallo"
    await chat.send(api)
    XCTAssertEqual(chat.draft, "fallo")
    XCTAssertNotNil(chat.error)
    XCTAssertEqual(chat.turns.count, 1)
    chat.draft = String(repeating: "x", count: 1001)
    XCTAssertFalse(chat.canSend)
  }
  func testReopenedConversationKeepsWhatIsPending() async throws {
    let api = ChatStub()
    let json = """
      [{"message":"Gasto","answer":"Propuesta","proposal":{"proposal_id":"\(api.id)","state":"pending"}},
      {"message":"Hola","answer":"¡Hola!"}]
      """
    let chat = PottsChat()
    chat.draft = "algo"
    let thread = UUID()
    chat.resume(thread, try JSONDecoder().decode([PottsTurn].self, from: Data(json.utf8)))
    XCTAssertEqual(chat.thread, thread)
    XCTAssertEqual(chat.draft, "")
    XCTAssertEqual(chat.turns.map { $0.proposal?.available }, [true, nil])
    // Written again, only the newest message shows it.
    chat.draft = "Gasto"
    await chat.send(api)
    XCTAssertEqual(chat.turns.map { $0.proposal?.available }, [nil, nil, true])
    XCTAssertEqual(chat.turns.first?.answer, "Propuesta")
    let saved = await chat.decide(api.id, confirm: true, api: api)
    XCTAssertTrue(saved)
  }
  func testCardShowsDebt() throws {
    let json =
      #"{"answer":"Saldos","action":"accounts","data":[{"id":"1","name":"Visa","kind":"credit_card","currency":"DOP","balance":"41000","credit_limit":"50000"}]}"#
    let result = try JSONDecoder().decode(PottsReply.self, from: Data(json.utf8))
    XCTAssertTrue(result.details.first?.contains("Debes") == true)
    XCTAssertEqual(result.details.first, "Visa · Debes " + Amount(value: 9000).text("DOP"))
  }

  func testGiftCombinesAccountAndCurrency() async throws {
    let api = ChatStub()
    let chat = PottsChat()
    chat.draft = "Me regalaron 10k"
    await chat.send(api)
    XCTAssertEqual(chat.turns.last?.choices.first?.name, "APAP")
    let before = await api.requests
    XCTAssertEqual(before.count, 1)
    let wallet = try XCTUnwrap(chat.turns.last?.choices.first)
    await chat.send(api, selected: wallet)
    let after = await api.requests
    XCTAssertEqual(after, [nil, api.id])
    XCTAssertEqual(chat.turns.last?.message, "APAP · 5606 · DOP")
    XCTAssertEqual(chat.turns.last?.proposal?.state, "pending")
  }
}
