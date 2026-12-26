import SwiftUI

struct PostedTransaction: Decodable, Sendable {
  let id: String
  let created_at: String

  var undoUntil: Date {
    (PottsDecision.date(created_at) ?? .distantPast).addingTimeInterval(5 * 60)
  }
}

protocol TransactionUndoWriter: Sendable {
  func undoTransaction(_ id: String) async throws
}

extension DashboardRepository: TransactionUndoWriter {
  func recordTransaction(
    _ fields: [String: String], settleRemaining: Bool = false
  ) async throws -> PostedTransaction {
    #if DEBUG && targetEnvironment(simulator)
      if ProcessInfo.processInfo.arguments.contains("-PepperDemoUITest"),
        let json = ProcessInfo.processInfo.environment["PEPPER_TEST_TRANSACTION"]
      {
        return try JSONDecoder().decode(PostedTransaction.self, from: Data(json.utf8))
      }
    #endif
    var body: [String: Any] = fields
    if settleRemaining { body["settle_remaining"] = true }
    let payload = try JSONSerialization.data(withJSONObject: body)
    let token = try await PepperSession.shared.bearer()
    let data = try await api.financeData("transactions", bearer: token, payload: payload, method: "POST")
    return try JSONDecoder().decode(PostedTransaction.self, from: data)
  }

  func undoTransaction(_ id: String) async throws {
    try await save("transactions/" + id + "/undo", body: [:])
  }
}

@MainActor @Observable
final class TransactionUndo {
  private(set) var transaction: PostedTransaction?
  private(set) var message: String?
  private(set) var error: String?
  private(set) var saving = false
  /// Tells one confirmation from the next, so Popps winks at each.
  private(set) var count = 0

  func present(_ message: String, for transaction: PostedTransaction?) {
    self.message = message
    self.transaction = transaction
    count += 1
    error = nil
  }

  func undo(using repository: any TransactionUndoWriter) async -> Bool {
    guard let transaction, !saving, transaction.undoUntil > .now else { return false }
    saving = true
    error = nil
    defer { saving = false }
    do {
      try await repository.undoTransaction(transaction.id)
      if self.transaction?.id == transaction.id { present("Movimiento deshecho.", for: nil) }
      return true
    } catch APIClient.APIError.conflict {
      if self.transaction?.id == transaction.id {
        error = "Este movimiento ya no se puede deshacer."
        self.transaction = nil
      }
    } catch {
      if self.transaction?.id == transaction.id {
        self.error = "No se pudo deshacer. Revisa la conexión e inténtalo de nuevo."
      }
    }
    return false
  }
}

struct TransactionUndoBanner: View {
  let undo: TransactionUndo
  let action: () -> Void

  var body: some View {
    if let message = undo.message {
      VStack(alignment: .leading, spacing: 8) {
        HStack {
          PoppsWink(size: 34).id(undo.count).frame(width: 40, height: 40)
            .background(Color.pepperHomeSurface, in: Circle())
          Text(message).font(.subheadline.weight(.semibold))
          Spacer(minLength: 4)
          if let transaction = undo.transaction {
            TimelineView(.explicit([.now, transaction.undoUntil])) { context in
              if context.date < transaction.undoUntil {
                Button("Deshacer", action: action)
                  .font(.subheadline.bold()).underline()
                  .frame(minHeight: 44)
                  .disabled(undo.saving)
              }
            }
          }
        }
        if let error = undo.error { Text(error).font(.footnote) }
      }
      .padding(.horizontal, 14).padding(.vertical, 4)
      .frame(minHeight: 50).foregroundStyle(.white)
      .background(Color.pepperGreen, in: RoundedRectangle(cornerRadius: 18))
    }
  }
}
