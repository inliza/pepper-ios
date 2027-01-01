import Foundation

struct Amount: Decodable, Sendable {
  let value: Decimal
  init(value: Decimal) { self.value = value }
  init(from decoder: Decoder) throws {
    let c = try decoder.singleValueContainer()
    if let number = try? c.decode(Decimal.self) {
      value = number
    } else {
      let raw = try c.decode(String.self)
      guard raw.wholeMatch(of: /-?[0-9]+(?:\.[0-9]+)?/) != nil,
        let number = Decimal(string: raw, locale: Locale(identifier: "en_US_POSIX"))
      else {
        throw DecodingError.dataCorruptedError(in: c, debugDescription: "Importe inválido")
      }
      value = number
    }
  }

  func text(_ code: String) -> String {
    if let currency = Money.Currency(rawValue: code) {
      return Money(amount: value, currency: currency).formatted
    }
    return code + " " + value.formatted(.number.precision(.fractionLength(0...2)))
  }
}

struct Position: Decodable, Sendable {
  let currency, snapshot_date: String
  let available_balance, bank_balance, third_party_funds, pending_classification,
    committed_money: Amount
  let missing_payment_accounts: [String]
}
struct Projection: Decodable, Sendable {
  let currency, as_of: String
  let periods: [Period]
  struct Period: Decodable, Sendable {
    let month: String
    let variable, committed, net, closing, income: Amount
    let first_deficit: String?
  }
}
struct Payment: Decodable, Identifiable, Sendable {
  let id, currency, description, due_date: String
  let remaining: Amount
  let paid, amount: Amount?
  let overdue: Bool
  let included: Bool?
  var purpose, account_id, source: String?
}
struct BankCatalog: Decodable, Sendable {
  let institutions: [Bank]
  struct Bank: Decodable, Identifiable, Sendable {
    let id, name: String
    var code: String?
  }
}
struct Wallet: Decodable, Identifiable, Sendable {
  let id, name, kind, currency: String
  let balance, credit_limit, personal_balance: Amount?
  let institution_id, last_four_digits: String?
  var is_savings: Bool?
  /// Of a card, as its statement says.
  var minimum_payment, annual_rate: Amount?
  /// The user decided not to buy with this card for now.
  var paused: Bool?
  var key: String { id + currency }
}
struct Movement: Decodable, Identifiable, Sendable {
  let id, currency, kind, occurred_at: String
  var description: String
  /// Missing in older movements and in the answers of an older server.
  var merchant: String?
  let amount: Amount
  let personal_amount: Amount?
  var category_id: String?
  let account_id: String
  let destination_account_id, destination_currency, commitment_id: String?
  let destination_amount: Amount?
}
struct ScenarioSummary: Decodable, Identifiable { let id, name: String }
struct ScenarioGoals: Decodable {
  let goals: [Goal]
  struct Goal: Decodable {
    let name, currency, deadline: String
    let amount, saved: Amount
  }
}

struct Dashboard: Sendable {
  var positions: [Position] = []
  var consolidated: Consolidated?
  /// Nil while the API does not offer it or it could not be read.
  var budget: MonthBudget?
  /// How to pay the cards. Nil while it could not be read.
  var cardPlan: CardPlan?
  var projections: [Projection] = []
  var payments: [Payment] = []
  var accounts: [Wallet] = []
  var alerts: Alerts?
  /// Nil while the API does not offer them or they could not be read.
  var notifications: Notifications?
  var loans: [LoanBody] = []
  var cards: [CardDates] = []
  var banks: [BankCatalog.Bank] = []
  var custody: [CustodyRow]?
  var parties: [Party]?
  var activity, monthActivity, received, expenses: [Movement]?
  func cardDates(_ account: Wallet) -> CardDates? { cards.first { $0.account_id == account.id } }
  func label(_ account: Wallet) -> String {
    let bank = banks.first { $0.id == account.institution_id }?.name
    return [bank == account.name ? nil : bank, account.titled].compactMap { $0 }
      .joined(separator: " · ")
  }
  func route(_ movement: Movement) -> String {
    func endpoint(_ id: String, _ code: String) -> String {
      guard let a = accounts.first(where: { $0.id == id && $0.currency == code }) else {
        return "Cuenta no disponible"
      }
      return label(a) + " (" + code + ")"
    }
    let source = endpoint(movement.account_id, movement.currency)
    if let id = movement.destination_account_id {
      return source + " → " + endpoint(id, movement.destination_currency ?? movement.currency)
    }
    return (movement.kind == "income" ? "Destino · " : "Origen · ") + source
  }
  var currencies: [String] {
    Set(
      positions.map(\.currency) + accounts.map(\.currency) + payments.map(\.currency)
        + projections.map(\.currency)
    ).sorted()
  }
  func pending(_ currency: String) -> [Payment] {
    payments.filter { $0.currency == currency && $0.remaining.value > 0 }.sorted {
      $0.due_date < $1.due_date
    }
  }
}

enum LocalDay {
  /// Current time for today, local noon for an earlier day, and nil for a future one.
  static func timestamp(_ date: Date, now: Date = .now) -> String? {
    let day = ProductDraft.day(date), today = ProductDraft.day(now)
    guard day <= today else { return nil }
    return day == today ? now.ISO8601Format() : day + "T12:00:00-04:00"
  }

  /// "Hoy", "Ayer" or the date.
  static func near(_ raw: String?, now: Date = .now) -> String {
    let day = text(raw, format: "yyyy-MM-dd")
    if day == ProductDraft.day(now) { return "Hoy" }
    if day == ProductDraft.day(now.addingTimeInterval(-86_400)) { return "Ayer" }
    return text(raw)
  }

  static func text(_ raw: String?, format: String = "d MMM") -> String {
    let f = DateFormatter()
    f.locale = Locale(identifier: "es_DO")
    f.timeZone = TimeZone(identifier: "America/Santo_Domingo")
    f.dateFormat = "yyyy-MM-dd"
    var date = Date()
    if let raw {
      let iso = ISO8601DateFormatter()
      iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
      guard
        let parsed = iso.date(from: raw) ?? ISO8601DateFormatter().date(from: raw)
          ?? f.date(from: raw)
      else { return raw }
      date = parsed
    }
    f.dateFormat = format
    let text = f.string(from: date)
    return text.prefix(1).uppercased() + text.dropFirst()
  }
}
