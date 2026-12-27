import SwiftUI

/// What can be added to the products.
enum NewProduct {
  case kind(ProductKind)
  case party
  case transfer
  static var options: [AddOption<NewProduct>] {
    ProductKind.allCases.map {
      AddOption(choice: .kind($0), title: $0.label, detail: $0.hint, symbol: $0.icon)
    } + [
      AddOption(
        choice: .party, title: "Tercero", detail: "Dinero que guardas para otra persona o negocio",
        symbol: "person.2")
    ]
  }
}

extension View {
  func addProductSheet(
    isPresented: Binding<Bool>, transfers: Bool = false, ask: @escaping (String) -> Void,
    choose: @escaping (NewProduct) -> Void
  ) -> some View {
    addSheet(
      "Agregar producto", isPresented: isPresented,
      options: NewProduct.options
        + (transfers
          ? [
            AddOption(
              choice: .transfer, title: "Transferir", detail: "Entre tus cuentas",
              symbol: "arrow.left.arrow.right")
          ] : []),
      phrase: "Quiero agregar una tarjeta", ask: ask, choose: choose)
  }
}

extension Dashboard {
  /// What is owed in cards and loans, by currency.
  var debts: [String: Decimal] {
    accounts.reduce(into: [:]) { totals, account in
      if let debt = account.debt, debt > 0 { totals[account.currency, default: 0] += debt }
    }
  }
  func bank(of account: Wallet) -> String? {
    banks.first { $0.id == account.institution_id }?.name
  }
  /// A card in each of its currencies, pesos first. Any other product stands alone.
  func currencies(of account: Wallet) -> [Wallet] {
    guard account.kind == "credit_card" else { return [account] }
    return accounts.filter { $0.id == account.id }
      .sorted { ($0.currency == "DOP" ? "" : $0.currency) < ($1.currency == "DOP" ? "" : $1.currency) }
  }
  func loan(_ account: Wallet) -> LoanBody? { loans.first { $0.account_id == account.id } }
  /// "RD$60,000 y US$2,000"
  func limits(of account: Wallet) -> String {
    currencies(of: account).compactMap { card in card.credit_limit?.text(card.currency) }
      .joined(separator: " y ")
  }
  /// Amounts by currency, pesos first: "RD$1,000 y US$20".
  static func joined(_ totals: [String: Decimal]) -> String {
    totals.keys.sorted().map { Amount(value: totals[$0] ?? 0).text($0) }.joined(separator: " y ")
  }
}

extension Wallet {
  /// Money in the account that belongs to others or has no owner yet.
  var held: Decimal {
    guard ["bank", "cash"].contains(kind), let balance, let personal_balance else { return 0 }
    return max(0, balance.value - personal_balance.value)
  }
  /// Two letters that tell the products apart: the currency of the money, or the kind of debt.
  var badge: String {
    switch kind {
    case "credit_card": "TC"
    case "loan": "PR"
    default: String(currency == "DOP" ? "RD" : currency.prefix(2))
    }
  }
  /// The name with the last digits, which stay together.
  var titled: String { name + (last_four_digits.map { " ··\u{00A0}" + $0 } ?? "") }
}

struct ProductsScreen: View {
  let model: DashboardModel
  let name: String
  let ask: (String) -> Void
  @State private var choosing = false
  @State private var selected: ProductKind?
  @State private var addingParty = false
  @State private var transferring = false
  @State private var editingRate = false
  @State private var notice = TransactionUndo()

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 20) {
        ScreenHeader(title: "Productos") {
          Button { choosing = true } label: { HeaderIcon("plus") }
            .accessibilityLabel("Agregar producto").disabled(model.data == nil)
        }
        if let data = model.data {
          if data.accounts.isEmpty {
            Text("Agrega dónde tienes tu dinero y lo que debes. Con eso Popps calcula lo que puedes gastar.")
              .foregroundStyle(Color.welcomeCaption)
            VStack(spacing: 8) {
              ForEach(ProductKind.allCases) { kind in
                Button { selected = kind } label: {
                  OptionRow(kind.label, detail: kind.hint, symbol: kind.icon)
                }.buttonStyle(.plain)
              }
            }
          } else {
            ProductsTotal(data: data, editRate: { editingRate = true })
            section("Cuentas y efectivo", ["bank", "cash"], data)
            section("Tarjetas", ["credit_card"], data, color: .pepperChartSurface)
            section("Préstamos", ["loan"], data)
            section("Por cobrar", ["receivable"], data)
          }
          PartyMoney(data: data)
        } else if model.error == nil {
          ProgressView().frame(maxWidth: .infinity)
        }
        if let message = model.error { Text(message).foregroundStyle(Color.pepperError) }
      }.padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 22)
    }
    .background(Color.pepperHomeSurface).foregroundStyle(Color.ink)
    .clearsMenu().ownHeader("Productos")
    .refreshable { await model.reload() }
    .safeAreaInset(edge: .top, spacing: 0) {
      TransactionUndoBanner(undo: notice) {}.padding(.horizontal, 20)
    }
    .hidePotts(choosing || selected != nil || addingParty || transferring || editingRate)
    .addProductSheet(
      isPresented: $choosing,
      transfers: TransferDraft.accounts(model.data?.accounts ?? []).count > 1, ask: ask
    ) { product in
      switch product {
      case .kind(let kind): selected = kind
      case .party: addingParty = true
      case .transfer: transferring = true
      }
    }
    .sheet(isPresented: $transferring) {
      TransferSheet(model: model) { notice.present($0, for: nil) }
    }
    .sheet(isPresented: $editingRate) {
      if let code = model.data?.foreignCurrency { RateSheet(model: model, currency: code) }
    }
    .sheet(item: $selected) { ProductSheet(model: model, kind: $0) }
    .sheet(isPresented: $addingParty) {
      PartySheet(model: model) {
        let message = "Listo, \(name). \($0) está agregado."
        notice.present(message, for: nil)
        AccessibilityNotification.Announcement(message).post()
      }
    }
  }

  @ViewBuilder private func section(
    _ title: String, _ kinds: [String], _ data: Dashboard, color: Color = .pepperSoft
  ) -> some View {
    // A card with several currencies is one product.
    let rows = data.accounts.filter { account in
      kinds.contains(account.kind) && data.currencies(of: account).first?.key == account.key
    }
    if !rows.isEmpty {
      CardSection(title: title, color: color) {
        ForEach(rows, id: \.key) { account in
          if account.key != rows.first?.key { BudgetLine() }
          NavigationLink(value: account.key) { ProductRow(account: account, data: data) }
            .buttonStyle(.plain).accessibilityIdentifier("product-" + account.key)
        }
      }
    }
  }
}

/// Own money, in one figure when the rate is known.
private struct ProductsTotal: View {
  let data: Dashboard
  let editRate: () -> Void

  var body: some View {
    let own = data.ownTotals
    let codes = own.keys.sorted()
    let estimate = own.count > 1 ? data.consolidated?.available_balance : nil
    let rate = own.count > 1 ? data.foreignCurrency.flatMap { data.rate($0) } : nil
    let owed = data.debts.isEmpty ? nil : "ebes " + Dashboard.joined(data.debts)
    VStack(alignment: .leading, spacing: 4) {
      Text("Lo que tienes").font(.subheadline).foregroundStyle(Color.heroCaption)
      if let estimate {
        figure("≈\u{00A0}" + estimate.text("DOP"))
      } else {
        figure(Amount(value: codes.first.flatMap { own[$0] } ?? 0).text(codes.first ?? "DOP"))
        if codes.count > 1 {
          caption("y " + Dashboard.joined(own.filter { $0.key != codes[0] })).font(.subheadline)
        }
      }
      if let rate {
        Button(action: editRate) {
          caption(rate.text + (rate.official ? " · Banco Central" : "") + (owed.map { " · d" + $0 } ?? "")).multilineTextAlignment(.leading)
            .contentShape(Rectangle().inset(by: -12))
        }.buttonStyle(.plain).accessibilityHint("Cambia la tasa con la que se estima tu total")
          .accessibilityIdentifier("productsRate")
      } else {
        if let owed { caption("D" + owed).accessibilityIdentifier("productsDebt") }
        if own.count > 1, data.consolidated != nil, let code = data.foreignCurrency {
          Button(action: editRate) {
            HeroAdd(title: code == "USD" ? "Agregar tasa del dólar" : "Agregar tasa de " + code)
          }.buttonStyle(.plain).accessibilityHint("Para ver tu total en pesos")
        }
      }
    }.heroCard()
  }

  private func caption(_ text: String) -> some View {
    Text(text).font(.footnote).monospacedDigit().foregroundStyle(Color.heroCaption)
  }

  private func figure(_ text: String) -> some View {
    Text(text).heroFigure().accessibilityIdentifier("productsTotal")
  }
}

private struct ProductRow: View {
  let account: Wallet
  let data: Dashboard
  @Environment(\.dynamicTypeSize) private var size

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
        : AnyLayout(HStackLayout(spacing: 11))
      layout {
        LetterTile(text: account.badge)
        VStack(alignment: .leading, spacing: 2) {
          // A long amount leaves little room beside it.
          Text(account.titled).rowName(lines: 3)
          if !detail.isEmpty {
            Text(detail).font(.footnote).monospacedDigit().foregroundStyle(Color.welcomeCaption)
          }
        }
        Spacer(minLength: 4)
        VStack(alignment: size.isAccessibilitySize ? .leading : .trailing, spacing: 2) {
          ForEach(data.currencies(of: account), id: \.key) { account in
            Text(account.debt.map { Amount(value: $0).text(account.currency) } ?? account.amountLabel)
              .accessibilityLabel(account.amountLabel)
          }
        }.monospacedDigit().lineLimit(1).minimumScaleFactor(0.7).layoutPriority(1)
        if !size.isAccessibilitySize {
          Image(systemName: "chevron.right").font(.footnote).foregroundStyle(Color.welcomeCaption)
            .accessibilityHidden(true)
        }
      }
      ForEach(data.currencies(of: account), id: \.key) { account in
        if let credit = CardCredit(account) { CardCreditBar(credit: credit) }
      }
    }.frame(minHeight: 48).contentShape(Rectangle()).accessibilityElement(children: .combine)
  }

  private var detail: String {
    switch account.kind {
    // Each bar says how much of its limit is left.
    case "credit_card": return account.pauseText(data) ?? ""
    case "loan":
      guard let loan = data.loan(account) else { return "Completa sus cuotas" }
      return "Cuota de " + loan.fee.text(account.currency)
    default:
      if account.held > 0, let balance = account.balance {
        return "Banco: " + balance.text(account.currency)
      }
      if account.currency != "DOP", let rate = data.rate(account.currency),
        let own = account.personal_balance
      {
        var value = own.value * rate.rate.value
        var rounded = Decimal()
        NSDecimalRound(&rounded, &value, 2, .plain)
        return "≈ " + Amount(value: rounded).text("DOP")
      }
      return data.bank(of: account).flatMap { $0 == account.name ? nil : $0 } ?? ""
    }
  }
}

extension Wallet {
  /// "En pausa · terminas en marzo"
  func pauseText(_ data: Dashboard) -> String? {
    guard paused == true else { return nil }
    let end = data.cardPlan.flatMap { $0.active ? $0.ends(self) : nil }
    return "En pausa" + (end.map { " · terminas en " + $0 } ?? "")
  }
  /// "Mínimo RD$3,000 · 60 % anual"
  var termsText: String? {
    guard let minimum_payment, let annual_rate else { return nil }
    return "Mínimo " + minimum_payment.text(currency) + " · " + annual_rate.value.formatted() + " % anual"
  }
}

/// What is left of the limit of a card in one currency.
struct CardCredit {
  enum Level { case plenty, half, low }
  let left, limit: Decimal
  let currency: String

  init?(_ card: Wallet) {
    guard let limit = card.credit_limit?.value, let debt = card.debt, limit > 0 else { return nil }
    self.limit = limit
    left = limit - debt
    currency = card.currency
  }
  /// Full while nothing is owed, empty when nothing is left.
  var fraction: Double { min(1, max(0, NSDecimalNumber(decimal: left / limit).doubleValue)) }
  var level: Level { left * 5 < limit ? .low : left * 2 <= limit ? .half : .plenty }
  var text: String {
    let whole = Amount(value: limit).text(currency)
    return left < 0
      ? "Te pasaste por " + Amount(value: -left).text(currency) + " · límite " + whole
      : "Te quedan " + Amount(value: left).text(currency) + " de " + whole
  }
}

private struct CardCreditBar: View {
  let credit: CardCredit

  private var color: Color {
    switch credit.level {
    case .plenty: .pepper
    case .half: .pepperGold
    case .low: .pepperRed
    }
  }
  var body: some View {
    VStack(alignment: .leading, spacing: 5) {
      BudgetBar(fraction: credit.fraction, color: color, track: .pepperLine)
      Text(credit.text).font(.footnote).monospacedDigit()
        .foregroundStyle(credit.left < 0 ? Color.pepperError : Color.welcomeCaption)
    }
  }
}

extension LoanBody {
  var fee: Amount {
    Amount(value: Decimal(string: installment, locale: Locale(identifier: "en_US_POSIX")) ?? 0)
  }
}
