import SwiftUI

/// The plan to pay the cards: how much now, what is left to live and when they end.
struct CardPlanScreen: View {
  let model: DashboardModel
  /// Says the result on the screen that opened this one.
  let undo: TransactionUndo
  @State private var plan: CardPlan?
  @State private var strategy: CardPlan.Strategy?
  @State private var living: Decimal?
  @State private var pause = true
  @State private var moved = false
  @State private var saving = false
  @State private var removing = false
  @State private var editingRate = false
  @State private var error: String?
  @State private var terms = [String: CardTerms]()
  @Environment(\.dismiss) private var dismiss
  @Environment(\.dynamicTypeSize) private var size

  /// The choices that the user is trying, to ask again when they change.
  private struct Trial: Equatable {
    var strategy: CardPlan.Strategy?
    var living: Decimal?
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 20) {
        if let plan {
          switch plan.status {
          case .none: Text("No debes nada en tus tarjetas. No necesitas un plan.").pepperCard()
          case .needs: missing(plan)
          case .enough: enough(plan)
          case .short: short(plan)
          case .plan: full(plan)
          }
        } else if error == nil {
          ProgressView().frame(maxWidth: .infinity).padding(.top, 40)
        }
        if let error {
          VStack(alignment: .leading, spacing: 4) {
            Text(error).foregroundStyle(Color.pepperError)
            if plan == nil { Button("Reintentar") { Task { await load() } }.frame(minHeight: 44) }
          }
        }
        if plan?.active == true {
          Button("Quitar plan") { removing = true }.foregroundStyle(Color.pepperError)
            .frame(maxWidth: .infinity, minHeight: 44).disabled(saving)
        }
      }.padding(.horizontal, 20).padding(.vertical, 12)
    }
    .scrollDismissesKeyboard(.interactively)
    .background(Color.pepperHomeSurface).foregroundStyle(Color.ink)
    .clearsMenu().navigationTitle(plan?.status == .needs ? "Datos de tus tarjetas" : "Plan de tarjetas")
    .hidePotts()
    .refreshable {
      await model.reload()
      await load()
    }
    .task(id: Trial(strategy: strategy, living: living)) {
      // Several taps in a row ask only once.
      if plan != nil { try? await Task.sleep(for: .milliseconds(300)) }
      if !Task.isCancelled { await load() }
    }
    .sheet(isPresented: $editingRate, onDismiss: { Task { await load() } }) {
      if let code = plan?.missingRate { RateSheet(model: model, currency: code) }
    }
    .confirmationDialog("¿Quitar el plan de tarjetas?", isPresented: $removing, titleVisibility: .visible) {
      Button("Quitar plan", role: .destructive) { Task { await stop() } }
      Button("Volver", role: .cancel) {}
    } message: {
      Text("«Libre para gastar» volverá a restar la deuda completa. Tus pagos no cambian.")
    }
  }

  // MARK: - Data

  private func load() async {
    do {
      let next = try await model.repository.cardPlan(strategy: strategy, living: living)
      guard !Task.isCancelled else { return }
      if plan == nil { pause = next.active ? next.pause : true }
      for card in next.cards where terms[card.id] == nil { terms[card.id] = CardTerms(card) }
      plan = next
      error = nil
    } catch is CancellationError {
    } catch {
      if !Task.isCancelled { self.error = "No pudimos calcular tu plan. Revisa la conexión e inténtalo de nuevo." }
    }
  }

  private func run(_ message: String, _ work: () async throws -> Void) async {
    guard !saving else { return }
    saving = true
    error = nil
    defer { saving = false }
    do {
      try await work()
    } catch {
      self.error = "No pudimos guardar el cambio. Revisa los datos y la conexión."
      return
    }
    undo.present(message, for: nil)
    dismiss()
    await model.reload()
  }

  private func use(_ plan: CardPlan) async {
    await run("Tu plan está activo. Nada se ha pagado todavía.") {
      try await model.repository.useCardPlan(
        strategy ?? plan.strategy, living: living ?? plan.living?.per_day.value, pause: pause)
    }
  }
  private func stop() async {
    await run("Plan quitado.") { try await model.repository.stopCardPlan() }
  }
  private func saveTerms(_ plan: CardPlan) async {
    guard !saving else { return }
    saving = true
    error = nil
    defer { saving = false }
    do {
      for card in plan.incomplete {
        guard let value = terms[card.id]?.value else { continue }
        try await model.repository.setCardTerms(
          card.account_id, currency: card.currency, minimum: value.minimum, rate: value.rate)
      }
    } catch {
      self.error = "No pudimos guardar los datos. Revísalos e inténtalo de nuevo."
      return
    }
    await load()
    await model.reload()
  }

  // MARK: - Every case

  private func hero(_ caption: String, _ figure: String, _ detail: String?, comparing plan: CardPlan? = nil) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(caption).font(.subheadline).foregroundStyle(Color.heroCaption)
      Text(figure).heroFigure().accessibilityIdentifier("planFigure")
      if let detail { Text(detail).font(.footnote).monospacedDigit().foregroundStyle(Color.heroCaption) }
      if let plan, let only = plan.only_minimums {
        Rectangle().fill(.white.opacity(0.23)).frame(height: 1).padding(.vertical, 8)
        VStack(alignment: .leading, spacing: 6) {
          line("Pagando solo los mínimos", only.ends_on.map(plan.when) ?? "No terminas")
          if let interest = only.interest { line("Intereses", about(interest.value)) }
        }.font(.subheadline)
      }
    }.heroCard()
  }
  private func line(_ name: String, _ value: String) -> some View {
    AdaptiveRow { Text(name) } value: { Text(value).monospacedDigit() }
  }
  private func about(_ value: Decimal) -> String { "≈\u{00A0}" + Amount(value: value.about).text("DOP") }
  private func day(_ raw: String) -> String { LocalDay.text(raw).lowercased() }
  private func before(_ plan: CardPlan) -> String {
    plan.next_payday.map { "Antes del " + day($0) } ?? "Antes de fin de mes"
  }
  private func footnote(_ text: String) -> some View {
    Text(text).font(.footnote).foregroundStyle(Color.welcomeCaption).padding(.horizontal, 16)
  }
  private func bills(_ plan: CardPlan) -> some View {
    PlanRow(
      icon: { OptionSymbol(symbol: "calendar") }, name: "Pagos y cuotas", detail: "Lo demás que vence",
      amount: (plan.bills ?? Amount(value: 0)).text("DOP"))
  }
  private func card(_ card: CardPlan.Card, _ detail: String) -> some View {
    PlanRow(
      icon: { OptionSymbol(symbol: "creditcard") }, name: card.name,
      detail: detail + (card.due_date.map { " · " + day($0) } ?? ""), amount: card.pay.text(card.currency)
    ).accessibilityElement(children: .combine).accessibilityIdentifier("planCard-" + card.id)
  }

  @ViewBuilder private func full(_ plan: CardPlan) -> some View {
    if let end = plan.plan?.ends_on {
      hero(
        "Terminas de pagarlas en", plan.when(end).prefix(1).uppercased() + plan.when(end).dropFirst(),
        plan.plan?.interest.map { about($0.value) + " en intereses" }, comparing: plan)
    } else {
      let total = plan.cards.compactMap { model.data?.pesos($0.pay.value, $0.currency) }.reduce(0, +)
      hero(
        "Para tus tarjetas, " + before(plan).lowercased(), Amount(value: total).text("DOP"),
        plan.next_payday == nil ? "Programa tus ingresos para saber cuándo terminas"
          : "A este ritmo no se ve cuándo terminas", comparing: plan)
    }
    CardSection(title: before(plan)) {
      if (plan.bills?.value ?? 0) > 0 {
        bills(plan)
        BudgetLine()
      }
      ForEach(plan.cards) { item in
        card(
          item, item.extra.value > 0
            ? (item.minimum.map { _ in "Mínimo + " } ?? "") + item.extra.text(item.currency) + " extra"
            : "Solo el mínimo")
        BudgetLine()
      }
      expenses(plan)
    }
    if Set(plan.options.map { $0.account_id + $0.currency }).count > 1 {
      VStack(alignment: .leading, spacing: 7) {
        SectionHeader(title: "El extra va primero a")
        first(plan)
      }
    }
    if let months = plan.plan?.months, months.count > 1 {
      CardSection(title: "Cada mes para tarjetas") {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: size.isAccessibilitySize ? 220 : 72))], spacing: 10) {
          ForEach(months.prefix(4), id: \.month) { month in
            VStack(spacing: 2) {
              Text(Amount(value: month.amount.value.about).text("DOP")).font(.subheadline).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.7)
              Text(LocalDay.text(month.month + "-15", format: "MMMM").lowercased())
                .font(.footnote).foregroundStyle(Color.welcomeCaption)
            }.accessibilityElement(children: .combine)
          }
        }
      }
    }
    CardSection(title: "Mientras tanto") {
      Toggle(isOn: $pause) {
        VStack(alignment: .leading, spacing: 2) {
          Text("Pausar " + plan.names)
          Text("Te aviso antes de sumar otra compra").font(.footnote).foregroundStyle(Color.welcomeCaption)
        }
      }.tint(.pepperGreen).frame(minHeight: 48).accessibilityIdentifier("planPause")
    }
    footnote(
      (plan.plan?.tight_on.map { "En \(plan.when($0)) tus ingresos quedarían justos para los mínimos. " } ?? "")
        + "Es un estimado, sin compras nuevas. Popps no paga por ti: marcas cada pago cuando lo hagas.")
    if !plan.active || changed(plan) {
      Button(plan.active ? "Guardar cambios" : "Usar este plan") { Task { await use(plan) } }
        .buttonStyle(PepperPrimaryButton()).disabled(saving)
    }
  }

  private func changed(_ plan: CardPlan) -> Bool {
    strategy != nil || living != nil || pause != plan.pause
  }

  @ViewBuilder private func expenses(_ plan: CardPlan) -> some View {
    if let kept = plan.living {
      let days = Decimal(max(1, plan.days))
      let now = living ?? kept.per_day.value
      let top = kept.max.value / days
      let step: Decimal = 100
      let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
        : AnyLayout(HStackLayout(spacing: 4))
      layout {
        VStack(alignment: .leading, spacing: 2) {
          Text("Para tus gastos")
          Text(Amount(value: now).text("DOP") + " por día").font(.footnote).monospacedDigit()
            .foregroundStyle(Color.welcomeCaption)
        }.frame(maxWidth: .infinity, alignment: .leading)
        HStack(spacing: 4) {
          round("minus", "Dejar menos para tus gastos") {
            living = max(0, now.stepped(step, up: false))
          }.disabled(now <= 0)
          Text(Amount(value: living.map { min($0 * days, kept.max.value) } ?? kept.amount.value).text("DOP"))
            .monospacedDigit().lineLimit(1).minimumScaleFactor(0.7).accessibilityIdentifier("planLiving")
          round("plus", "Dejar más para tus gastos") {
            living = min(top.stepped(1, up: false), now.stepped(step, up: true))
          }.disabled(now + 1 > top)
        }.layoutPriority(1)
      }.frame(minHeight: 48)
    }
  }
  private func round(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Image(systemName: symbol).font(.body.weight(.medium)).foregroundStyle(Color.pepper)
        .frame(width: 44, height: 44).background(Color.pepperMintStrong, in: Circle())
    }.buttonStyle(.plain).accessibilityLabel(label)
  }

  private func first(_ plan: CardPlan) -> some View {
    let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: 4))
    let chosen = strategy ?? plan.strategy
    return layout {
      ForEach(plan.options) { option in
        let on = option.strategy == chosen
        Button { strategy = option.strategy } label: {
          VStack(spacing: 1) {
            Text(option.name).font(.subheadline.weight(on ? .semibold : .regular)).lineLimit(1)
            Text(option.strategy == .avalanche ? "tasa más alta" : "deuda menor").font(.footnote)
          }
          .foregroundStyle(on ? Color.pepper : Color.welcomeCaption)
          .frame(maxWidth: .infinity, minHeight: 48)
          .background(on ? Color.pepperMintStrong : .clear, in: RoundedRectangle(cornerRadius: 20))
          .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
          .accessibilityIdentifier("planFirst-" + option.strategy.rawValue)
      }
    }.padding(4).background(Color.pepperSoft, in: RoundedRectangle(cornerRadius: 24))
  }

  @ViewBuilder private func enough(_ plan: CardPlan) -> some View {
    hero(
      "Te quedan después de pagar", (plan.living?.amount ?? Amount(value: 0)).text("DOP"),
      "Alcanza para pagar completo lo que vence, sin intereses")
    CardSection(title: before(plan)) {
      if (plan.bills?.value ?? 0) > 0 { bills(plan) }
      ForEach(plan.cards.filter { $0.pay.value > 0 }) { item in
        BudgetLine()
        card(item, "Completa")
      }
    }
  }

  /// Not even the minimums fit: what does, what does not, and what could wait.
  @ViewBuilder private func short(_ plan: CardPlan) -> some View {
    let steps = steps(plan)
    let cut = plan.first_missed.flatMap { missed in
      steps.firstIndex { $0.name == missed.description && $0.date == missed.due_date }
        ?? steps.firstIndex { $0.date >= missed.due_date }
    } ?? steps.count
    if moved, let move = plan.move {
      hero(
        "Te quedan " + before(plan).lowercased(), move.left.text("DOP"),
        move.description + " sale de tu próximo cobro")
      list("Cabe", steps.filter { !($0.name == move.description && $0.date == move.from) })
      list("Después de cobrar", [Step(name: move.description, date: move.to, amount: move.amount.text(move.currency), card: false)])
    } else {
      hero(
        "Te falta para lo mínimo " + before(plan).lowercased(), (plan.short ?? Amount(value: 0)).text("DOP"),
        plan.available.map { "Tienes " + $0.signedText("DOP") + " disponible" })
      list("Cabe", Array(steps.prefix(cut)))
      list("No cabe", Array(steps.dropFirst(cut)))
    }
    if let move = plan.move {
      VStack(alignment: .leading, spacing: 7) {
        SectionHeader(title: "Pepper te sugiere")
        VStack(alignment: .leading, spacing: 10) {
          Text(moved
            ? (move.group == "savings" ? "Retoma este ahorro cuando cobres."
              : "Antes de contar con esto, confirma la fecha con quien te cobra.")
            : (move.group == "savings" ? "Si dejas \(move.description) para después de cobrar, cubres lo demás a tiempo."
              : "Si puedes pagar \(move.description) al día siguiente de cobrar, cubres lo demás a tiempo."))
          Button { withAnimation { moved.toggle() } } label: {
            PlanButton(text: moved ? "Dejarlo el " + day(move.from) : "Probar con el " + day(move.to))
          }.buttonStyle(.plain).accessibilityIdentifier("planMove")
        }.pepperCard(.pepperChartSurface)
      }
    }
    footnote("Probar no cambia nada. Si no puedes mover un pago, habla con el banco antes del vencimiento.")
  }

  private struct Step {
    let name, date, amount: String
    let card: Bool
  }
  private func steps(_ plan: CardPlan) -> [Step] {
    let bills = (model.data?.budget?.due?.items ?? []).filter { $0.group != "cards" }
      .map { Step(name: $0.description, date: $0.due_date, amount: $0.to_pay.text($0.currency), card: false) }
    let cards = plan.cards.filter { $0.pay.value > 0 }
      .map { Step(name: $0.name, date: $0.due_date ?? plan.through, amount: $0.pay.text($0.currency), card: true) }
    return (bills + cards).sorted { $0.date < $1.date }
  }
  @ViewBuilder private func list(_ title: String, _ steps: [Step]) -> some View {
    if !steps.isEmpty {
      CardSection(title: title) {
        ForEach(steps.indices, id: \.self) { i in
          if i > 0 { BudgetLine() }
          PlanRow(
            icon: { OptionSymbol(symbol: steps[i].card ? "creditcard" : "calendar") }, name: steps[i].name,
            detail: (steps[i].card ? "Mínimo · " : "") + day(steps[i].date), amount: steps[i].amount)
        }
      }
    }
  }

  @ViewBuilder private func missing(_ plan: CardPlan) -> some View {
    if let code = plan.missingRate {
      StepRow(
        title: code == "USD" ? "Tasa del dólar" : "Tasa de " + code, detail: "Para sumar tus deudas",
        action: "Agregar", perform: { editingRate = true }
      ) { LetterTile(text: String(code.prefix(2))) }.pepperCard()
    } else {
      Text("Están en tu estado de cuenta. Los pido una vez; si cambian, los corriges en la tarjeta.")
        .foregroundStyle(Color.welcomeCaption)
      ForEach(plan.incomplete) { card in
        let same = plan.cards.filter { $0.account_id == card.account_id }.count > 1
        CardSection(title: card.name + (same ? " · " + ProductDetail.named(card.currency).lowercased() : "")) {
          CardTermsFields(
            terms: Binding(get: { terms[card.id] ?? CardTerms(card) }, set: { terms[card.id] = $0 }),
            name: card.name, currency: card.currency)
        }
      }
      Button("Ver mi plan") { Task { await saveTerms(plan) } }.buttonStyle(PepperPrimaryButton())
        .disabled(saving || plan.incomplete.contains { terms[$0.id]?.value == nil })
    }
  }
}

private extension Decimal {
  /// The next or previous multiple of a step.
  func stepped(_ step: Decimal, up: Bool) -> Decimal {
    var parts = self / step
    var whole = Decimal()
    NSDecimalRound(&whole, &parts, 0, .down)
    return up ? (whole + 1) * step : (whole * step == self && step > 1 ? whole - 1 : whole) * step
  }
}

private struct PlanRow<Icon: View>: View {
  @ViewBuilder let icon: () -> Icon
  let name, detail, amount: String
  @Environment(\.dynamicTypeSize) private var size

  var body: some View {
    let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
      : AnyLayout(HStackLayout(spacing: 11))
    layout {
      icon().frame(width: 38, height: 38)
        .background(Color.pepperMintStrong, in: RoundedRectangle(cornerRadius: 13)).accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 2) {
        Text(name).rowName()
        Text(detail).font(.footnote).monospacedDigit().foregroundStyle(Color.welcomeCaption)
      }
      Spacer(minLength: 4)
      Text(amount).monospacedDigit()
    }.frame(minHeight: 48)
  }
}

/// The minimum payment and the annual rate of a card, as written.
struct CardTerms: Equatable {
  var minimum = ""
  var rate = ""

  init(_ card: CardPlan.Card) { self.init(card.minimum, card.annual_rate) }
  init(_ minimum: Amount?, _ rate: Amount?) {
    let text = { (amount: Amount?) in amount.map { NSDecimalNumber(decimal: $0.value).stringValue } ?? "" }
    self.minimum = text(minimum)
    self.rate = text(rate)
  }
  var value: (minimum: String, rate: String)? {
    guard let minimum = ProductDraft.decimal(minimum), let rate = ProductDraft.decimal(rate),
      let share = Decimal(string: rate, locale: Locale(identifier: "en_US_POSIX")), share <= 300
    else { return nil }
    return (minimum, rate)
  }
}

struct CardTermsFields: View {
  @Binding var terms: CardTerms
  let name, currency: String

  var body: some View {
    PepperRow(label: "Pago mínimo") {
      HStack(spacing: 4) {
        Text(currency == "DOP" ? "RD$" : currency == "USD" ? "US$" : currency).foregroundStyle(Color.welcomeCaption)
        PepperNumericField(text: $terms.minimum, title: "Pago mínimo de " + name)
      }
    }
    PepperRow(label: "Tasa anual") {
      HStack(spacing: 4) {
        PepperNumericField(text: $terms.rate, title: "Tasa anual de " + name, rate: true)
        Text("%").foregroundStyle(Color.welcomeCaption)
      }
    }
  }
}
