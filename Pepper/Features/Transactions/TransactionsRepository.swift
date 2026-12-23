protocol TransactionsRepository: Sendable {
  func expenses() async throws -> [TransactionDTO]
}

extension DashboardRepository: TransactionsRepository {
  func expenses() async throws -> [TransactionDTO] {
    try await movements(all: false)
  }
  func movements(all: Bool) async throws -> [TransactionDTO] {
    let rows: [Movement] = try await read(all ? "transactions" : "transactions?kind=expense")
    return try rows.map { row in
      guard let code = Money.Currency(rawValue: row.currency) else {
        throw APIClient.APIError.invalidResponse
      }
      return TransactionDTO(
        id: row.id,
        title: all
          ? (PottsKind.transactions[row.kind]?.label ?? "Movimiento") + " · " + row.description
          : row.description,
        expense: Money(
          amount: (all ? row.amount : row.personal_amount ?? row.amount).value, currency: code))
    }
  }
}

struct AllMovements: TransactionsRepository {
  let repository: DashboardRepository
  func expenses() async throws -> [TransactionDTO] { try await repository.movements(all: true) }
}
