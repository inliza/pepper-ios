import SwiftUI

/// What someone else has in an account today, with the balance the bank shows.
struct HeldMoney {
  struct Owner: Identifiable, Hashable {
    let id, name: String
    let amount: Decimal
  }
  static let other = "new"
  let account: Wallet
  /// Who has money here, then the rest of the people the user keeps money for.
  let owners: [Owner]
  private let pending: Decimal
  var balance: String
  var name = ""
  /// Everything that does not belong to other people.
  var whole = false
  var ownerID: String { didSet { if ownerID != oldValue { suggest() } } }
  private var typed = ""

  init(account: Wallet, data: Dashboard?) {
    self.account = account
    let rows = (data?.custody ?? []).filter {
      $0.account_id == account.id && $0.currency == account.currency
    }
    var owners = [Owner]()
    for row in rows where row.kind != "pending" {
      guard let id = row.party_id, !owners.contains(where: { $0.id == id }) else { continue }
      let amount = rows.filter { $0.party_id == id }.reduce(Decimal.zero) { $0 + $1.amount.value }
      if amount > 0 { owners.append(Owner(id: id, name: row.title, amount: amount)) }
    }
    for party in data?.parties ?? [] where party.active && !owners.contains(where: { $0.id == party.id }) {
      owners.append(Owner(id: party.id, name: party.name, amount: 0))
    }
    self.owners = owners
    pending = rows.filter { $0.kind == "pending" }.reduce(Decimal.zero) { $0 + $1.amount.value }
    balance = Self.text(max(0, account.balance?.value ?? 0))
    ownerID = owners.first?.id ?? Self.other
    suggest()
  }

  private static func text(_ value: Decimal) -> String { NSDecimalNumber(decimal: value).stringValue }
  private static func number(_ text: String) -> Decimal? {
    ProductDraft.decimal(text).flatMap { Decimal(string: $0, locale: Locale(identifier: "en_US_POSIX")) }
  }
  private mutating func suggest() {
    whole = false
    typed = held > 0 ? Self.text(held) : ""
  }

  var owner: Owner? { owners.first { $0.id == ownerID } }
  /// What this person already has here.
  var held: Decimal { owner?.amount ?? 0 }
  var others: Decimal { owners.filter { $0.id != ownerID }.reduce(0) { $0 + $1.amount } }
  var total: Decimal? { Self.number(balance) }
  var amount: String {
    get { whole ? total.map { Self.text(max(0, $0 - others)) } ?? "" : typed }
    set {
      guard newValue != amount else { return }
      whole = false
      typed = newValue
    }
  }
  var theirs: Decimal? { Self.number(amount) }
  /// Money without a known owner is only used when the rest does not fit.
  var unknown: Decimal {
    guard let total, let theirs else { return pending }
    return min(pending, max(0, total - others - theirs))
  }
  var own: Decimal? {
    guard let total, let theirs else { return nil }
    return total - others - theirs - unknown
  }
  var changesBalance: Bool { total != nil && total != account.balance?.value }
  var problem: String? {
    guard let own, own < 0 else { return nil }
    return others > 0
      ? "Pasa del saldo. Otras personas ya tienen " + Amount(value: others).text(account.currency)
        + " en esta cuenta."
      : "Pasa del saldo de la cuenta."
  }
  private var newName: String? {
    let text = name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    return (1...100).contains(text.utf16.count) ? text : nil
  }
  var arguments: [String: String]? {
    guard let total, let theirs, problem == nil, theirs != held || changesBalance,
      let amount = ProductDraft.decimal(amount), let balance = ProductDraft.decimal(balance)
    else { return nil }
    var args = [
      "account_id": account.id, "currency": account.currency, "amount": amount,
      "reason": "Indicado desde la app",
    ]
    if let owner {
      args["party_id"] = owner.id
    } else {
      guard let newName, theirs > 0 else { return nil }
      args["party_name"] = newName
    }
    if total != account.balance?.value { args["actual_balance"] = balance }
    return args
  }
}

extension DashboardRepository {
  func hold(_ money: HeldMoney) async throws {
    guard let args = money.arguments else { throw APIClient.APIError.invalidResponse }
    #if DEBUG && targetEnvironment(simulator)
      if await DemoProducts.hold(money) { return }
    #endif
    try await run("hold_funds", args)
  }
}

struct HeldMoneySheet: View {
  let model: DashboardModel
  let saved: (String) -> Void
  @State private var draft: HeldMoney

  init(model: DashboardModel, account: Wallet, saved: @escaping (String) -> Void) {
    self.model = model
    self.saved = saved
    _draft = State(initialValue: HeldMoney(account: account, data: model.data))
  }

  var body: some View {
    let code = draft.account.currency
    ProductEditSheet(
      title: "Dinero de otros", action: "Guardar", valid: draft.arguments != nil,
      save: { try await model.repository.hold(draft) },
      saved: { saved("Dinero de otros actualizado.") }, model: model, tall: true
    ) {
      HomeIllustration(asset: "PepperTab-person", size: 40)
        .frame(width: 58, height: 58)
        .background(Color.pepperSandStrong, in: RoundedRectangle(cornerRadius: 20))
        .accessibilityHidden(true)
      PepperAmount(
        label: "Lo que no es tuyo", currency: code, amount: $draft.amount, suggested: true)
      Toggle("Es todo el saldo", isOn: $draft.whole).tint(.pepperGreen)
        .padding(.vertical, 5).frame(minHeight: 54).padding(.top, 6)
      Divider()
      if !draft.owners.isEmpty {
        PepperRow(label: "¿De quién es?") {
          Picker("¿De quién es?", selection: $draft.ownerID) {
            ForEach(draft.owners) { Text($0.name).tag($0.id) }
            Text("Otra persona").tag(HeldMoney.other)
          }.labelsHidden().accessibilityIdentifier("heldOwner")
        }
      }
      if draft.owner == nil {
        PepperRow(label: draft.owners.isEmpty ? "¿De quién es?" : "Nombre") {
          TextField("Consultorio", text: $draft.name).textInputAutocapitalization(.words)
            .accessibilityLabel("Nombre de la persona o negocio")
        }
      }
      PepperRow(label: draft.account.kind == "cash" ? "Efectivo total" : "Saldo en tu banco") {
        HStack(spacing: 3) {
          Text(code == "DOP" ? "RD$" : code == "USD" ? "US$" : code)
          PepperNumericField(text: $draft.balance, title: "Saldo total", suggested: true)
        }
      }
      if let problem = draft.problem {
        note(problem, .pepperError)
      } else if let own = draft.own {
        AdaptiveRow {
          Text("Tuyo en esta cuenta")
        } value: {
          Text(Amount(value: own).text(code)).fontWeight(.semibold).monospacedDigit()
            .accessibilityIdentifier("heldOwn")
        }.padding(.vertical, 5).frame(minHeight: 54)
      }
      note(
        "No cuenta en tu disponible ni en tu presupuesto, y no se registra como ingreso.",
        .welcomeCaption)
    }
  }

  private func note(_ text: String, _ color: Color) -> some View {
    Text(text).font(.footnote).foregroundStyle(color)
      .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 10)
  }
}
