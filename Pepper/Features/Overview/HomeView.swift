import SwiftUI

struct HomeView: View {
  /// What home opens over itself, so that going back returns to it.
  enum Route: String, Identifiable, Hashable {
    case due, plan, notifications
    var id: Self { self }
  }
  private enum Choice { case add(Adding), product }
  private enum Adding: Identifiable {
    case expense, income, bill
    case product(ProductKind), party
    var id: String { String(describing: self) }
  }
  let name: String
  let logout: () -> Void
  @Bindable var model: DashboardModel
  let jump: (PepperPlace) -> Void
  let ask: (String) -> Void
  @State private var profile = false
  @State private var editingReminders = false
  @State private var reminders = PaymentReminders.shared
  @State private var adding: Adding?
  @State private var choosing = false
  @State private var choosingProduct = false
  @State private var paying: DueAction?
  @State private var route: Route?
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
                jump: jump, openDue: openDue, editRate: { editingRate = true })
            } else {
              balanceCard(data)
            }
            if let alerts = data.alerts, !alerts.items.isEmpty {
              HomeInboxCard(alerts: alerts, model: model)
            }
            if let budget = data.budget, budget.free != nil, !data.accounts.isEmpty, !balanceHidden {
              HomeTipCard(budget: budget, model: model, jump: jump, open: { route = $0 })
            }
            upcoming(data)
            quietInbox(data)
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
      .clearsMenu()
      .refreshable { await model.reload() }
      .onChange(of: phase) { _, next in if next == .active { Task { await model.reload() } } }
      .hidePotts(choosing || choosingProduct || profile || confirmLogout || editingRate || adding != nil || paying != nil)
      .safeAreaInset(edge: .top, spacing: 0) {
        TransactionUndoBanner(undo: undo) {
          Task { if await undo.undo(using: model.repository) { await model.reload() } }
        }.padding(.horizontal, 20)
      }
      .addSheet(
        "Agregar", isPresented: $choosing,
        options: [
          AddOption(choice: Choice.add(.expense), title: "Gasto", symbol: "minus"),
          AddOption(choice: .add(.income), title: "Ingreso", symbol: "arrow.down"),
          AddOption(choice: .product, title: "Cuenta o tarjeta", symbol: "creditcard"),
          AddOption(choice: .add(.bill), title: "Gasto recurrente", detail: "Se repite cada mes", symbol: "repeat"),
        ], phrase: "Gasté RD$850 en comida", ask: ask
      ) { choice in
        switch choice {
        case .add(let item):
          if case .expense = item { model.expenseForm = ExpenseForm() }
          adding = item
        case .product: choosingProduct = true
        }
      }
      .addProductSheet(isPresented: $choosingProduct, ask: ask) { product in
        switch product {
        case .kind(let kind): adding = .product(kind)
        case .party: adding = .party
        case .transfer: break
        }
      }
      .dueSheet($paying, model: model, undo: undo)
      .onChange(of: reminders.opening, initial: true) { _, opening in
        // A tapped notice. What was being written in another sheet stays.
        guard opening else { return }
        reminders.opening = false
        profile = false
        route = .due
      }
      .navigationDestination(item: $route) { route in
        switch route {
        case .due: DueScreen(model: model)
        case .plan: CardPlanScreen(model: model, undo: undo)
        case .notifications: NotificationsScreen(model: model)
        }
      }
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
        case .party: PartySheet(model: model) { undo.present($0 + " está agregado.", for: nil) }
        }
      }
      .sheet(isPresented: $editingRate) {
        if let code = model.data?.foreignCurrency { RateSheet(model: model, currency: code) }
      }
      .sheet(isPresented: $profile) { profileSheet }
    }
  }

  /// An older server has no list of what is due. The budget is the closest to it.
  private func openDue() {
    if model.data?.budget?.due != nil { route = .due } else { jump(.budget) }
  }

  private var header: some View {
    HStack {
      Image("PepperLogo").resizable().scaledToFit().frame(width: 135, alignment: .leading)
        .accessibilityLabel("Popps").accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("homePepperLogo")
      Spacer()
      // An older server has none.
      if model.data?.notifications != nil {
        NotificationBell(count: model.newNotifications) { route = .notifications }
      }
      Button { choosing = true } label: { HeaderIcon("plus") }
        .accessibilityLabel("Agregar").disabled(model.data == nil)
      Button {
        profile = true
      } label: {
        if let initial = name.first {
          Text(String(initial).uppercased()).font(.system(size: 17))
            .frame(width: 44, height: 44).background(Color.pepperSoft, in: Circle())
            .contentShape(Circle())
        } else {
          HeaderIcon("person.crop.circle", quiet: true)
        }
      }
      .buttonStyle(.plain)
      .accessibilityLabel("Perfil")
    }
  }

  private func balanceCard(_ data: Dashboard) -> some View {
    let codes = data.balanceCurrencies
    let shown = codes.isEmpty ? [model.currency] : codes
    let total = codes.count > 1 ? data.consolidated?.available_balance : nil
    let main = total?.value ?? data.positions.first { $0.currency == shown[0] }?.available_balance.value
    return VStack(alignment: .leading, spacing: 4) {
      if codes.isEmpty {
        Text("Disponible").font(.subheadline).foregroundStyle(Color.heroCaption).frame(minHeight: 24)
      } else {
        HeroTitle(title: "Disponible", hidden: $balanceHidden)
      }
      if codes.isEmpty {
        Button(data.accounts.isEmpty ? "Agregar cuenta" : "Sin saldo disponible") { jump(.products) }
          .buttonStyle(.plain).font(.title2.bold()).frame(minHeight: 44)
      } else {
        let text = total.map { "≈\u{00A0}" + $0.text("DOP") } ?? balance(data, codes[0])
        Button { jump(.products) } label: {
          Text(balanceHidden ? "••••••" : text).heroFigure()
        }
        .buttonStyle(.plain)
        .accessibilityLabel(
          balanceHidden ? "Saldo oculto" : total.map { "Total estimado, " + $0.text("DOP") } ?? text)
        .accessibilityIdentifier(
          codes.count == 1 || total != nil ? "homeAvailableBalance" : "homeBalance-" + codes[0])
        let rest = total == nil ? Array(codes.dropFirst()) : codes
        if codes.count > 1 {
          let line = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(spacing: 4))
          line {
            ForEach(rest, id: \.self) { code in
              Text((total != nil && code == rest.first ? "" : "y ") + (balanceHidden ? "••••" : balance(data, code)))
                .accessibilityIdentifier("homeBalance-" + code)
            }
          }.font(.subheadline).monospacedDigit().foregroundStyle(Color.heroCaption)
          rateButton(data)
        }
      }
      if !balanceHidden { reserved(data) }
      HeroChips {
        HeroChip(title: "Por cobrar", amounts: balanceHidden ? ["••••"] : amounts(shown) { incoming(data, $0) }) {
          jump(.incomes)
        }
        HeroChip(title: "Por pagar", amounts: balanceHidden ? ["••••"] : amounts(shown) { outgoing(data, $0) }) {
          openDue()
        }
      }.padding(.top, 8)
    }
    .overlay(alignment: .topTrailing) { HeroCoin(value: main ?? 0) }
    .heroCard()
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
        if let rate {
          HStack(alignment: .firstTextBaseline, spacing: 6) {
            VStack(alignment: .leading, spacing: 1) {
              Text("Estimado · " + rate.text)
              Text("Tasa del " + rate.origin)
            }
            Image(systemName: "pencil")
          }
          .font(.footnote).foregroundStyle(Color.heroCaption)
          .frame(minHeight: 44, alignment: .leading).contentShape(Rectangle())
        } else {
          HeroAdd(title: code == "USD" ? "Agregar tasa del dólar" : "Agregar tasa de " + code)
        }
      }
      .buttonStyle(.plain)
      .accessibilityHint("Cambia la tasa con la que se estima tu total")
      .accessibilityIdentifier("homeRate")
    }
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

  @ViewBuilder private func upcoming(_ data: Dashboard) -> some View {
    let next = data.payments.filter { $0.remaining.value > 0 }
      .sorted { ($0.due_date, $0.id) < ($1.due_date, $1.id) }.prefix(3)
    if !next.isEmpty {
      VStack(alignment: .leading, spacing: 7) {
        let count = data.budget?.due?.items.count ?? 0
        Button(action: openDue) {
          SectionHeader(
            title: "Lo que viene", detail: count == 0 ? nil : count == 1 ? "1 pago" : "\(count) pagos",
            opens: true)
        }.buttonStyle(.plain).accessibilityIdentifier("homeUpcoming")
        VStack(spacing: 6) {
          ForEach(next) { bill in
            if bill.id != next.first?.id { BudgetLine() }
            // With a plan, a card asks only for its part.
            if let item = data.budget?.due?.items.first(where: { $0.item_id == bill.id }) {
              DueRow(item: item, data: data) { paying = $0 }
            } else {
            PaymentRow(
              id: bill.id, name: bill.description,
              amount: bill.remaining.text(bill.currency), due: bill.due_date, paid: false,
              overdue: bill.overdue, saving: bill.purpose == "savings"
            ) { paying = .bill(bill, bill.remaining.value) }
            }
          }
        }.pepperCard()
      }
    }
  }

  /// Where bank notices are set up, while there is none to review.
  @ViewBuilder private func quietInbox(_ data: Dashboard) -> some View {
    if data.alerts == nil {
      Text("Bandeja no disponible").foregroundStyle(Color.welcomeCaption).pepperCard()
    } else if data.alerts?.items.isEmpty == true {
      NavigationLink { InboxView(dashboard: model) } label: {
        OptionRow("Bandeja al día", symbol: "envelope")
      }.buttonStyle(.plain)
    }
  }

  private var profileSheet: some View {
    PepperSheet(title: "Perfil") {
      Text(name.isEmpty ? "Google" : name).font(.title2.bold()).padding()
      Button { editingReminders = true } label: {
        OptionRow("Avisos de pago", detail: reminders.settings.on ? "Activados" : "Desactivados", symbol: "bell")
      }
      .buttonStyle(.plain).accessibilityIdentifier("profileReminders")
      .sheet(isPresented: $editingReminders) { RemindersSheet(data: model.data) }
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
