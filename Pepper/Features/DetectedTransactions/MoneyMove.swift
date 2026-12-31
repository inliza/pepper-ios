import Foundation

/// Money that was just recorded: where it was, where it went and what changed.
struct MoneyMove {
  enum Mark: Equatable {
    case letters(String), drawing(LinkArt)
  }
  struct End: Equatable {
    let mark: Mark
    let name: String
  }
  struct Fact: Equatable {
    let mark: Mark
    let label, before: String
    /// Nil until the new figures arrive.
    var after: String?
    /// Part of the limit already spent, before and after.
    var spent: [Double]?
    /// Words, not an amount.
    var isStatus = false
  }

  let title, currency: String
  let amount: Amount
  let from, to: End
  let isIncome: Bool
  private let account: End
  private let accountID, categoryID: String?
  private let link: Fact?
  /// The month of the notice, whose limits are the only ones it changes.
  private let month: String?
  /// It goes with a deposit or a bill, whose change does not depend on new figures.
  var isLinked: Bool { link != nil }

  init?(_ alert: BankAlert, link: NoticeLink?, data: Dashboard?) {
    guard let amount = alert.draft.amount, let currency = alert.draft.currency else { return nil }
    self.amount = amount
    self.currency = currency
    isIncome = alert.isIncome
    accountID = alert.draft.account_id ?? alert.account?.id
    categoryID = isIncome || link != nil ? nil : alert.draft.category_id ?? alert.suggested_category?.id
    month = alert.draft.occurred_at.map { LocalDay.text($0, format: "yyyy-MM") }
    title = isIncome ? "Ingreso registrado" : link == nil ? "Gasto registrado" : "Pago registrado"
    account = End(
      mark: .letters(alert.accountLetters), name: alert.account?.name ?? alert.accountText ?? "Tu cuenta")
    let (id, code) = (categoryID, currency)
    let category = id.flatMap { id in
      data?.budget?.categories.first { $0.category_id == id && $0.currency == code }?.category
    }
    let other = link.map { End(mark: .drawing(alert.art($0)), name: $0.description) }
      ?? category.map { End(mark: .drawing(.concept($0, category: nil)), name: $0) }
      ?? End(
        mark: .drawing(.concept(alert.title, category: isIncome ? "ingreso" : alert.draft.description)),
        name: alert.party.name)
    from = isIncome ? other : account
    to = isIncome ? account : other
    self.link = link.map { link in
      let left = link.settles ? 0 : link.amount.value - amount.value
      return Fact(
        mark: other.mark, label: link.description, before: alert.isIncome ? "Por cobrar" : "Por pagar",
        after: alert.isIncome ? "Recibido" : left > 0 ? "Quedan " + Amount(value: left).text(code) : "Pagado",
        isStatus: true)
    }
  }

  /// What happens to the account. The figures come from the server, never from a sum made here.
  func accountFact(before: Dashboard?, after: Dashboard?) -> Fact? {
    guard let wallet = wallet(before), let old = Self.figure(wallet) else { return nil }
    return Fact(
      mark: account.mark, label: (wallet.kind == "credit_card" ? "Debes en " : "") + wallet.titled,
      before: old.signedText(currency),
      after: self.wallet(after).flatMap(Self.figure)?.signedText(currency))
  }

  /// What happens on the other side: the deposit or bill it goes with, or its limit of the month.
  func otherFact(before: Dashboard?, after: Dashboard?) -> Fact? {
    if let link { return link }
    guard isThisMonth(before), let row = category(before), let left = row.remaining else { return nil }
    let next = category(after)
    return Fact(
      mark: isIncome ? from.mark : to.mark, label: "Te queda en " + row.category,
      before: left.signedText(currency), after: next?.remaining?.signedText(currency),
      spent: [row.fraction, next?.fraction ?? row.fraction])
  }

  private func wallet(_ data: Dashboard?) -> Wallet? {
    data?.accounts.first { $0.id == accountID && $0.currency == currency }
  }
  private func isThisMonth(_ data: Dashboard?) -> Bool { data?.budget?.month == month }
  private func category(_ data: Dashboard?) -> MonthBudget.Category? {
    guard let categoryID else { return nil }
    return data?.budget?.categories.first { $0.category_id == categoryID && $0.currency == currency }
  }
  /// Own money in an account, or what is owed in a card.
  private static func figure(_ wallet: Wallet) -> Amount? {
    wallet.kind == "credit_card" ? wallet.debt.map(Amount.init) : wallet.personal_balance ?? wallet.balance
  }
}

/// Where everything is while the coin travels, by seconds since the money was recorded.
enum MoneyScene {
  /// The coin leaves the account, lands as Popps' eye, leaves again and arrives.
  static let leaves = 0.95, lands = 1.5, goes = 2.1, arrives = 2.65, rests = 3.3

  static let size = Curve((0.16, 0.5), (0.48, 1.06), (0.64, 1))
  static let shown = Curve((0.16, 0), (0.4, 1))
  static let wide = Curve((lands, 1), (lands + 0.11, 1.07), (lands + 0.29, 0.97), (lands + 0.5, 1))
  static let tall = Curve((lands, 1), (lands + 0.11, 0.88), (lands + 0.29, 1.05), (lands + 0.5, 1))
  static let rise = Curve((0.16, 24), (0.6, 0), (lands + 0.11, 0), (lands + 0.29, -9), (lands + 0.5, 0))
  static let tilt = Curve((goes, 0), (goes + 0.2, 5), (goes + 0.42, 0))
  static let ends = Curve((0.3, 0), (0.68, 1))
  static let dip = Curve((leaves, 1), (leaves + 0.13, 0.88), (leaves + 0.26, 1))
  static let pulse = Curve((arrives, 1), (arrives + 0.14, 1.16), (arrives + 0.32, 1))
  static let wave = Curve((arrives, 0), (arrives + 0.56, 1))
  static let tick = Curve((arrives + 0.12, 0), (arrives + 0.35, 1.22), (arrives + 0.48, 1))

  private static let wink = Curve((lands, 0), (lands + 0.22, 1.2), (lands + 0.35, 1))
  private static let lid = Curve((0.74, 1), (0.84, 0.1), (0.94, 1))
  private static let mouthWide = Curve((lands, 0.72), (lands + 0.26, 1.08), (lands + 0.46, 1))
  private static let mouthTall = Curve((lands, 0.5), (lands + 0.26, 1.12), (lands + 0.46, 1))

  static func pose(_ time: Double) -> PoppsPose {
    PoppsPose(
      wink: wink(time), lid: lid(time),
      smile: CGSize(width: mouthWide(time), height: mouthTall(time)), coin: time >= lands)
  }

  /// Which way the coin is flying and how far along, or nil while it rests.
  static func flight(_ time: Double) -> (outbound: Bool, part: Double)? {
    if time >= leaves && time < lands { return (false, (time - leaves) / (lands - leaves)) }
    if time >= goes && time < arrives { return (true, (time - goes) / (arrives - goes)) }
    return nil
  }
}
