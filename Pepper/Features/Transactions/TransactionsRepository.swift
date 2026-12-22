protocol TransactionsRepository: Sendable {
    func expenses() async throws -> [TransactionDTO]
}

struct DemoTransactionsRepository: TransactionsRepository {
    func expenses() async throws -> [TransactionDTO] {
        [
            .init(id: "1", title: "Almuerzo", expense: Money(amount: 850, currency: .DOP)),
            .init(id: "2", title: "Electricidad", expense: Money(amount: 1200, currency: .DOP))
        ]
    }
}
