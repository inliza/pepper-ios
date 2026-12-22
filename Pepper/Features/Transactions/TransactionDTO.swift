struct TransactionDTO: Identifiable, Sendable {
    let id: String
    let title: String
    let expense: Money
}
