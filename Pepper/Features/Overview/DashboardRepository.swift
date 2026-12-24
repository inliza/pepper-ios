import Foundation
import Observation

struct DashboardRepository: Sendable {
  let api: APIClient
  func read<T: Decodable & Sendable>(_ path: String, body: [String: String]? = nil) async throws
    -> T
  {
    let token = try await PepperSession.shared.bearer()
    let data = try await api.finance(path, bearer: token, body: body)
    return try JSONDecoder().decode(T.self, from: data)
  }

  func dashboard() async throws -> Dashboard {
    async let schedules: Schedules = read("schedules")
    async let catalog: BankCatalog = read("accounts/catalogs")
    async let positions: [Position] = read("overview")
    async let consolidated: Consolidated? = try? read("overview/consolidated")
    async let budget: MonthBudget? = try? monthBudget()
    async let accounts: [Wallet] = read("accounts")
    async let payments: [Payment] = read("overview/commitments")
    async let projections: [Projection] = read("planning/evolution")
    async let alerts: Alerts? = try? read("inbox/list", body: ["status": "pending"])
    let first = String(ProductDraft.day(Date()).prefix(7)) + "-01T00:00:00-04:00"
    async let custody: [CustodyRow]? = try? read("custody/balances")
    async let parties: [Party]? = try? read("custody/parties")
    async let activity: [Movement]? = try? read("transactions")
    async let month: [Movement]? = try? history("from=" + first)
    async let income: [Movement]? = try? read("transactions?kind=income")
    async let expenses: [Movement]? = try? read("transactions?kind=expense")
    return try await Dashboard(
      positions: positions, consolidated: consolidated, budget: budget, projections: projections,
      payments: payments, accounts: accounts,
      alerts: alerts, loans: schedules.loans, banks: catalog.institutions, custody: custody,
      parties: parties,
      activity: activity, monthActivity: month,
      received: income.map { Movement.personal($0, kind: "income") },
      expenses: expenses.map { Movement.personal($0, kind: "expense") })
  }

  func save(_ path: String, body: [String: String], method: String = "POST") async throws {
    let token = try await PepperSession.shared.bearer()
    _ = try await api.finance(path, bearer: token, body: body, method: method)
  }
}

@MainActor @Observable
final class DashboardModel {
  let repository: DashboardRepository
  var data: Dashboard?
  private var needsReload = false
  private var waiters = [CheckedContinuation<Void, Never>]()
  var revision = 0
  var loading = false
  var error: String?
  var currency = "DOP"
  init(repository: DashboardRepository) { self.repository = repository }

  func reload() async {
    #if DEBUG && targetEnvironment(simulator)
      if ProcessInfo.processInfo.arguments.contains("-PepperDemoUITest") {
        let json = ProcessInfo.processInfo.environment["PEPPER_TEST_CATALOG"] ?? "[]"
        let banks = try? JSONDecoder().decode([BankCatalog.Bank].self, from: Data(json.utf8))
        let accounts = ProcessInfo.processInfo.environment["PEPPER_TEST_ACCOUNTS"] ?? "[]"
        let expenseJSON = ProcessInfo.processInfo.environment["PEPPER_TEST_EXPENSES"] ?? "[]"
        let expenses = (try? JSONDecoder().decode([Movement].self, from: Data(expenseJSON.utf8))) ?? []
        let positionJSON = ProcessInfo.processInfo.environment["PEPPER_TEST_HOME_POSITIONS"] ?? "[]"
        let positions = (try? JSONDecoder().decode([Position].self, from: Data(positionJSON.utf8))) ?? []
        let paymentsJSON = ProcessInfo.processInfo.environment["PEPPER_TEST_PAYMENTS"] ?? "[]"
        let payments = (try? JSONDecoder().decode([Payment].self, from: Data(paymentsJSON.utf8))) ?? []
        let alerts = await DemoInbox.shared.alerts("pending")
        data = Dashboard(
          positions: positions,
          consolidated: positions.count > 1 ? DemoRate.consolidated(positions) : nil,
          budget: DemoBudget.current,
          payments: payments,
          accounts: (try? JSONDecoder().decode([Wallet].self, from: Data(accounts.utf8))) ?? [],
          alerts: alerts, banks: banks ?? [], custody: [], activity: expenses, monthActivity: expenses, received: [],
          expenses: Movement.personal(expenses, kind: "expense"))
        return
      }
    #endif
    if loading {
      needsReload = true
      await withCheckedContinuation { waiters.append($0) }
      return
    }
    loading = true
    defer {
      loading = false
      if needsReload {
        needsReload = false
        Task { await reload() }
      } else {
        let pending = waiters
        waiters = []
        for waiter in pending { waiter.resume() }
      }
    }
    do {
      let next = try await repository.dashboard()
      if !next.currencies.contains(currency) { currency = next.currencies.first ?? "DOP" }
      data = next
      revision += 1
      error = nil
    } catch APIClient.APIError.unauthorized {
      data = nil
      error = "Tu sesión venció. Cierra sesión y vuelve a entrar."
    } catch {
      if !Task.isCancelled {
        self.error = "No pudimos actualizar tus datos. Revisa la conexión e inténtalo de nuevo."
      }
    }
  }
}

extension DashboardRepository: AccountWriter {
  private struct Created: Decodable { let id: String }
  private func post<T: Encodable & Sendable>(_ path: String, _ body: T) async throws -> Data {
    let token = try await PepperSession.shared.bearer()
    return try await api.financeData(
      path, bearer: token, payload: JSONEncoder().encode(body), method: "POST")
  }
  func createAccount(_ body: AccountBody) async throws -> String {
    let data = try await post("accounts", body)
    return try JSONDecoder().decode(Created.self, from: data).id
  }
  func createSchedule(_ body: LoanBody) async throws {
    _ = try await post("schedules/loans", body)
  }
}
