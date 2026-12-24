import SwiftUI

struct AlertReviewSheet: View {
  let alert: BankAlert
  let bank: String
  let model: InboxModel
  let finished: () -> Void
  @State private var confirmDistinct = false

  private var noun: String { alert.isIncome ? "ingreso" : "gasto" }

  var body: some View {
    PepperSheet(
      title: alert.hasMatches ? "Comparar movimientos" : "Revisar movimiento",
      action: alert.hasMatches ? "Es el mismo · Descartar aviso"
        : alert.isIncome ? "Confirmar ingreso propio" : "Confirmar gasto",
      saving: model.saving, message: model.error,
      submit: { Task { await (alert.hasMatches ? discard() : accept()) } }
    ) {
      Text(alert.amountText ?? "").font(.largeTitle.bold()).monospacedDigit()
        .minimumScaleFactor(0.6).padding(.vertical, 14)
      PepperRow(label: "Concepto") { Text(alert.title) }
      PepperRow(label: alert.isIncome ? "Destino" : "Pagado con") { Text(alert.accountText ?? "") }
      PepperRow(label: "Fecha") { Text(alert.dateText ?? "") }
      PepperRow(label: "Banco") { Text(bank) }
      if alert.hasMatches { matches }
      if alert.isIncome {
        hint("Confirma solo si el dinero es tuyo. Si es de otra persona, descarta el aviso y regístralo como dinero de terceros.")
      }
      if alert.hasMatches {
        Button(alert.isIncome ? "Es otro ingreso propio" : "Es otro gasto") {
          confirmDistinct = true
        }.font(.headline).foregroundStyle(Color.pepper).frame(maxWidth: .infinity, minHeight: 50)
      }
    }
    .confirmationDialog(
      "¿Registrar otro \(noun)?", isPresented: $confirmDistinct, titleVisibility: .visible
    ) {
      Button("Registrar \(noun)") { Task { await accept() } }
      Button("Cancelar", role: .cancel) {}
    } message: {
      Text("Se registrará \(alert.amountText ?? "") aparte. Lo que ya tenías se conserva.")
    }
  }

  @ViewBuilder private var matches: some View {
    Text("Mismo monto y cuenta, con menos de 24 horas de diferencia")
      .font(.footnote.weight(.semibold)).frame(maxWidth: .infinity, alignment: .leading)
      .padding(.top, 16)
    ForEach(alert.possible_duplicates, id: \.id) { item in
      match(item.description, "Ya registrado", item.occurred_at, item.amount.text(item.currency))
    }
    ForEach(alert.pending_matches, id: \.code) { item in
      match(item.description ?? "Sin concepto", "Otro aviso pendiente", item.occurred_at, nil)
    }
  }

  private func match(_ name: String, _ source: String, _ date: String?, _ amount: String?)
    -> some View
  {
    HStack {
      VStack(alignment: .leading, spacing: 2) {
        Text(name).fontWeight(.semibold)
        Text([source, date.map { BankAlert.date($0) }]
          .compactMap { $0 }.joined(separator: " · "))
          .font(.footnote).foregroundStyle(Color.welcomeCaption)
      }
      Spacer(minLength: 6)
      if let amount { Text(amount).font(.subheadline.bold()).monospacedDigit() }
    }
    .padding(12).background(Color.pepperSand, in: RoundedRectangle(cornerRadius: 14))
    .padding(.top, 8)
  }

  private func hint(_ text: String) -> some View {
    Text(text).font(.footnote).foregroundStyle(Color.welcomeCaption)
      .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 12)
  }

  private func accept() async {
    let outcome = await model.resolve(
      .accept(alert), success: alert.isIncome ? "Ingreso registrado." : "Gasto registrado.")
    if outcome != .failed { finished() }
  }
  private func discard() async {
    let outcome = await model.resolve(.discard(alert), success: "Aviso descartado.")
    if outcome != .failed { finished() }
  }
}

struct AlertEditSheet: View {
  let alert: BankAlert
  let bank: String
  let model: InboxModel
  let data: Dashboard?
  let repository: DashboardRepository
  let finished: () -> Void
  @State private var draft: AlertDraft
  @State private var categories: [ExpenseCategory] = []

  init(
    alert: BankAlert, bank: String, model: InboxModel, data: Dashboard?,
    repository: DashboardRepository, finished: @escaping () -> Void
  ) {
    self.alert = alert
    self.bank = bank
    self.model = model
    self.data = data
    self.repository = repository
    self.finished = finished
    _draft = State(initialValue: AlertDraft(alert))
  }

  private var accounts: [Wallet] { draft.accounts(data?.accounts ?? [], banks: data?.banks ?? []) }
  private var options: [ExpenseCategory] { AlertDraft.categories(categories, kind: draft.kind) }

  var body: some View {
    PepperSheet(
      title: "Editar aviso", action: "Guardar cambios", saving: model.saving,
      disabled: draft.changes() == nil, message: draft.conceptProblem ?? model.error,
      submit: { Task { await save() } }
    ) {
      PepperAmount(label: "Monto", currency: draft.currency, amount: $draft.amount)
        .padding(.bottom, 18)
      PepperRow(label: "Concepto") { TextField("Requerido", text: $draft.description) }
      PepperRow(label: "Tipo") {
        Picker("Tipo", selection: $draft.kind) {
          if draft.kind.isEmpty { Text("Elige").tag("") }
          Text("Gasto").tag("expense")
          Text("Ingreso").tag("income")
        }.labelsHidden()
      }
      PepperRow(label: "Moneda") {
        Picker("Moneda", selection: $draft.currency) {
          Text("DOP").tag("DOP")
          Text("USD").tag("USD")
        }.labelsHidden()
      }
      PepperRow(label: "Cuenta") {
        if accounts.isEmpty {
          Text("Sin cuenta compatible")
        } else {
          Picker("Cuenta", selection: $draft.accountID) {
            Text("Elige una cuenta").tag("")
            ForEach(accounts, id: \.key) { Text(data?.label($0) ?? $0.name).tag($0.id) }
          }.labelsHidden()
        }
      }
      if !options.isEmpty {
        PepperRow(label: "Categoría") {
          ExpenseCategoryPicker(categories: options, selection: $draft.categoryID)
        }
      }
      PepperRow(label: "Fecha") {
        DatePicker("Fecha", selection: $draft.date, in: ...Date.now).labelsHidden()
      }
      Text(footer).font(.footnote).foregroundStyle(Color.welcomeCaption)
        .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 12)
    }
    .environment(\.timeZone, ProductDraft.zone).environment(\.locale, Locale(identifier: "es_DO"))
    .task { categories = await repository.expenseReferenceData().categories ?? [] }
    .onAppear(perform: matchAccount)
    .onChange(of: draft.currency) { matchAccount() }
    .onChange(of: draft.kind) {
      matchAccount()
      let ids = options.flatMap { [$0.id] + ($0.subcategories ?? []).map(\.id) }
      if !categories.isEmpty, !ids.contains(draft.categoryID) { draft.categoryID = "" }
    }
  }

  private var footer: String {
    guard accounts.isEmpty else { return "El aviso seguirá pendiente hasta que lo confirmes." }
    let digits = alert.draft.last_four.map { " terminada en " + $0 } ?? ""
    return "Agrega en Cuentas una cuenta de \(bank)\(digits) en \(draft.currency) para poder registrar este aviso."
  }

  /// Drops an account that no longer fits and selects the only possible one.
  private func matchAccount() {
    if accounts.contains(where: { $0.id == draft.accountID }) { return }
    draft.accountID = accounts.count == 1 ? accounts[0].id : ""
  }

  private func save() async {
    guard let changes = draft.changes() else { return }
    let outcome = await model.resolve(
      .edit(alert, changes), success: "Cambios guardados. El aviso sigue pendiente.")
    if outcome != .failed { finished() }
  }
}
