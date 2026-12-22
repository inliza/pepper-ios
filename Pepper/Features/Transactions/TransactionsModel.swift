import Observation

@MainActor @Observable
final class TransactionsModel {
    private let repository: any TransactionsRepository
    private(set) var expenses: [TransactionDTO] = []
    private(set) var failed = false

    init(repository: any TransactionsRepository) {
        self.repository = repository
    }

    func load() async {
        failed = false
        do { expenses = try await repository.expenses() }
        catch { failed = !Task.isCancelled }
    }
}
