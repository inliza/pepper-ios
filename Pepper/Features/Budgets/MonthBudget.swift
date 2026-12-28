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
    struct ByAccounts: Decodable, Sendable {
      let available, bills: Amount
      var cards: Amount
      let savings: Amount
      var amount: Amount
      /// The part of the cards to pay before the next income, and what nobody asks for yet.
      var cards_due, cards_later: Amount?
    }
    struct ByBudget: Decodable, Sendable { let limit, spent, over_assigned, amount: Amount }
    var amount, per_day: Amount
    let days: Int
    let next_payday: String?
    let through: String
    var limited_by: String
    var accounts: ByAccounts
    var budget: ByBudget?
    var limitedByBudget: Bool { limited_by == "budget" }
    /// What was spent over the limits while the accounts still cover what is coming.
    var overspent: Decimal? {
      guard limitedByBudget, amount.value < 0, accounts.amount.value >= 0, let budget,
        budget.spent.value > budget.limit.value
      else { return nil }
      return budget.spent.value - budget.limit.value
    }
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
  /// A payment that is still pending, also of the next month.
  struct DueItem: Decodable, Identifiable, Sendable {
    /// Nil when the plan pays a card before its statement.
    let item_id: String?
    let group, description, currency, due_date: String
    let amount: Amount
    /// Everything, or what the plan says.
    var to_pay: Amount
    let minimum: Amount?
    let overdue, estimated: Bool
    let account_id: String?
    var planned: Bool
    var id: String { (item_id ?? account_id ?? description) + currency + due_date }
    enum CodingKeys: String, CodingKey {
      case item_id = "id"
      case group, description, currency, due_date, amount, to_pay, minimum, overdue, estimated,
        account_id, planned
    }
  }
  struct Due: Decodable, Sendable {
    let through: String
    let next_payday: String?
    /// In pesos. Nil without a rate.
    var total: Amount?
    var items: [DueItem]
    let later: [DueItem]
  }
  struct Accepted: Decodable, Sendable { let paused_accounts: [String] }
  struct Category: Decodable, Identifiable, Sendable {
    let category_id: String?
    let category, currency: String
    var limit: Amount?
    var spent: Amount
    var remaining: Amount?
    /// The limit goes back to what it was next month.
    var this_month: Bool?
    var id: String { (category_id ?? "") + currency }
    var isOver: Bool { (remaining?.value ?? 0) < 0 }
    var fraction: Double { MonthBudget.fraction(spent.value, of: limit?.value ?? 0) }
  }

  let month: String
  let estimated: Bool
  /// Currencies in use without a rate. Totals leave them out.
  let missing: [String]
  var free: Free?
  /// What to pay before the next income and after it. Nil with an older server.
  var due: Due?
  /// The plan of the cards, when the user has one.
  var card_plan: Accepted?
  let income: Amount
  /// Whether part of the income had to be converted.
  var income_estimated: Bool?
  /// What the income of the month still has without a purpose. Nil without a known income.
  var unassigned: Amount?
  var groups: Groups
  let items: [Item]
  var categories: [Category]

  /// Loans and cards to pay that the month does not list: the next instalment and the statements.
  var otherDebts: [DueItem] {
    guard let due else { return [] }
    let listed = Set(items.map(\.id))
    var accounts = Set<String>()
    let now = due.items.filter { ["debts", "cards"].contains($0.group) }
    now.forEach { accounts.insert(($0.account_id ?? $0.description) + $0.currency) }
    for item in items where item.group == Group.debts.rawValue && item.remaining.value > 0 {
      if let bill = (due.items + due.later).first(where: { $0.item_id == item.id }) {
        accounts.insert((bill.account_id ?? bill.description) + bill.currency)
      }
    }
    // Of what comes after payday, only the next one of each debt.
    let next = due.later.filter { ["debts", "cards"].contains($0.group) }
      .filter { accounts.insert(($0.account_id ?? $0.description) + $0.currency).inserted }
    return (now + next).filter { !listed.contains($0.item_id ?? "") }
  }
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
  /// Only this month changes. Nil makes it repeat.
  var this_month: Bool?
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
  enum Action: Equatable {
    case move([BudgetLimit], String), openBudget(String), due(String), plan(String)
    /// Raise a limit for what was spent over them.
    case cover(LimitCover)
  }
  let text: String
  var action: Action?

  init(text: String, action: Action? = nil) {
    self.text = text
    self.action = action
  }

  init?(_ budget: MonthBudget) {
    // Moving money between limits would not change this.
    if let cover = LimitCover(budget), let spare = budget.unassigned {
      self.init(
        text: "Gastaste \(Amount(value: cover.excess).text("DOP")) más que tus límites. "
          + "Tienes \(spare.text("DOP")) sin asignar para cubrirlo.",
        action: .cover(cover))
      return
    }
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
              [BudgetLimit(category_id: id, currency: over.currency, amount: raw(limit.value + moved),
                 this_month: over.this_month == true ? true : nil),
               BudgetLimit(category_id: source, currency: over.currency, amount: raw(from.value - moved),
                 this_month: donor.this_month == true ? true : nil)],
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
    if let excess = budget.free?.overspent, budget.unassigned?.value ?? 0 >= 0 {
      self.init(
        text: "Gastaste \(Amount(value: excess).text("DOP")) más que tus límites. "
          + "El dinero de tus cuentas alcanza para lo que viene.",
        action: .openBudget("Revisar límites"))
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

/// What was spent over the limits and the money of the month that can cover it, in pesos.
struct LimitCover: Equatable {
  let excess, spare: Decimal
  /// The category that explains it. Nil when the numbers do not say it.
  let category_id: String?

  /// What it proposes: everything, or what there is.
  var amount: Decimal { min(excess, spare) }

  init?(_ budget: MonthBudget) {
    guard let excess = budget.free?.overspent, let spare = budget.unassigned?.value, spare > 0
    else { return nil }
    self.excess = excess
    self.spare = spare
    let known = budget.categories.filter { $0.category_id != nil && $0.currency == "DOP" }
    let over = known.filter { $0.limit != nil && $0.isOver }
      .min { ($0.remaining?.value ?? 0) < ($1.remaining?.value ?? 0) }
    let free = known.filter { $0.limit == nil && $0.spent.value > 0 }
      .max { $0.spent.value < $1.spent.value }
    // Without a category in most of it, choosing one would be a guess.
    let loose = budget.categories.filter { $0.category_id == nil }
      .reduce(Decimal.zero) { $0 + $1.spent.value }
    category_id = loose >= excess ? nil : (over ?? free)?.category_id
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
          Decimal(string: limit.amount, locale: Locale(identifier: "en_US_POSIX")),
          month: limit.this_month == true)
      }
      return current
    }
    static func remove(_ category: String, currency: String) -> MonthBudget? {
      update(category, currency, nil)
      return current
    }
    /// The payments of a plan, or the whole statements without one.
    static func follow(_ plan: CardPlan?) {
      guard var budget = current, var due = budget.due else { return }
      for i in due.items.indices where due.items[i].group == "cards" {
        let card = plan?.cards.first { $0.account_id == due.items[i].account_id }
        due.items[i].to_pay = card?.pay ?? due.items[i].amount
        due.items[i].planned = card != nil
      }
      let cards = due.items.filter { $0.group == "cards" }.reduce(Decimal.zero) { $0 + $1.to_pay.value }
      due.total = Amount(value: due.items.reduce(Decimal.zero) { $0 + $1.to_pay.value })
      budget.due = due
      budget.card_plan = plan.map { MonthBudget.Accepted(paused_accounts: $0.cards.map(\.account_id)) }
      if var free = budget.free {
        free.accounts.cards = Amount(value: cards)
        free.accounts.cards_due = free.accounts.cards
        free.accounts.amount = Amount(
          value: free.accounts.available.value - free.accounts.bills.value - cards - free.accounts.savings.value)
        free.amount = Amount(value: min(free.accounts.amount.value, free.budget?.amount.value ?? free.accounts.amount.value))
        free.per_day = Amount(value: max(0, free.amount.value) / Decimal(max(1, free.days)))
        budget.free = free
      }
      current = budget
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
    /// Moves what was spent between categories. The total of the month stays.
    static func spend(_ amount: Decimal, _ category: String?, _ currency: String) {
      guard let i = current?.categories.firstIndex(where: {
        $0.category_id == category && $0.currency == currency
      }), var row = current?.categories[i] else { return }
      row.spent = Amount(value: row.spent.value + amount)
      row.remaining = row.limit.map { Amount(value: $0.value - row.spent.value) }
      current?.categories[i] = row
    }
    private static func update(
      _ category: String, _ currency: String, _ limit: Decimal?, month: Bool = false
    ) {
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
      budget.categories[i].this_month = month
      budget.unassigned = budget.unassigned.map { Amount(value: $0.value - change) }
      if var free = budget.free, let old = free.budget {
        let next = MonthBudget.Free.ByBudget(
          limit: Amount(value: old.limit.value + change), spent: old.spent, over_assigned: old.over_assigned,
          amount: Amount(value: old.amount.value + change))
        free.budget = next
        free.amount = Amount(value: min(free.accounts.amount.value, next.amount.value))
        free.limited_by = next.amount.value < free.accounts.amount.value ? "budget" : "accounts"
        free.per_day = Amount(value: max(0, free.amount.value) / Decimal(max(1, free.days)))
        budget.free = free
      }
      current = budget
    }
  }
#endif
