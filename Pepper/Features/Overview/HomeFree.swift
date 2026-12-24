import SwiftUI

/// "Libre para gastar": what can be spent without touching what is coming, and where it comes from.
struct FreeCard: View {
  let free: MonthBudget.Free
  let estimated: Bool
  let data: Dashboard
  @Binding var hidden: Bool
  let jump: (PepperTab) -> Void
  let editRate: () -> Void
  @State private var expanded = false
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @Environment(\.dynamicTypeSize) private var size

  private var quiet: Color { Color(red: 0.875, green: 0.961, blue: 0.925) }

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack(alignment: .top) {
        Button { hidden.toggle() } label: {
          Label("Libre para gastar", systemImage: hidden ? "eye.slash" : "eye")
            .font(.subheadline).foregroundStyle(quiet).frame(minHeight: 34)
        }.buttonStyle(.plain).accessibilityLabel(hidden ? "Mostrar saldo" : "Ocultar saldo")
        Spacer(minLength: 6)
        coin
      }
      Text(hidden ? "••••••" : prefix + free.amount.signedText("DOP"))
        .font(.system(.largeTitle, weight: .bold)).monospacedDigit()
        .lineLimit(size.isAccessibilitySize ? nil : 1).minimumScaleFactor(0.6)
        .contentTransition(.numericText(value: NSDecimalNumber(decimal: free.amount.value).doubleValue))
        .animation(reduceMotion ? nil : .spring(duration: 0.7), value: free.amount.value)
        .accessibilityLabel(hidden ? "Saldo oculto" : "Libre para gastar, " + free.amount.signedText("DOP"))
        .accessibilityIdentifier("homeFree")
      Text(rhythm).font(.subheadline).foregroundStyle(quiet).monospacedDigit()
        .fixedSize(horizontal: false, vertical: true)
      Button {
        withAnimation(reduceMotion ? nil : .spring(duration: 0.4)) { expanded.toggle() }
      } label: {
        HStack(spacing: 6) {
          Text(expanded ? "Ocultar la cuenta" : "¿De dónde sale?")
          Image(systemName: "chevron.down").font(.footnote).rotationEffect(.degrees(expanded ? 180 : 0))
        }.font(.subheadline).frame(minHeight: 44).contentShape(Rectangle())
      }.buttonStyle(.plain).accessibilityIdentifier("homeFreeDetail")
      if expanded { account.transition(.opacity) }
      let chips = size.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8))
        : AnyLayout(HStackLayout(spacing: 10))
      chips {
        chip("Disponible", free.accounts.available, "homeAvailableBalance") { jump(.accounts) }
        chip("Por pagar", owed, "homeOwed") { jump(.budget) }
      }
    }
    .padding(19).foregroundStyle(.white)
    .background(Color.pepperGreen, in: RoundedRectangle(cornerRadius: 30))
  }

  private var prefix: String { estimated ? "≈\u{00A0}" : "" }
  private var owed: Amount {
    Amount(value: free.accounts.bills.value + free.accounts.cards.value)
  }

  private var rhythm: String {
    let payday = free.next_payday == nil
      ? "hasta fin de mes"
      : free.days == 0 ? "cobras hoy" : free.days == 1 ? "cobras mañana" : "cobras en \(free.days) días"
    if free.amount.value < 0 {
      return (free.limitedByBudget ? "Gastaste más de lo que planeaste"
        : "No alcanza para cubrir lo que viene") + " · " + payday
    }
    if hidden || free.amount.value == 0 { return payday.prefix(1).uppercased() + payday.dropFirst() }
    return "≈\u{00A0}" + free.per_day.text("DOP") + " por día · " + payday
  }

  /// The coin hops when the figure changes.
  private var coin: some View {
    Image(ConceptArt.moneda.asset).resizable().scaledToFit().frame(width: 36, height: 36)
      .keyframeAnimator(initialValue: CGFloat.zero, trigger: reduceMotion ? 0 : free.amount.value) {
        $0.offset(y: $1)
      } keyframes: { _ in
        SpringKeyframe(-18, duration: 0.22)
        SpringKeyframe(0, duration: 0.4, spring: .bouncy)
      }
      .accessibilityHidden(true)
  }

  private var account: some View {
    VStack(alignment: .leading, spacing: 9) {
      row("Disponible en cuentas", free.accounts.available)
      if data.balanceCurrencies.count > 1 { currencies }
      ForEach(held, id: \.self) {
        Text($0).font(.footnote).foregroundStyle(quiet)
      }
      row("Pagos que vienen", free.accounts.bills, minus: true)
      row("Lo que debes en tarjetas", free.accounts.cards, minus: true)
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
          Label(rate.text + " · " + LocalDay.text(rate.updated_at).lowercased(), systemImage: "pencil")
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
    _ title: String, _ amount: Amount, _ id: String, action: @escaping () -> Void
  ) -> some View {
    Button(action: action) {
      VStack(alignment: .leading, spacing: 2) {
        Text(title).font(.footnote).foregroundStyle(quiet)
        Text(hidden ? "••••" : prefix + amount.signedText("DOP"))
          .font(.body.weight(.semibold)).monospacedDigit()
          .lineLimit(size.isAccessibilitySize ? nil : 1).minimumScaleFactor(0.6)
      }
      .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
      .padding(.horizontal, 13).padding(.vertical, 7)
      .background(.white.opacity(0.13), in: RoundedRectangle(cornerRadius: 18))
      .contentShape(Rectangle())
    }.buttonStyle(.plain).accessibilityIdentifier(id)
  }
}

/// The first bank notice, ready to review without leaving home.
struct HomeInboxCard: View {
  let alerts: Alerts
  let model: DashboardModel
  @State private var inbox: InboxModel
  @State private var reviewing: BankAlert?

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
        HStack(spacing: 6) {
          SectionTitle("Bandeja · " + String(alerts.items.count) + (alerts.has_more ? "+" : ""))
          Image(systemName: "chevron.right").font(.footnote).foregroundStyle(Color.welcomeCaption)
            .accessibilityHidden(true)
          Spacer(minLength: 0)
        }.frame(minHeight: 44).contentShape(Rectangle())
      }.buttonStyle(.plain).padding(.horizontal, 16)
      if let alert = alerts.items.first {
        VStack(alignment: .leading, spacing: 10) {
          HStack(spacing: 11) {
            ConceptIcon(name: alert.title, category: alert.isIncome ? "ingreso" : nil, size: 38)
            VStack(alignment: .leading, spacing: 2) {
              Text(alert.title)
              Text([bank(alert), alert.dateText].compactMap { $0 }.joined(separator: " · "))
                .font(.footnote).foregroundStyle(Color.welcomeCaption)
            }
            Spacer(minLength: 4)
            if let amount = alert.amountText { Text(amount).monospacedDigit() }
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
      AlertReviewSheet(alert: alert, bank: bank(alert), model: inbox) {
        reviewing = nil
        Task { await model.reload() }
      }
    }
    .hidePotts(reviewing != nil)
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
  let jump: (PepperTab) -> Void
  @State private var saving = false
  @State private var failed = false

  private var fallback: BudgetTip {
    guard let free = budget.free, free.amount.value > 0 else {
      return BudgetTip(text: "Este mes está justo. Revisa qué pagos puedes mover.", action: .openBudget("Ver pagos"))
    }
    return BudgetTip(
      text: "Vas bien. Puedes gastar cerca de \(free.per_day.text("DOP")) por día "
        + (free.next_payday == nil ? "hasta fin de mes." : "hasta tu próximo cobro."))
  }

  var body: some View {
    let tip = BudgetTip(budget) ?? fallback
    VStack(alignment: .leading, spacing: 7) {
      SectionTitle("Pepper te sugiere").padding(.horizontal, 16)
      VStack(alignment: .leading, spacing: 10) {
        HStack(alignment: .top, spacing: 11) {
          Image("pepper-asistente").resizable().scaledToFit().frame(width: 38, height: 38)
            .accessibilityHidden(true)
          Text(tip.text).frame(maxWidth: .infinity, alignment: .leading)
        }
        if failed {
          Text("No se pudo guardar. Inténtalo de nuevo.").font(.footnote)
            .foregroundStyle(Color.pepperError)
        }
        switch tip.action {
        case .move(let limits, let title):
          button(title) { Task { await move(limits) } }.disabled(saving)
        case .openBudget(let title): button(title) { jump(.budget) }
        case nil: EmptyView()
        }
      }.pepperCard(.pepperChartSurface)
    }
  }

  private func button(_ title: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Color.pepper)
        .frame(maxWidth: .infinity, minHeight: 44).background(Color.pepperMintStrong, in: Capsule())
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
