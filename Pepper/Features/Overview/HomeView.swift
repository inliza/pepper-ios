import SwiftUI

struct HomeView: View {
  private enum Adding: Identifiable {
    case expense, income, bill
    case product(ProductKind)
    var id: String { String(describing: self) }
  }
  let name: String
  let logout: () -> Void
  @Bindable var model: DashboardModel
  let jump: (PepperTab) -> Void
  let ask: (String) -> Void
  @State private var profile = false
  @State private var adding: Adding?
  @State private var paying: Payment?
  @State private var categories: [ExpenseCategory] = []
  @State private var undo = TransactionUndo()
  @State private var confirmLogout = false
  @State private var editingRate = false
  @AppStorage("pepper.home.balanceHidden") private var balanceHidden = false
  @Environment(\.scenePhase) private var phase
  @Environment(\.dynamicTypeSize) private var size

  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 20) {
          header
          if let message = model.error {
            Text(message).foregroundStyle(Color.pepperError)
            Button("Reintentar") { Task { await model.reload() } }
          }
          if let data = model.data {
            if !data.accounts.isEmpty, let budget = data.budget, let free = budget.free {
              FreeCard(
                free: free, estimated: budget.estimated, data: data, hidden: $balanceHidden,
                jump: jump, editRate: { editingRate = true })
            } else {
              balanceCard(data)
            }
            if let alerts = data.alerts, !alerts.items.isEmpty {
              HomeInboxCard(alerts: alerts, model: model)
            }
            if let budget = data.budget, budget.free != nil, !data.accounts.isEmpty, !balanceHidden {
              HomeTipCard(budget: budget, model: model, jump: jump)
            }
            upcoming(data)
            recentMovements(data).padding(.top, 10)
            secondaryLinks(data)
          } else if model.loading {
            ProgressView().frame(maxWidth: .infinity)
          }
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
        .padding(.bottom, 22)
      }
      .background(Color.pepperHomeSurface)
      .foregroundStyle(Color.ink)
      .refreshable { await model.reload() }
      .onChange(of: phase) { _, next in if next == .active { Task { await model.reload() } } }
      .hidePotts(profile || confirmLogout || editingRate || adding != nil || paying != nil)
      .safeAreaInset(edge: .top, spacing: 0) {
        TransactionUndoBanner(undo: undo) {
          Task { if await undo.undo(using: model.repository) { await model.reload() } }
        }.padding(.horizontal, 20)
      }
      .sheet(item: $paying) { PaymentSheet(bill: $0, model: model, undo: undo) }
      .sheet(item: $adding) { item in
        switch item {
        case .expense:
          ExpenseEntrySheet(model: model, categories: categories) { message, _, _ in
            undo.present(message, for: nil)
          }.task {
            categories = (await model.repository.expenseReferenceData().categories ?? [])
              .filter(\.acceptsExpenses)
          }
        case .income: EntryForm(model: model, type: .income)
        case .bill:
          CommitmentEditor(model: model, cadence: .monthly) { message in
            undo.present(message, for: nil)
            await model.reload()
          }
        case .product(let kind): ProductSheet(model: model, kind: kind)
        }
      }
      .sheet(isPresented: $editingRate) {
        if let code = model.data?.foreignCurrency { RateSheet(model: model, currency: code) }
      }
      .sheet(isPresented: $profile) { profileSheet }
    }
  }

  private var header: some View {
    HStack {
      Image("PepperLogo").resizable().scaledToFit().frame(width: 110, alignment: .leading)
        .accessibilityLabel("Popps").accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("homePepperLogo")
      Spacer()
      Menu {
        Button { adding = .expense } label: { Label("Gasto", systemImage: "minus.circle") }
        Button { adding = .income } label: { Label("Ingreso", systemImage: "arrow.down.circle") }
        Button { adding = .bill } label: { Label("Gasto fijo", systemImage: "repeat") }
        Menu {
          ForEach(ProductKind.allCases) { kind in
            Button { adding = .product(kind) } label: { Label(kind.label, systemImage: kind.icon) }
          }
        } label: {
          Label("Cuenta o tarjeta", systemImage: "creditcard")
        }
        Button { ask("Gasté ") } label: { Label("Decírselo a Pepper", systemImage: "bubble") }
      } label: {
        Image(systemName: "plus").font(.title3.weight(.medium)).frame(width: 44, height: 44)
          .background(Color.pepperSoft, in: Circle())
      }.accessibilityLabel("Agregar").disabled(model.data == nil)
      Button {
        profile = true
      } label: {
        Image(systemName: "person.crop.circle").font(.title3.weight(.medium))
          .frame(width: 44, height: 44)
          .background(Color.pepperSoft, in: Circle())
      }
      .buttonStyle(.plain)
      .accessibilityLabel("Perfil")
    }
  }

  private func balanceCard(_ data: Dashboard) -> some View {
    let codes = data.balanceCurrencies
    let shown = codes.isEmpty ? [model.currency] : codes
    let total = codes.count > 1 ? data.consolidated?.available_balance : nil
    return VStack(alignment: .leading, spacing: 13) {
      HStack(alignment: .top, spacing: 6) {
        VStack(alignment: .leading, spacing: 5) {
          if codes.isEmpty {
            Text("Disponible").font(.headline)
            Button(data.accounts.isEmpty ? "Agregar cuenta" : "Sin saldo disponible") { jump(.accounts) }
              .buttonStyle(.plain).font(.title2.bold())
          } else {
            Button {
              balanceHidden.toggle()
            } label: {
              Label("Disponible", systemImage: balanceHidden ? "eye.slash" : "eye")
                .font(.headline)
                .frame(minHeight: 36, alignment: .leading)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(balanceHidden ? "Mostrar saldo" : "Ocultar saldo")
            if codes.count == 1 || total != nil {
              let text = total.map { "≈ " + $0.text("DOP") } ?? balance(data, codes[0])
              Button {
                jump(.accounts)
              } label: {
                Text(balanceHidden ? "••••••" : text)
                  .font(.largeTitle.bold()).monospacedDigit()
                  .lineLimit(size.isAccessibilitySize ? nil : 1).minimumScaleFactor(0.6)
              }
              .buttonStyle(.plain)
              .accessibilityLabel(
                balanceHidden ? "Saldo oculto"
                  : total.map { "Total estimado, " + $0.text("DOP") } ?? text)
              .accessibilityIdentifier("homeAvailableBalance")
            }
            if codes.count > 1 { rateButton(data) }
          }
        }.frame(maxWidth: .infinity, alignment: .leading)
        if !size.isAccessibilitySize {
          HomeIllustration(asset: "PepperHome-wallet", size: codes.count > 1 ? 84 : 100)
        }
      }
      if codes.count > 1 {
        let row = size.isAccessibilitySize || codes.count > 2
          ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 10))
        row { ForEach(codes, id: \.self) { currencyBalance(data, $0) } }
      }
      if !balanceHidden { reserved(data) }
      Rectangle().fill(Color.white.opacity(0.23)).frame(height: 1)
      let split = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
        : AnyLayout(HStackLayout(alignment: .center, spacing: 8))
      split {
        balanceAction("Por cobrar", amounts(shown) { incoming(data, $0) },
          symbol: "arrow.down.left", tab: .incomes)
        if !size.isAccessibilitySize {
          Rectangle().fill(Color.white.opacity(0.23)).frame(width: 1, height: 42)
        }
        balanceAction("Por pagar", amounts(shown) { outgoing(data, $0) },
          symbol: "arrow.up.right", tab: .budget)
      }
    }
    .padding(19)
    .foregroundStyle(.white)
    .background(Color.pepperGreen, in: RoundedRectangle(cornerRadius: 30))
  }

  private func balance(_ data: Dashboard, _ code: String) -> String {
    data.positions.first { $0.currency == code }?.available_balance.text(code) ?? "—"
  }

  /// One line per currency that has something, or a single line when none does.
  private func amounts(_ codes: [String], _ value: (String) -> Amount?) -> [String] {
    let known = codes.compactMap { code in value(code).map { (code, $0) } }
    let used = known.filter { $0.1.value != 0 }
    return (used.isEmpty ? Array(known.prefix(1)) : used).map { $0.1.text($0.0) }
      + (known.isEmpty ? ["—"] : [])
  }

  private var month: String { String(ProductDraft.day(.now).prefix(7)) }

  private func period(_ data: Dashboard, _ code: String) -> Projection.Period? {
    data.projections.first { $0.currency == code }?.periods.first { $0.month == month }
  }

  private func incoming(_ data: Dashboard, _ code: String) -> Amount? { period(data, code)?.income }

  private func outgoing(_ data: Dashboard, _ code: String) -> Amount {
    period(data, code)?.committed
      ?? Amount(
        value: data.pending(code)
          .filter { ($0.included ?? true) && ($0.overdue || $0.due_date.hasPrefix(month)) }
          .reduce(0) { $0 + $1.remaining.value })
  }

  /// The rate behind the total, or how to add it. Absent while the API does not offer rates.
  @ViewBuilder private func rateButton(_ data: Dashboard) -> some View {
    if let consolidated = data.consolidated, let code = data.foreignCurrency {
      let rate = consolidated.missing.isEmpty ? data.rate(code) : nil
      Button {
        editingRate = true
      } label: {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
          VStack(alignment: .leading, spacing: 1) {
            if let rate {
              Text("Estimado · " + rate.text)
              Text("Tasa del " + LocalDay.text(rate.updated_at).lowercased())
            } else {
              Text(code == "USD" ? "Agregar tasa del dólar" : "Agregar tasa de " + code)
                .fontWeight(.semibold)
              Text("Para ver tu total en pesos")
            }
          }
          Image(systemName: rate == nil ? "plus.circle" : "pencil")
        }
        .font(.footnote).foregroundStyle(Color.white.opacity(0.9))
        .frame(minHeight: 44, alignment: .leading).contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .accessibilityHint("Cambia la tasa con la que se estima tu total")
      .accessibilityIdentifier("homeRate")
    }
  }

  private func currencyBalance(_ data: Dashboard, _ code: String) -> some View {
    Button {
      jump(.accounts)
    } label: {
      VStack(alignment: .leading, spacing: 2) {
        Text(code == "DOP" ? "Pesos" : code == "USD" ? "Dólares" : code)
          .font(.caption).foregroundStyle(Color.white.opacity(0.85))
        Text(balanceHidden ? "••••" : balance(data, code))
          .font(.headline).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
      }
      .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
      .padding(.horizontal, 12).padding(.vertical, 7)
      .background(.white.opacity(0.13), in: RoundedRectangle(cornerRadius: 16))
    }.buttonStyle(.plain).accessibilityIdentifier("homeBalance-" + code)
  }

  /// Money that is held but not counted, by currency.
  @ViewBuilder private func reserved(_ data: Dashboard) -> some View {
    let others = data.balanceCurrencies.compactMap { code in
      data.positions.first { $0.currency == code && $0.third_party_funds.value > 0 }?
        .third_party_funds.text(code)
    }
    let pending = data.balanceCurrencies.compactMap { code in
      data.positions.first { $0.currency == code && $0.pending_classification.value > 0 }?
        .pending_classification.text(code)
    }
    if !others.isEmpty {
      Text("Sin contar " + others.joined(separator: " y ") + " de terceros")
        .font(.subheadline).foregroundStyle(Color.white.opacity(0.85))
    }
    if !pending.isEmpty {
      Text("Por identificar · " + pending.joined(separator: " y "))
        .font(.footnote).foregroundStyle(Color.white.opacity(0.85))
    }
  }

  private func balanceAction(_ title: String, _ amounts: [String], symbol: String, tab: PepperTab) -> some View {
    Button {
      jump(tab)
    } label: {
      HStack(spacing: 6) {
        Image(systemName: symbol).font(.subheadline.weight(.semibold))
          .frame(width: 30, height: 30).background(.white.opacity(0.16), in: Circle())
          .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: 2) {
          Text(title).font(.caption).foregroundStyle(Color.white.opacity(0.85))
          ForEach(balanceHidden ? ["••••"] : amounts, id: \.self) { amount in
            Text(amount).font(.subheadline.bold()).monospacedDigit().minimumScaleFactor(0.7)
          }
        }
        Spacer(minLength: 0)
      }.frame(minHeight: 44).contentShape(Rectangle())
    }.buttonStyle(.plain)
  }

  @ViewBuilder private func upcoming(_ data: Dashboard) -> some View {
    let next = data.payments.filter { $0.remaining.value > 0 }
      .sorted { ($0.due_date, $0.id) < ($1.due_date, $1.id) }.prefix(3)
    if !next.isEmpty {
      VStack(alignment: .leading, spacing: 7) {
        Button { jump(.budget) } label: {
          HStack(spacing: 6) {
            SectionTitle("Lo que viene")
            Image(systemName: "chevron.right").font(.footnote).foregroundStyle(Color.welcomeCaption)
              .accessibilityHidden(true)
            Spacer(minLength: 0)
          }.frame(minHeight: 30).contentShape(Rectangle())
        }.buttonStyle(.plain).padding(.horizontal, 16)
        VStack(spacing: 10) {
          ForEach(next) { bill in
            if bill.id != next.first?.id { BudgetLine() }
            PaymentRow(
              id: bill.id, name: bill.description, category: bill.kindOfConcept,
              amount: bill.remaining.text(bill.currency), due: bill.due_date, paid: false,
              overdue: bill.overdue, saving: bill.purpose == "savings"
            ) { paying = bill }
          }
        }.pepperCard()
      }
    }
  }

  private func recentMovements(_ data: Dashboard) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack {
        SectionTitle("Últimos movimientos")
        Spacer(minLength: 4)
        NavigationLink {
          ActivityView(data: data, repository: model.repository)
        } label: {
          Text("Ver todos").font(.subheadline.weight(.semibold)).foregroundStyle(Color.pepper)
            .frame(minHeight: 44)
        }.buttonStyle(.plain)
      }
      if let items = data.activity {
        if items.isEmpty { Text("Sin movimientos").foregroundStyle(Color.welcomeCaption) }
        ForEach(Array(items.prefix(4))) { item in
          HomeMovementRow(item: item, data: data)
          if item.id != items.prefix(4).last?.id { Divider() }
        }
      } else {
        Text("No se pudieron cargar los movimientos.").foregroundStyle(Color.welcomeCaption)
      }
    }
  }

  private func secondaryLinks(_ data: Dashboard) -> some View {
    VStack(spacing: 0) {
      if data.alerts == nil {
        access("Bandeja no disponible", "envelope", available: false)
          .foregroundStyle(Color.welcomeCaption)
        Divider()
      } else if data.alerts?.items.isEmpty == true {
        NavigationLink { InboxView(dashboard: model) } label: { access("Bandeja al día", "envelope") }
        Divider()
      }
      NavigationLink {
        ForecastView(projections: data.projections)
      } label: {
        access("Evolución", "chart.line.uptrend.xyaxis")
      }
    }
  }

  private func access(_ text: String, _ icon: String, available: Bool = true) -> some View {
    HStack {
      Label(text, systemImage: icon)
      Spacer()
      if available { Image(systemName: "chevron.right") }
    }.frame(minHeight: 44)
  }

  private var profileSheet: some View {
    PepperSheet(title: "Perfil") {
      Text(name.isEmpty ? "Google" : name).font(.title2.bold()).padding()
      Button("Cerrar sesión", role: .destructive) { confirmLogout = true }.padding()
        .confirmationDialog(
          "¿Cerrar la sesión de Popps?", isPresented: $confirmLogout, titleVisibility: .visible
        ) {
          Button("Sí, cerrar sesión", role: .destructive, action: logout)
          Button("Cancelar", role: .cancel) {}
        }
      #if DEBUG && targetEnvironment(simulator)
        Divider()
        ConnectionView().padding()
      #endif
    }
  }
}
