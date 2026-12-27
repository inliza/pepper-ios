import Foundation

/// How to pay the cards with what there is until the next income. The API does the maths, in pesos.
struct CardPlan: Decodable, Sendable {
  enum Status: String, Decodable, Sendable { case none, enough, plan, short, needs }
  enum Strategy: String, Codable, Hashable, Sendable {
    /// The highest rate first, or the smallest debt first.
    case avalanche, snowball
  }
  struct Need: Decodable, Sendable {
    let account_id, name: String?
    let currency, field: String
  }
  struct Living: Decodable, Sendable { var amount, per_day, max: Amount }
  struct Card: Decodable, Identifiable, Sendable {
    let account_id, name, currency: String
    let debt: Amount
    var minimum, annual_rate: Amount?
    let due_date: String?
    var pay, extra: Amount
    let ends_on: String?
    var paused: Bool
    var id: String { account_id + currency }
  }
  struct Outcome: Decodable, Sendable {
    struct Month: Decodable, Sendable {
      let month: String
      let amount: Amount
    }
    let ends_on, tight_on: String?
    let interest: Amount?
    let months: [Month]
  }
  struct Option: Decodable, Identifiable, Sendable {
    let strategy: Strategy
    let account_id, name, currency: String
    var id: Strategy { strategy }
  }
  struct Missed: Decodable, Sendable {
    let description, due_date: String
    let missing: Amount
  }
  struct Move: Decodable, Sendable {
    let id: String?
    let group, description, currency, from, to: String
    let amount, left: Amount
  }

  var status: Status
  let as_of, through: String
  let next_payday: String?
  let days: Int
  var strategy: Strategy
  var needs: [Need]
  let available, bills, savings, minimums, short: Amount?
  var living: Living?
  var cards: [Card]
  let plan, only_minimums: Outcome?
  let options: [Option]
  let first_missed: Missed?
  let move: Move?
  var active, pause: Bool

  /// Cards whose data is still missing, once each.
  var incomplete: [Card] {
    cards.filter { card in
      needs.contains { $0.account_id == card.account_id && $0.currency == card.currency }
    }
  }
  /// The currency whose rate is needed before anything else.
  var missingRate: String? { needs.first { $0.field == "exchange_rate" }?.currency }
  /// Whether there is something to see beyond paying everything.
  var useful: Bool { active || [.plan, .short, .needs].contains(status) }
  /// "Azul y Verde", or "tus tarjetas" when there are more.
  var names: String {
    let names = cards.reduce(into: [String]()) { if !$0.contains($1.name) { $0.append($1.name) } }
    return names.count > 2 ? "tus tarjetas" : names.joined(separator: " y ")
  }
  /// "marzo", or "marzo de 2028" when it is more than a year away.
  func when(_ month: String) -> String {
    func index(_ text: String) -> Int {
      let parts = text.split(separator: "-").prefix(2).compactMap { Int($0) }
      return parts.count == 2 ? parts[0] * 12 + parts[1] : 0
    }
    let far = index(month) - index(as_of) > 11
    return LocalDay.text(month.prefix(7) + "-15", format: far ? "MMMM 'de' yyyy" : "MMMM").lowercased()
  }
  func ends(_ account: Wallet) -> String? {
    let ends = cards.filter { $0.account_id == account.id }.map(\.ends_on)
    guard !ends.isEmpty, !ends.contains(where: { $0 == nil }) else { return nil }
    return ends.compactMap { $0 }.max().map(when)
  }
}

extension Decimal {
  /// An estimate does not need its cents: hundreds are enough from a thousand on.
  var about: Decimal {
    var value = self
    var rounded = Decimal()
    NSDecimalRound(&rounded, &value, value >= 1000 ? -2 : 0, .plain)
    return rounded
  }
}

extension BudgetTip {
  /// The cards cannot be paid in full: this comes before any other advice.
  static func urgent(_ plan: CardPlan?) -> BudgetTip? {
    guard let plan else { return nil }
    let payday = plan.next_payday == nil ? "este mes" : "antes de cobrar"
    switch plan.status {
    case .short:
      guard let short = plan.short else { return nil }
      let first = plan.first_missed.map {
        " Lo primero que no cabe es \($0.description), el \(LocalDay.text($0.due_date).lowercased())."
      }
      return BudgetTip(
        text: "Te faltan \(short.text("DOP")) para cubrir lo mínimo \(payday)." + (first ?? ""),
        action: .plan("Ver opciones"))
    case .needs where plan.missingRate == nil:
      return BudgetTip(
        text: "No te alcanza para pagar las tarjetas completas. Para armarte un plan me faltan su pago mínimo y su tasa.",
        action: .plan("Completar datos"))
    case .plan where !plan.active:
      let extra = plan.cards.first { $0.extra.value > 0 }
      let kept = plan.living.map { " y dejar \($0.amount.text("DOP")) para tus gastos" } ?? ""
      return BudgetTip(
        text: "No te alcanza para pagar las tarjetas completas. Puedes cubrir los mínimos"
          + (extra.map { ", abonar \($0.extra.text($0.currency)) más a \($0.name)" } ?? "") + kept + ".",
        action: .plan("Ver plan"))
    default: return nil
    }
  }
  /// How the cards are going, when nothing else needs attention.
  static func calm(_ plan: CardPlan?) -> BudgetTip? {
    guard let plan, !plan.cards.isEmpty else { return nil }
    if plan.active, plan.status == .plan {
      let end = plan.plan?.ends_on.map { " Terminas de pagar las tarjetas en \(plan.when($0))." }
      return BudgetTip(text: "Vas con tu plan." + (end ?? ""), action: .plan("Ver plan"))
    }
    if plan.status == .enough, let living = plan.living {
      return BudgetTip(
        text: "Te alcanza para pagar completo lo que vence de tus tarjetas, sin intereses. Te quedan "
          + living.amount.text("DOP") + ".", action: .due("Ver pagos"))
    }
    return nil
  }
}

extension DashboardRepository {
  private struct PlanBody: Encodable {
    let strategy: CardPlan.Strategy
    let living_per_day: String?
    let pause: Bool
  }

  /// The plan in use, or what it would be with other choices. Asking changes nothing.
  func cardPlan(strategy: CardPlan.Strategy? = nil, living: Decimal? = nil) async throws -> CardPlan {
    #if DEBUG && targetEnvironment(simulator)
      if let plan = await DemoCardPlan.read(strategy, living) { return plan }
    #endif
    var query = [String]()
    if let strategy { query.append("strategy=" + strategy.rawValue) }
    if let living { query.append("living_per_day=" + NSDecimalNumber(decimal: living).stringValue) }
    return try await read("budget/card-plan" + (query.isEmpty ? "" : "?" + query.joined(separator: "&")))
  }

  func useCardPlan(_ strategy: CardPlan.Strategy, living: Decimal?, pause: Bool) async throws {
    #if DEBUG && targetEnvironment(simulator)
      if await DemoCardPlan.use(strategy, living, pause: pause) { return }
    #endif
    let body = PlanBody(
      strategy: strategy, living_per_day: living.map { NSDecimalNumber(decimal: $0).stringValue },
      pause: pause)
    let token = try await PepperSession.shared.bearer()
    _ = try await api.financeData(
      "budget/card-plan", bearer: token, payload: try JSONEncoder().encode(body), method: "PUT")
  }

  func stopCardPlan() async throws {
    #if DEBUG && targetEnvironment(simulator)
      if await DemoCardPlan.stop() { return }
    #endif
    let token = try await PepperSession.shared.bearer()
    _ = try await api.financeData("budget/card-plan", bearer: token, payload: nil, method: "DELETE")
  }

  func setCardTerms(_ card: String, currency: String, minimum: String, rate: String) async throws {
    #if DEBUG && targetEnvironment(simulator)
      if await DemoCardPlan.terms(card, currency: currency, minimum: minimum, rate: rate) { return }
    #endif
    try await save(
      "accounts/" + card + "/terms",
      body: ["currency": currency, "minimum_payment": minimum, "annual_rate": rate], method: "PATCH")
  }
}

#if DEBUG && targetEnvironment(simulator)
  /// An example plan. Its figures come written; only what is kept for expenses moves the extra.
  @MainActor enum DemoCardPlan {
    static var current: CardPlan? = ProcessInfo.processInfo.environment["PEPPER_TEST_CARD_PLAN"]
      .flatMap { try? JSONDecoder().decode(CardPlan.self, from: Data($0.utf8)) }

    static func read(_ strategy: CardPlan.Strategy?, _ living: Decimal?) -> CardPlan? {
      guard var plan = current else { return nil }
      if !plan.needs.isEmpty { plan.status = .needs }
      if let strategy { move(&plan, to: strategy) }
      if let living, let before = plan.living {
        let kept = min(before.max.value, living * Decimal(plan.days))
        let spare = before.max.value - kept
        plan.living?.amount = Amount(value: kept)
        plan.living?.per_day = Amount(value: living)
        let first = plan.options.first { $0.strategy == plan.strategy }?.account_id
        if let i = plan.cards.firstIndex(where: { $0.account_id == first }) {
          plan.cards[i].extra = Amount(value: spare)
          plan.cards[i].pay = Amount(value: (plan.cards[i].minimum?.value ?? 0) + spare)
        }
      }
      return plan
    }
    private static func move(_ plan: inout CardPlan, to strategy: CardPlan.Strategy) {
      let extra = plan.cards.reduce(Decimal.zero) { $0 + $1.extra.value }
      let first = plan.options.first { $0.strategy == strategy }?.account_id
      plan.strategy = strategy
      for i in plan.cards.indices {
        let more = plan.cards[i].account_id == first ? extra : 0
        plan.cards[i].extra = Amount(value: more)
        plan.cards[i].pay = Amount(value: (plan.cards[i].minimum?.value ?? 0) + more)
      }
    }
    static func use(_ strategy: CardPlan.Strategy, _ living: Decimal?, pause: Bool) -> Bool {
      guard var plan = read(strategy, living) else { return false }
      plan.active = true
      plan.pause = pause
      for i in plan.cards.indices { plan.cards[i].paused = pause }
      current = plan
      DemoBudget.follow(plan)
      for card in plan.cards { _ = DemoProducts.change(card.account_id) { $0["paused"] = pause } }
      return true
    }
    static func stop() -> Bool {
      guard var plan = current else { return false }
      plan.active = false
      for i in plan.cards.indices { plan.cards[i].paused = false }
      current = plan
      DemoBudget.follow(nil)
      for card in plan.cards { _ = DemoProducts.change(card.account_id) { $0["paused"] = false } }
      return true
    }
    static func terms(_ card: String, currency: String, minimum: String, rate: String) -> Bool {
      guard DemoProducts.active else { return false }
      current?.needs.removeAll { $0.account_id == card && $0.currency == currency }
      return DemoProducts.change(card, currency: currency) {
        $0["minimum_payment"] = minimum
        $0["annual_rate"] = rate
      }
    }
  }
#endif
