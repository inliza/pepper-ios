import Foundation

enum PottsValue: Decodable, Sendable, Equatable {
  case scalar(String)
  case object([String: PottsValue])
  case array([PottsValue])
  case empty
  init(from decoder: Decoder) throws {
    let c = try decoder.singleValueContainer()
    if let s = try? c.decode(String.self) {
      self = .scalar(s)
    } else if let n = try? c.decode(Decimal.self) {
      self = .scalar(NSDecimalNumber(decimal: n).stringValue)
    } else if let b = try? c.decode(Bool.self) {
      self = .scalar(b ? "Sí" : "No")
    } else if let a = try? c.decode([PottsValue].self) {
      self = .array(a)
    } else if let o = try? c.decode([String: PottsValue].self) {
      self = .object(o)
    } else {
      self = .empty
    }
  }
  var text: String? {
    if case .scalar(let s) = self, !s.isEmpty { return s }
    return nil
  }
  var fields: [String: PottsValue]? {
    if case .object(let d) = self { return d }
    return nil
  }
}
typealias PottsFields = [String: PottsValue]
extension Dictionary where Key == String, Value == PottsValue {
  func str(_ k: String) -> String? { self[k]?.text }
  func number(_ k: String) -> Decimal? {
    guard let raw = str(k), raw.wholeMatch(of: /^-?[0-9]+(?:\.[0-9]+)?$/) != nil else { return nil }
    return Decimal(string: raw, locale: Locale(identifier: "en_US_POSIX"))
  }
  var firstBalance: PottsFields {
    if case .array(let values) = self["balances"] { return values.first?.fields ?? [:] }
    return self
  }
}
enum PottsDestination: Equatable {
  case account(String, String)
  case movements, received, commitments
  case income(String)
  func path(in data: Dashboard?) -> [String] {
    guard case .account(let id, let code) = self,
      let item = data?.accounts.first(where: { $0.id == id && $0.currency == code })
    else { return [] }
    return [item.key]
  }
}
struct PottsReceipt {
  let message: String
  var title: String?
  var subtitle: String?
  var amount: String?
  var button: String?
  var destination: PottsDestination?
  var income: RecurringIncome?
  var incomeNote = false
}
struct PottsKind {
  let label, question, action, success, button: String
  init(
    _ label: String, _ question: String, _ action: String, _ success: String,
    _ button: String = "Ver movimiento"
  ) {
    self.label = label
    self.question = question
    self.action = action
    self.success = success
    self.button = button
  }
  static let accounts = [
    "bank": Self(
      "Cuenta de banco", "¿Creamos esta cuenta?", "Crear cuenta", "Tu cuenta está creada.",
      "Ver cuenta"),
    "cash": Self(
      "Efectivo", "¿Agregamos este efectivo?", "Agregar efectivo", "Tu efectivo está agregado.",
      "Ver efectivo"),
    "loan": Self(
      "Préstamo", "¿Agregamos este préstamo?", "Agregar préstamo", "Tu préstamo está agregado.",
      "Ver préstamo"),
    "credit_card": Self(
      "Tarjeta de crédito", "¿Agregamos esta tarjeta?", "Agregar tarjeta",
      "Tu tarjeta está agregada.", "Ver tarjeta"),
  ]
  static let payment = Self(
    "Pago", "¿Registramos este pago?", "Registrar pago", "Tu pago está registrado.")
  static let transactions = [
    "expense": Self(
      "Gasto", "¿Registramos este gasto?", "Registrar gasto", "Tu gasto está registrado."),
    "income": Self(
      "Ingreso", "¿Registramos este ingreso?", "Registrar ingreso", "Tu ingreso está registrado."),
    "transfer": Self(
      "Transferencia", "¿Registramos esta transferencia?", "Registrar transferencia",
      "Tu transferencia está registrada."),
    "loan_payment": payment, "card_payment": payment,
  ]
}
extension PottsDecision {
  static func date(_ raw: String?) -> Date? {
    guard let raw else { return nil }
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return f.date(from: raw) ?? ISO8601DateFormatter().date(from: raw)
  }
  var expired: Bool {
    state == "expired"
      || (state == "pending" && (Self.date(expires_at).map { $0 <= Date() } ?? (expires_at != nil)))
  }
  var available: Bool { state == "pending" && !expired }
  func receipt(name: String, data: Dashboard?) -> PottsReceipt? {
    guard state == "completed" else { return nil }
    let first = name.split(whereSeparator: \.isWhitespace).first
    func message(_ text: String) -> String { first.map { "Listo, \($0). " + text } ?? "Listo." }
    if operation == "stop_income" {
      return PottsReceipt(message: message("El ingreso está detenido."))
    }
    if operation == "recurring_income" || operation == "income_account" {
      let created = operation == "recurring_income"
      var receipt = PottsReceipt(
        message: message(
          created
            ? "Tu ingreso recurrente está agregado." : "La cuenta del ingreso está actualizada."))
      if let r = result, let id = r.str("id") {
        let account = data?.accounts.first(where: {
          $0.id == r.str("account_id") && $0.currency == r.str("currency")
        })
        receipt.income = RecurringIncome(fields: r, accountName: account?.name)
        receipt.button = "Ver ingreso"
        receipt.destination = .income(id)
      }
      receipt.incomeNote = created
      return receipt
    }
    if operation == "percent_expenses" || args?.str("amount_type") == "percent" && operation == "recurring_expense" {
      // Their amount is calculated, so there is no figure to repeat here.
      return PottsReceipt(
        message: message("Popps calculará el monto con cada ingreso."), button: "Ver pagos",
        destination: .commitments)
    }
    let fallback = PottsReceipt(message: message("Los cambios están guardados."))
    // Setting money aside changes an account and has no id of its own.
    let changed = operation == "hold_funds" ? args?.str("account_id") : nil
    guard let r = result, let id = r.str("id") ?? changed else { return fallback }
    let detail: PottsKind
    let title: String
    let value: Decimal
    let currency: String
    let route: PottsDestination
    var bank = r.str("institution_id")
    switch operation {
    case "create_account":
      let balance = r.firstBalance
      guard let kind = r.str("kind"), let info = PottsKind.accounts[kind], let n = r.str("name"),
        let code = balance.str("currency"),
        let v = balance.number("opening_balance") ?? balance.number("balance")
      else { return fallback }
      detail = info
      title = n
      currency = code
      value = ["credit_card", "loan"].contains(kind) ? abs(v) : v
      route = .account(id, code)
    case "transaction", "create_commitment", "recurring_expense":
      guard let n = r.str("description") ?? r.str("name"), let code = r.str("currency"),
        let v = r.number("amount")
      else { return fallback }
      title = n
      value = v
      currency = code
      if operation == "transaction" {
        guard let kind = r.str("kind"), let info = PottsKind.transactions[kind] else {
          return fallback
        }
        detail = info
        if kind == "income" {
          route = .received
        } else if kind == "expense" {
          route = .movements
        } else if let account = r.str("account_id") {
          route = .account(account, code)
        } else {
          return fallback
        }
      } else {
        detail = PottsKind(
          "Pago", "", "", "Tu pago está programado.", "Ver pagos")
        route = .commitments
      }
      bank =
        bank
        ?? data?.accounts.first(where: { $0.id == r.str("account_id") && $0.currency == code })?
        .institution_id
    case "hold_funds":
      guard let code = args?.str("currency"), let v = r.number("amount") else { return fallback }
      let wallet = data?.accounts.first(where: { $0.id == id && $0.currency == code })
      title = references?["party_id"] ?? args?.str("party_name") ?? "Dinero de otros"
      bank = wallet?.institution_id
      detail = PottsKind(
        "No es tuyo", "", "", "Ese dinero no cuenta como tuyo.", "Ver cuenta")
      value = v
      currency = code
      route = .account(id, code)
    case "reconcile_balance", "reconcile_card":
      guard let account = args?.str("account_id"), let code = args?.str("currency"),
        let v = r.number(operation == "reconcile_card" ? "actual_debt" : "actual_balance")
      else { return fallback }
      let wallet = data?.accounts.first(where: { $0.id == account && $0.currency == code })
      title =
        wallet?.name ?? r.str("name") ?? (operation == "reconcile_card" ? "Tarjeta" : "Cuenta")
      bank = wallet?.institution_id
      detail = PottsKind("Ajuste de saldo", "", "", "El saldo está actualizado.", "Ver cuenta")
      value = v
      currency = code
      route = .account(account, code)
    default: return fallback
    }
    guard let code = Money.Currency(rawValue: currency) else { return fallback }
    let institution = data?.banks.first(where: { $0.id == bank })?.name ?? r.str("institution_name")
    return PottsReceipt(
      message: message(detail.success), title: title,
      subtitle: [detail.label, institution].compactMap { $0 }.joined(separator: " · "),
      amount: Money(amount: value, currency: code).formatted, button: detail.button,
      destination: route)
  }
}

enum PottsEdit: String {
  case amount, currency, name, institution, digits, date
  func phrase(_ raw: String, currency: String, date: Date = Date()) -> String? {
    let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    switch self {
    case .amount:
      let normalized = s.replacingOccurrences(of: ",", with: ".")
      guard normalized.wholeMatch(of: /^[0-9]{1,16}(?:\.[0-9]{1,2})?$/) != nil,
        let amount = Decimal(string: normalized, locale: Locale(identifier: "en_US_POSIX")),
        amount > 0, ["DOP", "USD"].contains(currency)
      else { return nil }
      let formatted = amount.formatted(
        .number.locale(Locale(identifier: "en_US_POSIX")).grouping(.never).precision(
          .fractionLength(2)))
      return "eran " + (currency == "USD" ? "US$" : "RD$") + formatted
    case .currency: return s == "USD" ? "en dólares" : s == "DOP" ? "en pesos" : nil
    case .name: return (1...100).contains(s.count) ? "se llama " + s : nil
    case .institution: return s.isEmpty ? nil : "De la entidad " + s
    case .digits: return s.wholeMatch(of: /^[0-9]{4}$/) != nil ? "termina en " + s : nil
    case .date:
      guard ProductDraft.day(date) <= ProductDraft.day(Date()) else { return nil }
      return "fue el "
        + ProductDraft.day(date).split(separator: "-").reversed().joined(separator: "/")
    }
  }
  var error: String {
    switch self {
    case .amount: "Escribe un importe mayor que cero con hasta dos decimales."
    case .digits: "Escribe cuatro dígitos."
    case .name: "Escribe un nombre de 1 a 100 caracteres."
    case .date: "Elige hoy o una fecha anterior."
    default: "Elige una opción."
    }
  }
}

struct PottsRow: Identifiable {
  let id: String
  let label, value: String
  let edit: PottsEdit?
  var raw: String
  init(
    _ key: String, _ label: String, _ value: String, _ edit: PottsEdit? = nil, raw: String? = nil
  ) {
    id = key
    self.label = label
    self.value = value
    self.edit = edit
    self.raw = raw ?? value
  }
}
extension PottsDecision {
  var kindInfo: PottsKind? {
    let kind = args?.str("kind") ?? ""
    return operation == "transaction"
      ? PottsKind.transactions[kind]
      : operation == "create_account" ? PottsKind.accounts[kind] : nil
  }
  static let other: Set<String> = Set(
    "exchange_rate savings identity inbox_review reconcile_balance reconcile_card create_category rename_category confirm_bill loan_end recurring_expense percent_expenses stop_expense loan_schedule card_policy card_schedule confirm_statement generate_schedule create_party split_deposit classify_deposit opening_allocation hold_funds apply_custody snapshot create_commitment cancel_commitment payslip recurring_income stop_income create_budget approve_changes create_scenario copy_scenario simulate categorize undo_transaction edit_transaction edit_recurring_income edit_recurring_expense"
      .split(separator: " ").map(String.init))
  var currency: String { args?.firstBalance.str("currency") ?? "" }
  func rows(data: Dashboard?) -> [PottsRow] {
    if operation == "income_account", let a = args {
      return [
        PottsRow("income", "Ingreso", references?["target_id"] ?? "Ingreso recurrente"),
        PottsRow(
          "account", "Cuenta",
          references?["account_id"] ?? data?.accounts.first(where: { $0.id == a.str("account_id") }
          )?.name ?? "Sin indicar"),
      ]
    }
    guard let a = args, kindInfo != nil || Self.other.contains(operation ?? "") else { return [] }
    if operation == "edit_transaction" {
      // A name that comes empty is removed.
      return [PottsRow("target_id", "Movimiento", references?["target_id"] ?? "Movimiento")]
        + [("merchant", "Comercio", "Sin comercio"), ("description", "Concepto", "Sin concepto")]
        .filter { a[$0.0] != nil }.map { PottsRow($0.0, $0.1, a.str($0.0) ?? $0.2) }
    }
    if operation == "percent_expenses" {
      let preview = a["preview"]?.fields
      func items(_ value: PottsValue?) -> [PottsValue] {
        if case .array(let list) = value { return list }
        return []
      }
      let amounts = items(preview?["amounts"])
      return items(a["expenses"]).enumerated().compactMap { index, item in
        guard let share = item.fields, let percent = share.number("income_percent") else { return nil }
        // Null when an income has no exchange rate, zero when there is no income yet.
        let amount = amounts.indices.contains(index) ? ["v": amounts[index]].number("v") : nil
        return PottsRow(
          "share" + String(index), share.str("description") ?? "Gasto",
          IncomeShare.label(percent)
            + (amount.map { $0 > 0 ? " · ≈ " + Amount(value: $0).text("DOP") : "" } ?? ""))
      } + [
        PottsRow("starts_on", "Primer pago", LocalDay.text(a.str("starts_on") ?? "")),
        PottsRow("base", "Se calcula con", "Tus ingresos del mes"),
      ]
    }
    if operation == "hold_funds" {
      let who = references?["party_id"] ?? a.str("party_name") ?? "otra persona"
      func money(_ key: String, _ label: String) -> PottsRow? {
        a.number(key).map { PottsRow(key, label, Amount(value: $0).text(currency)) }
      }
      let others = (a.number("third_party_funds") ?? 0) - (a.number("amount") ?? 0)
      let raised = a.number("difference") != 0
      return [
        money("amount", "De " + who),
        PottsRow(
          "account_id", "Cuenta",
          references?["account_id"]
            ?? data?.accounts.first { $0.id == a.str("account_id") }?.name ?? "Cuenta"),
        raised ? money("previous_balance", "Saldo en Popps") : nil,
        raised ? money("actual_balance", "Saldo nuevo") : nil,
        others > 0
          ? PottsRow("others", "De otras personas", Amount(value: others).text(currency)) : nil,
        a.number("pending_classification") == 0
          ? nil : money("pending_classification", "Por identificar"),
        money("personal_after", "Tuyo en esa cuenta"),
      ].compactMap { $0 }
    }
    let account = operation == "create_account"
    let movement = operation == "transaction"
    let kind = a.str("kind")
    var rows = [PottsRow]()
    let moneyKey = account ? "opening_balance" : "amount"
    if let amount = a.firstBalance.number(moneyKey), !currency.isEmpty {
      let debt = account && (kind == "loan" || kind == "credit_card")
      let v = debt ? abs(amount) : amount
      let editable = (movement || account) && a["destination_amount"] == nil && a["balances"] == nil
      rows.append(
        PottsRow(
          "amount", debt ? "Deuda actual" : account ? "Saldo inicial" : "Importe",
          Amount(value: v).text(currency), editable ? .amount : nil,
          raw: NSDecimalNumber(decimal: v).stringValue))
    }
    if !currency.isEmpty {
      rows.append(
        PottsRow(
          "currency", "Moneda", currency,
          (movement || account) && a["balances"] == nil ? .currency : nil))
    }
    if let name = a.str("name") {
      rows.append(PottsRow("name", "Nombre", name, account ? .name : nil))
    }
    if account && kind != "cash" {
      let institution =
        references?["institution_id"]
        ?? data?.banks.first(where: { $0.id == a.str("institution_id") })?.name
      rows.append(
        PottsRow(
          "institution", "Institución", institution ?? "Agregar", .institution,
          raw: institution ?? ""))
      rows.append(
        PottsRow(
          "digits", "Terminación", a.str("last_four_digits") ?? "Agregar", .digits,
          raw: a.str("last_four_digits") ?? ""))
    }
    let titles = [
      "commitment_id": "Pago", "target_id": "Referencia", "purpose": "Propósito",
      "confirmed": "Confirmado", "usage_policy": "Uso", "is_savings": "Ahorro", "day": "Día",
      "day_of_week": "Día de semana", "payment_days_after_close": "Días tras el corte",
      "deadline": "Fecha límite", "start_date": "Inicio", "end_date": "Fin",
      "effective_on": "Aplica desde", "pay_date": "Fecha de pago", "paid_on": "Fecha de pago",
      "source": "Origen", "status": "Estado", "notes": "Notas", "merchant": "Comercio",
      "decision": "Decisión", "date": "Fecha", "category": "Categoría", "schedule_id": "Calendario",
      "budget_id": "Presupuesto", "scenario_id": "Escenario",
      "description": "Concepto", "account_id": "Cuenta", "destination_account_id": "Destino",
      "category_id": "Categoría", "party_id": "Beneficiario",
      "destination_currency": "Moneda de destino", "due_date": "Vencimiento", "starts_on": "Inicio",
      "ends_on": "Fin", "reason": "Motivo", "closing_day": "Día de corte",
      "pay_day": "Día de cobro", "second_day": "Segundo día",
      "weekday": "Día de la semana",
      "payment_day": "Día de pago", "annual_rate": "Tasa anual",
      "income_percent": "% de tus ingresos", "next_due_date": "Próximo pago",
      "last_due_date": "Última cuota", "day_of_month": "Día del mes", "frequency": "Frecuencia",
      "expense_type": "Tipo de gasto", "amount_type": "Importe", "action": "Acción",
      "expected_on": "Fecha prevista", "title": "Título", "rate": "Pesos por unidad", "month": "Mes", "year": "Año",
      "period": "Período", "kind": "Tipo",
    ]
    for key in [
      "description", "account_id", "destination_account_id", "category_id", "party_id",
      "destination_currency",
    ] + titles.keys.sorted() {
      if key == "kind" && kindInfo != nil || rows.contains(where: { $0.id == key }) { continue }
      let label =
        references?[key]
        ?? (key.hasSuffix("_id")
          ? data?.accounts.first(where: { $0.id == a.str(key) })?.name : a.str(key))
      if let label, UUID(uuidString: label) == nil, let title = titles[key] {
        let translations = [
          "monthly": "Mensual", "yearly": "Anual", "fixed": "Fijo", "variable": "Variable",
          "percent": "% de tus ingresos",
          "utility": "Servicio", "subscription": "Suscripción", "third_party": "Tercero",
          "personal": "Propio", "pending": "Por identificar", "bank": "Banco", "cash": "Efectivo",
          "credit_card": "Tarjeta", "loan": "Préstamo",
        ]
        let translated =
          ["frequency", "kind", "purpose", "amount_type", "expense_type", "usage_policy"].contains(
            key) ? translations[label] : nil
        rows.append(PottsRow(key, title, translated ?? label))
      }
    }
    for (key, label) in [
      ("net", "Neto"), ("gross", "Bruto"), ("limit", "Límite"), ("total", "Total"),
      ("minimum_payment", "Pago mínimo"),
      ("credit_limit", "Límite"),
      ("destination_amount", kind == "loan_payment" ? "Capital" : "Importe de destino"),
      ("previous_balance", "Saldo anterior"), ("actual_balance", "Saldo corregido"),
      ("previous_debt", "Deuda anterior"), ("actual_debt", "Deuda corregida"),
      ("principal", "Monto original"), ("installment", "Cuota"), ("difference", "Diferencia"),
      ("personal_after", "Saldo propio"), ("third_party_funds", "Fondos de terceros"),
      ("pending_classification", "Por clasificar"),
    ] {
      if let v = a.firstBalance.number(key) {
        rows.append(
          PottsRow(
            key, label,
            Amount(value: v).text(
              key == "destination_amount" ? a.str("destination_currency") ?? currency : currency)))
      }
    }
    if !account {
      if let bank = references?["institution_id"]
        ?? data?.banks.first(where: { $0.id == a.str("institution_id") })?.name
      {
        rows.append(PottsRow("institution", "Institución", bank))
      }
      if let digits = a.str("last_four_digits") {
        rows.append(PottsRow("digits", "Terminación", digits))
      }
    }
    if case .array(let parts) = a["allocations"] {
      for (index, item) in parts.enumerated() {
        guard let part = item.fields, let amount = part.number("amount") else { continue }
        let key = "allocations." + String(index)
        let label =
          references?[key]
          ?? (part.str("purpose") == "personal" ? "Propio" : "Distribución " + String(index + 1))
        rows.append(PottsRow(key, label, Amount(value: amount).text(currency)))
      }
    }
    if case .array(let balances) = a["balances"] {
      for (index, item) in balances.enumerated().dropFirst() {
        guard let balance = item.fields, let code = balance.str("currency"),
          let amount = balance.number("opening_balance")
        else { continue }
        let debt = kind == "loan" || kind == "credit_card"
        rows.append(
          PottsRow(
            "balance" + String(index), debt ? "Deuda en " + code : "Saldo en " + code,
            Amount(value: debt ? abs(amount) : amount).text(code)))
        if let limit = balance.number("credit_limit") {
          rows.append(
            PottsRow("limit" + String(index), "Límite en " + code, Amount(value: limit).text(code)))
        }
      }
    }
    if movement {
      let date =
        Self.date(a.str("occurred_at")) ?? Self.date(expires_at)?.addingTimeInterval(-900) ?? Date()
      rows.append(PottsRow("date", "Fecha", ProductDraft.day(date), .date))
    }
    return rows
  }
}
