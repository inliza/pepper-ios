import Foundation

struct ExpenseCalendar {
  static var calendar: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "America/Santo_Domingo") ?? .gmt
    return calendar
  }

  let today: Date
  let startOfMonth: Date
  let endOfMonth: Date

  init(now: Date = .now) {
    let calendar = Self.calendar
    today = calendar.startOfDay(for: now)
    let month = calendar.dateInterval(of: .month, for: now)
    startOfMonth = month?.start ?? today
    endOfMonth = Self.shift(month?.end ?? today, by: -1)
  }

  static func shift(_ date: Date, by days: Int) -> Date {
    calendar.date(byAdding: .day, value: days, to: date) ?? date
  }

  func week(_ offset: Int) -> [Date] {
    (-6...0).map { Self.shift(today, by: $0 - offset * 7) }
  }

  func month(_ items: [Movement]) -> [Movement] {
    let key = String(ProductDraft.day(today).prefix(7)) + "-"
    return Movement.personal(items, kind: "expense").filter { $0.day.hasPrefix(key) }
  }
}

struct ExpenseCategory: Decodable {
  let id: String
  let name: String
  var kind: String?
  let subcategories: [ExpenseCategory]?

  /// Subcategories inherit the kind of their parent.
  var acceptsExpenses: Bool { kind != "income" }
}

struct ExpenseBudget: Decodable, Identifiable {
  let id, category_id, currency, starts_on, ends_on: String
  let amount: Amount
}

struct ExpenseReferenceData {
  var categoryNames: [String: String]?
  var categories: [ExpenseCategory]?
  var budgets: [ExpenseBudget]?
}

extension DashboardRepository {
  func expenseReferenceData() async -> ExpenseReferenceData {
    #if DEBUG && targetEnvironment(simulator)
      if ProcessInfo.processInfo.arguments.contains("-PepperDemoUITest") {
        let env = ProcessInfo.processInfo.environment
        let decoder = JSONDecoder()
        let categories = try? decoder.decode(
          [ExpenseCategory].self, from: Data((env["PEPPER_TEST_EXPENSE_CATEGORIES"] ?? "[]").utf8))
        let budgets = try? decoder.decode(
          [ExpenseBudget].self, from: Data((env["PEPPER_TEST_EXPENSE_BUDGETS"] ?? "[]").utf8))
        return ExpenseReferenceData(
          categoryNames: categories.map(Self.categoryNames), categories: categories, budgets: budgets)
      }
    #endif
    async let categories: [ExpenseCategory]? = try? read("categories")
    async let budgets: [ExpenseBudget]? = try? read("scenarios/budgets")
    return await ExpenseReferenceData(
      categoryNames: categories.map(Self.categoryNames), categories: categories, budgets: budgets)
  }

  private static func categoryNames(_ roots: [ExpenseCategory]) -> [String: String] {
    (roots + roots.flatMap { $0.subcategories ?? [] }).reduce(into: [:]) {
      $0[$1.id] = $1.name
    }
  }

  func expenses(from start: Date, through end: Date) async throws -> [Movement] {
    #if DEBUG && targetEnvironment(simulator)
      if ProcessInfo.processInfo.arguments.contains("-PepperDemoUITest") {
        let json = ProcessInfo.processInfo.environment["PEPPER_TEST_EXPENSES"] ?? "[]"
        let lower = ProductDraft.day(start), upper = ProductDraft.day(end)
        return try Movement.personal(JSONDecoder().decode([Movement].self, from: Data(json.utf8)),
          kind: "expense").filter { $0.day >= lower && $0.day <= upper }
      }
    #endif
    let from = ProductDraft.day(start) + "T00:00:00-04:00"
    let to = ProductDraft.day(ExpenseCalendar.shift(end, by: 1)) + "T00:00:00-04:00"
    return try await Movement.personal(
      history("kind=expense&from=\(from)&to=\(to)"), kind: "expense")
  }
}

enum ExpenseArt: String {
  case cafe, `super`, carro, salidas, gas, farmacia, moneda

  init(category: String?) {
    let name = (category ?? "").folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
    switch name {
    case "cafe", "cafeteria", "cafeterias": self = .cafe
    case "super", "supermercado", "supermercados", "compras": self = .super
    case "transporte", "auto", "vehiculo": self = .carro
    case "salidas", "restaurantes", "comida", "alimentacion": self = .salidas
    case "gas", "gasolina", "combustible": self = .gas
    case "farmacia", "salud", "medicinas": self = .farmacia
    default: self = .moneda
    }
  }

  var asset: String { "PepperExpense-" + rawValue }
}
