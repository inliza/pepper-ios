import Foundation

/// The plan of the current month and what is free to spend, calculated by the API in pesos.
struct MonthBudget: Decodable, Sendable {
  enum Group: String, CaseIterable, Decodable, Hashable, Identifiable, Sendable {
    case daily, fixed, debts, savings
    var id: Self { self }
    var title: String {
      switch self {
      case .daily: "Día a día"
      case .fixed: "Recurrentes"
      case .debts: "Deudas"
      case .savings: "Ahorro y metas"
      }
    }
  }
  struct Free: Decodable, Sendable {
    struct ByAccounts: Decodable, Sendable { let available, bills, cards, savings, amount: Amount }
    struct ByBudget: Decodable, Sendable { let limit, spent, over_assigned, amount: Amount }
    let amount, per_day: Amount
    let days: Int
    let next_payday: String?
    let through, limited_by: String
    let accounts: ByAccounts
    let budget: ByBudget?
    var limitedByBudget: Bool { limited_by == "budget" }
  }
  struct Total: Decodable, Sendable {
    var amount, paid: Amount
  }
  struct Groups: Decodable, Sendable {
    var fixed, debts, savings, daily: Total
  }
  struct Item: Decodable, Identifiable, Sendable {
    let id, group, description, currency, due_date: String
    let category: String?
    let amount, paid, remaining: Amount
    let overdue: Bool
  }
  struct Category: Decodable, Identifiable, Sendable {
    let category_id: String?
    let category, currency: String
    var limit: Amount?
    var spent: Amount
    var remaining: Amount?
    var id: String { (category_id ?? "") + currency }
    var isOver: Bool { (remaining?.value ?? 0) < 0 }
    var fraction: Double { MonthBudget.fraction(spent.value, of: limit?.value ?? 0) }
  }

  let month: String
  let estimated: Bool
  /// Currencies in use without a rate. Totals leave them out.
  let missing: [String]
  let free: Free?
  let income: Amount
  /// Whether part of the income had to be converted.
  var income_estimated: Bool?
  /// What the income of the month still has without a purpose. Nil without a known income.
  var unassigned: Amount?
  var groups: Groups
  let items: [Item]
  var categories: [Category]

  /// Whether part of a group had to be converted.
  func converts(_ group: Group) -> Bool {
    group == .daily ? limited.contains { $0.currency != "DOP" }
      : rows(group).contains { $0.currency != "DOP" }
  }
  func total(_ group: Group) -> Total {
    switch group {
    case .daily: groups.daily
    case .fixed: groups.fixed
    case .debts: groups.debts
    case .savings: groups.savings
    }
  }
  func rows(_ group: Group) -> [Item] {
    items.filter { $0.group == group.rawValue }.sorted {
      ($0.remaining.value == 0 ? 1 : 0, $0.due_date, $0.id)
        < ($1.remaining.value == 0 ? 1 : 0, $1.due_date, $1.id)
    }
  }
  var limited: [Category] { categories.filter { $0.limit != nil } }
  /// Categories with purchases this month and no limit.
  var unlimited: [Category] { categories.filter { $0.limit == nil && $0.spent.value > 0 } }

  static func fraction(_ part: Decimal, of whole: Decimal) -> Double {
    guard whole > 0 else { return part > 0 ? 1 : 0 }
    return min(1, max(0, NSDecimalNumber(decimal: part / whole).doubleValue))
  }
}

struct BudgetLimit: Codable, Equatable, Sendable {
  let category_id, currency, amount: String
}

struct LimitSuggestion: Decodable, Sendable {
  struct Row: Decodable, Identifiable, Sendable {
    let category_id, category, currency: String
    let amount: Amount
    var id: String { category_id + currency }
  }
  let basis: String
  let months: Int
  let limits: [Row]
  var explanation: String {
    if basis != "months" { return "Según lo que llevas gastado este mes." }
    return months == 1 ? "Según lo que gastaste el mes pasado."
      : "Según tu gasto promedio de los últimos \(months) meses."
  }
}

/// One thing worth doing now, from the numbers of the month.
struct BudgetTip: Equatable {
  enum Action: Equatable { case move([BudgetLimit], String), openBudget(String) }
  let text: String
  var action: Action?

  init(text: String, action: Action? = nil) {
    self.text = text
    self.action = action
  }

  init?(_ budget: MonthBudget) {
    let over = budget.limited.filter { $0.isOver && $0.category_id != nil }
      .min { ($0.remaining?.value ?? 0) < ($1.remaining?.value ?? 0) }
    if let over, let limit = over.limit, let id = over.category_id, let missing = over.remaining {
      let excess = -missing.value
      let start = "\(over.category) se pasó por \(Amount(value: excess).text(over.currency))."
      let donor = budget.limited
        .filter { $0.currency == over.currency && $0.category_id != nil && ($0.remaining?.value ?? 0) > 0 }
        .max { ($0.remaining?.value ?? 0) < ($1.remaining?.value ?? 0) }
      if let donor, let spare = donor.remaining, let from = donor.limit, let source = donor.category_id {
        let moved = min(excess, spare.value)
        // A limit cannot be zero.
        if from.value > moved {
          let raw = { (value: Decimal) in NSDecimalNumber(decimal: value).stringValue }
          self.init(
            text: start + " En \(donor.category) te sobran \(spare.text(donor.currency)).",
            action: .move(
              [BudgetLimit(category_id: id, currency: over.currency, amount: raw(limit.value + moved)),
               BudgetLimit(category_id: source, currency: over.currency, amount: raw(from.value - moved))],
              "Mover " + Amount(value: moved).text(over.currency)))
          return
        }
      }
      self.init(text: start, action: .openBudget("Revisar límites"))
      return
    }
    if budget.limited.isEmpty {
      self.init(
        text: "Ponle un límite a lo que gastas cada mes. Te preparo una propuesta con tus gastos.",
        action: .openBudget("Armar mi presupuesto"))
      return
    }
    if let left = budget.unassigned, left.value != 0 {
      self.init(
        text: left.value > 0
          ? "Tienes \(left.text("DOP")) de este mes sin asignar."
          : "Asignaste \(Amount(value: -left.value).text("DOP")) más de lo que entra este mes.",
        action: .openBudget(left.value > 0 ? "Decidir para qué" : "Ajustar"))
      return
    }
    return nil
  }
}

extension Amount {
  /// The minus sign goes before the currency symbol.
  func signedText(_ code: String) -> String {
    value < 0 ? "−" + Amount(value: -value).text(code) : text(code)
  }
}

extension DashboardRepository {
  func monthBudget() async throws -> MonthBudget {
    #if DEBUG && targetEnvironment(simulator)
      if let budget = await DemoBudget.current { return budget }
    #endif
    return try await read("budget")
  }

  func limitSuggestion() async throws -> LimitSuggestion {
    #if DEBUG && targetEnvironment(simulator)
      if ProcessInfo.processInfo.arguments.contains("-PepperDemoUITest") {
        let json = ProcessInfo.processInfo.environment["PEPPER_TEST_BUDGET_SUGGESTION"]
          ?? #"{"basis":"this_month","months":1,"limits":[]}"#
        return try JSONDecoder().decode(LimitSuggestion.self, from: Data(json.utf8))
      }
    #endif
    return try await read("budget/suggestion")
  }

  /// Assign the result to the model only once it is here: `model.data?.budget = try await …` opens
  /// the access before waiting, so the screen would draw the previous budget and stay there.
  func setLimits(_ limits: [BudgetLimit]) async throws -> MonthBudget {
    #if DEBUG && targetEnvironment(simulator)
      if let budget = await DemoBudget.set(limits) { return budget }
    #endif
    return try await budget(
      "budget/limits", method: "PUT", payload: JSONEncoder().encode(["limits": limits]))
  }

  func removeLimit(_ category: String, currency: String) async throws -> MonthBudget {
    #if DEBUG && targetEnvironment(simulator)
      if let budget = await DemoBudget.remove(category, currency: currency) { return budget }
    #endif
    return try await budget(
      "budget/limits/" + category + "?currency=" + currency, method: "DELETE", payload: nil)
  }

  func createExpenseCategory(_ name: String) async throws -> String {
    let created: ExpenseCategory = try await read(
      "categories", body: ["name": name, "kind": "expense"])
    return created.id
  }

  private func budget(_ path: String, method: String, payload: Data?) async throws -> MonthBudget {
    let data = try await api.financeData(
      path, bearer: PepperSession.shared.bearer(), payload: payload, method: method)
    return try JSONDecoder().decode(MonthBudget.self, from: data)
  }
}

#if DEBUG && targetEnvironment(simulator)
  /// Example month that remembers the limits changed while the app is open.
  @MainActor enum DemoBudget {
    static var current: MonthBudget? = ProcessInfo.processInfo.environment["PEPPER_TEST_BUDGET"]
      .flatMap { try? JSONDecoder().decode(MonthBudget.self, from: Data($0.utf8)) }

    static func set(_ limits: [BudgetLimit]) -> MonthBudget? {
      for limit in limits {
        update(limit.category_id, limit.currency,
          Decimal(string: limit.amount, locale: Locale(identifier: "en_US_POSIX")))
      }
      return current
    }
    static func remove(_ category: String, currency: String) -> MonthBudget? {
      update(category, currency, nil)
      return current
    }
    static func record(_ alert: BankAlert) {
      guard var budget = current, !alert.isIncome, let amount = alert.draft.amount?.value,
        let i = budget.categories.firstIndex(where: {
          $0.category_id == alert.draft.category_id && $0.currency == alert.draft.currency
        })
      else { return }
      budget.categories[i].spent = Amount(value: budget.categories[i].spent.value + amount)
      budget.categories[i].remaining = budget.categories[i].remaining.map {
        Amount(value: $0.value - amount)
      }
      current = budget
    }
    private static func update(_ category: String, _ currency: String, _ limit: Decimal?) {
      guard var budget = current,
        let i = budget.categories.firstIndex(where: {
          $0.category_id == category && $0.currency == currency
        })
      else { return }
      let change = (limit ?? 0) - (budget.categories[i].limit?.value ?? 0)
      budget.categories[i].limit = limit.map(Amount.init)
      budget.categories[i].remaining = limit.map {
        Amount(value: $0 - budget.categories[i].spent.value)
      }
      budget.groups.daily.amount = Amount(value: budget.groups.daily.amount.value + change)
      budget.unassigned = budget.unassigned.map { Amount(value: $0.value - change) }
      current = budget
    }
  }
#endif
