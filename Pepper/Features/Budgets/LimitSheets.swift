import SwiftUI

/// The amount of a limit, with buttons for small changes.
private struct LimitAmount: View {
  let currency: String
  @Binding var amount: String
  private var step: Decimal { currency == "DOP" ? 500 : 10 }
  private var value: Decimal {
    ProductDraft.decimal(amount).flatMap {
      Decimal(string: $0, locale: Locale(identifier: "en_US_POSIX"))
    } ?? 0
  }

  var body: some View {
    PepperAmount(label: "Límite del mes", currency: currency, amount: $amount, suggested: true)
    HStack(spacing: 14) {
      change("minus", "Bajar", -step).disabled(value <= step)
      change("plus", "Subir", step)
    }.padding(.top, 4).padding(.bottom, 14)
  }

  private func change(_ symbol: String, _ label: String, _ delta: Decimal) -> some View {
    let text = Amount(value: abs(delta)).text(currency)
    return Button {
      amount = NSDecimalNumber(decimal: max(0, value + delta)).stringValue
    } label: {
      Label(text, systemImage: symbol).font(.subheadline).foregroundStyle(Color.pepper)
        .padding(.horizontal, 16).frame(minHeight: 44).background(Color.pepperMintStrong, in: Capsule())
    }.buttonStyle(.plain).accessibilityLabel(label + " " + text)
  }
}

/// Whether a limit goes back to what it was next month.
private struct OnceToggle: View {
  @Binding var once: Bool
  var body: some View {
    Toggle("Solo este mes", isOn: $once).frame(minHeight: 52)
    Divider().padding(.bottom, 12)
  }
  static func note(_ once: Bool) -> String {
    once ? "El próximo mes vuelve a como estaba." : "El límite se repite cada mes hasta que lo cambies."
  }
}

/// Raises the limit of a category with money of the month that has no purpose yet.
struct CoverSheet: View {
  let cover: LimitCover
  let model: DashboardModel
  @State private var amount: String
  @State private var selection: String
  @State private var name = ""
  @State private var once = true
  @State private var categories: [ExpenseCategory] = []
  @State private var saving = false
  @State private var error: String?
  @Environment(\.dismiss) private var dismiss
  private static let new = "new"

  init(cover: LimitCover, model: DashboardModel) {
    self.cover = cover
    self.model = model
    _amount = State(initialValue: NSDecimalNumber(decimal: cover.amount).stringValue)
    _selection = State(initialValue: cover.category_id ?? "")
  }

  private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
  private var value: Decimal? {
    ProductDraft.decimal(amount, positive: true).flatMap {
      Decimal(string: $0, locale: Locale(identifier: "en_US_POSIX"))
    }
  }
  private var tooMuch: Bool { (value ?? 0) > cover.spare }
  private var valid: Bool {
    value != nil && !tooMuch && !selection.isEmpty
      && (selection != Self.new || (1...100).contains(trimmed.utf16.count))
  }
  private var limit: Decimal {
    model.data?.budget?.categories.first { $0.category_id == selection && $0.currency == "DOP" }?
      .limit?.value ?? 0
  }

  var body: some View {
    PepperSheet(
      title: "Cubrir lo que gastaste", action: "Subir límite", saving: saving, disabled: !valid,
      message: tooMuch ? "Solo te quedan \(Amount(value: cover.spare).text("DOP")) sin asignar." : error,
      submit: { Task { await save() } }
    ) {
      PepperAmount(label: "Agregar al límite", currency: "DOP", amount: $amount, suggested: true)
        .padding(.bottom, 14)
      PepperRow(label: "Categoría") {
        Picker("Categoría", selection: $selection) {
          if selection.isEmpty { Text("Elige").tag("") }
          ForEach(categories, id: \.id) { root in
            Text(root.name).tag(root.id)
            ForEach(root.subcategories ?? [], id: \.id) { child in
              Text(root.name + " · " + child.name).tag(child.id)
            }
          }
          Text("Nueva").tag(Self.new)
        }.labelsHidden().accessibilityIdentifier("coverCategory")
      }
      if selection == Self.new {
        PepperRow(label: "Nombre") {
          TextField("Imprevistos", text: $name).accessibilityLabel("Nombre")
        }
      }
      OnceToggle(once: $once)
      Text(note).font(.footnote).foregroundStyle(Color.welcomeCaption)
        .multilineTextAlignment(.center).accessibilityIdentifier("coverNote")
    }
    .task {
      categories = (await model.repository.expenseReferenceData().categories ?? [])
        .filter(\.acceptsExpenses)
    }
  }

  private var note: String {
    guard valid, let value else { return "No mueve dinero de tus cuentas." }
    let next = Amount(value: limit + value).text("DOP")
    return (limit > 0 ? "El límite sube de \(Amount(value: limit).text("DOP")) a \(next). "
      : "El límite queda en \(next). ") + OnceToggle.note(once)
  }

  private func save() async {
    guard valid, let value, !saving else { return }
    saving = true
    error = nil
    defer { saving = false }
    do {
      if selection == Self.new {
        let id = try await model.repository.createExpenseCategory(trimmed)
        // A retry reuses the category that was already created.
        categories.append(ExpenseCategory(id: id, name: trimmed, kind: "expense", subcategories: nil))
        selection = id
      }
      let total = NSDecimalNumber(decimal: limit + value).stringValue
      let budget = try await model.repository.setLimits(
        [BudgetLimit(category_id: selection, currency: "DOP", amount: total, this_month: once ? true : nil)])
      model.data?.budget = budget
      dismiss()
    } catch APIClient.APIError.conflict {
      error = "Ya tienes una categoría con ese nombre. Elígela en la lista."
    } catch {
      self.error = "No se pudo guardar. Revisa la conexión e inténtalo de nuevo."
    }
  }
}

struct LimitSheet: View {
  let category: MonthBudget.Category
  let model: DashboardModel
  @State private var amount: String
  @State private var once: Bool
  @State private var saving = false
  @State private var error: String?
  @State private var removing = false
  @Environment(\.dismiss) private var dismiss

  init(category: MonthBudget.Category, model: DashboardModel) {
    self.category = category
    self.model = model
    _once = State(initialValue: category.this_month == true)
    _amount = State(
      initialValue: category.limit.map { NSDecimalNumber(decimal: $0.value).stringValue } ?? "")
  }

  private var valid: String? { ProductDraft.decimal(amount, positive: true) }

  var body: some View {
    PepperSheet(
      title: category.category, action: "Guardar límite", saving: saving, disabled: valid == nil,
      message: error, submit: { Task { await save() } },
      menu: category.limit == nil ? nil : AnyView(
        PepperActionsMenu(row: true) {
          Button(role: .destructive) { removing = true } label: {
            Label("Quitar límite", systemImage: "trash")
          }.tint(Color.pepperError)
        })
    ) {
      ConceptIcon(name: category.category, size: 81)
      LimitAmount(currency: category.currency, amount: $amount)
      OnceToggle(once: $once)
      Text("Llevas gastado \(category.spent.text(category.currency)) este mes. " + OnceToggle.note(once))
        .font(.footnote).foregroundStyle(Color.welcomeCaption).multilineTextAlignment(.center)
    }
    .confirmationDialog(
      "¿Quitar el límite de " + category.category + "?", isPresented: $removing,
      titleVisibility: .visible
    ) {
      Button("Quitar límite", role: .destructive) { Task { await remove() } }
      Button("Cancelar", role: .cancel) {}
    } message: {
      Text("Tus gastos se conservan. Solo deja de contar en tu presupuesto.")
    }
  }

  private func save() async {
    guard let id = category.category_id, let valid else { return }
    await change {
      try await model.repository.setLimits(
        [BudgetLimit(
          category_id: id, currency: category.currency, amount: valid, this_month: once ? true : nil)])
    }
  }

  private func remove() async {
    guard let id = category.category_id else { return }
    await change { try await model.repository.removeLimit(id, currency: category.currency) }
  }

  private func change(_ action: () async throws -> MonthBudget) async {
    guard !saving else { return }
    saving = true
    error = nil
    defer { saving = false }
    do {
      let budget = try await action()
      model.data?.budget = budget
      dismiss()
    } catch {
      self.error = "No se pudo guardar. Revisa la conexión e inténtalo de nuevo."
    }
  }
}

/// A limit for a category that has none, existing or new.
struct NewLimitSheet: View {
  let model: DashboardModel
  @State private var categories: [ExpenseCategory] = []
  @State private var selection = ""
  @State private var name = ""
  @State private var currency = "DOP"
  @State private var amount = ""
  @State private var saving = false
  @State private var error: String?
  @Environment(\.dismiss) private var dismiss

  private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
  private var valid: String? { ProductDraft.decimal(amount, positive: true) }

  var body: some View {
    PepperSheet(
      title: "Agregar categoría", action: "Guardar límite", saving: saving,
      disabled: valid == nil || (selection.isEmpty && !(1...100).contains(trimmed.utf16.count)),
      message: error, submit: { Task { await save() } }
    ) {
      LimitAmount(currency: currency, amount: $amount)
      if !categories.isEmpty {
        PepperRow(label: "Categoría") {
          Picker("Categoría", selection: $selection) {
            Text("Nueva").tag("")
            ForEach(categories, id: \.id) { root in
              Text(root.name).tag(root.id)
              ForEach(root.subcategories ?? [], id: \.id) { child in
                Text(root.name + " · " + child.name).tag(child.id)
              }
            }
          }.labelsHidden()
        }
      }
      if selection.isEmpty {
        PepperRow(label: "Nombre") {
          HStack(spacing: 8) {
            TextField("Mascotas", text: $name).accessibilityLabel("Nombre")
            if !trimmed.isEmpty { ConceptIcon(name: trimmed, size: 34) }
          }
        }
      }
      PepperRow(label: "Moneda") {
        Picker("Moneda", selection: $currency) {
          Text("DOP").tag("DOP")
          Text("USD").tag("USD")
        }.labelsHidden()
      }
    }
    .task {
      categories = (await model.repository.expenseReferenceData().categories ?? [])
        .filter(\.acceptsExpenses)
    }
  }

  private func save() async {
    guard let valid, !saving else { return }
    saving = true
    error = nil
    defer { saving = false }
    do {
      let id: String
      if selection.isEmpty {
        id = try await model.repository.createExpenseCategory(trimmed)
        // A retry reuses the category that was already created.
        categories.append(ExpenseCategory(id: id, name: trimmed, kind: "expense", subcategories: nil))
        selection = id
      } else {
        id = selection
      }
      let budget = try await model.repository.setLimits(
        [BudgetLimit(category_id: id, currency: currency, amount: valid)])
      model.data?.budget = budget
      dismiss()
    } catch APIClient.APIError.conflict {
      error = "Ya tienes una categoría con ese nombre. Elígela en la lista."
    } catch {
      self.error = "No se pudo guardar. Revisa la conexión e inténtalo de nuevo."
    }
  }
}

/// Limits proposed from past spending. Nothing is saved until the user accepts.
struct SuggestionSheet: View {
  let model: DashboardModel
  @State private var suggestion: LimitSuggestion?
  @State private var amounts: [String: String] = [:]
  @State private var failed = false
  @State private var saving = false
  @State private var error: String?
  @State private var adding = false
  @Environment(\.dismiss) private var dismiss

  /// Nil when an amount is not valid. An empty one leaves its category without a limit.
  static func limits(_ rows: [LimitSuggestion.Row], amounts: [String: String]) -> [BudgetLimit]? {
    var limits: [BudgetLimit] = []
    for row in rows {
      let text = (amounts[row.id] ?? "").trimmingCharacters(in: .whitespaces)
      if text.isEmpty { continue }
      guard let value = ProductDraft.decimal(text, positive: true) else { return nil }
      limits.append(BudgetLimit(category_id: row.category_id, currency: row.currency, amount: value))
    }
    return limits
  }

  private var rows: [LimitSuggestion.Row] { suggestion?.limits ?? [] }
  private var limits: [BudgetLimit]? { Self.limits(rows, amounts: amounts) }

  var body: some View {
    PepperSheet(
      title: "Tu presupuesto", action: rows.isEmpty ? nil : "Guardar presupuesto", saving: saving,
      disabled: limits?.isEmpty ?? true, message: error, submit: { Task { await save() } }
    ) {
      if let suggestion {
        if rows.isEmpty {
          Text("Todavía no hay gastos con categoría para proponerte límites.")
            .multilineTextAlignment(.center).padding(.vertical, 12)
          Button("Agregar una categoría") { adding = true }.frame(minHeight: 44)
        } else {
          Text(suggestion.explanation + " Cambia lo que quieras, o borra un monto para no ponerle límite.")
            .font(.subheadline).foregroundStyle(Color.welcomeCaption)
            .frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 8)
          ForEach(rows) { row in
            HStack(spacing: 11) {
              ConceptIcon(name: row.category, size: 38)
              Text(row.category)
              Spacer(minLength: 6)
              Text(row.currency == "DOP" ? "RD$" : "US$").foregroundStyle(Color.welcomeCaption)
              PepperNumericField(
                text: Binding(get: { amounts[row.id] ?? "" }, set: { amounts[row.id] = $0 }),
                title: "Límite de " + row.category, placeholder: "Sin límite")
            }.frame(minHeight: 56)
            Divider()
          }
        }
      } else if failed {
        Text("No pudimos preparar la propuesta.").padding(.vertical, 12)
        Button("Reintentar") { Task { await load() } }.frame(minHeight: 44)
      } else {
        ProgressView("Revisando tus gastos…").padding(.vertical, 30)
      }
    }
    .task { await load() }
    .sheet(isPresented: $adding, onDismiss: { dismiss() }) { NewLimitSheet(model: model) }
  }

  private func load() async {
    failed = false
    do {
      let next = try await model.repository.limitSuggestion()
      amounts = Dictionary(
        next.limits.map { ($0.id, NSDecimalNumber(decimal: $0.amount.value).stringValue) },
        uniquingKeysWith: { first, _ in first })
      suggestion = next
    } catch {
      if !Task.isCancelled { failed = true }
    }
  }

  private func save() async {
    guard let limits, !limits.isEmpty, !saving else { return }
    saving = true
    error = nil
    defer { saving = false }
    do {
      let budget = try await model.repository.setLimits(limits)
      model.data?.budget = budget
      dismiss()
    } catch {
      self.error = "No se pudo guardar. Revisa la conexión e inténtalo de nuevo."
    }
  }
}
