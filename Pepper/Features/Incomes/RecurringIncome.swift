import Foundation
import Observation

struct RecurringIncome: Decodable, Identifiable, Sendable {
  let id, description: String
  let amount: Amount
  let currency, frequency: String
  let pay_day: Int?
  let weekday: Int?
  let effective_on: String?
  let second_day: Int?
  let starts_on: String
  let ends_on, stopped_on: String?
  var account_id, account_name: String?

  init?(fields a: PottsFields, accountName: String?) {
    guard let title = a.str("description"), let value = a.number("amount"),
      let code = a.str("currency"), let cadence = a.str("frequency"),
      let start = a.str("starts_on")
    else { return nil }
    id = a.str("id") ?? ""
    description = title
    amount = Amount(value: value)
    currency = code
    frequency = cadence
    pay_day = Int(a.str("pay_day") ?? "")
    weekday = Int(a.str("weekday") ?? "")
    effective_on = a.str("effective_on")
    if cadence == "weekly" ? weekday == nil : pay_day == nil { return nil }
    second_day = Int(a.str("second_day") ?? "")
    starts_on = start
    ends_on = a.str("ends_on")
    stopped_on = a.str("stopped_on")
    account_id = a.str("account_id")
    account_name = accountName ?? a.str("account_name")
  }
  var days: [Int] {
    [pay_day, frequency == "semimonthly" ? second_day : nil].compactMap { $0 }.sorted()
  }
  var cadence: String {
    switch frequency {
    case "weekly": return "Semanal"
    case "semimonthly": return "Quincenal"
    default: return "Mensual"
    }
  }
  var money: String { amount.text(currency) }
  var account: String { account_name ?? (account_id == nil ? "Sin indicar" : "Cuenta asociada") }
  func active(on today: String) -> Bool {
    stopped_on == nil && (ends_on.map { $0 >= today } ?? true)
  }
  func choices(_ wallets: [Wallet]) -> [Wallet] {
    wallets.filter { $0.currency == currency && ["bank", "cash"].contains($0.kind) }
  }
  func upcoming(now: Date = Date()) -> [String] {
    let start = max(ProductDraft.day(now), starts_on, effective_on ?? starts_on)
    guard active(on: start), let date = PottsDecision.date(start + "T12:00:00-04:00") else {
      return []
    }
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = ProductDraft.zone
    if frequency == "weekly", let weekday {
      let startWeekday = (calendar.component(.weekday, from: date) + 5) % 7 + 1
      let first = (weekday - startWeekday + 7) % 7
      return (0..<3).compactMap { offset in
        calendar.date(byAdding: .day, value: first + 7 * offset, to: date).map(ProductDraft.day)
      }.filter { value in ends_on.map { value <= $0 } ?? true }
    }
    guard let first = calendar.dateInterval(of: .month, for: date)?.start else { return [] }
    var result = [String]()
    // Four months cover three monthly payments even after this month's payday.
    for offset in 0...3 {
      guard let month = calendar.date(byAdding: .month, value: offset, to: first),
        let range = calendar.range(of: .day, in: .month, for: month)
      else { break }
      for day in days where (1...31).contains(day) {
        guard let value = calendar.date(byAdding: .day, value: min(day, range.count) - 1, to: month)
        else { continue }
        let key = ProductDraft.day(value)
        if let end = ends_on, key > end { return result }
        if key >= start && result.last != key { result.append(key) }
        if result.count == 3 { return result }
      }
    }
    return result
  }
}

struct IncomeLink: Encodable {
  let account_id: String?
  enum CodingKeys: String, CodingKey { case account_id }
  func encode(to encoder: Encoder) throws {
    var c = encoder.container(keyedBy: CodingKeys.self)
    try c.encode(account_id, forKey: .account_id)
  }
}
protocol IncomeRepository: Sendable {
  func incomes() async throws -> [RecurringIncome]
  func linkIncome(_ id: String, account: String?) async throws
  func stopIncome(_ id: String) async throws
}
extension DashboardRepository: IncomeRepository {
  func incomes() async throws -> [RecurringIncome] {
    #if DEBUG && targetEnvironment(simulator)
      if ProcessInfo.processInfo.arguments.contains("-PepperDemoUITest") {
        let fixture = ProcessInfo.processInfo.environment["PEPPER_TEST_INCOMES"] ?? "[]"
        return try JSONDecoder().decode([RecurringIncome].self, from: Data(fixture.utf8))
      }
    #endif
    return try await read("planning/incomes")
  }
  func linkIncome(_ id: String, account: String?) async throws {
    let body = try JSONEncoder().encode(IncomeLink(account_id: account))
    _ = try await api.financeData(
      "planning/incomes/" + id, bearer: PepperSession.shared.bearer(), payload: body,
      method: "PATCH")
  }
  func stopIncome(_ id: String) async throws {
    _ = try await api.financeData(
      "planning/incomes/" + id, bearer: PepperSession.shared.bearer(), payload: nil,
      method: "DELETE")
  }
}
enum IncomeRoute: Hashable {
  case list
  case detail(String)
}
@MainActor @Observable final class IncomeStore {
  let repository: any IncomeRepository
  var items = [RecurringIncome]()
  var loading = false
  var saving = false
  var error: String?
  private var revision = 0
  init(_ repository: any IncomeRepository) { self.repository = repository }
  func path(for id: String) -> [IncomeRoute] {
    items.contains { $0.id == id } ? [.list, .detail(id)] : [.list]
  }
  func reload() async {
    revision += 1
    let current = revision
    loading = true
    error = nil
    defer { if current == revision { loading = false } }
    do {
      let list = try await repository.incomes()
      guard current == revision else { return }
      let now = ProductDraft.day(Date())
      items = list.filter { $0.active(on: now) }
    } catch {
      if current == revision && !Task.isCancelled {
        self.error = "No pudimos cargar los ingresos. Inténtalo de nuevo."
      }
    }
  }
  func assign(_ id: String, to account: Wallet?) async -> Bool {
    guard !saving, let item = items.first(where: { $0.id == id }) else { return false }
    if let account, item.choices([account]).isEmpty { return false }
    saving = true
    error = nil
    defer { saving = false }
    do {
      try await repository.linkIncome(id, account: account?.id)
      revision += 1
      loading = false
      if let index = items.firstIndex(where: { $0.id == id }) {
        items[index].account_id = account?.id
        items[index].account_name = account?.name
      }
      return true
    } catch {
      self.error = "No pudimos cambiar la cuenta. Se mantiene la anterior."
      return false
    }
  }
  func stop(_ id: String) async -> Bool {
    guard !saving else { return false }
    saving = true
    error = nil
    defer { saving = false }
    do {
      try await repository.stopIncome(id)
      items.removeAll { $0.id == id }
      await reload()
      return true
    } catch {
      self.error = "No pudimos detener el ingreso. Inténtalo de nuevo."
      return false
    }
  }
}
