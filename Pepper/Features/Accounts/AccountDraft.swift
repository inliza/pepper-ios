import Foundation
import Observation

enum ProductKind: String, CaseIterable, Identifiable, Sendable {
  case bank, cash
  case card = "credit_card"
  case loan
  var id: String { rawValue }
  var label: String {
    switch self {
    case .bank: "Cuenta de banco"
    case .cash: "Efectivo"
    case .card: "Tarjeta de crédito"
    case .loan: "Préstamo"
    }
  }
  var title: String {
    switch self {
    case .bank: "Agregar cuenta"
    case .cash: "Agregar efectivo"
    case .card: "Agregar tarjeta"
    case .loan: "Agregar préstamo"
    }
  }
  var hint: String {
    switch self {
    case .bank: "Ahorro, corriente o nómina"
    case .cash: "Dinero en mano"
    case .card: "Límite, corte y pago"
    case .loan: "Cuotas y vencimiento"
    }
  }
  var icon: String {
    switch self {
    case .bank: "building.columns"
    case .cash: "banknote"
    case .card: "creditcard"
    case .loan: "doc.text"
    }
  }
  var debt: Bool { self == .card || self == .loan }
  var usesDigits: Bool { self == .card || self == .bank }
}

struct AccountBody: Encodable, Sendable {
  let name, kind: String
  let currency, opening_balance: String?
  let institution_id, last_four_digits, credit_limit: String?
  let closing_day, payment_day: Int?
  /// In place of the single currency.
  var balances: [Balance]? = nil

  struct Balance: Encodable, Equatable, Sendable {
    let currency, opening_balance, credit_limit: String
  }
}

struct LoanBody: Codable, Sendable {
  let account_id, principal, annual_rate, installment, next_due_date: String
  let last_due_date: String?
  /// Only read. The day survives a shorter month, and the upcoming one is the first not paid yet.
  var payment_day: Int?
  var upcoming_due_date: String?
  var day: Int? { payment_day ?? Int(next_due_date.suffix(2)) }
  var upcoming: String { upcoming_due_date ?? next_due_date }
}

/// The day a loan is paid each month. A shorter month uses its last day.
enum LoanDay {
  static func text(_ day: Int) -> String {
    day == 31 ? "El último día de cada mes" : "El " + String(day) + " de cada mes"
  }
  /// The first instalments that could fall on a day, from the month of the next one not paid.
  static func options(_ day: Int, upcoming: String, today: String, count: Int = 3) -> [String] {
    let parts = max(upcoming.prefix(7), today.prefix(7)).split(separator: "-").compactMap { Int($0) }
    guard parts.count == 2, (1...31).contains(day) else { return [] }
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0) ?? .gmt
    return (0...count).compactMap { offset -> String? in
      let month = parts[1] - 1 + offset
      let (year, number) = (parts[0] + month / 12, month % 12 + 1)
      guard let first = calendar.date(from: DateComponents(year: year, month: number)),
        let length = calendar.range(of: .day, in: .month, for: first)?.count
      else { return nil }
      return String(format: "%04d-%02d-%02d", year, number, min(day, length))
    }.filter { $0 >= today }.prefix(count).map { $0 }
  }
}

struct Schedules: Decodable, Sendable {
  let loans: [LoanBody]
  let cards: [CardDates]?
}

struct ProductDraft {
  let kind: ProductKind
  var name = "", amount = "", currency = "DOP", institution = "", digits = "", limit = ""
  var closing: Int?, payment: Int?
  /// A card that also has dollars, with its own debt and limit.
  var dollars = false, dollarDebt = "", dollarLimit = ""
  var principal = "", rate = "", installment = ""
  var next: Date?, last: Date?
  static let zone = TimeZone(identifier: "America/Santo_Domingo")!

  static func day(_ date: Date) -> String {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.timeZone = zone
    f.dateFormat = "yyyy-MM-dd"
    return f.string(from: date)
  }

  static func decimal(_ input: String, positive: Bool = false, rate: Bool = false) -> String? {
    let text = input.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
    let valid =
      rate
      ? text.wholeMatch(of: /(?:0|[1-9][0-9]{0,3})(?:\.[0-9]{1,5})?/) != nil
      : text.wholeMatch(of: /(?:0|[1-9][0-9]{0,15})(?:\.[0-9]{1,2})?/) != nil
    guard valid, let number = Decimal(string: text, locale: Locale(identifier: "en_US_POSIX")),
      !positive || number > 0
    else { return nil }
    return text
  }

  var account: AccountBody? {
    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty, trimmed.count <= 100, let value = Self.decimal(amount) else {
      return nil
    }
    if kind.usesDigits && !digits.isEmpty && digits.wholeMatch(of: /[0-9]{4}/) == nil { return nil }
    let card = kind == .card
    let credit = Self.decimal(limit, positive: true)
    if card
      && (credit == nil || (closing == nil) != (payment == nil)
        || ![closing, payment].compactMap({ $0 }).allSatisfy({ (1...31).contains($0) }))
    {
      return nil
    }
    func opening(_ value: String) -> String {
      kind.debt && Self.decimal(value, positive: true) != nil ? "-" + value : value
    }
    var balances: [AccountBody.Balance]?
    if card && dollars {
      guard let credit, let other = Self.decimal(dollarLimit, positive: true),
        let debt = dollarDebt.isEmpty ? "0" : Self.decimal(dollarDebt)
      else { return nil }
      balances = [
        .init(currency: "DOP", opening_balance: opening(value), credit_limit: credit),
        .init(currency: "USD", opening_balance: opening(debt), credit_limit: other),
      ]
    }
    return AccountBody(
      name: trimmed, kind: kind.rawValue, currency: balances == nil ? currency : nil,
      opening_balance: balances == nil ? opening(value) : nil,
      institution_id: kind == .cash || institution.isEmpty ? nil : institution,
      last_four_digits: kind.usesDigits && !digits.isEmpty ? digits : nil,
      credit_limit: card && balances == nil ? credit : nil, closing_day: card ? closing : nil,
      payment_day: card ? payment : nil, balances: balances)
  }

  func schedule(for id: String) -> LoanBody? {
    guard kind == .loan, let original = Self.decimal(principal, positive: true),
      let interest = Self.decimal(rate, rate: true),
      let fee = Self.decimal(installment, positive: true),
      let next, last.map({ Self.day($0) >= Self.day(next) }) ?? true
    else { return nil }
    return LoanBody(
      account_id: id, principal: original, annual_rate: interest, installment: fee,
      next_due_date: Self.day(next), last_due_date: last.map(Self.day))
  }
}

protocol AccountWriter: Sendable {
  func createAccount(_ body: AccountBody) async throws -> String
  func createSchedule(_ body: LoanBody) async throws
}

@MainActor @Observable
final class ProductSubmission {
  private(set) var accountID: String?
  private(set) var saving = false
  private(set) var completed = false
  var message: String?
  init(existing: String? = nil) { accountID = existing }

  func submit(_ draft: ProductDraft, to writer: any AccountWriter) async {
    guard !saving, !completed else { return }
    if draft.kind == .loan && draft.schedule(for: accountID ?? "") == nil {
      message =
        "Completa monto original, tasa, cuota y próximo pago. La última cuota no puede ser anterior al próximo pago."
      return
    }
    saving = true
    message = nil
    defer { saving = false }
    do {
      if accountID == nil {
        guard let body = draft.account else {
          message = "Revisa el nombre, el importe y los campos de la cuenta."
          return
        }
        accountID = try await writer.createAccount(body)
      }
      if draft.kind == .loan, let id = accountID, let body = draft.schedule(for: id) {
        try await writer.createSchedule(body)
      }
      completed = true
    } catch {
      message =
        accountID == nil
        ? "No pudimos confirmar el registro. Revisa Productos antes de repetirlo."
        : "El préstamo ya está creado. Reintenta solo las cuotas o complétalas desde Productos."
    }
  }
}

extension Wallet {
  var debt: Decimal? {
    guard let balance else { return nil }
    switch kind {
    case "credit_card": return credit_limit.map { max(0, $0.value - balance.value) }
    case "loan": return max(0, -balance.value)
    default: return nil
    }
  }
  var amountLabel: String {
    if kind == "credit_card" || kind == "loan" {
      guard let debt else { return "Deuda sin confirmar" }
      return "Debes " + Amount(value: debt).text(currency)
    }
    if kind == "bank" || kind == "cash" { return personal_balance?.text(currency) ?? "—" }
    return (personal_balance ?? balance)?.text(currency) ?? "—"
  }
}
