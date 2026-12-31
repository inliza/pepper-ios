import Foundation

/// A bank notice waiting for the owner's decision. It never changes a balance on its own.
struct BankAlert: Decodable, Identifiable, Sendable {
  struct Draft: Decodable, Sendable {
    var kind, currency, occurred_at, last_four, account_id, category_id: String?
    /// Who was paid or who paid, as the bank says it.
    var description: String?
    /// What the user wants to call it.
    var concept: String?
    /// Digits of the card used. A debit card does not share them with its account.
    var card: String?
    /// "own" when the money moved between accounts of the same person.
    var transfer: String?
    var amount: Amount?
  }
  struct Account: Decodable, Sendable {
    let id, name, kind: String
    let last_four_digits: String?
  }
  struct PendingMatch: Decodable, Sendable {
    let code: String
    let description, occurred_at: String?
  }
  struct Duplicate: Decodable, Sendable {
    let id, description, currency, occurred_at: String
    let amount: Amount
  }

  let code, bank, status: String
  let version: Int
  let extraction: String?
  var draft: Draft
  let account: Account?
  let missing: [String]
  let pending_matches: [PendingMatch]
  let possible_duplicates: [Duplicate]
  /// Missing in the answers of an older server.
  var links: [NoticeLink]?
  struct Category: Decodable, Equatable, Sendable { let id, name: String }
  /// The one it takes by its name when nobody chose another.
  var suggested_category: Category?

  /// The category it will be recorded in, when its name is known.
  func category(in data: Dashboard?) -> Category? {
    guard !isIncome else { return nil }
    guard let id = draft.category_id else { return suggested_category }
    return data?.budget?.categories.first { $0.category_id == id }.map { Category(id: id, name: $0.category) }
  }

  var id: String { code }
  var isPending: Bool { status == "pending" }
  var isIncome: Bool { draft.kind == "income" }
  /// Rejected or cancelled charges, transfers and card payments cannot be recorded from a notice.
  var isUnsupported: Bool { extraction == "unsupported" }
  var hasMatches: Bool { !pending_matches.isEmpty || !possible_duplicates.isEmpty }
  var title: String {
    draft.concept ?? draft.description.map(Counterpart.calm) ?? "Aviso sin comercio"
  }

  var amountText: String? {
    guard let amount = draft.amount, let currency = draft.currency else { return nil }
    let sign = draft.kind == "income" ? "+ " : draft.kind == "expense" ? "− " : ""
    return sign + amount.text(currency)
  }
  var accountText: String? {
    guard let account else {
      return draft.last_four.map { "·· " + $0 } ?? draft.card.map { "Tarjeta ·· " + $0 }
    }
    return account.name + (account.last_four_digits.map { " ·· " + $0 } ?? "")
  }
  var dateText: String? { draft.occurred_at.map { Self.date($0) } }

  /// Names the year only when it is not the current one.
  static func date(_ raw: String, now: Date = .now) -> String {
    let current = LocalDay.text(raw, format: "yyyy") == String(ProductDraft.day(now).prefix(4))
    return LocalDay.text(raw, format: current ? "d MMM · h:mm a" : "d MMM yyyy · h:mm a")
  }

  /// Why the notice cannot be accepted yet. Nil when it is ready.
  func blocker(now: Date = .now) -> String? {
    if draft.transfer == "own" {
      return "Es dinero entre tus cuentas. Si falta, regístralo como transferencia en Productos y descarta el aviso."
    }
    if isUnsupported {
      return "Este aviso no se puede registrar desde aquí. Revísalo con tu banco y descártalo."
    }
    if !missing.isEmpty {
      let names = [
        "amount": "monto", "currency": "moneda", "kind": "tipo", "description": "comercio",
        "occurred_at": "fecha", "account_id": "cuenta",
      ]
      return "Falta " + missing.map { names[$0] ?? $0 }.formatted(
        .list(type: .and).locale(Locale(identifier: "es_DO")))
    }
    if let date = PottsDecision.date(draft.occurred_at), date > now {
      return "La fecha está en el futuro"
    }
    if isIncome, account?.kind != "bank" {
      return "Un ingreso debe ir a una cuenta de banco"
    }
    return nil
  }
}

struct Alerts: Decodable, Sendable {
  let items: [BankAlert]
  let has_more: Bool
}

struct AlertChanges: Encodable, Equatable, Sendable {
  enum Field: Equatable, Sendable { case keep, clear, set(String) }
  var kind, amount, currency, occurred_at, account_id: String?
  var description = Field.keep
  var concept = Field.keep
  var category = Field.keep

  var isEmpty: Bool { self == AlertChanges() }

  private enum CodingKeys: String, CodingKey {
    case kind, amount, currency, description, concept, occurred_at, account_id, category_id
  }
  func encode(to encoder: Encoder) throws {
    var c = encoder.container(keyedBy: CodingKeys.self)
    try c.encodeIfPresent(kind, forKey: .kind)
    try c.encodeIfPresent(amount, forKey: .amount)
    try c.encodeIfPresent(currency, forKey: .currency)
    try c.encodeIfPresent(occurred_at, forKey: .occurred_at)
    try c.encodeIfPresent(account_id, forKey: .account_id)
    for (field, key) in [
      (description, CodingKeys.description), (concept, .concept), (category, .category_id),
    ] {
      switch field {
      case .keep: break
      case .clear: try c.encodeNil(forKey: key)
      case .set(let value): try c.encode(value, forKey: key)
      }
    }
  }
}

struct AlertReview: Encodable, Equatable, Sendable {
  enum Decision: String, Encodable, Sendable { case accept, edit, discard }
  let code: String
  let version: Int
  let decision: Decision
  var changes: AlertChanges?
  /// The owner compared the matches and says this is another movement.
  var distinct: Bool?
  /// The owner says the income is their own money.
  var personal: Bool?
  /// The expected deposit or bill that it pays.
  var link: NoticeLink.Ref?

  /// `concept` and `category` are what the user chose while reviewing it. Nothing else changes in that step.
  static func accept(
    _ alert: BankAlert, link: NoticeLink.Ref? = nil, concept: AlertChanges.Field = .keep,
    category: AlertChanges.Field = .keep
  ) -> AlertReview {
    let changes = AlertChanges(concept: concept, category: category)
    return AlertReview(
      code: alert.code, version: alert.version, decision: .accept,
      changes: changes.isEmpty ? nil : changes,
      distinct: alert.hasMatches ? true : nil, personal: alert.isIncome ? true : nil, link: link)
  }
  static func discard(_ alert: BankAlert) -> AlertReview {
    AlertReview(code: alert.code, version: alert.version, decision: .discard)
  }
  static func edit(_ alert: BankAlert, _ changes: AlertChanges) -> AlertReview {
    AlertReview(code: alert.code, version: alert.version, decision: .edit, changes: changes)
  }
}

/// A review is prepared and then confirmed, as in Potts, so both follow the same server rules.
protocol InboxAPI: Sendable {
  func alerts(status: String, page: Int) async throws -> Alerts
  func prepare(_ review: AlertReview) async throws -> UUID
  func confirm(_ proposal: UUID) async throws
}

extension DashboardRepository: InboxAPI {
  private struct ListQuery: Encodable {
    let status: String
    let page: Int
  }
  private struct ReviewRequest: Encodable {
    let operation = "inbox_review"
    let args: AlertReview
  }

  func alerts(status: String, page: Int) async throws -> Alerts {
    #if DEBUG && targetEnvironment(simulator)
      if DemoInbox.active { return await DemoInbox.shared.alerts(status) }
    #endif
    let data = try await send("inbox/list", ListQuery(status: status, page: page))
    return try JSONDecoder().decode(Alerts.self, from: data)
  }

  func prepare(_ review: AlertReview) async throws -> UUID {
    #if DEBUG && targetEnvironment(simulator)
      if DemoInbox.active { return await DemoInbox.shared.prepare(review) }
    #endif
    let data = try await send("agent/operations", ReviewRequest(args: review))
    return try JSONDecoder().decode(PottsDecision.self, from: data).proposal_id
  }

  func confirm(_ proposal: UUID) async throws {
    #if DEBUG && targetEnvironment(simulator)
      if DemoInbox.active { return await DemoInbox.shared.confirm(proposal) }
    #endif
    guard try await decide(proposal, confirm: true).state == "completed" else {
      throw APIClient.APIError.invalidResponse
    }
  }

  private func send<T: Encodable>(_ path: String, _ body: T) async throws -> Data {
    let payload = try JSONEncoder().encode(body)
    let token = try await PepperSession.shared.bearer()
    return try await api.financeData(path, bearer: token, payload: payload, method: "POST")
  }
}

#if DEBUG && targetEnvironment(simulator)
  /// In-memory notices for the interface tests. Accept and discard move them between lists.
  actor DemoInbox {
    static let shared = DemoInbox()
    static var active: Bool { ProcessInfo.processInfo.arguments.contains("-PepperDemoUITest") }
    private var moved: [String: String] = [:]
    private var reviews: [UUID: AlertReview] = [:]
    private var rows = DemoInbox.list("PEPPER_TEST_INBOX")
    private var items: [BankAlert] {
      let data = try? JSONSerialization.data(withJSONObject: rows)
      return data.flatMap { try? JSONDecoder().decode([BankAlert].self, from: $0) } ?? []
    }
    private static func list(_ name: String) -> [[String: Any]] {
      let json = ProcessInfo.processInfo.environment[name] ?? "[]"
      return (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [[String: Any]] ?? []
    }
    /// As the server does: the changes complete the notice, which stays pending.
    private func edit(_ review: AlertReview) {
      guard let i = rows.firstIndex(where: { $0["code"] as? String == review.code }),
        let data = try? JSONEncoder().encode(review.changes),
        let changes = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
      else { return }
      let draft = (rows[i]["draft"] as? [String: Any] ?? [:]).merging(changes) { $1 }
      rows[i]["draft"] = draft
      rows[i]["missing"] = (rows[i]["missing"] as? [String] ?? []).filter {
        draft[$0] == nil && !($0 == "description" && draft["concept"] is String)
      }
      if let account = Self.list("PEPPER_TEST_ACCOUNTS").first(where: {
        $0["id"] as? String == draft["account_id"] as? String
      }) {
        rows[i]["account"] = account
      }
    }

    func alerts(_ status: String) -> Alerts {
      Alerts(items: items.filter { (moved[$0.code] ?? $0.status) == status }, has_more: false)
    }
    func prepare(_ review: AlertReview) -> UUID {
      let id = UUID()
      reviews[id] = review
      return id
    }
    func confirm(_ id: UUID) async {
      guard let review = reviews.removeValue(forKey: id) else { return }
      if review.changes != nil { edit(review) }
      if review.decision == .edit { return }
      moved[review.code] = review.decision == .accept ? "accepted" : "discarded"
      if review.decision == .accept, let alert = items.first(where: { $0.code == review.code }) {
        await DemoProducts.record(alert)
        if review.link == nil { await DemoBudget.record(alert) }
      }
    }
  }
#endif
