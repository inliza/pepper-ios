import XCTest
@testable import Pepper

final class PepperTests: XCTestCase {
    func testCurrency() {
        XCTAssertEqual(Money(amount: 1200, currency: .DOP).formatted, "RD$1,200")
        XCTAssertEqual(Money(amount: 633.33, currency: .USD).formatted, "US$633.33")
    }

    @MainActor func testReloadDoesNotDuplicateExpenses() async {
        let model = TransactionsModel(repository: DemoTransactionsRepository())
        await model.load()
        await model.load()
        XCTAssertEqual(model.expenses.count, 2)
        XCTAssertFalse(model.failed)
    }
}

private struct DemoTransactionsRepository: TransactionsRepository {
    func expenses() async throws -> [TransactionDTO] {
        [
            .init(id: "1", title: "Almuerzo", expense: Money(amount: 850, currency: .DOP)),
            .init(id: "2", title: "Electricidad", expense: Money(amount: 1200, currency: .DOP))
        ]
    }
}
