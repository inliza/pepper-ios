import SwiftUI

struct CommitmentDraft {
  var amount = ""
  var description = ""
  var currency = "DOP"
  /// Nil for a single commitment.
  var cadence: ExpenseCadence?
  var date = Date.now
  var end: Date?
  var savings = false
  var subscription = false
  var variable = false
  /// Follows the income of each month instead of having its own amount.
  var share = false
  var percent = ""
  var categoryID = ""

  /// A share is monthly, in pesos and never savings.
  var isShare: Bool { share && cadence == .monthly && !savings }

  var path: String { cadence == nil ? "overview/commitments" : "schedules/expenses" }

  func payload(requestID: String, now: Date = .now) -> [String: String]? {
    let text = description.trimmingCharacters(in: .whitespacesAndNewlines)
    let day = ProductDraft.day(date)
    guard (1...150).contains(text.utf16.count) else { return nil }
    var body = [
      "description": text, "currency": isShare ? "DOP" : currency,
      "purpose": savings ? "savings" : "payment", "external_id": "pepper-bill:" + requestID,
    ]
    if isShare {
      guard let percent = IncomeShare.percent(percent) else { return nil }
      body["income_percent"] = percent
    } else {
      guard let value = ProductDraft.decimal(amount, positive: true) else { return nil }
      body["amount"] = value
    }
    guard let cadence else {
      body["due_date"] = day
      return body
    }
    guard day >= ProductDraft.day(now) else { return nil }
    body["frequency"] = cadence.rawValue
    body["starts_on"] = day
    if let end {
      guard ProductDraft.day(end) >= day else { return nil }
      body["ends_on"] = ProductDraft.day(end)
    }
    if !savings {
      body["expense_type"] = subscription ? "subscription" : "fixed"
      body["amount_type"] = isShare ? "percent" : variable ? "variable" : "fixed"
      if !categoryID.isEmpty { body["category_id"] = categoryID }
    }
    return body
  }
}

extension Payment {
  /// Loan installments and card statements stay due while the debt exists, so they are not cancelled here.
  var cancellable: Bool { remaining.value > 0 && ["manual", "recurring"].contains(source ?? "") }
}

extension DashboardRepository {
  func createCommitment(_ draft: CommitmentDraft, requestID: String) async throws {
    guard let body = draft.payload(requestID: requestID) else { throw APIClient.APIError.invalidResponse }
    if Self.demo { return }
    try await save(draft.path, body: body)
  }

  func commitments() async throws -> [Payment] {
    #if DEBUG && targetEnvironment(simulator)
      if Self.demo, let json = ProcessInfo.processInfo.environment["PEPPER_TEST_PAYMENTS"] {
        return try JSONDecoder().decode([Payment].self, from: Data(json.utf8))
      }
    #endif
    return try await read("overview/commitments")
  }

  func cancelCommitment(_ id: String) async throws {
    if Self.demo { return }
    _ = try await api.financeData(
      "overview/commitments/" + id, bearer: PepperSession.shared.bearer(), payload: nil,
      method: "DELETE")
  }

  private static var demo: Bool {
    #if DEBUG && targetEnvironment(simulator)
      ProcessInfo.processInfo.arguments.contains("-PepperDemoUITest")
    #else
      false
    #endif
  }
}

struct CommitmentEditor: View {
  let model: DashboardModel
  let saved: (String) async -> Void
  @State private var draft: CommitmentDraft
  @State private var categories: [ExpenseCategory] = []
  @State private var requestID = UUID().uuidString
  @State private var saving = false
  @State private var error: String?
  @Environment(\.dismiss) private var dismiss

  init(
    model: DashboardModel, cadence: ExpenseCadence? = nil, currency: String? = nil,
    savings: Bool = false,
    saved: @escaping (String) async -> Void
  ) {
    self.model = model
    self.saved = saved
    let code = currency ?? model.currency
    _draft = State(
      initialValue: CommitmentDraft(
        currency: code == "USD" ? "USD" : "DOP", cadence: cadence, savings: savings))
  }

  private var payload: [String: String]? { draft.payload(requestID: requestID) }

  private var title: String {
    draft.savings ? "Agregar ahorro" : draft.cadence == nil ? "Agregar pago" : "Agregar gasto recurrente"
  }

  var body: some View {
    PepperSheet(
      title: title, action: title, saving: saving,
      disabled: payload == nil, message: error, submit: { Task { await submit() } }
    ) {
      if !draft.isShare {
        PepperAmount(
          label: draft.cadence != nil && draft.variable && !draft.savings ? "Monto estimado" : "Monto",
          currency: draft.currency, amount: $draft.amount
        ).padding(.bottom, 12)
      }
      PepperRow(label: "Concepto") {
        TextField(draft.savings ? "Fondo de emergencia" : "Electricidad", text: $draft.description)
          .accessibilityLabel("Concepto")
      }
      if !draft.isShare {
        PepperRow(label: "Moneda") {
          Picker("Moneda", selection: $draft.currency) {
            Text("DOP").tag("DOP")
            Text("USD").tag("USD")
          }.labelsHidden()
        }
      }
      PepperRow(label: "Para") {
        Picker("Para", selection: $draft.savings) {
          Text("Un pago").tag(false)
          Text("Ahorrar").tag(true)
        }.labelsHidden()
      }
      PepperRow(label: "Se repite") {
        Picker("Se repite", selection: $draft.cadence) {
          Text("Una sola vez").tag(ExpenseCadence?.none)
          ForEach(ExpenseCadence.allCases) { Text($0.label).tag(Optional($0)) }
        }.labelsHidden()
      }
      PepperRow(label: draft.cadence == nil ? "Vence el" : "Primer vencimiento") {
        if draft.cadence == nil {
          DatePicker("Vence el", selection: $draft.date, displayedComponents: .date).labelsHidden()
        } else {
          DatePicker(
            "Primer vencimiento", selection: $draft.date, in: today..., displayedComponents: .date
          ).labelsHidden()
        }
      }
      if draft.cadence != nil { recurringFields }
      Text(
        draft.savings
          ? "Popps lo reserva en tu plan. No mueve dinero en tu banco."
          : "Popps lo suma a lo que tienes por pagar. No realiza el pago."
      )
      .font(.footnote).foregroundStyle(Color.welcomeCaption)
      .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 10)
    }
    .environment(\.timeZone, ProductDraft.zone).environment(\.locale, Locale(identifier: "es_DO"))
    .onChange(of: draft.cadence) {
      if draft.cadence == nil { draft.end = nil } else { draft.date = max(draft.date, today) }
    }
    .onChange(of: draft.share) {
      // The month's income is complete at its end. The date can still be changed.
      if draft.isShare, ProductDraft.day(draft.date) == ProductDraft.day(today) {
        draft.date = ExpenseCalendar().endOfMonth
      }
    }
    .onChange(of: draft.date) { if let end = draft.end, end < draft.date { draft.end = draft.date } }
    .task {
      categories = (await model.repository.expenseReferenceData().categories ?? [])
        .filter(\.acceptsExpenses)
    }
  }

  private var today: Date { ExpenseCalendar().today }

  @ViewBuilder private var recurringFields: some View {
    if !draft.savings {
      if !categories.isEmpty {
        PepperRow(label: "Categoría") {
          ExpenseCategoryPicker(categories: categories, selection: $draft.categoryID)
        }
      }
      if draft.cadence == .monthly {
        Toggle("Es un % de mis ingresos", isOn: $draft.share).frame(minHeight: 52)
        Divider()
        if draft.share { IncomeShareField(percent: $draft.percent) }
      }
      if !draft.isShare {
        Toggle("El monto cambia en cada factura", isOn: $draft.variable).frame(minHeight: 52)
        Divider()
      }
      Toggle("Es una suscripción", isOn: $draft.subscription).frame(minHeight: 52)
      Divider()
    }
    Toggle(
      "Fecha final",
      isOn: Binding(get: { draft.end != nil }, set: { draft.end = $0 ? draft.date : nil })
    ).frame(minHeight: 52)
    if let end = draft.end {
      DatePicker(
        "Hasta", selection: Binding(get: { end }, set: { draft.end = $0 }),
        in: ExpenseCalendar.calendar.startOfDay(for: draft.date)..., displayedComponents: .date
      ).frame(minHeight: 48)
    }
  }

  private func submit() async {
    guard !saving, payload != nil else { return }
    saving = true
    error = nil
    defer { saving = false }
    let message: String
    do {
      try await model.repository.createCommitment(draft, requestID: requestID)
      message = "Agregado a tu presupuesto."
    } catch APIClient.APIError.conflict {
      // An earlier attempt with this identifier was stored even though its response was lost.
      message = "Ya estaba agregado. Revisa sus datos."
    } catch APIClient.APIError.unauthorized {
      error = "Tu sesión venció. Cierra sesión y vuelve a entrar."
      return
    } catch {
      self.error = "No pudimos confirmarlo. Puedes reintentar sin duplicarlo."
      return
    }
    dismiss()
    await saved(message)
  }
}
