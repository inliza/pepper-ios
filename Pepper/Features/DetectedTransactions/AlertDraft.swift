import Foundation

/// Editable copy of a notice. `changes` holds only what differs from the original.
struct AlertDraft {
  var kind: String
  var amount: String
  var currency: String
  var description: String
  var date: Date
  var accountID: String
  var categoryID: String
  private let original: BankAlert
  private let originalDate: Date?

  init(_ alert: BankAlert, now: Date = .now) {
    original = alert
    let draft = alert.draft
    originalDate = PottsDecision.date(draft.occurred_at)
    kind = draft.kind ?? ""
    amount = draft.amount.map { "\($0.value)" } ?? ""
    currency = draft.currency ?? "DOP"
    description = draft.description ?? ""
    date = min(originalDate ?? now, now)
    accountID = alert.account?.id ?? draft.account_id ?? ""
    categoryID = draft.category_id ?? ""
  }

  var value: String? { ProductDraft.decimal(amount, positive: true) }

  /// Same rule as the API: the text comes from an email, so it only accepts plain characters.
  var concept: String? {
    let text = description.trimmingCharacters(in: .whitespacesAndNewlines)
    guard (1...100).contains(text.utf16.count),
      text.wholeMatch(of: /[\p{L}\p{M}0-9 .,'&()#\/\-]+/) != nil,
      text.firstMatch(of: /(?:[0-9][ \-]?){8}/) == nil
    else { return nil }
    return text
  }
  var conceptProblem: String? {
    concept == nil && !description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
      ? "Usa hasta 100 letras, números o signos simples en el concepto, sin números largos." : nil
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
    guard ["income", "expense"].contains(kind), let value, let concept, date <= now else {
      return nil
    }
    let source = original.draft
    var changes = AlertChanges()
    if kind != source.kind { changes.kind = kind }
    if Decimal(string: value, locale: Locale(identifier: "en_US_POSIX")) != source.amount?.value {
      changes.amount = value
    }
    if currency != source.currency { changes.currency = currency }
    if concept != source.description { changes.description = concept }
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
