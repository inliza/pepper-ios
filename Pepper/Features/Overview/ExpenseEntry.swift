import SwiftUI

struct ExpenseDraft {
  var amount = ""
  var description = ""
  var categoryID = ""
  var date = Date.now

  var value: String? { ProductDraft.decimal(amount, positive: true) }
  var total: Decimal? {
    value.flatMap { Decimal(string: $0, locale: Locale(identifier: "en_US_POSIX")) }
  }
  var concept: String? {
    let text = description.trimmingCharacters(in: .whitespacesAndNewlines)
    return (1...250).contains(text.utf16.count) ? text : nil
  }

  static func sources(_ accounts: [Wallet]) -> [Wallet] {
    accounts.filter { ["bank", "cash", "credit_card"].contains($0.kind) }
  }

  /// Own money left in the account, or credit left in the card. Never mixes both.
  func remaining(in wallet: Wallet) -> (label: String, amount: Decimal)? {
    guard let total else { return nil }
    if wallet.kind == "credit_card" {
      return wallet.balance.map { ("Crédito disponible después", $0.value - total) }
    }
    return wallet.personal_balance.map { ("Saldo propio después", $0.value - total) }
  }

  func payload(source: Wallet, requestID: String, now: Date = .now) -> [String: String]? {
    guard let value, let concept, !Self.sources([source]).isEmpty,
      let occurred = LocalDay.timestamp(date, now: now)
    else { return nil }
    var body = [
      "kind": "expense", "account_id": source.id, "currency": source.currency,
      "amount": value, "description": concept,
      "occurred_at": occurred,
      "external_id": "pepper-expense:" + requestID,
    ]
    if !categoryID.isEmpty { body["category_id"] = categoryID }
    return body
  }
}

/// What is being written, owned by the dashboard so that a rebuilt sheet neither loses it
/// nor changes the identifier that prevents duplicates. Every opening starts a new one.
@MainActor @Observable final class ExpenseForm {
  let requestID = UUID().uuidString
  var draft = ExpenseDraft()
  var sourceKey = ""
  var confirm = false
  var saving = false
  var error: String?
}

struct ExpenseCategoryPicker: View {
  let categories: [ExpenseCategory]
  @Binding var selection: String

  var body: some View {
    Picker("Categoría", selection: $selection) {
      Text("Sin categoría").tag("")
      ForEach(categories, id: \.id) { root in
        Text(root.name).tag(root.id)
        ForEach(root.subcategories ?? [], id: \.id) { child in
          Text(root.name + " · " + child.name).tag(child.id)
        }
      }
    }.labelsHidden()
  }
}

struct ExpenseEntrySheet: View {
  let model: DashboardModel
  let categories: [ExpenseCategory]
  let saved: (String, Date, String) -> Void
  @Bindable private var entry: ExpenseForm
  @Environment(\.dismiss) private var dismiss

  init(
    model: DashboardModel, categories: [ExpenseCategory],
    saved: @escaping (String, Date, String) -> Void
  ) {
    self.model = model
    self.categories = categories
    self.saved = saved
    entry = model.expenseForm
  }

  private var draft: ExpenseDraft { entry.draft }
  private var sources: [Wallet] { ExpenseDraft.sources(model.data?.accounts ?? []) }
  private var source: Wallet? { sources.first { $0.key == entry.sourceKey } }
  private var payload: [String: String]? {
    source.flatMap { draft.payload(source: $0, requestID: entry.requestID) }
  }

  var body: some View {
    if sources.isEmpty {
      PepperSheet(title: "Registrar gasto") {
        Text("Primero agrega una cuenta, efectivo o tarjeta desde Productos.").padding()
      }
    } else {
      form
    }
  }

  private var form: some View {
    PepperSheet(
      title: "Registrar gasto", action: "Registrar gasto", saving: entry.saving,
      disabled: payload == nil, message: entry.error, submit: { entry.confirm = true }
    ) {
      PepperAmount(
        label: "Monto gastado", currency: source?.currency ?? model.currency, amount: $entry.draft.amount
      ).padding(.bottom, 18)
      PepperRow(label: "Concepto") { TextField("Almuerzo", text: $entry.draft.description) }
      AccountPicker(label: "Pagado con", accounts: sources, data: model.data, selection: $entry.sourceKey)
      if !categories.isEmpty {
        PepperRow(label: "Categoría") {
          ExpenseCategoryPicker(categories: categories, selection: $entry.draft.categoryID)
        }
      }
      PepperRow(label: "Fecha") {
        DatePicker("Fecha", selection: $entry.draft.date, in: ...Date.now, displayedComponents: .date)
          .labelsHidden()
      }
      if let source, let left = draft.remaining(in: source) {
        LabeledContent(left.label, value: Amount(value: left.amount).text(source.currency))
          .foregroundStyle(left.amount < 0 ? Color.pepperError : Color.ink)
          .padding(.vertical, 10)
      }
      if !(model.data?.pending(source?.currency ?? model.currency).isEmpty ?? true) {
        Text("Si pagas una factura o cuota pendiente, regístrala desde Presupuesto.")
          .font(.footnote).foregroundStyle(Color.welcomeCaption)
          .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8)
      }
    }
    .environment(\.timeZone, ProductDraft.zone).environment(\.locale, Locale(identifier: "es_DO"))
    .onAppear { if sources.count == 1 { entry.sourceKey = sources[0].key } }
    .confirmationDialog("¿Registrar este gasto?", isPresented: $entry.confirm, titleVisibility: .visible) {
      Button("Confirmar gasto") { Task { await submit() } }
      Button("Cancelar", role: .cancel) {}
    } message: {
      if let source, let total = draft.total {
        Text(
          [draft.concept ?? "", Amount(value: total).text(source.currency), name(source),
            LocalDay.text(ProductDraft.day(draft.date))].joined(separator: " · "))
      }
    }
  }

  private func name(_ wallet: Wallet) -> String { model.data?.label(wallet) ?? wallet.name }

  private func submit() async {
    guard !entry.saving, let source, let payload else { return }
    entry.saving = true
    entry.error = nil
    do {
      _ = try await model.repository.recordTransaction(payload)
      saved("Gasto registrado.", draft.date, source.currency)
    } catch APIClient.APIError.conflict {
      // An earlier attempt with this identifier was stored even though its response was lost.
      saved("Este gasto ya estaba registrado. Revisa sus datos.", draft.date, source.currency)
    } catch APIClient.APIError.unauthorized {
      entry.error = "Tu sesión venció. Cierra sesión y vuelve a entrar."
      entry.saving = false
      return
    } catch {
      entry.error = "No pudimos confirmar el gasto. Puedes reintentar sin duplicarlo."
      entry.saving = false
      return
    }
    // Still saving: nothing can be sent again while the sheet closes.
    dismiss()
    await model.reload()
  }
}
