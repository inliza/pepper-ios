import SwiftUI

/// "Libre para gastar": what can be spent without touching what is coming, and where it comes from.
struct FreeCard: View {
  let free: MonthBudget.Free
  let estimated: Bool
  let data: Dashboard
  @Binding var hidden: Bool
  let jump: (PepperPlace) -> Void
  let openDue: () -> Void
  let editRate: () -> Void
  @State private var expanded = false
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private var quiet: Color { .heroCaption }

  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      HeroTitle(title: "Libre para gastar", hidden: $hidden)
      Text(hidden ? "••••••" : free.amount.signedText("DOP"))
        .heroFigure()
        .contentTransition(.numericText(value: NSDecimalNumber(decimal: free.amount.value).doubleValue))
        .animation(reduceMotion ? nil : .spring(duration: 0.7), value: free.amount.value)
        .accessibilityLabel(hidden ? "Saldo oculto" : "Libre para gastar, " + free.amount.signedText("DOP"))
        .accessibilityIdentifier("homeFree")
      Text(rhythm).font(.footnote).foregroundStyle(quiet).monospacedDigit()
        .fixedSize(horizontal: false, vertical: true)
      Button {
        withAnimation(reduceMotion ? nil : .spring(duration: 0.4)) { expanded.toggle() }
      } label: {
        Text(expanded ? "Ocultar la cuenta" : "¿De dónde sale?").font(.subheadline).frame(minHeight: 44).contentShape(Rectangle())
      }.buttonStyle(.plain).accessibilityIdentifier("homeFreeDetail")
      if expanded { account.transition(.opacity) }
      HeroChips {
        chip("Disponible", free.accounts.available, "homeAvailableBalance", note: "En tus cuentas") {
          jump(.products)
        }
        chip("Por pagar", owed, "homeOwed", estimated: owesAbroad, note: until, action: openDue)
      }
    }
    .overlay(alignment: .topTrailing) { HeroCoin(value: free.amount.value) }
    .heroCard()
  }

  private var prefix: String { estimated ? "≈\u{00A0}" : "" }
  /// Whether part of what is owed had to be converted.
  private var owesAbroad: Bool {
    data.payments.contains { $0.currency != "DOP" && $0.remaining.value > 0 }
      || data.debts.keys.contains { $0 != "DOP" }
  }
  /// The total of the list that this opens.
  private var owed: Amount {
    data.budget?.due?.total
      ?? Amount(value: free.accounts.bills.value + free.accounts.cards.value)
  }
  private var planned: Bool { data.budget?.card_plan != nil }
  private var until: String {
    planned ? "Con tu plan"
      : free.next_payday.map { "Antes del " + LocalDay.text($0).lowercased() } ?? "Hasta fin de mes"
  }

  private var rhythm: String {
    let payday = free.next_payday == nil
      ? "hasta fin de mes"
      : free.days == 0 ? "cobras hoy" : free.days == 1 ? "cobras mañana" : "cobras en \(free.days) días"
    if free.amount.value < 0 {
      return (free.accounts.amount.value < 0 ? "No alcanza para cubrir lo que viene"
        : free.overspent != nil ? "Tu dinero alcanza, pero pasaste tus límites"
        : "Tu dinero alcanza, pero asignaste más de lo que entra") + " · " + payday
    }
    if hidden || free.amount.value == 0 { return payday.prefix(1).uppercased() + payday.dropFirst() }
    return "≈\u{00A0}" + free.per_day.text("DOP") + " por día · " + payday
  }

  private var account: some View {
    VStack(alignment: .leading, spacing: 9) {
      row("Disponible en cuentas", free.accounts.available)
      if data.balanceCurrencies.count > 1 { currencies }
      ForEach(held, id: \.self) {
        Text($0).font(.footnote).foregroundStyle(quiet)
      }
      row("Pagos que vienen", free.accounts.bills, minus: true)
      if let due = free.accounts.cards_due {
        row(planned ? "Tarjetas, según tu plan" : "Tarjetas, completas", due, minus: true)
        if let later = free.accounts.cards_later, later.value > 0 {
          row("Compras que aún no te cobran", later, minus: true)
        }
      } else {
        row("Lo que debes en tarjetas", free.accounts.cards, minus: true)
      }
      row("Ahorro por apartar", free.accounts.savings, minus: true)
      Rectangle().fill(.white.opacity(0.23)).frame(height: 1)
      row("Según tus cuentas", free.accounts.amount, strong: true)
      if let budget = free.budget {
        row("Según tu presupuesto", budget.amount, strong: true)
        Text("Usamos el menor de los dos: "
          + (free.limitedByBudget ? "tu presupuesto." : "tus cuentas."))
          .font(.footnote).foregroundStyle(quiet)
      }
    }.padding(.bottom, 6)
  }

  private var currencies: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text(data.balanceCurrencies.compactMap { code in
        data.positions.first { $0.currency == code }.map {
          hidden ? "•••• " + code : $0.available_balance.text(code)
        }
      }.joined(separator: " y ")).font(.footnote).monospacedDigit()
      if let code = data.foreignCurrency, let rate = data.rate(code) {
        Button(action: editRate) {
          Label(rate.text + " · " + rate.origin, systemImage: "pencil")
            .font(.footnote).frame(minHeight: 44).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityIdentifier("homeRate")
          .accessibilityHint("Cambia la tasa con la que se estima tu total")
      }
    }.foregroundStyle(quiet)
  }

  /// Money that is in the accounts but does not count.
  private var held: [String] {
    guard !hidden else { return [] }
    let list = { (value: (Position) -> Amount) in
      data.positions.filter { value($0).value > 0 }.map { value($0).text($0.currency) }
        .joined(separator: " y ")
    }
    let others = list(\.third_party_funds)
    let pending = list(\.pending_classification)
    return (others.isEmpty ? [] : ["Sin contar " + others + " de terceros"])
      + (pending.isEmpty ? [] : ["Por identificar: " + pending])
  }

  private func row(_ title: String, _ amount: Amount, minus: Bool = false, strong: Bool = false) -> some View {
    AdaptiveRow {
      Text(title)
    } value: {
      Text(hidden ? "••••" : (minus && amount.value != 0 ? "−\u{00A0}" : "") + amount.signedText("DOP"))
        .monospacedDigit()
    }
    .font(.subheadline.weight(strong ? .semibold : .regular))
    .accessibilityElement(children: .combine)
  }

  private func chip(
    _ title: String, _ amount: Amount, _ id: String, estimated: Bool = true, note: String,
    action: @escaping () -> Void
  ) -> some View {
    HeroChip(
      title: title, amounts: [hidden ? "••••" : (estimated ? prefix : "") + amount.signedText("DOP")], note: note,
      action: action
    ).accessibilityIdentifier(id)
  }
}

/// The first bank notice, ready to review without leaving home.
struct HomeInboxCard: View {
  let alerts: Alerts
  let model: DashboardModel
  @State private var inbox: InboxModel
  @State private var reviewing: BankAlert?
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  init(alerts: Alerts, model: DashboardModel) {
    self.alerts = alerts
    self.model = model
    _inbox = State(initialValue: InboxModel(api: model.repository))
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 7) {
      NavigationLink {
        InboxView(dashboard: model)
      } label: {
        SectionHeader(
          title: "Bandeja",
          detail: String(alerts.items.count) + (alerts.has_more ? "+" : "") + " por revisar", opens: true)
      }.buttonStyle(.plain)
        .accessibilityLabel("Bandeja, \(alerts.items.count) por revisar")
      if let alert = alerts.items.first {
        VStack(alignment: .leading, spacing: 10) {
          HStack(spacing: 11) {
            ConceptIcon(name: alert.title, category: alert.draft.concept == nil ? alert.isIncome ? "ingreso" : nil : alert.draft.description, size: 38)
            VStack(alignment: .leading, spacing: 2) {
              Text(alert.title).rowName()
              Text(source(alert))
                .font(.footnote).foregroundStyle(Color.welcomeCaption)
            }
            Spacer(minLength: 4)
            if let amount = alert.amountText { Text(alert.isIncome ? amount : amount.replacing("− ", with: "")).monospacedDigit() }
          }
          if alert.blocker() == nil {
            HStack {
              Text("¿Lo registramos?").font(.subheadline).foregroundStyle(Color.welcomeCaption)
              Spacer(minLength: 6)
              Button { reviewing = alert } label: { action("Revisar") }.buttonStyle(.plain)
                .accessibilityIdentifier("homeReviewAlert")
            }
          } else {
            HStack {
              Text("Le falta algo para registrarlo").font(.subheadline)
                .foregroundStyle(Color.welcomeCaption)
              Spacer(minLength: 6)
              NavigationLink { InboxView(dashboard: model) } label: { action("Ver aviso") }
                .buttonStyle(.plain)
            }
          }
        }.pepperCard(.pepperSand)
      }
    }
    .sheet(item: $reviewing) { alert in
      AlertReviewSheet(alert: alert, model: inbox, dashboard: model) { next in
        reviewing = nil
        Task {
          // The card changes once it can be seen.
          try? await Task.sleep(for: .milliseconds(350))
          guard let next else { return await model.reload() }
          withAnimation(reduceMotion ? nil : .snappy) { model.show(next) }
        }
      }
    }
    .hidePotts(reviewing != nil)
  }

  /// The account it moved, or the bank while the account is not known.
  private func source(_ alert: BankAlert) -> String {
    if alert.account != nil, let account = alert.accountText { return account }
    return [bank(alert), alert.draft.occurred_at.map { LocalDay.text($0).lowercased() }]
      .compactMap { $0 }.joined(separator: " · ")
  }
  private func bank(_ alert: BankAlert) -> String {
    model.data?.banks.first { $0.code == alert.bank }?.name ?? alert.bank
  }
  private func action(_ text: String) -> some View {
    Text(text).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
      .padding(.horizontal, 18).frame(minHeight: 44).background(Color.pepperGreen, in: Capsule())
  }
}

/// One suggestion from the numbers of the month. Limits only change when the user taps it.
struct HomeTipCard: View {
  let budget: MonthBudget
  let model: DashboardModel
  let jump: (PepperPlace) -> Void
  let open: (HomeView.Route) -> Void
  @State private var saving = false
  @State private var failed = false
  @State private var covering: LimitCover?

  private var fallback: BudgetTip {
    guard let free = budget.free, free.amount.value > 0 else {
      return BudgetTip(text: "Este mes está justo. Revisa qué pagos puedes mover.", action: .due("Ver pagos"))
    }
    return BudgetTip(
      text: "Vas bien. Puedes gastar cerca de \(free.per_day.text("DOP")) por día "
        + (free.next_payday == nil ? "hasta fin de mes." : "hasta tu próximo cobro."))
  }

  var body: some View {
    let plan = model.data?.cardPlan
    let tip = BudgetTip.urgent(plan) ?? BudgetTip(budget) ?? BudgetTip.calm(plan) ?? fallback
    VStack(alignment: .leading, spacing: 7) {
      SectionHeader(title: "Pepper te sugiere")
      VStack(alignment: .leading, spacing: 10) {
        Text(tip.text).frame(maxWidth: .infinity, alignment: .leading)
        if failed {
          Text("No se pudo guardar. Inténtalo de nuevo.").font(.footnote)
            .foregroundStyle(Color.pepperError)
        }
        switch tip.action {
        case .move(let limits, let title):
          button(title) { Task { await move(limits) } }.disabled(saving)
        case .openBudget(let title): button(title) { jump(.budget) }
        case .due(let title): button(title) { open(.due) }
        case .cover(let cover): button("Cubrirlo") { covering = cover }
        case .plan(let title): button(title) { open(.plan) }
        case nil: EmptyView()
        }
      }.pepperCard(.pepperChartSurface)
    }
    .sheet(isPresented: Binding(get: { covering != nil }, set: { if !$0 { covering = nil } })) {
      if let covering { CoverSheet(cover: covering, model: model) }
    }
    .hidePotts(covering != nil)
  }

  private func button(_ title: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
        .padding(.horizontal, 18).frame(minHeight: 44).background(Color.pepperGreen, in: Capsule())
    }.buttonStyle(.plain).accessibilityIdentifier("homeTipAction")
  }

  private func move(_ limits: [BudgetLimit]) async {
    guard !saving else { return }
    saving = true
    defer { saving = false }
    do {
      let budget = try await model.repository.setLimits(limits)
      model.data?.budget = budget
      failed = false
    } catch {
      failed = true
    }
  }
}
