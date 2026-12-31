import XCTest

@testable import Pepper

private actor UndoWriter: TransactionUndoWriter {
  private(set) var reversed: [String] = []
  var failure: APIClient.APIError?

  init(failure: APIClient.APIError? = nil) { self.failure = failure }

  func undoTransaction(_ id: String) async throws {
    if let failure { throw failure }
    reversed.append(id)
  }
}

@MainActor
final class TransactionUndoTests: XCTestCase {
  func testSuccessOnlyReversesTheDisplayedTransaction() async {
    let writer = UndoWriter()
    let undo = TransactionUndo()
    undo.present("Pago registrado.", for: PostedTransaction(id: "payment", created_at: Date().ISO8601Format()))
    let result = await undo.undo(using: writer)
    XCTAssertTrue(result)
    XCTAssertNil(undo.transaction)
    XCTAssertEqual(undo.message, "Movimiento deshecho.")
    let repeated = await undo.undo(using: writer)
    XCTAssertFalse(repeated)
    let reversed = await writer.reversed
    XCTAssertEqual(reversed, ["payment"])
  }

  func testExpiredAndBlockedTransactionsCannotBeRetried() async {
    let writer = UndoWriter(failure: .conflict)
    let undo = TransactionUndo()
    undo.present("Cobro registrado.", for: PostedTransaction(id: "expired",
      created_at: Date().addingTimeInterval(-301).ISO8601Format()))
    let expired = await undo.undo(using: writer)
    XCTAssertFalse(expired)
    undo.present("Cobro registrado.", for: PostedTransaction(id: "blocked", created_at: Date().ISO8601Format()))
    let blocked = await undo.undo(using: writer)
    XCTAssertFalse(blocked)
    XCTAssertNil(undo.transaction)
    XCTAssertEqual(undo.error, "Este movimiento ya no se puede deshacer.")
  }

  func testLeavesOnItsOwn() async throws {
    let undo = TransactionUndo(stay: .milliseconds(80), stayWithUndo: .milliseconds(600))
    undo.present("Gasto registrado.", for: nil)
    XCTAssertEqual(undo.message, "Gasto registrado.")
    try await Task.sleep(for: .milliseconds(300))
    XCTAssertNil(undo.message)
    // With «Deshacer» there is more time.
    let payment = PostedTransaction(id: "payment", created_at: Date().ISO8601Format())
    undo.present("Pago registrado.", for: payment)
    try await Task.sleep(for: .milliseconds(200))
    XCTAssertEqual(undo.transaction?.id, "payment")
    try await Task.sleep(for: .milliseconds(800))
    XCTAssertNil(undo.message)
    XCTAssertNil(undo.transaction)
  }

  func testANewNoticeStartsAgainAndCanBeDismissed() async throws {
    let undo = TransactionUndo(stay: .milliseconds(400), stayWithUndo: .milliseconds(400))
    undo.present("Uno", for: nil)
    try await Task.sleep(for: .milliseconds(250))
    undo.present("Dos", for: nil)
    try await Task.sleep(for: .milliseconds(250))
    XCTAssertEqual(undo.message, "Dos")
    undo.dismiss()
    XCTAssertNil(undo.message)
  }

  func testAFailureStaysToBeRead() async throws {
    let undo = TransactionUndo(stay: .milliseconds(50), stayWithUndo: .milliseconds(600))
    undo.present("Pago registrado.", for: PostedTransaction(id: "blocked", created_at: Date().ISO8601Format()))
    _ = await undo.undo(using: UndoWriter(failure: .conflict))
    try await Task.sleep(for: .milliseconds(200))
    XCTAssertNotNil(undo.error)
    try await Task.sleep(for: .milliseconds(800))
    XCTAssertNil(undo.message)
    XCTAssertNil(undo.error)
  }
}
