import SwiftUI

/// What registering a pending payment opens.
enum DueAction: Identifiable {
  case bill(Payment, Decimal), card(Wallet, Decimal)
  var id: String {
    switch self {
    case .bill(let bill, _): "bill-" + bill.id
    case .card(let card, _): "card-" + card.key
    }
  }
}

extension Dashboard {
  /// An amount in pesos, or nil without the rate of its currency.
  func pesos(_ amount: Decimal, _ code: String) -> Decimal? {
    code == "DOP" ? amount : rate(code).map { amount * $0.rate.value }
  }
  func account(of item: MonthBudget.DueItem) -> Wallet? {
    accounts.first { $0.id == item.account_id && $0.currency == item.currency }
  }
  func action(for item: MonthBudget.DueItem) -> DueAction? {
    // The plan can pay a card before its statement, or more than it asks for.
    if item.group == "cards", item.item_id == nil || item.to_pay.value > item.amount.value {
      return account(of: item).map { .card($0, item.to_pay.value) }
    }
    return payments.first { $0.id == item.item_id }.map { .bill($0, item.to_pay.value) }
  }
  /// Cards that owe something and have no date to pay it.
  var undatedCards: [Wallet] {
    accounts.filter { $0.kind == "credit_card" && ($0.debt ?? 0) > 0 && cardDates($0) == nil }
      .reduce(into: []) { list, card in
        if !list.contains(where: { $0.id == card.id }) { list.append(card) }
      }
  }
}

/// A pending payment: what it is, when it is due and how much to pay now.
struct DueRow: View {
  let item: MonthBudget.DueItem
  let data: Dashboard
  let open: (DueAction) -> Void

  var body: some View {
    let account = data.account(of: item)
    PaymentRow(
      id: item.item_id ?? "card-" + (item.account_id ?? ""),
      name: item.group == "cards" ? account?.titled ?? item.description : item.description,
      amount: (item.estimated ? "≈\u{00A0}" : "") + item.to_pay.text(item.currency),
      due: item.due_date, paid: false, overdue: item.overdue, note: note
    ) { if let action = data.action(for: item) { open(action) } }
  }

  private var note: String? {
    if item.group == "debts" { return "Cuota" }
    guard item.group == "cards" else { return nil }
    if item.planned { return "Con tu plan · debes " + item.amount.text(item.currency) }
    return item.minimum.flatMap { $0.value > 0 ? "Mínimo " + $0.text(item.currency) : nil }
  }
}

extension View {
  func dueSheet(_ action: Binding<DueAction?>, model: DashboardModel, undo: TransactionUndo) -> some View {
    sheet(item: action) { item in
      switch item {
      case .bill(let bill, let amount):
        PaymentSheet(bill: bill, model: model, undo: undo, suggested: amount)
      case .card(let card, let amount):
        CardPaymentSheet(model: model, card: card, amount: amount) { undo.present($0, for: nil) }
      }
    }
  }
}

/// Everything to pay before the next income. Its total is the one of home.
struct DueScreen: View {
  let model: DashboardModel
  @State private var paying: DueAction?
  @State private var dating: Wallet?
  @State private var editingReminders = false
  @State private var reminders = PaymentReminders.shared
  @State private var undo = TransactionUndo()

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 20) {
        if let data = model.data, let budget = data.budget, let due = budget.due {
          hero(due, budget)
          if !reminders.settings.on {
            Button { editingReminders = true } label: {
              OptionRow("Avisarme el día de pago", symbol: "bell")
            }.buttonStyle(.plain).accessibilityIdentifier("dueReminders")
          }
          if let plan = data.cardPlan, plan.useful { advice(plan) }
          ForEach(sections(due), id: \.title) { section in
            CardSection(title: section.title, detail: subtotal(section.items, data)) {
              rows(section.items, data)
            }
          }
          if due.items.isEmpty {
            Text(due.next_payday == nil ? "No tienes pagos hasta fin de mes." : "No tienes pagos antes de cobrar.")
              .pepperCard()
          }
          if !data.undatedCards.isEmpty { undated(data.undatedCards) }
          if let note = included(budget) { footnote(note) }
          let later = Array(due.later.prefix(6))
          if !later.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
              CardSection(title: due.next_payday == nil ? "Más adelante" : "Después de cobrar") {
                rows(later, data)
              }
              footnote("Lo de después no resta de «Libre para gastar» todavía.")
            }
          }
        } else if model.data != nil {
          VStack(alignment: .leading, spacing: 8) {
            Text("No pudimos cargar tus pagos.")
            Button("Reintentar") { Task { await model.reload() } }.frame(minHeight: 44)
          }.pepperCard()
        }
        NavigationLink { PaymentsList(model: model) } label: {
          OptionRow("Todos los pagos", symbol: "calendar")
        }.buttonStyle(.plain)
      }.padding(.horizontal, 20).padding(.vertical, 12)
    }
    .background(Color.pepperHomeSurface).foregroundStyle(Color.ink)
    .clearsMenu().navigationTitle("Por pagar")
    .refreshable { await model.reload() }
    .toolbar {
      if reminders.settings.on {
        ToolbarItem(placement: .topBarTrailing) {
          Button { editingReminders = true } label: { Image(systemName: "bell") }
            .accessibilityLabel("Avisos de pago")
        }
      }
    }
    .sheet(isPresented: $editingReminders) { RemindersSheet(data: model.data) }
    .hidePotts(paying != nil || dating != nil || editingReminders)
    .safeAreaInset(edge: .top, spacing: 0) {
      TransactionUndoBanner(undo: undo) {
        Task { if await undo.undo(using: model.repository) { await model.reload() } }
      }.padding(.horizontal, 20)
    }
    .dueSheet($paying, model: model, undo: undo)
    .sheet(item: $dating) { card in
      CardDatesSheet(model: model, card: card, current: nil) { undo.present($0, for: nil) }
    }
  }

  private func hero(_ due: MonthBudget.Due, _ budget: MonthBudget) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(due.next_payday.map { "Antes de tu próximo cobro, el " + LocalDay.text($0).lowercased() }
        ?? "Hasta fin de mes").font(.subheadline).foregroundStyle(Color.heroCaption)
      if let total = due.total {
        Text((budget.estimated ? "≈\u{00A0}" : "") + total.text("DOP")).heroFigure()
          .accessibilityIdentifier("dueTotal")
        if let available = budget.free?.accounts.available {
          Text("Tienes " + available.signedText("DOP") + " disponible"
            + (total.value > available.value
              ? " · faltan " + Amount(value: total.value - available.value).text("DOP") : ""))
            .font(.footnote).monospacedDigit().foregroundStyle(Color.heroCaption)
        }
      } else {
        Text("Falta una tasa de cambio").font(.title2.bold())
        Text("Agrégala en Presupuesto para sumar todo en pesos.").font(.footnote)
          .foregroundStyle(Color.heroCaption)
      }
    }.heroCard()
  }

  @ViewBuilder private func advice(_ plan: CardPlan) -> some View {
    let (text, action): (String, String) =
      plan.status == .short ? ("No cabe todo, ni con los mínimos.", "Ver opciones")
      : plan.active ? ("Vas con tu plan de tarjetas.", "Ver plan")
      : ("Las tarjetas completas no caben. Con un plan puedes cubrir lo demás y dejar para tus gastos.",
        plan.status == .needs ? "Completar datos" : "Ver plan")
    VStack(alignment: .leading, spacing: 10) {
      Text(text).frame(maxWidth: .infinity, alignment: .leading)
      NavigationLink { CardPlanScreen(model: model, undo: undo) } label: { PlanButton(text: action) }
        .buttonStyle(.plain).accessibilityIdentifier("duePlan")
    }.pepperCard(.pepperChartSurface)
  }

  private func rows(_ items: [MonthBudget.DueItem], _ data: Dashboard) -> some View {
    ForEach(items) { item in
      if item.id != items.first?.id { BudgetLine() }
      DueRow(item: item, data: data) { paying = $0 }
    }
  }

  private func undated(_ cards: [Wallet]) -> some View {
    CardSection(title: "Sin fecha de pago") {
      ForEach(cards) { card in
        if card.id != cards.first?.id { BudgetLine() }
        StepRow(
          title: card.titled, detail: "Debes " + Amount(value: card.debt ?? 0).text(card.currency),
          action: "Poner fecha", quiet: .pepperMintStrong, perform: { dating = card }
        ) { LetterTile(text: card.badge) }
      }
    }
  }

  /// What home already subtracts and this list does not show.
  private func included(_ budget: MonthBudget) -> String? {
    guard let accounts = budget.free?.accounts else { return nil }
    let later = accounts.cards_later?.value ?? 0
    let parts = [
      later > 0 ? Amount(value: later).text("DOP") + " de tarjetas que aún no te cobran" : nil,
      accounts.savings.value > 0 ? accounts.savings.text("DOP") + " de ahorro" : nil,
    ].compactMap { $0 }
    return parts.isEmpty ? nil
      : "«Libre para gastar» también resta " + parts.joined(separator: " y ") + "."
  }

  private func footnote(_ text: String) -> some View {
    Text(text).font(.footnote).foregroundStyle(Color.welcomeCaption).padding(.horizontal, 16)
  }

  private func subtotal(_ items: [MonthBudget.DueItem], _ data: Dashboard) -> String? {
    let values = items.map { data.pesos($0.to_pay.value, $0.currency) }
    guard !values.contains(where: { $0 == nil }) else { return nil }
    let exact = items.allSatisfy { $0.currency == "DOP" && !$0.estimated }
    return (exact ? "" : "≈\u{00A0}") + Amount(value: values.compactMap { $0 }.reduce(0, +)).text("DOP")
  }

  /// By month. What is overdue belongs to the current one.
  private func sections(_ due: MonthBudget.Due) -> [(title: String, items: [MonthBudget.DueItem])] {
    let today = ProductDraft.day(.now)
    let groups = Dictionary(grouping: due.items) { String(max($0.due_date, today).prefix(7)) }
    return groups.keys.sorted().map { month in
      let name = LocalDay.text(month + "-15", format: "MMMM")
      let last = due.next_payday != nil && month == due.through.prefix(7)
      return (name + (last ? ", antes de cobrar" : ""), groups[month] ?? [])
    }
  }
}

struct PlanButton: View {
  let text: String
  var quiet = false
  var body: some View {
    Text(text).font(.subheadline.weight(.semibold)).foregroundStyle(quiet ? Color.pepper : .white)
      .padding(.horizontal, 18).frame(minHeight: 44)
      .background(quiet ? Color.pepperMintStrong : .pepperGreen, in: Capsule()).contentShape(Capsule())
  }
}
