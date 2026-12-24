import SwiftUI

enum BudgetRoute: Hashable { case group(MonthBudget.Group), payments }

/// What the budget screens can open.
enum BudgetSheet: Identifiable {
  case limit(MonthBudget.Category), newLimit, suggestion, payment(Payment)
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
  let jump: (PepperTab) -> Void
  /// Opens Pepper with a phrase ready to send.
  let ask: (String) -> Void
  @State private var sheet: BudgetSheet?
  @State private var undo = TransactionUndo()

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 22) {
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
            HStack {
              Label("Todos los pagos", systemImage: "calendar")
              Spacer()
              Image(systemName: "chevron.right").font(.footnote).foregroundStyle(Color.welcomeCaption)
            }.frame(minHeight: 44).contentShape(Rectangle())
          }.buttonStyle(.plain).padding(.horizontal, 16)
        }
      }.padding(.horizontal, 20).padding(.vertical, 12)
    }
    .background(Color.pepperHomeSurface).foregroundStyle(Color.ink)
    .navigationTitle("Presupuesto")
    .refreshable { await model.reload() }
    .toolbar {
      ToolbarItem(placement: .topBarTrailing) {
        Menu {
          Button { sheet = .newLimit } label: {
            Label("Categoría", systemImage: "tag")
            Text("Con su límite del mes")
          }
          Button { sheet = .expense } label: {
            Label("Gasto fijo", systemImage: "repeat")
            Text("Se repite cada mes")
          }
          Button { sheet = .loan } label: {
            Label("Préstamo", systemImage: "building.columns")
            Text("Con su cuota")
          }
          Button { sheet = .saving } label: {
            Label("Ahorro", systemImage: "banknote")
            Text("Lo que apartas cada mes")
          }
          Button { ask("¿Cuánto puedo gastar?") } label: {
            Label("Preguntarle a Pepper", systemImage: "bubble")
          }
        } label: {
          Image(systemName: "plus")
        }.accessibilityLabel("Agregar al presupuesto").disabled(model.data == nil)
      }
    }
    .budgetSheets($sheet, model: model, undo: undo)
  }
}

/// A group with everything that can be done with it.
struct BudgetGroupScreen: View {
  let group: MonthBudget.Group
  let model: DashboardModel
  let ask: (String) -> Void
  @State private var sheet: BudgetSheet?
  @State private var undo = TransactionUndo()

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 22) {
        if let budget = model.data?.budget {
          BudgetGroupSection(
            group: group, budget: budget, model: model, detail: true, open: { sheet = $0 })
          VStack(alignment: .leading, spacing: 7) {
            SectionTitle("Opciones").padding(.horizontal, 16)
            VStack(spacing: 8) { options(budget) }
          }
        }
      }.padding(.horizontal, 20).padding(.vertical, 12)
    }
    .background(Color.pepperHomeSurface).foregroundStyle(Color.ink)
    .navigationTitle(group.title)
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
      option("Agregar gasto fijo", "Se repite cada mes", "plus") { sheet = .expense }
      option("Gastos recurrentes", "Cambia el monto, la fecha o detenlos", "repeat") {
        sheet = .recurring
      }
      pepper("¿Qué pagos tengo vencidos?")
    case .debts:
      option("Agregar préstamo", "Con su cuota", "plus") { sheet = .loan }
      pepper("¿Cuándo termino mis préstamos?")
    case .savings:
      option("Agregar ahorro", "Lo que apartas cada mes", "plus") { sheet = .saving }
      NavigationLink {
        GoalsView(repository: model.repository)
      } label: {
        optionLabel("Ver metas", "Las de tus escenarios", "flag")
      }.buttonStyle(.plain)
      pepper("¿Cuánto puedo gastar?")
    }
  }

  private func option(
    _ title: String, _ detail: String, _ symbol: String, action: @escaping () -> Void
  ) -> some View {
    Button(action: action) { optionLabel(title, detail, symbol) }.buttonStyle(.plain)
  }

  private func pepper(_ phrase: String) -> some View {
    Button { ask(phrase) } label: {
      row(phrase: "Pedírselo a Pepper", detail: "«" + phrase + "»") {
        Image("pepper-asistente").resizable().scaledToFit().padding(3)
      }
    }.buttonStyle(.plain)
  }

  private func optionLabel(_ title: String, _ detail: String, _ symbol: String) -> some View {
    row(phrase: title, detail: detail) {
      Image(systemName: symbol).font(.body.weight(.medium)).foregroundStyle(Color.pepper)
    }
  }

  private func row<Icon: View>(
    phrase: String, detail: String, @ViewBuilder icon: () -> Icon
  ) -> some View {
    HStack(spacing: 11) {
      icon().frame(width: 38, height: 38)
        .background(Color.pepperMintStrong, in: RoundedRectangle(cornerRadius: 13))
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: 2) {
        Text(phrase)
        Text(detail).font(.footnote).foregroundStyle(Color.welcomeCaption)
      }
      Spacer(minLength: 4)
      Image(systemName: "chevron.right").font(.footnote).foregroundStyle(Color.welcomeCaption)
        .accessibilityHidden(true)
    }.frame(minHeight: 48).multilineTextAlignment(.leading).pepperCard().contentShape(Rectangle())
  }
}

private extension View {
  func budgetSheets(
    _ sheet: Binding<BudgetSheet?>, model: DashboardModel, undo: TransactionUndo
  ) -> some View {
    modifier(BudgetSheets(sheet: sheet, model: model, undo: undo))
  }
}

private struct BudgetSheets: ViewModifier {
  @Binding var sheet: BudgetSheet?
  let model: DashboardModel
  let undo: TransactionUndo

  func body(content: Content) -> some View {
    content
      .safeAreaInset(edge: .top, spacing: 0) {
        TransactionUndoBanner(undo: undo) {
          Task { if await undo.undo(using: model.repository) { await model.reload() } }
        }.padding(.horizontal, 20)
      }
      .hidePotts(sheet != nil)
      .sheet(item: $sheet) { item in
        switch item {
        case .limit(let category): LimitSheet(category: category, model: model)
        case .newLimit: NewLimitSheet(model: model)
        case .suggestion: SuggestionSheet(model: model)
        case .payment(let bill): PaymentSheet(bill: bill, model: model, undo: undo)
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
  let jump: (PepperTab) -> Void
  let open: (BudgetSheet) -> Void
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  private var parts: [(group: MonthBudget.Group, color: Color)] {
    [(.fixed, .pepperGreen), (.debts, .budgetDebts), (.savings, .pepperGold), (.daily, .budgetDaily)]
  }

  var body: some View {
    let left = budget.unassigned
    VStack(alignment: .leading, spacing: 12) {
      AdaptiveRow {
        Text("Entra en " + LocalDay.text(budget.month + "-01", format: "MMMM").lowercased())
      } value: {
        Text(estimate(budget.income)).monospacedDigit()
      }
      split(max(0, left?.value ?? 0))
      LazyVGrid(
        columns: [GridItem(.adaptive(minimum: 130), alignment: .leading)], alignment: .leading,
        spacing: 4
      ) {
        ForEach(parts, id: \.group) { part in
          HStack(spacing: 6) {
            Circle().fill(part.color).frame(width: 9, height: 9).accessibilityHidden(true)
            Text(part.group.title)
          }.font(.footnote)
        }
      }
      if let left {
        AdaptiveRow {
          Text(left.value == 0 ? "Todo asignado" : left.value > 0 ? "Por asignar"
            : "Te pasaste del ingreso")
        } value: {
          if left.value == 0 {
            Image(systemName: "checkmark").foregroundStyle(Color.pepper).accessibilityHidden(true)
          } else {
            Text(estimate(Amount(value: abs(left.value)))).monospacedDigit()
          }
        }.foregroundStyle(left.value < 0 ? Color.pepperError : Color.ink).accessibilityIdentifier("budgetUnassigned")
      } else {
        Text("Popps no sabe cuánto cobras este mes. Con eso te dice cuánto te queda por asignar.")
          .font(.footnote).foregroundStyle(Color.welcomeCaption)
        Button("Programar mis ingresos") { jump(.incomes) }.frame(minHeight: 44)
      }
      ForEach(budget.missing, id: \.self) { code in
        Button { open(.rate(code)) } label: {
          Label(
            (code == "USD" ? "Agrega la tasa del dólar" : "Agrega la tasa de " + code)
              + " para contar todo tu dinero", systemImage: "plus.circle")
            .font(.footnote).multilineTextAlignment(.leading).frame(minHeight: 44)
        }
      }
    }.pepperCard()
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
      VStack(alignment: .leading, spacing: 10) {
        if group == .daily { daily } else { payments }
      }.pepperCard(group == .daily ? .pepperChartSurface : group == .savings ? .pepperSand : .pepperSoft)
    }
  }

  private var header: some View {
    let total = budget.total(group)
    let left = total.amount.value - total.paid.value
    let text =
      group == .daily
      ? (budget.limited.isEmpty ? "" : left < 0 ? "Te pasaste " + money(-left) : "Quedan " + money(left))
      : total.amount.value == 0 ? "" : money(total.paid.value) + " de " + total.amount.text("DOP")
    return AdaptiveRow {
      SectionTitle(detail ? (group == .daily ? "Este mes" : group == .savings ? "Apartado este mes" : "Pagado este mes") : group.title)
    } value: {
      Text(text).font(.subheadline).monospacedDigit()
        .foregroundStyle(group == .daily && left < 0 ? Color.pepperError : Color.welcomeCaption)
    }
  }

  private func money(_ value: Decimal) -> String {
    (budget.estimated ? "≈\u{00A0}" : "") + Amount(value: value).text("DOP")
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
        if category.id != limited.first?.id { BudgetLine() }
        Button { open(.limit(category)) } label: { row(category) }
          .buttonStyle(.plain).disabled(category.category_id == nil)
          .accessibilityIdentifier("budgetCategory-" + category.id)
      }
    }
    if !budget.unlimited.isEmpty && (detail || !limited.isEmpty) {
      BudgetLine()
      if detail {
        ForEach(budget.unlimited) { category in
          Button { open(.limit(category)) } label: {
            BudgetRow(name: category.category, detail: category.category_id == nil
              ? "Gastado, sin categoría" : "Gastado, sin límite",
              amount: category.spent.text(category.currency))
          }.buttonStyle(.plain).disabled(category.category_id == nil)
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
    VStack(alignment: .leading, spacing: 7) {
      BudgetRow(
        name: category.category,
        detail: category.spent.text(category.currency) + " de " + (category.limit?.text(category.currency) ?? "—"),
        amount: category.remaining?.signedText(category.currency) ?? "—", over: category.isOver)
      BudgetBar(fraction: category.fraction, over: category.isOver)
    }
  }

  @ViewBuilder private var payments: some View {
    let rows = budget.rows(group)
    let total = budget.total(group)
    if total.amount.value > 0 {
      BudgetBar(
        fraction: MonthBudget.fraction(total.paid.value, of: total.amount.value),
        color: group == .savings ? .pepperGold : .pepper,
        track: group == .savings ? .pepperSandStrong : .pepperMintStrong)
    }
    ForEach(rows) { item in
      if item.id != rows.first?.id { BudgetLine() }
      PaymentRow(
        id: item.id, name: item.description, category: item.category ?? group.concept,
        amount: (item.remaining.value == 0 ? item.amount : item.remaining).text(item.currency),
        due: item.due_date, paid: item.remaining.value == 0, overdue: item.overdue,
        saving: group == .savings
      ) {
        if let bill = model.data?.payments.first(where: { $0.id == item.id }) { open(.payment(bill)) }
      }
    }
    if rows.isEmpty {
      Button { open(group == .fixed ? .expense : group == .debts ? .loan : .saving) } label: {
        Label(
          group == .fixed ? "Agregar gasto fijo" : group == .debts ? "Agregar préstamo"
            : "Agregar ahorro", systemImage: "plus.circle")
          .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
      }
    }
    if group == .savings { BudgetGoal(model: model) }
  }
}

private extension MonthBudget.Group {
  /// What to draw when the name of a payment says nothing.
  var concept: String? {
    self == .debts ? "préstamo" : self == .savings ? "ahorro" : nil
  }
}

struct BudgetLine: View {
  var body: some View { Rectangle().fill(Color.pepperLine).frame(height: 1) }
}

private struct BudgetRow: View {
  let name, detail, amount: String
  var over = false
  @Environment(\.dynamicTypeSize) private var size

  var body: some View {
    let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
      : AnyLayout(HStackLayout(spacing: 11))
    layout {
      ConceptIcon(name: name, size: 38)
      VStack(alignment: .leading, spacing: 2) {
        Text(name)
        Text(detail).font(.footnote).foregroundStyle(Color.welcomeCaption).monospacedDigit()
      }
      Spacer(minLength: 4)
      Text(amount).monospacedDigit().foregroundStyle(over ? Color.pepperError : Color.ink)
    }.frame(minHeight: 48).contentShape(Rectangle())
  }
}

/// A payment with a circle that is filled once it is paid.
struct PaymentRow: View {
  let id, name: String
  var category: String?
  let amount, due: String
  let paid, overdue: Bool
  var saving = false
  let open: () -> Void
  @Environment(\.dynamicTypeSize) private var size

  var body: some View {
    Button(action: open) {
      let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
        : AnyLayout(HStackLayout(spacing: 11))
      layout {
        HStack(spacing: 11) {
          Image(systemName: paid ? "checkmark.circle.fill" : "circle")
            .font(.title2.weight(.light)).foregroundStyle(paid ? Color.pepper : Color.welcomeCaption)
            .contentTransition(.symbolEffect(.replace))
          ConceptIcon(name: name, category: category, size: 38).opacity(paid ? 0.6 : 1)
        }
        VStack(alignment: .leading, spacing: 2) {
          Text(name)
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
          VStack(alignment: .leading, spacing: 7) {
            BudgetRow(
              name: goal.name, detail: "Meta para el " + LocalDay.text(goal.deadline, format: "d MMM yyyy").lowercased(),
              amount: goal.saved.text(goal.currency))
            BudgetBar(fraction: goal.fraction, color: .pepperGold, track: .pepperSandStrong)
            Text("de " + goal.amount.text(goal.currency)).font(.footnote)
              .foregroundStyle(Color.welcomeCaption)
          }
        }.buttonStyle(.plain).accessibilityIdentifier("budgetGoal")
      }
    }
    .task(id: model.revision) {
      if let next = try? await model.repository.highlightedGoal(), !Task.isCancelled { goal = next }
    }
  }
}
