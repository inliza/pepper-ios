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
