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
  func loan(_ account: Wallet) -> LoanBody? { loans.first { $0.account_id == account.id } }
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
    .ownHeader("Productos")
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
    let rows = data.accounts.filter { kinds.contains($0.kind) }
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
          caption(rate.text + (owed.map { " · d" + $0 } ?? "")).multilineTextAlignment(.leading)
            .contentShape(Rectangle().inset(by: -12))
        }.buttonStyle(.plain).accessibilityHint("Cambia la tasa con la que se estima tu total")
          .accessibilityIdentifier("productsRate")
      } else {
        if let owed { caption("D" + owed).accessibilityIdentifier("productsDebt") }
        if own.count > 1, data.consolidated != nil, let code = data.foreignCurrency {
          Button(action: editRate) {
            Label(
              code == "USD" ? "Agregar tasa del dólar" : "Agregar tasa de " + code,
              systemImage: "plus.circle"
            ).font(.footnote).frame(minHeight: 44).contentShape(Rectangle())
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
          Text(account.titled).rowName()
          if !detail.isEmpty {
            Text(detail).font(.footnote).monospacedDigit().foregroundStyle(Color.welcomeCaption)
          }
        }
        Spacer(minLength: 4)
        Text(amount).monospacedDigit().accessibilityLabel(account.amountLabel)
        if !size.isAccessibilitySize {
          Image(systemName: "chevron.right").font(.footnote).foregroundStyle(Color.welcomeCaption)
            .accessibilityHidden(true)
        }
      }
      if let limit = account.credit_limit, let debt = account.debt, limit.value > 0 {
        BudgetBar(fraction: MonthBudget.fraction(debt, of: limit.value), over: debt > limit.value)
      }
    }.frame(minHeight: 48).contentShape(Rectangle()).accessibilityElement(children: .combine)
  }

  private var amount: String {
    account.debt.map { Amount(value: $0).text(account.currency) } ?? account.amountLabel
  }

  private var detail: String {
    switch account.kind {
    case "credit_card":
      return account.credit_limit.map { "Límite " + $0.text(account.currency) } ?? ""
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

extension LoanBody {
  var fee: Amount {
    Amount(value: Decimal(string: installment, locale: Locale(identifier: "en_US_POSIX")) ?? 0)
  }
}
