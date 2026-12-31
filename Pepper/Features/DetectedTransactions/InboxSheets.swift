import SwiftUI

struct AlertReviewSheet: View {
  let alert: BankAlert
  let model: InboxModel
  let dashboard: DashboardModel
  /// With the data after recording it, when it was already read.
  let finished: (Dashboard?) -> Void
  @State private var confirmDistinct = false
  @State private var chosen: String?
  @State private var concept: String
  /// The limit the user picked, or that they want none.
  @State private var limitID: String?
  @State private var unlimited = false
  @State private var move: MoneyMove?
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  /// `link` is what was already chosen while completing the notice.
  init(
    alert: BankAlert, model: InboxModel, dashboard: DashboardModel, link: NoticeLink.Ref? = nil,
    finished: @escaping (Dashboard?) -> Void
  ) {
    self.alert = alert
    self.model = model
    self.dashboard = dashboard
    self.finished = finished
    _concept = State(initialValue: alert.draft.concept ?? "")
    _chosen = State(initialValue: link.flatMap { ref in alert.links?.first { $0.ref == ref }?.key })
  }

  // MARK: Limit of the month

  private var budget: MonthBudget? { dashboard.data?.budget }
  /// Deposits have no limit, and a bill already has its category.
  private var choice: LimitChoice {
    LimitChoice(alert.isIncome || link != nil ? nil : budget, currency: alert.draft.currency)
  }
  /// What the server gives it if nobody chooses. Other words may name another one.
  private var given: String? {
    alert.draft.category_id ?? (words == .keep ? alert.suggested_category?.id : nil)
  }
  private var hint: LimitChoice.Hint? {
    given != nil ? nil : choice.hint(concept: named.draft.concept, merchant: alert.draft.description)
  }
  private var categoryID: String? {
    if link != nil || alert.isIncome || unlimited { return nil }
    return limitID ?? given ?? hint.flatMap { $0.named ? $0.id : nil }
  }
  private var category: AlertChanges.Field {
    if link != nil || alert.isIncome { return .keep }
    if unlimited { return .clear }
    return categoryID == given ? .keep : categoryID.map { .set($0) } ?? .keep
  }
  private func pick(_ id: String?) {
    withAnimation(reduceMotion ? nil : .snappy) { (limitID, unlimited) = (id, id == nil) }
  }
  /// The limit Pepper asks about. A bill of the same amount goes first, unless the user wrote it.
  private var asked: LimitChoice.Limit? {
    guard !alert.hasMatches, link == nil, !unlimited, categoryID == nil, let hint, let limit = choice[hint.id]
    else { return nil }
    guard let bill = links.first(where: \.likely) else { return limit }
    let same = ConceptArt.find(bill.description).map { $0 == ConceptArt.find(limit.category) } ?? false
    return !same && (hint.written || alert.gap(from: bill) != nil) ? limit : nil
  }
  /// Once it has a limit by hand, Pepper does not ask about a bill.
  private var asksBill: Bool { !alert.hasMatches && asked == nil && limitID == nil }

  private var noun: String { alert.isIncome ? "ingreso" : "gasto" }
  private var links: [NoticeLink] { alert.links ?? [] }
  private var link: NoticeLink? { links.first { $0.key == chosen } }
  private var words: AlertChanges.Field { AlertDraft.concept(concept, from: alert.draft.concept) }
  /// The notice with the concept as it is being written.
  private var named: BankAlert {
    var copy = alert
    switch words {
    case .keep: break
    case .clear: copy.draft.concept = nil
    case .set(let text): copy.draft.concept = text
    }
    // The new words may name another one, and only the server knows it.
    if words != .keep { copy.suggested_category = nil }
    return copy
  }
  /// Without a merchant, the concept is its only name.
  private var nameless: Bool { named.draft.concept == nil && alert.draft.description == nil }
  private var wordsProblem: String? {
    nameless ? "Escribe un concepto." : AlertDraft.accepts(concept: concept) ? nil : AlertDraft.wordsRule
  }

  var body: some View {
    if let move {
      MoneyMovedSheet(move: move, model: dashboard, closed: finished).transition(.opacity)
    } else {
      review
    }
  }

  private var review: some View {
    ScrollViewReader { page in sheet(page) }
  }

  private func sheet(_ page: ScrollViewProxy) -> some View {
    PepperSheet(
      title: alert.hasMatches ? "Comparar movimientos" : "Revisar aviso",
      action: alert.hasMatches ? "Es el mismo · Descartar aviso" : "Confirmar " + noun,
      saving: model.saving, disabled: !alert.hasMatches && wordsProblem != nil,
      message: wordsProblem ?? model.error,
      submit: { Task { await (alert.hasMatches ? discard() : accept()) } },
      note: alert.isIncome && !alert.hasMatches ? BankAlert.ownMoney : nil
    ) {
      LinkHero(
        art: alert.isIncome ? .coin : .concept(named.title, category: alert.draft.description),
        from: .notice, to: link.map(alert.art))
      if let amount = alert.draft.amount, let currency = alert.draft.currency {
        LinkFigure(caption: caption, amount: amount, currency: currency).padding(.bottom, 14)
      }
      Group {
        if let asked {
          PepperNudge(
            options: [alert.option(asked, month: budget?.month)],
            chosen: Binding(get: { nil }, set: { pick($0) })
          ).id(asked.id)
        } else {
          PepperNudge(options: options, chosen: $chosen, suggests: asksBill)
        }
      }.padding(.bottom, 14)
      VStack(spacing: 8) {
        alert.accountFact(alert.isIncome ? "Entró en" : "Pagado con")
        if alert.draft.description != nil {
          BudgetLine().padding(.leading, 49)
          LinkFact(
            tile: ConceptArt.initial(alert.party.name) ?? "·", label: alert.party.label,
            text: alert.party.name)
        }
        BudgetLine().padding(.leading, 49)
        ConceptFact(concept: $concept, required: alert.draft.description == nil) {
          // Once the keyboard is up, the whole card stays over the button.
          Task {
            try? await Task.sleep(for: .milliseconds(400))
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
              page.scrollTo("facts", anchor: .bottom)
            }
          }
        }
        if !choice.limits.isEmpty || other != nil {
          BudgetLine().padding(.leading, 49)
          LimitFact(
            limit: choice[categoryID], category: other,
            limits: choice.limits.map { alert.option($0, month: budget?.month) },
            showsLeft: alert.isOf(budget?.month), pick: pick)
        }
      }.pepperCard().id("facts")
      if alert.hasMatches { matches }
      LinkRow(
        options: options, title: alert.isIncome ? "Asociar a un cobro" : "Asociar a un pago",
        other: alert.isIncome ? "Elegir otro cobro" : "Elegir otro pago",
        chosen: $chosen, suggests: asksBill)
      if alert.hasMatches {
        Button(alert.isIncome ? "Es otro ingreso propio" : "Es otro gasto") {
          confirmDistinct = true
        }.disabled(wordsProblem != nil).font(.headline).foregroundStyle(Color.pepper).frame(maxWidth: .infinity, minHeight: 50)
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

  private var caption: String {
    if let link {
      return (alert.isIncome ? "Va con tu cobro del " : "Va con tu pago del ")
        + LocalDay.text(link.due_on, format: "d MMM") + (alert.gap(from: link).map { " · " + $0 } ?? "")
    }
    let transfer = alert.party.label == "Para"
    return (alert.isIncome ? "Dinero recibido el " : transfer ? "Dinero enviado el " : "Gasto del ")
      + (alert.hasMatches ? alert.dateText ?? "" : alert.day)
  }

  private var options: [LinkOption] { links.map(alert.option) }
  /// A category it has and that has no limit.
  private var other: String? {
    guard link == nil, let categoryID, choice[categoryID] == nil else { return nil }
    return named.category(in: dashboard.data)?.name
  }

  @ViewBuilder private var matches: some View {
    Text("Mismo monto y cuenta, con menos de 24 horas de diferencia")
      .font(.footnote.weight(.semibold)).frame(maxWidth: .infinity, alignment: .leading)
      .padding(.top, 16)
    ForEach(alert.possible_duplicates, id: \.id) { item in
      match(item.description, "Ya registrado", item.occurred_at, item.amount.text(item.currency))
    }
    ForEach(alert.pending_matches, id: \.code) { item in
      match(item.description ?? "Sin comercio", "Otro aviso pendiente", item.occurred_at, nil)
    }
  }

  private func match(_ name: String, _ source: String, _ date: String?, _ amount: String?)
    -> some View
  {
    HStack {
      VStack(alignment: .leading, spacing: 2) {
        Text(name)
        Text([source, date.map { BankAlert.date($0) }]
          .compactMap { $0 }.joined(separator: " · "))
          .font(.footnote).foregroundStyle(Color.welcomeCaption)
      }
      Spacer(minLength: 6)
      if let amount { Text(amount).monospacedDigit() }
    }
    .padding(12).background(Color.pepperSand, in: RoundedRectangle(cornerRadius: 14))
    .padding(.top, 8)
  }

  private func accept() async {
    let link = link
    var named = named
    named.draft.category_id = categoryID
    named.suggested_category = nil
    let review = AlertReview.accept(alert, link: link?.ref, concept: words, category: category)
    switch await model.resolve(review, holding: true) {
    case .done:
      let result = MoneyMove(named, link: link, data: dashboard.data)
      guard let result else { return finished(nil) }
      withAnimation(reduceMotion ? nil : .easeOut(duration: 0.25)) { move = result }
    case .changed: finished(nil)
    case .failed: break
    }
  }
  private func discard() async {
    let outcome = await model.resolve(.discard(alert), success: "Aviso descartado.")
    if outcome != .failed { finished(nil) }
  }
}

struct AlertEditSheet: View {
  let alert: BankAlert
  let bank: String
  let model: InboxModel
  let data: Dashboard?
  let repository: DashboardRepository
  /// Says what the notice goes with once nothing is missing, to review it right away.
  let completed: (NoticeLink.Ref?) async -> Void
  let finished: () -> Void
  @State private var draft: AlertDraft
  @State private var chosen: String?
  @State private var before: AlertDraft?
  @State private var continuing = false
  @State private var categories: [ExpenseCategory] = []

  init(
    alert: BankAlert, bank: String, model: InboxModel, data: Dashboard?,
    repository: DashboardRepository, completed: @escaping (NoticeLink.Ref?) async -> Void,
    finished: @escaping () -> Void
  ) {
    self.alert = alert
    self.bank = bank
    self.model = model
    self.data = data
    self.repository = repository
    self.completed = completed
    self.finished = finished
    _draft = State(initialValue: AlertDraft(alert))
  }

  private var accounts: [Wallet] { draft.accounts(data?.accounts ?? [], banks: data?.banks ?? []) }
  private var incomplete: Bool { !alert.missing.isEmpty && !alert.isUnsupported }
  private var ready: Bool { incomplete && draft.changes() != nil && !draft.accountID.isEmpty }
  /// Only while something is missing: a complete notice asks when it is reviewed.
  private var links: [NoticeLink] {
    guard incomplete, !alert.hasMatches else { return [] }
    return (alert.links ?? []).filter {
      $0.currency == draft.currency && (draft.kind.isEmpty || ($0.kind ?? draft.kind) == draft.kind)
    }
  }
  private var link: NoticeLink? { links.first { $0.key == chosen } }
  private var options: [ExpenseCategory] { AlertDraft.categories(categories, kind: draft.kind) }

  var body: some View {
    PepperSheet(
      title: incomplete ? "Completar aviso" : "Editar aviso",
      action: ready ? "Continuar" : "Guardar cambios", saving: model.saving || continuing,
      disabled: draft.changes() == nil, message: draft.wordsProblem ?? model.error,
      submit: { Task { await save() } }
    ) {
      PepperAmount(label: "Monto", currency: draft.currency, amount: $draft.amount)
        .padding(.bottom, links.contains(where: \.likely) || link != nil ? 10 : 18)
      PepperNudge(options: links.map(alert.option), chosen: $chosen).padding(.bottom, 14)
      WordFields(label: draft.merchantLabel, merchant: $draft.merchant, concept: $draft.concept)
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
      if accounts.isEmpty {
        PepperRow(label: "Cuenta") { Text("Sin cuenta compatible") }
      } else {
        AccountPicker(
          label: "Cuenta", accounts: accounts, data: data,
          selection: Binding(
            get: { accounts.first { $0.id == draft.accountID }?.key ?? "" },
            set: { key in draft.accountID = accounts.first { $0.key == key }?.id ?? "" }))
      }
      if !options.isEmpty {
        PepperRow(label: "Categoría") {
          ExpenseCategoryPicker(
            categories: options, selection: $draft.categoryID, automatic: draft.kind == "expense")
        }
      }
      PepperRow(label: "Fecha") {
        DatePicker("Fecha", selection: $draft.date, in: ...Date.now).labelsHidden()
      }
      LinkRow(
        options: links.map(alert.option),
        title: draft.kind.isEmpty ? "Asociar a un cobro o pago"
          : draft.kind == "income" ? "Asociar a un cobro" : "Asociar a un pago",
        other: "Elegir otro", chosen: $chosen)
      Text(footer).font(.footnote).foregroundStyle(Color.welcomeCaption)
        .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 12)
    }
    .environment(\.timeZone, ProductDraft.zone).environment(\.locale, Locale(identifier: "es_DO"))
    .task { categories = await repository.expenseReferenceData().categories ?? [] }
    .onAppear(perform: matchAccount)
    .onChange(of: draft.currency) { matchAccount() }
    .onChange(of: chosen) { fill() }
    .onChange(of: draft.kind) {
      matchAccount()
      let ids = options.flatMap { [$0.id] + ($0.subcategories ?? []).map(\.id) }
      if !categories.isEmpty, !ids.contains(draft.categoryID) { draft.categoryID = "" }
    }
  }

  private var footer: String {
    guard accounts.isEmpty else { return "El aviso seguirá pendiente hasta que lo confirmes." }
    let digits = alert.draft.last_four.map { " terminada en " + $0 } ?? ""
    return "Agrega en Productos una cuenta de \(bank)\(digits) en \(draft.currency) para poder registrar este aviso."
  }

  /// Takes from the deposit or bill what the bank did not say, and gives it back when it is removed.
  private func fill() {
    if let before {
      draft.take(before)
      self.before = nil
    }
    guard let link = (alert.links ?? []).first(where: { $0.key == chosen }) else { return }
    before = draft
    draft.fill(from: link)
    if !accounts.contains(where: { $0.id == draft.accountID }),
      accounts.contains(where: { $0.id == link.account_id })
    {
      draft.accountID = link.account_id ?? ""
    }
    matchAccount()
  }

  /// Drops an account that no longer fits and selects the only possible one.
  private func matchAccount() {
    if accounts.contains(where: { $0.id == draft.accountID }) { return }
    draft.accountID = accounts.count == 1 ? accounts[0].id : ""
  }

  private func save() async {
    guard let changes = draft.changes() else { return }
    let (complete, ref) = (ready, link?.ref)
    let outcome = await model.resolve(
      .edit(alert, changes), success: "Cambios guardados. El aviso sigue pendiente.")
    guard outcome != .failed else { return }
    guard outcome == .done, complete else { return finished() }
    continuing = true
    await completed(ref)
    continuing = false
  }
}
