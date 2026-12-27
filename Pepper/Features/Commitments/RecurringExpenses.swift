import SwiftUI

struct RecurringExpenseRule: Decodable, Identifiable, Sendable {
  let id, description, currency, frequency, starts_on: String
  let amount: Amount
  let next_due_date, ends_on, stopped_at, effective_on: String?
  let purpose, amount_type: String
  let expense_type, category_id: String?
  let income_percent: Amount?
  /// False while an income has no exchange rate.
  let amount_known: Bool?

  /// Present when it follows the income.
  var share: Decimal? { amount_type == "percent" ? income_percent?.value : nil }
  var amountText: String {
    guard share != nil else { return amount.text(currency) }
    return amount_known == false || amount.value <= 0 ? "Por calcular" : "≈ " + amount.text(currency)
  }
  var detail: String {
    (share.map { IncomeShare.label($0) + " de tus ingresos · " } ?? "")
      + (isSubscription ? "Suscripción · " : "") + cadence
      + (next_due_date.map { " · Próximo " + LocalDay.text($0) } ?? "")
  }

  var isSubscription: Bool { expense_type == "subscription" }
  /// What to send when that changes. An older "utility" stays unless it becomes a subscription.
  func type(subscription: Bool) -> String? {
    subscription == isSubscription ? nil : subscription ? "subscription" : "fixed"
  }
  var cadence: String { ExpenseCadence(rawValue: frequency)?.label ?? frequency }
}

enum ExpenseCadence: String, CaseIterable, Identifiable {
  case weekly, biweekly, monthly, yearly
  var id: Self { self }
  var label: String {
    switch self {
    case .weekly: "Semanal"
    case .biweekly: "Cada dos semanas"
    case .monthly: "Mensual"
    case .yearly: "Anual"
    }
  }
}

struct RecurringExpenses: View {
  let model: DashboardModel
  @State private var rules: [RecurringExpenseRule]?
  @State private var failure = false
  @State private var editing: RecurringExpenseRule?
  @State private var stopping: RecurringExpenseRule?
  @State private var saving = false
  @State private var adding = false
  @State private var error: String?
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      List {
        if let error { Text(error).foregroundStyle(Color.pepperError) }
        if let rules {
          if rules.isEmpty { Text("Aún no tienes gastos recurrentes.") }
          ForEach(rules) { rule in
            HStack(spacing: 4) {
              Button {
                editing = rule
              } label: {
                VStack(alignment: .leading, spacing: 5) {
                  LabeledContent(rule.description, value: rule.amountText)
                  Text(rule.detail)
                    .font(.footnote).foregroundStyle(Color.welcomeCaption)
                  if let date = rule.effective_on, date > ProductDraft.day(.now) {
                    Text("Cambio desde " + LocalDay.text(date)).font(.footnote).foregroundStyle(Color.pepper)
                  }
                }
                .padding(.vertical, 4)
                .contentShape(Rectangle())
              }.buttonStyle(.plain).accessibilityIdentifier("editExpense-" + rule.id)
              PepperActionsMenu(label: "Opciones de " + rule.description, row: true) {
                Button { editing = rule } label: { Label("Editar", systemImage: "pencil") }
                PepperStopAction { stopping = rule }
              }
            }.disabled(saving)
          }
        } else if failure {
          Button("Reintentar") { Task { await reload() } }
        } else {
          ProgressView("Cargando gastos recurrentes…")
        }
      }
      .pepperList().navigationTitle("Gastos recurrentes")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .topBarLeading) {
          Button { adding = true } label: { Image(systemName: "plus") }
            .accessibilityLabel("Agregar gasto recurrente")
        }
        ToolbarItem(placement: .confirmationAction) { Button("Listo") { dismiss() } }
      }
      .confirmationDialog(
        "¿Detener " + (stopping?.description ?? "gasto") + "?",
        isPresented: Binding(get: { stopping != nil }, set: { if !$0 { stopping = nil } }),
        titleVisibility: .visible, presenting: stopping
      ) { rule in
        Button("Detener gasto", role: .destructive) { Task { await stop(rule) } }
        Button("Cancelar", role: .cancel) {}
      } message: { _ in
        Text("Se cancelarán los pagos futuros. Los registrados, los vencidos y los de hoy se conservan.")
      }
      .task { await reload() }
      .refreshable { await reload() }
      .sheet(isPresented: $adding) {
        CommitmentEditor(model: model, cadence: .monthly) { _ in
          await reload()
          await model.reload()
        }
      }
      .sheet(item: $editing) { rule in
        RecurringExpenseEditor(rule: rule, repository: model.repository) {
          await reload()
          await model.reload()
        }
      }
    }
  }

  private func stop(_ rule: RecurringExpenseRule) async {
    guard !saving else { return }
    saving = true
    error = nil
    defer { saving = false }
    do {
      try await model.repository.stopRecurringExpense(rule.id)
      rules?.removeAll { $0.id == rule.id }
      await reload()
      await model.reload()
    } catch {
      self.error = "No pudimos detener el gasto. Inténtalo de nuevo."
    }
  }

  private func reload() async {
    struct Schedules: Decodable, Sendable { let expenses: [RecurringExpenseRule] }
    do {
      let response: Schedules
      #if DEBUG && targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("-PepperDemoUITest") {
          let json = ProcessInfo.processInfo.environment["PEPPER_TEST_RECURRING_EXPENSES"] ?? "{\"expenses\":[]}"
          response = try JSONDecoder().decode(Schedules.self, from: Data(json.utf8))
        } else {
          response = try await model.repository.read("schedules")
        }
      #else
        response = try await model.repository.read("schedules")
      #endif
      guard !Task.isCancelled else { return }
      rules = response.expenses.filter { $0.stopped_at == nil }.sorted {
        $0.description.localizedStandardCompare($1.description) == .orderedAscending
      }
      failure = false
    } catch {
      if !Task.isCancelled { failure = true }
    }
  }
}

extension DashboardRepository {
  func stopRecurringExpense(_ id: String) async throws {
    _ = try await api.financeData(
      "schedules/expenses/" + id, bearer: PepperSession.shared.bearer(), payload: nil,
      method: "DELETE")
  }
}

private struct ExpenseTermsPatch: Encodable, Sendable {
  let effective_on: String
  let description, amount, frequency: String?
  let changingEnd: Bool
  let amount_type, income_percent, expense_type, next_due_date, ends_on: String?
  /// Empty removes the category.
  let category: String?

  private enum CodingKeys: String, CodingKey {
    case description, amount, frequency, amount_type, income_percent, expense_type, category_id, next_due_date
    case ends_on, effective_on
  }
  func encode(to encoder: Encoder) throws {
    var body = encoder.container(keyedBy: CodingKeys.self)
    try body.encodeIfPresent(description, forKey: .description)
    try body.encodeIfPresent(amount, forKey: .amount)
    try body.encodeIfPresent(frequency, forKey: .frequency)
    try body.encode(effective_on, forKey: .effective_on)
    try body.encodeIfPresent(amount_type, forKey: .amount_type)
    try body.encodeIfPresent(income_percent, forKey: .income_percent)
    try body.encodeIfPresent(expense_type, forKey: .expense_type)
    if let category { try body.encode(category.isEmpty ? nil : category, forKey: .category_id) }
    try body.encodeIfPresent(next_due_date, forKey: .next_due_date)
    if changingEnd { try body.encode(ends_on, forKey: .ends_on) }
  }
}

struct RecurringExpenseEditor: View {
  let rule: RecurringExpenseRule
  let repository: DashboardRepository
  let saved: () async -> Void
  @State private var description: String
  @State private var amount: String
  @State private var cadence: ExpenseCadence
  @State private var variable: Bool
  @State private var share: Bool
  @State private var percent: String
  @State private var subscription: Bool
  @State private var categoryID: String
  @State private var categories: [ExpenseCategory] = []
  @State private var changeDate = false
  @State private var next: Date
  @State private var effective: Date
  @State private var hasEnd: Bool
  @State private var end: Date
  @State private var saving = false
  @State private var error: String?
  @Environment(\.dismiss) private var dismiss

  init(rule: RecurringExpenseRule, repository: DashboardRepository, saved: @escaping () async -> Void) {
    self.rule = rule
    self.repository = repository
    self.saved = saved
    _description = State(initialValue: rule.description)
    // The amount of a share is calculated, so there is none to edit.
    _amount = State(
      initialValue: rule.share == nil ? NSDecimalNumber(decimal: rule.amount.value).stringValue : "")
    _share = State(initialValue: rule.share != nil)
    _percent = State(initialValue: rule.share.map { NSDecimalNumber(decimal: $0).stringValue } ?? "")
    _cadence = State(initialValue: ExpenseCadence(rawValue: rule.frequency) ?? .monthly)
    _variable = State(initialValue: rule.amount_type == "variable")
    _subscription = State(initialValue: rule.isSubscription)
    _categoryID = State(initialValue: rule.category_id ?? "")
    let start = rule.effective_on.flatMap { PottsDecision.date($0 + "T12:00:00-04:00") } ?? .now
    let effective = max(start, .now)
    let next = rule.next_due_date.flatMap { PottsDecision.date($0 + "T12:00:00-04:00") } ?? effective
    _next = State(initialValue: max(next, effective))
    _effective = State(initialValue: effective)
    _hasEnd = State(initialValue: rule.ends_on != nil)
    _end = State(initialValue: rule.ends_on.flatMap { PottsDecision.date($0 + "T12:00:00-04:00") } ?? .now)
  }

  private var canShare: Bool {
    rule.purpose != "savings" && rule.currency == "DOP" && cadence == .monthly
  }
  private var isShare: Bool { share && canShare }

  private var patch: ExpenseTermsPatch? {
    let text = description.trimmingCharacters(in: .whitespacesAndNewlines)
    let ending = hasEnd ? ProductDraft.day(end) : nil
    let date = ProductDraft.day(effective)
    let newDate = changeDate || cadence.rawValue != rule.frequency ? ProductDraft.day(next) : nil
    let start = newDate ?? rule.starts_on
    guard !text.isEmpty, text.count <= 150,
      let value = isShare ? IncomeShare.percent(percent) : ProductDraft.decimal(amount, positive: true),
      ending.map({ $0 >= start }) ?? true,
      date >= ProductDraft.day(.now), newDate.map({ $0 >= date }) ?? true
    else { return nil }
    let changedDescription = rule.description != text ? text : nil
    let before = isShare ? rule.share : rule.share == nil ? rule.amount.value : nil
    let changedValue = before.map { NSDecimalNumber(decimal: $0).stringValue }
      != NSDecimalNumber(string: value).stringValue ? value : nil
    let changedAmount = isShare ? nil : changedValue
    let changedPercent = isShare ? changedValue : nil
    let changedFrequency = cadence.rawValue != rule.frequency ? cadence.rawValue : nil
    let type = isShare ? "percent" : variable ? "variable" : "fixed"
    let changedType = rule.purpose != "savings" && type != rule.amount_type ? type : nil
    let changedKind = rule.purpose != "savings" ? rule.type(subscription: subscription) : nil
    let changedCategory = categoryID != rule.category_id ?? "" ? categoryID : nil
    let changeEnd = rule.ends_on != ending
    guard changedDescription != nil || changedValue != nil || changedFrequency != nil ||
      changedType != nil || changedKind != nil || changedCategory != nil || newDate != nil || changeEnd
    else { return nil }
    return ExpenseTermsPatch(effective_on: date, description: changedDescription,
      amount: changedAmount, frequency: changedFrequency, changingEnd: changeEnd,
      amount_type: changedType, income_percent: changedPercent, expense_type: changedKind, next_due_date: newDate, ends_on: ending,
      category: changedCategory)
  }

  var body: some View {
    PepperSheet(title: "Editar gasto recurrente", action: "Guardar cambios", saving: saving,
      disabled: patch == nil, message: error, submit: { Task { await save() } }
    ) {
      Text("Actualiza los pagos previstos. Los pagos registrados y las facturas confirmadas se conservan.")
        .font(.subheadline).foregroundStyle(Color.welcomeCaption)
        .frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 10)
      if !isShare {
        PepperAmount(label: variable ? "Monto base estimado" : "Monto por pago", currency: rule.currency,
          amount: $amount).padding(.bottom, 12)
      }
      PepperRow(label: "Concepto") { TextField("Gasto recurrente", text: $description) }
      if rule.purpose != "savings" {
        if !categories.isEmpty {
          PepperRow(label: "Categoría") {
            ExpenseCategoryPicker(categories: categories, selection: $categoryID)
          }
        }
        if canShare {
          Toggle("Es un % de mis ingresos", isOn: $share).frame(minHeight: 48)
          Divider()
          if share { IncomeShareField(percent: $percent) }
        }
        if !isShare {
          Toggle("El monto cambia en cada factura", isOn: $variable).frame(minHeight: 48)
          if variable {
            Text("Popps estima el pago con las últimas facturas confirmadas, si las hay.")
              .font(.footnote).foregroundStyle(Color.welcomeCaption)
              .frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 6)
          }
          Divider()
        }
        Toggle("Es una suscripción", isOn: $subscription).frame(minHeight: 48)
        Divider()
      }
      PepperRow(label: "Frecuencia") {
        Picker("Frecuencia", selection: $cadence) {
          ForEach(ExpenseCadence.allCases) { Text($0.label).tag($0) }
        }.labelsHidden()
      }
      DatePicker("Aplica desde", selection: $effective,
        in: ExpenseCalendar.calendar.startOfDay(for: .now)..., displayedComponents: .date)
        .environment(\.timeZone, ProductDraft.zone).frame(minHeight: 48)
      if cadence.rawValue == rule.frequency {
        Toggle("Cambiar próximo vencimiento", isOn: $changeDate).frame(minHeight: 48)
      }
      if changeDate || cadence.rawValue != rule.frequency {
        DatePicker("Próximo vencimiento", selection: $next,
          in: ExpenseCalendar.calendar.startOfDay(for: effective)..., displayedComponents: .date)
          .environment(\.timeZone, ProductDraft.zone).frame(minHeight: 46)
      }
      Toggle("Fecha final", isOn: $hasEnd).frame(minHeight: 48)
      if hasEnd {
        DatePicker("Hasta", selection: $end, displayedComponents: .date)
          .environment(\.timeZone, ProductDraft.zone)
      }
    }
    .task {
      guard rule.purpose != "savings" else { return }
      categories = (await repository.expenseReferenceData().categories ?? []).filter(\.acceptsExpenses)
    }
    .onChange(of: effective) { _, date in
      if ProductDraft.day(next) < ProductDraft.day(date) { next = date }
    }
  }

  private func save() async {
    guard let patch, !saving else { return }
    saving = true
    error = nil
    defer { saving = false }
    do {
      try await repository.patchRecurring("schedules/expenses/" + rule.id, patch)
      await saved()
      dismiss()
    } catch {
      self.error = "No se pudo guardar el gasto. Revisa la fecha de las facturas confirmadas y la conexión."
    }
  }
}
