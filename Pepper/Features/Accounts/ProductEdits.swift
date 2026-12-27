import SwiftUI

/// When a card closes and when it is paid.
struct CardDates: Codable, Equatable, Sendable {
  let account_id: String
  let closing_day: Int
  var payment_day, payment_days_after_close: Int?

  var text: String {
    let close = "Corta el \(closing_day)"
    if let payment_day { return close + ", paga el \(payment_day)" }
    if let days = payment_days_after_close { return close + ", paga \(days) días después" }
    return close
  }
}

/// What the bank says today, against what Popps has.
struct BalanceCorrection {
  let account: Wallet
  var amount: String

  init(account: Wallet) {
    self.account = account
    let start = Self.current(account).map { max(0, $0) }
    amount = start.map { NSDecimalNumber(decimal: $0).stringValue } ?? ""
  }

  var debt: Bool { ["credit_card", "loan"].contains(account.kind) }
  var operation: String {
    switch account.kind {
    case "credit_card": "reconcile_card"
    case "loan": "reconcile_loan"
    default: "reconcile_balance"
    }
  }
  /// The debt, or the whole balance with the money of others.
  static func current(_ account: Wallet) -> Decimal? {
    guard let balance = account.balance?.value else { return nil }
    switch account.kind {
    case "credit_card": return account.credit_limit.map { $0.value - balance }
    case "loan": return -balance
    default: return balance
    }
  }
  /// Money in the account that is not the user's, or not classified yet.
  var reserved: Decimal {
    guard !debt, let balance = account.balance, let own = account.personal_balance else { return 0 }
    return max(0, balance.value - own.value)
  }
  var difference: Decimal? {
    guard let current = Self.current(account), let text = ProductDraft.decimal(amount),
      let value = Decimal(string: text, locale: Locale(identifier: "en_US_POSIX"))
    else { return nil }
    return value - current
  }
  var problem: String? {
    guard let difference, let current = Self.current(account) else { return nil }
    return reserved > 0 && current + difference < reserved
      ? "No alcanza para los " + Amount(value: reserved).text(account.currency)
        + " que guardas de otros en esta cuenta. Cámbialo en Dinero de otros." : nil
  }
  var arguments: [String: String]? {
    guard let difference, difference != 0, problem == nil, let value = ProductDraft.decimal(amount)
    else { return nil }
    return [
      "account_id": account.id, "currency": account.currency,
      debt ? "actual_debt" : "actual_balance": value, "reason": "Corregido desde la app",
    ]
  }
}

struct CardPayment {
  let card: Wallet
  var amount: String

  init(card: Wallet) {
    self.card = card
    amount = card.debt.map { NSDecimalNumber(decimal: $0).stringValue } ?? ""
  }

  static func sources(for card: Wallet, in all: [Wallet]) -> [Wallet] {
    TransferDraft.accounts(all).filter { $0.currency == card.currency }
  }
  func payload(from source: Wallet, requestID: String, now: Date = .now) -> [String: String]? {
    guard card.kind == "credit_card", !Self.sources(for: card, in: [source]).isEmpty,
      let value = ProductDraft.decimal(amount, positive: true)
    else { return nil }
    return [
      "kind": "card_payment", "account_id": source.id, "destination_account_id": card.id,
      "currency": card.currency, "amount": value, "description": "Pago de " + card.name,
      "occurred_at": now.ISO8601Format(), "external_id": "pepper-card-payment:" + requestID,
    ]
  }
}

extension DashboardRepository {
  private struct OperationRequest: Encodable {
    let operation: String
    let args: [String: String]
  }

  /// The same correction the assistant prepares. The user already saw the difference.
  func correct(_ correction: BalanceCorrection) async throws {
    guard let args = correction.arguments else { throw APIClient.APIError.invalidResponse }
    #if DEBUG && targetEnvironment(simulator)
      if await DemoProducts.correct(correction) { return }
    #endif
    try await run(correction.operation, args)
  }

  /// Prepares and confirms an operation whose result the user already saw in the sheet.
  func run(_ operation: String, _ args: [String: String]) async throws {
    let token = try await PepperSession.shared.bearer()
    let data = try await api.financeData(
      "agent/operations", bearer: token,
      payload: JSONEncoder().encode(OperationRequest(operation: operation, args: args)),
      method: "POST")
    let proposal = try JSONDecoder().decode(PottsDecision.self, from: data).proposal_id
    guard try await decide(proposal, confirm: true).state == "completed" else {
      throw APIClient.APIError.invalidResponse
    }
  }

  func rename(_ account: Wallet, to name: String) async throws {
    #if DEBUG && targetEnvironment(simulator)
      if await DemoProducts.change(account.id, { $0["name"] = name }) { return }
    #endif
    try await save("accounts/" + account.id, body: ["name": name], method: "PATCH")
  }

  func setCardLimit(_ card: Wallet, to limit: String) async throws {
    #if DEBUG && targetEnvironment(simulator)
      if await DemoProducts.limit(card, to: limit) { return }
    #endif
    try await save(
      "accounts/" + card.id + "/limit", body: ["currency": card.currency, "credit_limit": limit],
      method: "PATCH")
  }

  func addCurrency(_ currency: String, to card: Wallet, limit: String, debt: String) async throws {
    #if DEBUG && targetEnvironment(simulator)
      if await DemoProducts.add(currency, to: card, limit: limit, debt: debt) { return }
    #endif
    do {
      try await save(
        "accounts/" + card.id + "/currencies",
        body: ["currency": currency, "credit_limit": limit, "debt": debt], method: "POST")
    } catch APIClient.APIError.conflict {
      // An earlier attempt was stored even though its response was lost.
    }
  }

  func setLoanDay(_ day: Int, next: String, for loan: LoanBody) async throws {
    #if DEBUG && targetEnvironment(simulator)
      if await DemoProducts.loanDay(day, next: next, for: loan) { return }
    #endif
    struct Change: Encodable {
      let payment_day: Int
      let next_due_date: String
    }
    let token = try await PepperSession.shared.bearer()
    _ = try await api.financeData(
      "schedules/loans/" + loan.account_id, bearer: token,
      payload: try JSONEncoder().encode(Change(payment_day: day, next_due_date: next)), method: "PATCH")
  }

  func setCardDates(_ dates: CardDates, replacing: Bool) async throws {
    #if DEBUG && targetEnvironment(simulator)
      if await DemoProducts.dates(dates) { return }
    #endif
    struct Change: Encodable {
      let closing_day: Int
      let payment_day, payment_days_after_close: Int?
    }
    let encoder = JSONEncoder()
    let payload =
      replacing
      ? try encoder.encode(
        Change(
          closing_day: dates.closing_day, payment_day: dates.payment_day,
          payment_days_after_close: dates.payment_days_after_close))
      : try encoder.encode(dates)
    let token = try await PepperSession.shared.bearer()
    _ = try await api.financeData(
      replacing ? "schedules/cards/" + dates.account_id : "schedules/cards", bearer: token,
      payload: payload, method: replacing ? "PATCH" : "POST")
  }
}

/// A sheet that saves one change of a product or movement and says what happened.
struct ProductEditSheet<Fields: View>: View {
  let title, action: String
  let valid: Bool
  let save: () async throws -> Void
  let saved: () -> Void
  let model: DashboardModel
  /// Opens whole when half the screen would hide a figure.
  var tall = false
  @ViewBuilder let fields: () -> Fields
  @State private var saving = false
  @State private var error: String?
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    PepperSheet(
      title: title, action: action, saving: saving, disabled: !valid, message: error,
      submit: { Task { await submit() } }, content: fields)
      .presentationDetents(tall ? [.large] : [.medium, .large])
  }

  private func submit() async {
    guard valid, !saving else { return }
    saving = true
    error = nil
    defer { saving = false }
    do {
      try await save()
    } catch APIClient.APIError.unauthorized {
      error = "Tu sesión venció. Cierra sesión y vuelve a entrar."
      return
    } catch {
      self.error = "No pudimos guardar el cambio. Revisa los datos y la conexión."
      return
    }
    saved()
    dismiss()
    await model.reload()
  }
}

private struct SheetNote: View {
  let text: String
  var error = false
  init(_ text: String, error: Bool = false) {
    self.text = text
    self.error = error
  }
  var body: some View {
    Text(text).font(.footnote).foregroundStyle(error ? Color.pepperError : Color.welcomeCaption)
      .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 10)
  }
}

struct CorrectionSheet: View {
  let model: DashboardModel
  let saved: (String) -> Void
  @State private var draft: BalanceCorrection

  init(model: DashboardModel, account: Wallet, saved: @escaping (String) -> Void) {
    self.model = model
    self.saved = saved
    _draft = State(initialValue: BalanceCorrection(account: account))
  }

  var body: some View {
    let account = draft.account
    ProductEditSheet(
      title: draft.debt ? "Corregir lo que debes" : "Corregir balance", action: "Guardar",
      valid: draft.arguments != nil, save: { try await model.repository.correct(draft) },
      saved: { saved(draft.debt ? "Deuda corregida." : "Balance corregido.") }, model: model
    ) {
      PepperAmount(
        label: draft.debt ? "Lo que debes hoy"
          : account.kind == "cash" ? "Lo que tienes hoy" : "Lo que dice tu banco hoy",
        currency: account.currency, amount: $draft.amount, suggested: true
      ).padding(.bottom, 12)
      if let problem = draft.problem {
        SheetNote(problem, error: true)
      } else if let change = draft.difference, change != 0 {
        AdaptiveRow {
          Text(change > 0 ? "Popps le suma" : "Popps le resta")
        } value: {
          Text(Amount(value: abs(change)).text(account.currency)).monospacedDigit()
        }.padding(.vertical, 8).accessibilityIdentifier("correctionDifference")
      }
      if draft.reserved > 0 {
        SheetNote(
          "Escribe el total, con los " + Amount(value: draft.reserved).text(account.currency)
            + " que guardas de otros.")
      }
      SheetNote(
        draft.debt
          ? "Escribe toda la deuda, no el pago mínimo. No se registra como pago ni como gasto."
          : "No se registra como ingreso ni como gasto. Si te falta un movimiento, mejor regístralo.")
    }
  }
}

struct RenameSheet: View {
  let model: DashboardModel
  let account: Wallet
  let saved: (String) -> Void
  @State private var name = ""

  private var valid: String? {
    let text = name.trimmingCharacters(in: .whitespacesAndNewlines)
    return (1...100).contains(text.utf16.count) && text != account.name ? text : nil
  }

  var body: some View {
    ProductEditSheet(
      title: "Cambiar nombre", action: "Guardar nombre", valid: valid != nil,
      save: { if let valid { try await model.repository.rename(account, to: valid) } },
      saved: { saved("Nombre cambiado.") }, model: model
    ) {
      PepperRow(label: "Nombre") {
        TextField("Nombre", text: $name).accessibilityLabel("Nombre del producto")
      }
    }.onAppear { name = account.name }
  }
}

struct CardLimitSheet: View {
  let model: DashboardModel
  let card: Wallet
  let saved: (String) -> Void
  @State private var limit: String

  init(model: DashboardModel, card: Wallet, saved: @escaping (String) -> Void) {
    self.model = model
    self.card = card
    self.saved = saved
    _limit = State(
      initialValue: card.credit_limit.map { NSDecimalNumber(decimal: $0.value).stringValue } ?? "")
  }

  private var valid: String? {
    guard let text = ProductDraft.decimal(limit, positive: true),
      Decimal(string: text, locale: Locale(identifier: "en_US_POSIX")) != card.credit_limit?.value
    else { return nil }
    return text
  }

  var body: some View {
    ProductEditSheet(
      title: "Cambiar límite", action: "Guardar límite", valid: valid != nil,
      save: { if let valid { try await model.repository.setCardLimit(card, to: valid) } },
      saved: { saved("Límite cambiado.") }, model: model
    ) {
      PepperAmount(
        label: "Límite de crédito", currency: card.currency, amount: $limit, suggested: true
      ).padding(.bottom, 12)
      SheetNote("Cambia cuánto te queda disponible. Lo que debes sigue igual.")
    }
  }
}

/// What the statement asks for as a minimum, and what the debt costs.
struct CardTermsSheet: View {
  let model: DashboardModel
  let card: Wallet
  let saved: (String) -> Void
  @State private var terms: CardTerms

  init(model: DashboardModel, card: Wallet, saved: @escaping (String) -> Void) {
    self.model = model
    self.card = card
    self.saved = saved
    _terms = State(initialValue: CardTerms(card.minimum_payment, card.annual_rate))
  }

  var body: some View {
    ProductEditSheet(
      title: "Pago mínimo y tasa", action: "Guardar",
      valid: terms.value != nil && terms != CardTerms(card.minimum_payment, card.annual_rate),
      save: {
        guard let value = terms.value else { return }
        try await model.repository.setCardTerms(
          card.id, currency: card.currency, minimum: value.minimum, rate: value.rate)
      },
      saved: { saved("Datos guardados.") }, model: model
    ) {
      CardTermsFields(terms: $terms, name: card.name, currency: card.currency)
      SheetNote("Están en tu estado de cuenta. Popps los usa para tu plan de pagos. Lo que debes sigue igual.")
    }
  }
}

/// Another debt and limit in the same card.
struct CardCurrencySheet: View {
  let model: DashboardModel
  let card: Wallet
  let currency: String
  let saved: (String) -> Void
  @State private var limit = ""
  @State private var debt = ""

  private var name: String { ProductDetail.named(currency).lowercased() }
  private var valid: (limit: String, debt: String)? {
    guard let limit = ProductDraft.decimal(limit, positive: true),
      let debt = debt.isEmpty ? "0" : ProductDraft.decimal(debt)
    else { return nil }
    return (limit, debt)
  }

  var body: some View {
    ProductEditSheet(
      title: "Agregar " + name, action: "Agregar " + name, valid: valid != nil,
      save: {
        guard let valid else { return }
        try await model.repository.addCurrency(currency, to: card, limit: valid.limit, debt: valid.debt)
      },
      saved: { saved("Tu tarjeta ya tiene " + name + ".") }, model: model
    ) {
      PepperAmount(label: "Límite en " + name, currency: currency, amount: $limit)
        .padding(.bottom, 12)
      PepperRow(label: "Lo que debes hoy") {
        PepperNumericField(text: $debt, title: "Lo que debes en " + name, placeholder: "0")
      }
      SheetNote(card.name + " sigue siendo una sola tarjeta, con el mismo corte y pago. Lo que debes no se registra como gasto.")
    }
  }
}

struct CardDatesSheet: View {
  private enum Rule: String, CaseIterable, Identifiable {
    case day = "Un día fijo"
    case after = "Días tras el corte"
    var id: Self { self }
  }
  let model: DashboardModel
  let card: Wallet
  let current: CardDates?
  let saved: (String) -> Void
  @State private var closing = 15
  @State private var rule = Rule.day
  @State private var payment = 5
  @State private var days = 20

  private var dates: CardDates {
    CardDates(
      account_id: card.id, closing_day: closing, payment_day: rule == .day ? payment : nil,
      payment_days_after_close: rule == .after ? days : nil)
  }

  var body: some View {
    ProductEditSheet(
      title: "Corte y pago", action: "Guardar fechas", valid: dates != current,
      save: { try await model.repository.setCardDates(dates, replacing: current != nil) },
      saved: { saved("Fechas guardadas.") }, model: model
    ) {
      picker("Día de corte", $closing, 1...31)
      PepperRow(label: "Se paga") {
        Picker("Se paga", selection: $rule) {
          ForEach(Rule.allCases) { Text($0.rawValue).tag($0) }
        }.labelsHidden()
      }
      if rule == .day {
        picker("Día de pago", $payment, 1...31)
      } else {
        picker("Días tras el corte", $days, 1...60)
      }
      SheetNote("Con esto Popps calcula tu próximo pago. Los pagos que ya registraste no cambian.")
    }
    .onAppear {
      guard let current else { return }
      closing = current.closing_day
      rule = current.payment_days_after_close == nil ? .day : .after
      payment = current.payment_day ?? payment
      days = current.payment_days_after_close ?? days
    }
  }

  private func picker(_ title: String, _ value: Binding<Int>, _ range: ClosedRange<Int>) -> some View {
    PepperRow(label: title) {
      Picker(title, selection: value) { ForEach(range, id: \.self) { Text(String($0)).tag($0) } }
        .labelsHidden()
    }
  }
}

/// Moves the instalments that are not paid yet to another day of the month.
struct LoanDaySheet: View {
  let model: DashboardModel
  let loan: LoanBody
  let saved: (String) -> Void
  @State private var day: Int
  @State private var next = ""

  init(model: DashboardModel, loan: LoanBody, saved: @escaping (String) -> Void) {
    self.model = model
    self.loan = loan
    self.saved = saved
    _day = State(initialValue: loan.day ?? 1)
  }

  private var options: [String] {
    LoanDay.options(day, upcoming: loan.upcoming, today: ProductDraft.day(.now))
  }
  private var chosen: String { options.contains(next) ? next : options.first ?? "" }

  var body: some View {
    ProductEditSheet(
      title: "Día de pago", action: "Guardar día",
      valid: !chosen.isEmpty && (day != loan.day || chosen != loan.upcoming),
      save: { try await model.repository.setLoanDay(day, next: chosen, for: loan) },
      saved: { saved("Día de pago cambiado.") }, model: model
    ) {
      PepperRow(label: "Se paga el día") {
        Picker("Se paga el día", selection: $day) {
          ForEach(1...31, id: \.self) { Text($0 == 31 ? "31 o último" : String($0)).tag($0) }
        }.labelsHidden()
      }
      PepperRow(label: "Próxima cuota") {
        Picker("Próxima cuota", selection: Binding(get: { chosen }, set: { next = $0 })) {
          ForEach(options, id: \.self) {
            Text(LocalDay.text($0, format: "d MMM yyyy").lowercased()).tag($0)
          }
        }.labelsHidden()
      }
      SheetNote(
        day > 28
          ? "En los meses más cortos se paga el último día. Las cuotas que ya pagaste no cambian."
          : "Las cuotas que ya pagaste no cambian.")
    }
  }
}

/// A payment to a card that has no statement waiting for it.
struct CardPaymentSheet: View {
  let model: DashboardModel
  let saved: (String) -> Void
  @State private var draft: CardPayment
  @State private var source = ""
  @State private var requestID = UUID().uuidString

  init(model: DashboardModel, card: Wallet, amount: Decimal? = nil, saved: @escaping (String) -> Void) {
    self.model = model
    self.saved = saved
    var draft = CardPayment(card: card)
    if let amount { draft.amount = NSDecimalNumber(decimal: amount).stringValue }
    _draft = State(initialValue: draft)
  }

  private var sources: [Wallet] { CardPayment.sources(for: draft.card, in: model.data?.accounts ?? []) }
  private var payload: [String: String]? {
    sources.first { $0.key == source }.flatMap { draft.payload(from: $0, requestID: requestID) }
  }

  var body: some View {
    ProductEditSheet(
      title: "Pagar " + draft.card.name, action: "Registrar pago", valid: payload != nil,
      save: { if let payload { try await pay(payload) } },
      saved: { saved("Pago registrado.") }, model: model
    ) {
      PepperAmount(
        label: "Monto pagado", currency: draft.card.currency, amount: $draft.amount, suggested: true
      ).padding(.bottom, 12)
      if sources.isEmpty {
        SheetNote("Agrega una cuenta o efectivo en " + draft.card.currency + " para registrar el pago.")
      } else {
        AccountPicker(label: "Sale de", accounts: sources, data: model.data, selection: $source)
      }
      SheetNote("Popps lo registra. No mueve dinero en tu banco ni cuenta como otro gasto.")
    }.onAppear { if sources.count == 1 { source = sources[0].key } }
  }

  private func pay(_ payload: [String: String]) async throws {
    #if DEBUG && targetEnvironment(simulator)
      if DemoProducts.pay(draft, from: source) { return }
    #endif
    do {
      _ = try await model.repository.recordTransaction(payload)
    } catch APIClient.APIError.conflict {
      // An earlier attempt with this identifier was stored even though its response was lost.
    }
  }
}

#if DEBUG && targetEnvironment(simulator)
  /// The products of the demo. Changes last until the app closes.
  @MainActor enum DemoProducts {
    static let active = ProcessInfo.processInfo.arguments.contains("-PepperDemoUITest")
    private static var rows = read("PEPPER_TEST_ACCOUNTS") as? [[String: Any]] ?? []
    private static var cards: [CardDates] = decode(read("PEPPER_TEST_CARDS")) ?? []
    static var wallets: [Wallet] { decode(rows) ?? [] }
    static var dates: [CardDates] { cards }
    private static var held = read("PEPPER_TEST_CUSTODY") as? [[String: Any]] ?? []
    static var custody: [CustodyRow] { decode(held) ?? [] }
    static func hold(_ money: HeldMoney) -> Bool {
      guard active, let total = money.total, let theirs = money.theirs, let own = money.own else {
        return false
      }
      let account = money.account
      let id = money.owner?.id ?? money.name
      held.removeAll {
        $0["party_id"] as? String == id && $0["account_id"] as? String == account.id
      }
      held.append([
        "party_id": id, "party_name": money.owner?.name ?? money.name, "account_id": account.id,
        "account_name": account.name, "currency": account.currency, "kind": "third_party",
        "amount": NSDecimalNumber(decimal: theirs).stringValue,
      ])
      return change(account.id, currency: account.currency) { row in
        row["balance"] = NSDecimalNumber(decimal: total).stringValue
        row["personal_balance"] = NSDecimalNumber(decimal: own).stringValue
      }
    }
    private(set) static var loans: [LoanBody] = decode(read("PEPPER_TEST_LOANS")) ?? []
    static func loanDay(_ day: Int, next: String, for loan: LoanBody) -> Bool {
      guard active, let i = loans.firstIndex(where: { $0.account_id == loan.account_id }) else {
        return false
      }
      loans[i].payment_day = day
      loans[i].upcoming_due_date = next
      return true
    }

    private static func read(_ key: String) -> Any {
      let json = ProcessInfo.processInfo.environment[key] ?? "[]"
      return (try? JSONSerialization.jsonObject(with: Data(json.utf8))) ?? []
    }
    private static func decode<T: Decodable>(_ value: Any) -> T? {
      (try? JSONSerialization.data(withJSONObject: value))
        .flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }

    static func change(_ id: String, currency: String? = nil, _ edit: (inout [String: Any]) -> Void) -> Bool {
      guard active else { return false }
      for i in rows.indices
      where rows[i]["id"] as? String == id
        && (currency == nil || rows[i]["currency"] as? String == currency)
      { edit(&rows[i]) }
      return true
    }
    private static func add(_ delta: Decimal, to account: Wallet, limit: String? = nil) -> Bool {
      change(account.id, currency: account.currency) { row in
        for key in ["balance", "personal_balance"] {
          if let text = row[key] as? String, let value = Decimal(string: text) {
            row[key] = NSDecimalNumber(decimal: value + delta).stringValue
          }
        }
        if let limit { row["credit_limit"] = limit }
      }
    }
    static func record(_ alert: BankAlert) {
      guard let amount = alert.draft.amount?.value,
        let account = wallets.first(where: {
          $0.id == alert.draft.account_id && $0.currency == alert.draft.currency
        })
      else { return }
      _ = add(alert.isIncome ? amount : -amount, to: account)
    }
    static func correct(_ correction: BalanceCorrection) -> Bool {
      let delta = correction.difference ?? 0
      return add(correction.debt ? -delta : delta, to: correction.account)
    }
    static func limit(_ card: Wallet, to limit: String) -> Bool {
      add((Decimal(string: limit) ?? 0) - (card.credit_limit?.value ?? 0), to: card, limit: limit)
    }
    static func add(_ currency: String, to card: Wallet, limit: String, debt: String) -> Bool {
      guard active, var row = rows.first(where: { $0["id"] as? String == card.id }) else { return false }
      let left = (Decimal(string: limit) ?? 0) - (Decimal(string: debt) ?? 0)
      row["currency"] = currency
      row["credit_limit"] = limit
      row["balance"] = NSDecimalNumber(decimal: left).stringValue
      rows.append(row)
      return true
    }
    static func dates(_ next: CardDates) -> Bool {
      guard active else { return false }
      cards.removeAll { $0.account_id == next.account_id }
      cards.append(next)
      return true
    }
    static func pay(_ payment: CardPayment, from key: String) -> Bool {
      guard active, let amount = TransferDraft.number(payment.amount),
        let source = wallets.first(where: { $0.key == key })
      else { return false }
      return add(-amount, to: source) && add(amount, to: payment.card)
    }
  }
#endif
