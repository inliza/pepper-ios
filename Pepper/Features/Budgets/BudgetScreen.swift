import SwiftUI

enum BudgetRoute: Hashable { case group(MonthBudget.Group), payments, forecast, plan }

/// What the budget screens can open.
enum BudgetSheet: Identifiable {
  case limit(MonthBudget.Category), newLimit, suggestion, payment(DueAction)
  case expense, recurring, loan, saving, rate(String)
  var id: String {
    switch self {
    case .limit(let category): "limit-" + category.id
    case .payment(let bill): "payment-" + bill.id
    case .rate(let code): "rate-" + code
    default: String(describing: self)
    }
  }
}

struct BudgetScreen: View {
  let model: DashboardModel
  let jump: (PepperPlace) -> Void
  /// Opens Pepper with a phrase ready to send.
  let ask: (String) -> Void
  @State private var sheet: BudgetSheet?
  @State private var choosing = false
  let undo: TransactionUndo

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 20) {
        ScreenHeader(title: "Presupuesto") {
          Button { choosing = true } label: { HeaderIcon("plus") }
            .accessibilityLabel("Agregar al presupuesto").disabled(model.data == nil)
        }
        if let budget = model.data?.budget {
          BudgetSummary(budget: budget, jump: jump, open: { sheet = $0 })
          ForEach(MonthBudget.Group.allCases) { group in
            BudgetGroupSection(group: group, budget: budget, model: model, open: { sheet = $0 })
          }
        } else if model.data != nil {
          VStack(alignment: .leading, spacing: 8) {
            Text("No pudimos cargar tu presupuesto.")
            Button("Reintentar") { Task { await model.reload() } }.frame(minHeight: 44)
          }.pepperCard()
        } else if model.loading {
          ProgressView().frame(maxWidth: .infinity)
        }
        if let error = model.error { Text(error).foregroundStyle(Color.pepperError) }
        if model.data != nil {
          NavigationLink(value: BudgetRoute.payments) {
            OptionRow("Todos los pagos", symbol: "calendar")
          }.buttonStyle(.plain)
          NavigationLink(value: BudgetRoute.forecast) {
            OptionRow("Evolución", symbol: "chart.line.uptrend.xyaxis")
          }.buttonStyle(.plain).padding(.top, -12)
        }
      }.padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 22)
    }
    .background(Color.pepperHomeSurface).foregroundStyle(Color.ink)
    .clearsMenu().ownHeader("Presupuesto")
    .refreshable { await model.reload() }
    .addSheet(
      "Agregar al presupuesto", isPresented: $choosing,
      options: [
        AddOption(choice: BudgetSheet.newLimit, title: "Categoría", detail: "Con su límite del mes", symbol: "tag"),
        AddOption(choice: .expense, title: "Gasto recurrente", detail: "Se repite cada mes", symbol: "repeat"),
        AddOption(choice: .saving, title: "Ahorro", detail: "Lo que apartas cada mes", symbol: "banknote"),
        AddOption(choice: .loan, title: "Préstamo", detail: "Con su cuota", symbol: "doc.text"),
      ], phrase: "Pon un límite de RD$5,000 a Salidas", ask: ask, choose: { sheet = $0 }
    )
    .budgetSheets($sheet, model: model, undo: undo, choosing: choosing)
  }
}

/// A group with everything that can be done with it.
struct BudgetGroupScreen: View {
  let group: MonthBudget.Group
  let model: DashboardModel
  let ask: (String) -> Void
  @State private var sheet: BudgetSheet?
  let undo: TransactionUndo

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 20) {
        if let budget = model.data?.budget {
          BudgetGroupSection(
            group: group, budget: budget, model: model, detail: true, open: { sheet = $0 })
          VStack(alignment: .leading, spacing: 7) {
            SectionHeader(title: "Opciones")
            VStack(spacing: 8) { options(budget) }
          }
        }
      }.padding(.horizontal, 20).padding(.vertical, 12)
    }
    .background(Color.pepperHomeSurface).foregroundStyle(Color.ink)
    .clearsMenu().navigationTitle(group.title)
    .refreshable { await model.reload() }
    .budgetSheets($sheet, model: model, undo: undo)
  }

  @ViewBuilder private func options(_ budget: MonthBudget) -> some View {
    switch group {
    case .daily:
      option("Agregar categoría", "Con su límite del mes", "plus") { sheet = .newLimit }
      if !budget.unlimited.isEmpty {
        option("Proponer límites", "Según lo que has gastado", "wand.and.stars") { sheet = .suggestion }
      }
      if let first = budget.limited.first, let limit = first.limit {
        let step = first.currency == "DOP" ? Decimal(1000) : 20
        pepper("Sube \(first.category) a \(Amount(value: limit.value + step).text(first.currency))")
      } else {
        pepper("¿Cuánto gasté este mes?")
      }
    case .fixed:
      option("Agregar gasto recurrente", "Se repite cada mes", "plus") { sheet = .expense }
      option("Gastos recurrentes", "Cambia el monto, la fecha o detenlos", "repeat") {
        sheet = .recurring
      }
      pepper("¿Qué pagos tengo vencidos?")
    case .debts:
      if budget.otherDebts.contains(where: { $0.group == "cards" }) {
        Text("Las compras con tarjeta cuentan en Día a día cuando las haces. Pagar la tarjeta no las suma otra vez.")
          .font(.footnote).foregroundStyle(Color.welcomeCaption).padding(.horizontal, 16)
          .padding(.bottom, 4)
      }
      option("Agregar préstamo", "Con su cuota", "plus") { sheet = .loan }
      pepper("¿Cuándo termino mis préstamos?")
    case .savings:
      option("Agregar ahorro", "Lo que apartas cada mes", "plus") { sheet = .saving }
      NavigationLink {
        GoalsView(repository: model.repository)
      } label: {
        OptionRow("Ver metas", detail: "Las de tus escenarios", symbol: "flag")
      }.buttonStyle(.plain)
      pepper("¿Cuánto puedo gastar?")
    }
  }

  private func option(
    _ title: String, _ detail: String, _ symbol: String, action: @escaping () -> Void
  ) -> some View {
    Button(action: action) { OptionRow(title, detail: detail, symbol: symbol) }.buttonStyle(.plain)
  }

  private func pepper(_ phrase: String) -> some View {
    Button { ask(phrase) } label: {
      OptionRow(pepper: "Pedírselo a Pepper", detail: "«" + phrase + "»")
    }.buttonStyle(.plain)
  }
}

private extension View {
  func budgetSheets(
    _ sheet: Binding<BudgetSheet?>, model: DashboardModel, undo: TransactionUndo, choosing: Bool = false
  ) -> some View {
    modifier(BudgetSheets(sheet: sheet, model: model, undo: undo, choosing: choosing))
  }
}

private struct BudgetSheets: ViewModifier {
  @Binding var sheet: BudgetSheet?
  let model: DashboardModel
  let undo: TransactionUndo
  let choosing: Bool

  func body(content: Content) -> some View {
    content
      .safeAreaInset(edge: .top, spacing: 0) {
        TransactionUndoBanner(undo: undo) {
          Task { if await undo.undo(using: model.repository) { await model.reload() } }
        }.padding(.horizontal, 20)
      }
      .hidePotts(choosing || sheet != nil)
      .sheet(item: $sheet) { item in
        switch item {
        case .limit(let category): LimitSheet(category: category, model: model)
        case .newLimit: NewLimitSheet(model: model)
        case .suggestion: SuggestionSheet(model: model)
        case .payment(.bill(let bill, let amount)):
          PaymentSheet(bill: bill, model: model, undo: undo, suggested: amount)
        case .payment(.card(let card, let amount)):
          CardPaymentSheet(model: model, card: card, amount: amount) { undo.present($0, for: nil) }
        case .expense:
          CommitmentEditor(model: model, cadence: .monthly) { await added($0) }
        case .saving:
          CommitmentEditor(model: model, cadence: .monthly, savings: true) { await added($0) }
        case .recurring: RecurringExpenses(model: model)
        case .loan: ProductSheet(model: model, kind: .loan)
        case .rate(let code): RateSheet(model: model, currency: code)
        }
      }
  }

  private func added(_ message: String) async {
    undo.present(message, for: nil)
    await model.reload()
  }
}

private struct BudgetSummary: View {
  let budget: MonthBudget
  let jump: (PepperPlace) -> Void
  let open: (BudgetSheet) -> Void
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private var parts: [(group: MonthBudget.Group, color: Color)] {
    [(.fixed, .pepperGreen), (.debts, .budgetDebts), (.savings, .pepperGold), (.daily, .budgetDaily)]
  }

  var body: some View {
    let left = budget.unassigned
    let known = budget.income.value > 0
    VStack(alignment: .leading, spacing: 12) {
      AdaptiveRow {
        Text("Entra en " + LocalDay.text(budget.month + "-01", format: "MMMM").lowercased())
      } value: {
        if known {
          Text((budget.income_estimated == true ? "≈\u{00A0}" : "") + budget.income.text("DOP"))
            .monospacedDigit()
        } else {
          Text("Por completar").font(.subheadline).foregroundStyle(Color.welcomeCaption)
        }
      }
      // Nothing to draw until there is some money to split.
      if known || parts.contains(where: { budget.total($0.group).amount.value > 0 }) {
        split(max(0, left?.value ?? 0))
        LazyVGrid(
          columns: [GridItem(.adaptive(minimum: 130), alignment: .leading)], alignment: .leading,
          spacing: 7
        ) {
          ForEach(parts, id: \.group) { part in
            HStack(spacing: 6) {
              Circle().fill(part.color).frame(width: 9, height: 9).accessibilityHidden(true)
              Text(part.group.title)
            }.font(.footnote)
          }
        }
      }
      if let left {
        AdaptiveRow {
          Text(left.value == 0 ? "Todo asignado" : left.value > 0 ? "Por asignar"
            : "Te pasaste del ingreso")
        } value: {
          if left.value == 0 {
            Image(systemName: "checkmark").accessibilityHidden(true)
          } else {
            Text(estimate(Amount(value: abs(left.value)))).monospacedDigit()
          }
        }.foregroundStyle(left.value < 0 ? Color.pepperError : Color.ink).accessibilityIdentifier("budgetUnassigned")
        if left.value > 0 {
          HStack(spacing: 8) {
            assign("Apartarlo", .saving)
            assign("A una categoría", .newLimit)
          }
        }
      }
      // One step at a time: income in another currency cannot be counted without its rate.
      ForEach(budget.missing, id: \.self) { code in
        BudgetLine()
        StepRow(
          title: code == "USD" ? "Tasa del dólar" : "Tasa de " + code,
          detail: code == "USD" ? "Para sumar tus dólares" : "Para sumar ese dinero",
          action: "Agregar", perform: { open(.rate(code)) }
        ) { LetterTile(text: String(code.prefix(2))) }
          .accessibilityIdentifier("budgetRate-" + code)
      }
      if !known && budget.missing.isEmpty {
        BudgetLine()
        StepRow(
          title: "Tus ingresos", detail: "Para armar tu plan", action: "Programar",
          perform: { jump(.incomes) }
        ) { Image(ConceptArt.moneda.asset).resizable().scaledToFit() }
          .accessibilityIdentifier("budgetIncome")
      }
    }.pepperCard()
  }

  private func assign(_ title: String, _ sheet: BudgetSheet) -> some View {
    Button { open(sheet) } label: {
      Text(title).font(.subheadline).foregroundStyle(Color.pepper).padding(.horizontal, 16)
        .frame(minHeight: 44).background(Color.pepperMintStrong, in: Capsule())
    }.buttonStyle(.plain)
  }

  private func estimate(_ amount: Amount) -> String {
    (budget.estimated ? "≈\u{00A0}" : "") + amount.text("DOP")
  }

  private func split(_ unassigned: Decimal) -> some View {
    let values = parts.map { budget.total($0.group).amount.value }
    let whole = values.reduce(0, +) + unassigned
    let used = values.filter { $0 > 0 }.count
    return GeometryReader { space in
      let width = max(0, space.size.width - CGFloat(max(0, used - 1)) * 3)
      HStack(spacing: 3) {
        ForEach(parts.indices, id: \.self) { i in
          if values[i] > 0 {
            parts[i].color
              .frame(width: width * CGFloat(MonthBudget.fraction(values[i], of: whole)))
          }
        }
        Spacer(minLength: 0)
      }
    }
    .frame(height: 14).background(Color.pepperLine).clipShape(Capsule())
    .animation(reduceMotion ? nil : .spring(duration: 0.6), value: values)
    .accessibilityHidden(true)
  }
}

struct BudgetBar: View {
  let fraction: Double
  var over = false
  var color = Color.pepper
  var track = Color.pepperMintStrong
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    GeometryReader { space in
      Capsule().fill(over ? Color.pepperError : color).frame(width: space.size.width * fraction)
    }
    .frame(height: 9).background(track, in: Capsule())
    .animation(reduceMotion ? nil : .spring(duration: 0.6), value: fraction)
    .accessibilityHidden(true)
  }
}

private struct BudgetGroupSection: View {
  let group: MonthBudget.Group
  let budget: MonthBudget
  let model: DashboardModel
  var detail = false
  let open: (BudgetSheet) -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 7) {
      if detail {
        header.padding(.horizontal, 16)
      } else {
        NavigationLink(value: BudgetRoute.group(group)) {
          HStack(spacing: 6) {
            header
            Image(systemName: "chevron.right").font(.footnote).foregroundStyle(Color.welcomeCaption)
              .accessibilityHidden(true)
          }.frame(minHeight: 30).contentShape(Rectangle())
        }
        .buttonStyle(.plain).padding(.horizontal, 16)
        .accessibilityIdentifier("budgetGroup-" + group.rawValue)
      }
      VStack(alignment: .leading, spacing: 8) {
        if group == .daily { daily } else { payments }
      }.pepperCard(group == .daily ? .pepperChartSurface : group == .savings ? .pepperSand : .pepperSoft)
    }
  }

  /// Debts add what is due outside the month: the next instalment and the cards.
  private var total: MonthBudget.Total {
    var total = budget.total(group)
    guard group == .debts, let data = model.data else { return total }
    let more = budget.otherDebts.compactMap { data.pesos($0.to_pay.value, $0.currency) }.reduce(0, +)
    total.amount = Amount(value: total.amount.value + more)
    return total
  }

  private var header: some View {
    let total = total
    let left = total.amount.value - total.paid.value
    let text =
      group == .daily
      ? (budget.limited.isEmpty ? "" : left < 0 ? "Te pasaste " + money(-left) : money(left))
      : total.amount.value == 0 ? "" : money(total.paid.value) + " de " + total.amount.text("DOP")
    return AdaptiveRow {
      SectionTitle(detail ? (group == .daily ? "Este mes" : group == .savings ? "Apartado este mes" : group == .debts ? "Por pagar" : "Pagado este mes") : group.title)
    } value: {
      Text(text).font(.subheadline).monospacedDigit()
        .accessibilityLabel(group == .daily && left >= 0 && !text.isEmpty ? "Quedan " + text : text)
        .foregroundStyle(group == .daily && left < 0 ? Color.pepperError : Color.welcomeCaption)
    }
  }

  private func money(_ value: Decimal) -> String {
    (budget.converts(group) || (group == .debts && budget.otherDebts.contains { $0.currency != "DOP" }) ? "≈\u{00A0}" : "") + Amount(value: value).text("DOP")
  }

  @ViewBuilder private var daily: some View {
    let limited = budget.limited
    if limited.isEmpty {
      HStack(alignment: .top) {
        VStack(alignment: .leading, spacing: 4) {
          Text("Ponle un límite a tu día a día")
          Text("Popps te propone uno por categoría, según lo que gastas. Tú lo ajustas.")
            .font(.footnote).foregroundStyle(Color.welcomeCaption)
        }
        Spacer(minLength: 6)
        Image(ConceptArt.moneda.asset).resizable().scaledToFit().frame(width: 52, height: 52)
          .accessibilityHidden(true)
      }
      Button("Ver propuesta") { open(.suggestion) }.buttonStyle(PepperPrimaryButton())
    } else {
      BudgetBar(
        fraction: MonthBudget.fraction(budget.groups.daily.paid.value, of: budget.groups.daily.amount.value),
        over: budget.groups.daily.paid.value > budget.groups.daily.amount.value)
      ForEach(limited) { category in
        BudgetLine()
        Button { open(.limit(category)) } label: { row(category) }
          .buttonStyle(.plain).disabled(category.category_id == nil)
          .accessibilityIdentifier("budgetCategory-" + category.id)
      }
    }
    if !budget.unlimited.isEmpty && (detail || !limited.isEmpty) {
      BudgetLine()
      if detail {
        ForEach(budget.unlimited) { category in
          if category.category_id == nil {
            NavigationLink {
              UncategorizedScreen(model: model, month: budget.month, currency: category.currency)
            } label: {
              BudgetRow(name: category.category, detail: "Ponles una para verlos en su límite",
                amount: category.spent.text(category.currency), opens: true)
            }.buttonStyle(.plain).accessibilityIdentifier("budgetUncategorized-" + category.currency)
          } else {
            Button { open(.limit(category)) } label: {
              BudgetRow(name: category.category, detail: "Gastado, sin límite",
                amount: category.spent.text(category.currency))
            }.buttonStyle(.plain)
          }
          if category.id != budget.unlimited.last?.id { BudgetLine() }
        }
      } else {
        let spent = Dictionary(grouping: budget.unlimited, by: \.currency)
          .mapValues { $0.reduce(Decimal.zero) { $0 + $1.spent.value } }
        LabeledContent("Sin límite",
          value: spent.keys.sorted().map { Amount(value: spent[$0] ?? 0).text($0) }
            .joined(separator: " y "))
          .font(.subheadline).foregroundStyle(Color.welcomeCaption)
      }
    }
  }

  private func row(_ category: MonthBudget.Category) -> some View {
    VStack(alignment: .leading, spacing: 0) {
      BudgetRow(
        name: category.category,
        detail: category.spent.text(category.currency) + " de " + (category.limit?.text(category.currency) ?? "—"),
        amount: category.remaining?.signedText(category.currency) ?? "—", over: category.isOver)
      BudgetBar(fraction: category.fraction, over: category.isOver)
    }
  }

  @ViewBuilder private var payments: some View {
    let rows = budget.rows(group)
    let others = group == .debts ? budget.otherDebts : []
    let total = total
    if total.amount.value > 0 {
      BudgetBar(
        fraction: MonthBudget.fraction(total.paid.value, of: total.amount.value),
        color: group == .savings ? .pepperGold : .pepper,
        track: group == .savings ? .pepperSandStrong : .pepperMintStrong)
    }
    ForEach(rows) { item in
      if item.id != rows.first?.id { BudgetLine() }
      PaymentRow(
        id: item.id, name: item.description,
        amount: (item.remaining.value == 0 ? item.amount : item.remaining).text(item.currency),
        due: item.due_date, paid: item.remaining.value == 0, overdue: item.overdue,
        saving: group == .savings
      ) {
        if let bill = model.data?.payments.first(where: { $0.id == item.id }) {
          open(.payment(.bill(bill, bill.remaining.value)))
        }
      }
    }
    if let data = model.data {
      ForEach(others) { item in
        if !rows.isEmpty || item.id != others.first?.id { BudgetLine() }
        DueRow(item: item, data: data) { open(.payment($0)) }
      }
    }
    if group == .debts, model.data?.cardPlan?.useful == true {
      NavigationLink(value: BudgetRoute.plan) {
        PlanButton(text: model.data?.cardPlan?.status == .short ? "Ver opciones" : "Ver plan", quiet: true)
      }.buttonStyle(.plain).padding(.top, 2).accessibilityIdentifier("budgetPlan")
    }
    if rows.isEmpty && others.isEmpty {
      StepRow(
        title: group == .fixed ? "Gastos recurrentes" : group == .debts ? "Préstamos" : "Un ahorro",
        detail: group == .fixed ? "Lo que pagas cada mes" : group == .debts ? "Con su cuota del mes"
          : "Lo que apartas cada mes",
        action: "Agregar", quiet: group == .savings ? .pepperSandStrong : .pepperMintStrong,
        perform: { open(group == .fixed ? .expense : group == .debts ? .loan : .saving) }
      ) {
        OptionSymbol(symbol: group == .fixed ? "calendar" : group == .debts ? "building.columns" : "star")
          .frame(width: 38, height: 38)
          .background(
            group == .savings ? Color.pepperSandStrong : .pepperMintStrong,
            in: RoundedRectangle(cornerRadius: 13))
      }
    }
    if group == .savings { BudgetGoal(model: model) }
  }
}

struct BudgetLine: View {
  var body: some View { Rectangle().fill(Color.pepperLine).frame(height: 1) }
}

private struct BudgetRow: View {
  let name, detail, amount: String
  var over = false
  var opens = false
  @Environment(\.dynamicTypeSize) private var size

  var body: some View {
    let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
      : AnyLayout(HStackLayout(spacing: 11))
    layout {
      ConceptIcon(name: name, size: 38)
      VStack(alignment: .leading, spacing: 2) {
        Text(name).rowName()
        Text(detail).font(.footnote).foregroundStyle(Color.welcomeCaption).monospacedDigit()
      }
      Spacer(minLength: 4)
      HStack(spacing: 6) {
        Text(amount).monospacedDigit().foregroundStyle(over ? Color.pepperError : Color.ink)
        if opens {
          Image(systemName: "chevron.right").font(.footnote).foregroundStyle(Color.welcomeCaption)
            .accessibilityHidden(true)
        }
      }
    }.frame(minHeight: 48).contentShape(Rectangle())
  }
}

/// A payment with a circle that is filled once it is paid.
struct PaymentRow: View {
  let id, name: String
  let amount, due: String
  let paid, overdue: Bool
  var saving = false
  var note: String?
  let open: () -> Void
  @Environment(\.dynamicTypeSize) private var size

  var body: some View {
    Button(action: open) {
      let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
        : AnyLayout(HStackLayout(spacing: 11))
      layout {
        ZStack {
          if paid {
            Circle().fill(Color.pepperGreen)
            Image(systemName: "checkmark").font(.system(size: 13, weight: .bold))
              .foregroundStyle(.white)
          } else {
            Circle().strokeBorder(Color.welcomeCaption, lineWidth: 2)
          }
        }.frame(width: 27, height: 27)
        VStack(alignment: .leading, spacing: 2) {
          Text(name).rowName()
          if let note { Text(note).font(.footnote).foregroundStyle(Color.welcomeCaption) }
          Text(detail).font(.footnote).foregroundStyle(overdue && !paid ? Color.pepperError : Color.welcomeCaption)
        }
        Spacer(minLength: 4)
        Text(amount).monospacedDigit()
      }
      .foregroundStyle(paid ? Color.welcomeCaption : Color.ink)
      .frame(minHeight: 48).contentShape(Rectangle())
    }
    .buttonStyle(.plain).disabled(paid)
    .accessibilityElement(children: .combine)
    .accessibilityHint(paid ? "" : saving ? "Registra que ya lo apartaste" : "Registra que ya lo pagaste")
    .accessibilityIdentifier("payment-" + id)
  }

  private var detail: String {
    if paid { return saving ? "Apartado" : "Pagado" }
    let day = LocalDay.text(due, format: "d MMM").lowercased()
    return overdue ? "Venció el " + day : saving ? "Para el " + day : "Vence el " + day
  }
}

/// The closest goal, until goals have a place of their own.
private struct BudgetGoal: View {
  let model: DashboardModel
  @State private var goal: ScenarioGoals.Goal?

  var body: some View {
    // A stack, because a task on an empty group never runs.
    VStack(alignment: .leading, spacing: 10) {
      if let goal {
        BudgetLine()
        NavigationLink {
          HomeGoalDetail(goal: goal, repository: model.repository)
        } label: {
          VStack(alignment: .leading, spacing: 0) {
            BudgetRow(
              name: goal.name,
              detail: goal.saved.text(goal.currency) + " de " + goal.amount.text(goal.currency),
              amount: LocalDay.text(goal.deadline, format: "MMM yyyy").lowercased())
            BudgetBar(fraction: goal.fraction, color: .pepperGold, track: .pepperSandStrong)
          }
        }.buttonStyle(.plain).accessibilityIdentifier("budgetGoal")
      }
    }
    .task(id: model.revision) {
      if let next = try? await model.repository.highlightedGoal(), !Task.isCancelled { goal = next }
    }
  }
}
