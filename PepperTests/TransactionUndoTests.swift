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
}
