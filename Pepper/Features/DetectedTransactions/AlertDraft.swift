import Foundation

/// Editable copy of a notice. `changes` holds only what differs from the original.
struct AlertDraft {
  var kind: String
  var amount: String
  var currency: String
  /// Who was paid or who paid.
  var merchant: String
  /// What the user wants to call it. One of the two is enough.
  var concept: String
  var date: Date
  var accountID: String
  var categoryID: String
  /// "Transferencia de ", which the label already says.
  private let start: String
  private let original: BankAlert
  private let originalDate: Date?

  init(_ alert: BankAlert, now: Date = .now) {
    original = alert
    let draft = alert.draft
    originalDate = PottsDecision.date(draft.occurred_at)
    kind = draft.kind ?? ""
    amount = draft.amount.map { "\($0.value)" } ?? ""
    currency = draft.currency ?? "DOP"
    let other = Counterpart(draft.description ?? "")
    (start, merchant) = (other.start, other.name)
    concept = draft.concept ?? ""
    date = min(originalDate ?? now, now)
    accountID = alert.account?.id ?? draft.account_id ?? ""
    categoryID = draft.category_id ?? ""
  }

  /// What a deposit or bill says of its notice. What the bank wrote stays.
  mutating func fill(from link: NoticeLink) {
    if kind.isEmpty, let known = link.kind { kind = known }
    if Self.clean(merchant).isEmpty, Self.clean(concept).isEmpty { concept = link.description }
  }
  /// Goes back to those fields as they were.
  mutating func take(_ other: AlertDraft) {
    (kind, concept, accountID) = (other.kind, other.concept, other.accountID)
  }

  var value: String? { ProductDraft.decimal(amount, positive: true) }

  var merchantLabel: String {
    Counterpart(original.draft.description ?? "").label(income: kind == "income")
  }
  private static func clean(_ text: String) -> String {
    text.trimmingCharacters(in: .whitespacesAndNewlines)
  }
  /// As it is saved, or empty.
  private var party: String {
    let name = Self.clean(merchant)
    return name.isEmpty ? "" : start + name
  }
  /// Same rule as the API: the text comes from an email, so it only accepts plain characters.
  private static func accepts(_ text: String) -> Bool {
    text.isEmpty
      || text.utf16.count <= 100
        && text.wholeMatch(of: /[\p{L}\p{M}0-9 .,'&()#\/\-]+/) != nil
        && text.firstMatch(of: /(?:[0-9][ \-]?){8}/) == nil
  }
  var wordsProblem: String? {
    Self.accepts(party) && Self.accepts(Self.clean(concept))
      ? nil : Self.wordsRule
  }
  static func accepts(concept: String) -> Bool { accepts(clean(concept)) }
  static let wordsRule = "Usa hasta 100 letras, números o signos simples, sin números largos."
  /// What the user wrote as the concept, next to the one it had.
  static func concept(_ text: String, from old: String?) -> AlertChanges.Field {
    change(clean(text), from: old)
  }
  private static func change(_ text: String, from old: String?) -> AlertChanges.Field {
    text == old ?? "" ? .keep : text.isEmpty ? .clear : .set(text)
  }

  /// Accounts of the bank that sent the notice, in its currency and with its last digits.
  func accounts(_ wallets: [Wallet], banks: [BankCatalog.Bank]) -> [Wallet] {
    let institutions = Set(banks.filter { $0.code == original.bank }.map(\.id))
    return wallets.filter {
      $0.currency == currency && ["bank", "credit_card"].contains($0.kind)
        && $0.institution_id.map(institutions.contains) == true
        && (original.draft.last_four == nil || $0.last_four_digits == original.draft.last_four)
        && (kind != "income" || $0.kind == "bank")
    }
  }

  static func categories(_ all: [ExpenseCategory], kind: String) -> [ExpenseCategory] {
    all.filter { $0.kind == nil || $0.kind == "both" || $0.kind == kind }
  }

  func changes(now: Date = .now) -> AlertChanges? {
    guard ["income", "expense"].contains(kind), let value, wordsProblem == nil,
      !party.isEmpty || !Self.clean(concept).isEmpty, date <= now
    else { return nil }
    let source = original.draft
    var changes = AlertChanges()
    if kind != source.kind { changes.kind = kind }
    if Decimal(string: value, locale: Locale(identifier: "en_US_POSIX")) != source.amount?.value {
      changes.amount = value
    }
    if currency != source.currency { changes.currency = currency }
    changes.description = Self.change(party, from: source.description)
    changes.concept = Self.change(Self.clean(concept), from: source.concept)
    if originalDate.map({ abs($0.timeIntervalSince(date)) >= 1 }) ?? true {
      changes.occurred_at = date.ISO8601Format()
    }
    if !accountID.isEmpty, accountID != (original.account?.id ?? source.account_id) {
      changes.account_id = accountID
    }
    if categoryID != source.category_id ?? "" {
      changes.category = categoryID.isEmpty ? .clear : .set(categoryID)
    }
    return changes.isEmpty ? nil : changes
  }
}
