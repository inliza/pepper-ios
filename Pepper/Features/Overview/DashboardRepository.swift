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
    async let cardPlan: CardPlan? = try? cardPlan()
    async let accounts: [Wallet] = read("accounts")
    async let payments: [Payment] = read("overview/commitments")
    async let projections: [Projection] = read("planning/evolution")
    async let alerts: Alerts? = try? read("inbox/list", body: ["status": "pending"])
    async let notifications: Notifications? = try? read("notifications")
    let first = String(ProductDraft.day(Date()).prefix(7)) + "-01T00:00:00-04:00"
    async let custody: [CustodyRow]? = try? read("custody/balances")
    async let parties: [Party]? = try? read("custody/parties")
    async let activity: [Movement]? = try? read("transactions")
    async let month: [Movement]? = try? history("from=" + first)
    async let income: [Movement]? = try? read("transactions?kind=income")
    async let expenses: [Movement]? = try? read("transactions?kind=expense")
    return try await Dashboard(
      positions: positions, consolidated: consolidated, budget: budget, cardPlan: cardPlan,
      projections: projections,
      payments: payments, accounts: accounts,
      alerts: alerts, notifications: notifications, loans: schedules.loans, cards: schedules.cards ?? [], banks: catalog.institutions, custody: custody,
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
  /// The expense being written by hand. Replaced each time its sheet opens.
  var expenseForm = ExpenseForm()
  var loading = false
  var error: String?
  var currency = "DOP"
  /// Up to when the notifications were seen in this session.
  var notificationsSeen: Date?
  private static let unreachable = "No pudimos actualizar tus datos. Revisa la conexión e inténtalo de nuevo."
  init(repository: DashboardRepository) { self.repository = repository }

  /// Reads the data without showing it yet, or nil when it cannot be read.
  func peek() async -> Dashboard? {
    #if DEBUG && targetEnvironment(simulator)
      if let demo = await demo() { return demo }
    #endif
    return try? await repository.dashboard()
  }

  /// Shows what `peek` read.
  func show(_ next: Dashboard) {
    apply(next)
    // What is being read may be older than this.
    if loading { needsReload = true }
  }

  private func apply(_ next: Dashboard) {
    if !next.currencies.contains(currency) { currency = next.currencies.first ?? "DOP" }
    data = next
    revision += 1
    error = nil
  }

  #if DEBUG && targetEnvironment(simulator)
    private func demo() async -> Dashboard? {
      if ProcessInfo.processInfo.arguments.contains("-PepperDemoUITest") {
        let json = ProcessInfo.processInfo.environment["PEPPER_TEST_CATALOG"] ?? "[]"
        let banks = try? JSONDecoder().decode([BankCatalog.Bank].self, from: Data(json.utf8))
        let expenses = DemoMovements.all
        let positionJSON = ProcessInfo.processInfo.environment["PEPPER_TEST_HOME_POSITIONS"] ?? "[]"
        let positions = (try? JSONDecoder().decode([Position].self, from: Data(positionJSON.utf8))) ?? []
        let paymentsJSON = ProcessInfo.processInfo.environment["PEPPER_TEST_PAYMENTS"] ?? "[]"
        let payments = (try? JSONDecoder().decode([Payment].self, from: Data(paymentsJSON.utf8))) ?? []
        let alerts = await DemoInbox.shared.alerts("pending")
        return Dashboard(
          positions: positions,
          consolidated: positions.count > 1 ? DemoRate.consolidated(positions) : nil,
          budget: DemoBudget.current, cardPlan: DemoCardPlan.read(nil, nil),
          payments: payments,
          accounts: DemoProducts.wallets,
          alerts: alerts, notifications: DemoNotifications.current, loans: DemoProducts.loans, cards: DemoProducts.dates, banks: banks ?? [], custody: DemoProducts.custody, activity: expenses, monthActivity: expenses, received: [],
          expenses: Movement.personal(expenses, kind: "expense"))
      }
      return nil
    }
  #endif

  func reload() async {
    #if DEBUG && targetEnvironment(simulator)
      if let demo = await demo() {
        // Every second reading fails, so that a test can tell that there was one.
        if data != nil, ProcessInfo.processInfo.environment["PEPPER_TEST_UNSTEADY"] != nil {
          error = error == nil ? Self.unreachable : nil
        }
        data = demo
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
      apply(try await repository.dashboard())
    } catch APIClient.APIError.unauthorized {
      data = nil
      error = "Tu sesión venció. Cierra sesión y vuelve a entrar."
    } catch {
      if !Task.isCancelled {
        self.error = Self.unreachable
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
