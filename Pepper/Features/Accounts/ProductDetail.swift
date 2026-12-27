import SwiftUI

/// One product: its figure, what can be done with it and its movements.
struct ProductDetail: View {
  private enum Action: Identifiable {
    case pay(Wallet), bill(Payment), correct(Wallet), limit(Wallet), terms(Wallet), currency(String)
    case held, dates, loanDay, transfer, rename, institution, instalments
    var id: String {
      switch self {
      case .bill(let bill): "bill-" + bill.id
      case .pay(let card): "pay-" + card.key
      case .correct(let account): "correct-" + account.key
      case .limit(let card): "limit-" + card.key
      case .terms(let card): "terms-" + card.key
      default: String(describing: self)
      }
    }
  }
  /// One of the currencies of a card, for what is done in only one of them.
  private struct Choice {
    let wallets: [Wallet]
    let label: (Wallet) -> String
    let action: (Wallet) -> Action
  }
  let model: DashboardModel
  let key: String
  let jump: (PepperPlace) -> Void
  let ask: (String) -> Void
  @State private var action: Action?
  @State private var choice: Choice?
  @State private var notice = TransactionUndo()

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 20) {
        if let data = model.data, let account = data.accounts.first(where: { $0.key == key }) {
          hero(account, data)
          VStack(alignment: .leading, spacing: 7) {
            SectionHeader(title: "Opciones")
            VStack(spacing: 8) { options(account, data) }
          }
          if account.kind == "loan", let loan = data.loan(account) { terms(loan, account) }
          AccountActivity(accounts: data.currencies(of: account), model: model, data: data)
        } else if model.data != nil {
          Text("Este producto ya no está disponible.").foregroundStyle(Color.welcomeCaption)
        }
      }.padding(.horizontal, 20).padding(.top, 4).padding(.bottom, 22)
    }
    .background(Color.pepperHomeSurface).foregroundStyle(Color.ink)
    .clearsMenu().navigationTitle("").navigationBarTitleDisplayMode(.inline)
    .hidePotts(action != nil || choice != nil)
    .refreshable { await model.reload() }
    .safeAreaInset(edge: .top, spacing: 0) {
      TransactionUndoBanner(undo: notice) {
        Task { if await notice.undo(using: model.repository) { await model.reload() } }
      }.padding(.horizontal, 20)
    }
    .confirmationDialog(
      "¿En qué moneda?",
      isPresented: Binding(get: { choice != nil }, set: { if !$0 { choice = nil } }),
      titleVisibility: .visible, presenting: choice
    ) { choice in
      ForEach(choice.wallets, id: \.key) { wallet in
        Button(Self.named(wallet.currency) + " · " + choice.label(wallet)) {
          action = choice.action(wallet)
        }
      }
      Button("Cancelar", role: .cancel) {}
    }
    .sheet(item: $action) { item in
      if let account = model.data?.accounts.first(where: { $0.key == key }) {
        sheet(item, account)
      }
    }
  }

  @ViewBuilder private func sheet(_ item: Action, _ account: Wallet) -> some View {
    let saved = { (message: String) in notice.present(message, for: nil) }
    switch item {
    case .pay(let card): CardPaymentSheet(model: model, card: card, saved: saved)
    case .bill(let bill): PaymentSheet(bill: bill, model: model, undo: notice)
    case .correct(let account): CorrectionSheet(model: model, account: account, saved: saved)
    case .held: HeldMoneySheet(model: model, account: account, saved: saved)
    case .limit(let card): CardLimitSheet(model: model, card: card, saved: saved)
    case .terms(let card): CardTermsSheet(model: model, card: card, saved: saved)
    case .currency(let code): CardCurrencySheet(model: model, card: account, currency: code, saved: saved)
    case .dates:
      CardDatesSheet(
        model: model, card: account, current: model.data?.cardDates(account), saved: saved)
    case .loanDay:
      if let loan = model.data?.loan(account) { LoanDaySheet(model: model, loan: loan, saved: saved) }
    case .transfer: TransferSheet(model: model, source: key, saved: saved)
    case .rename: RenameSheet(model: model, account: account, saved: saved)
    case .institution: InstitutionSheet(model: model, account: account, saved: saved)
    case .instalments: ProductSheet(model: model, kind: .loan, existing: account)
    }
  }

  private func hero(_ account: Wallet, _ data: Dashboard) -> some View {
    let wallets = data.currencies(of: account)
    return VStack(alignment: .leading, spacing: 4) {
      Text(account.titled).font(.subheadline).foregroundStyle(Color.heroCaption)
        .accessibilityAddTraits(.isHeader)
      ForEach(wallets, id: \.key) { account in
        let first = account.key == wallets.first?.key
        let suffix = first ? "" : account.currency
        if !first {
          Rectangle().fill(.white.opacity(0.23)).frame(height: 1).padding(.vertical, 8)
        }
        Text(account.debt.map { Amount(value: $0).text(account.currency) } ?? account.amountLabel)
          .heroFigure()
          .accessibilityLabel(account.amountLabel).accessibilityIdentifier("productAmount" + suffix)
        Text(subtitle(account, data)).font(.footnote).monospacedDigit()
          .foregroundStyle(Color.heroCaption).accessibilityIdentifier("productDetail" + suffix)
      }
      if let bank = data.bank(of: account), bank != account.name {
        Text(bank).font(.footnote).foregroundStyle(Color.heroCaption)
      }
    }.heroCard()
  }

  private func subtitle(_ account: Wallet, _ data: Dashboard) -> String {
    let code = account.currency
    switch account.kind {
    case "credit_card":
      guard let left = account.balance?.value else { return "Debes" }
      return left < 0
        ? "Debes · te pasaste del límite por " + Amount(value: -left).text(code)
        : "Debes · te quedan " + Amount(value: left).text(code) + " de límite"
    case "loan":
      return data.loan(account).map { "Debes · cuota de " + $0.fee.text(code) } ?? "Debes"
    case "receivable": return "Por cobrar"
    default:
      guard account.held > 0 else { return "Disponible" }
      let owners = (data.custody ?? []).filter {
        $0.account_id == account.id && $0.currency == code && $0.amount.value > 0
      }
      let names = Set(owners.map(\.title))
      let whose = names.count == 1 && owners.first?.kind != "pending" ? names.first : nil
      return "Tuyo · otros " + Amount(value: account.held).text(code)
        + (whose.map { " son de " + $0 } ?? " no son tuyos o están por identificar")
    }
  }

  @ViewBuilder private func options(_ account: Wallet, _ data: Dashboard) -> some View {
    switch account.kind {
    case "credit_card":
      if let plan = data.cardPlan, plan.useful, plan.cards.contains(where: { $0.account_id == account.id }) {
        NavigationLink { CardPlanScreen(model: model, undo: notice) } label: {
          OptionRow(
            "Plan de tarjetas", detail: account.pauseText(data) ?? "Cuánto pagar y cuándo terminas",
            symbol: "chart.line.downtrend.xyaxis")
        }.buttonStyle(.plain)
      }
      let cards = data.currencies(of: account).filter { $0.debt != nil }
      let owed = cards.filter { ($0.debt ?? 0) > 0 }
      if !owed.isEmpty {
        option("Marcar como pagada", "Registra el pago desde tu cuenta", "checkmark") {
          choose(owed, label: Self.owes) { card in
            data.pending(card.currency).first { $0.account_id == card.id }.map { .bill($0) }
              ?? .pay(card)
          }
        }
      }
      if !cards.isEmpty {
        option("Corregir lo que debes", "Si no coincide con tu banco", "equal") {
          choose(cards, label: Self.owes) { .correct($0) }
        }
        option("Cambiar límite", data.limits(of: account), "arrow.up.arrow.down") {
          choose(cards, label: { $0.credit_limit?.text($0.currency) ?? "" }) { .limit($0) }
        }
        option("Pago mínimo y tasa", cards.compactMap(\.termsText).first ?? "Para tu plan de pagos", "percent") {
          choose(cards, label: { $0.termsText ?? "sin datos" }) { .terms($0) }
        }
        if cards.count == 1 {
          let code = account.currency == "DOP" ? "USD" : "DOP"
          option(
            "Agregar " + Self.named(code).lowercased(), "Si la misma tarjeta tiene otra deuda", "plus"
          ) { action = .currency(code) }
        }
      }
      option("Corte y pago", data.cardDates(account)?.text ?? "Agregar fechas", "calendar") {
        action = .dates
      }
    case "loan":
      if let loan = data.loan(account) {
        option("Ver la cuota", "En Presupuesto, Deudas", "calendar") { jump(.debts) }
        option("Cambiar día de pago", loan.day.map(LoanDay.text), "calendar.badge.clock") {
          action = .loanDay
        }
      } else {
        option("Completar cuotas", "Monto original, tasa y fecha", "calendar.badge.plus") {
          action = .instalments
        }
      }
      if account.balance != nil {
        option("Corregir lo que debes", "Si no coincide con tu banco", "equal") {
          action = .correct(account)
        }
      }
    case "bank", "cash":
      if account.balance != nil {
        option(
          "Corregir balance",
          account.kind == "cash" ? "Si no coincide con lo que tienes" : "Si no coincide con tu banco",
          "equal"
        ) { action = .correct(account) }
        // Without this list a change could forget what someone already has.
        if data.custody != nil {
          option(
            "Dinero de otros",
            account.held > 0
              ? Amount(value: account.held).text(account.currency) + " no son tuyos"
              : "Si una parte no es tuya", "person"
          ) { action = .held }
        }
      }
      if TransferDraft.accounts(data.accounts).count > 1 {
        option("Transferir", "A otra de tus cuentas", "arrow.left.arrow.right") { action = .transfer }
      }
    default: EmptyView()
    }
    option("Cambiar nombre", nil, "pencil") { action = .rename }
    if ["bank", "credit_card", "loan"].contains(account.kind) {
      option("Banco y últimos dígitos", "Para reconocer sus avisos", "building.columns") {
        action = .institution
      }
    }
    if let phrase = Self.phrase(account) {
      Button { ask(phrase) } label: {
        OptionRow(pepper: "Pedírselo a Pepper", detail: "«" + phrase + "»")
      }.buttonStyle(.plain)
    }
  }

  static func named(_ currency: String) -> String {
    currency == "DOP" ? "Pesos" : currency == "USD" ? "Dólares" : currency
  }
  private static func owes(_ card: Wallet) -> String {
    "debes " + Amount(value: card.debt ?? 0).text(card.currency)
  }
  /// Asks for the currency only when there is more than one.
  private func choose(
    _ wallets: [Wallet], label: @escaping (Wallet) -> String, action next: @escaping (Wallet) -> Action
  ) {
    if wallets.count == 1 {
      action = next(wallets[0])
    } else {
      choice = Choice(wallets: wallets, label: label, action: next)
    }
  }

  /// A correction with today's figure, ready to edit in the chat.
  static func phrase(_ account: Wallet) -> String? {
    guard let current = BalanceCorrection.current(account) else { return nil }
    let amount = Amount(value: max(0, current)).text(account.currency)
    func named(_ kind: String, _ pattern: String) -> String {
      account.name.lowercased().hasPrefix(pattern) ? account.name : kind + " " + account.name
    }
    switch account.kind {
    case "credit_card": return "La deuda de mi \(named("tarjeta", "tarjeta")) es \(amount)"
    case "loan": return "La deuda de mi \(named("préstamo", "préstamo")) es \(amount)"
    case "bank", "cash": return "El balance de \(account.name) es \(amount)"
    default: return nil
    }
  }

  private func option(
    _ title: String, _ detail: String?, _ symbol: String, action: @escaping () -> Void
  ) -> some View {
    Button(action: action) { OptionRow(title, detail: detail, symbol: symbol) }.buttonStyle(.plain)
  }

  private func terms(_ loan: LoanBody, _ account: Wallet) -> some View {
    CardSection(title: "Cuotas") {
      term("Cuota mensual", loan.fee.text(account.currency))
      BudgetLine()
      term("Tasa anual", (Decimal(string: loan.annual_rate) ?? 0).formatted() + " %")
      BudgetLine()
      if let day = loan.day {
        term("Día de pago", LoanDay.text(day))
        BudgetLine()
      }
      term("Próxima cuota", LocalDay.text(loan.upcoming, format: "d MMM yyyy").lowercased())
      if let last = loan.last_due_date {
        BudgetLine()
        term("Última cuota", LocalDay.text(last, format: "d MMM yyyy").lowercased())
      }
    }
  }
  private func term(_ name: String, _ value: String) -> some View {
    AdaptiveRow { Text(name) } value: { Text(value).monospacedDigit().foregroundStyle(Color.welcomeCaption) }
      .frame(minHeight: 32)
  }
}

private struct InstitutionSheet: View {
  let model: DashboardModel
  let account: Wallet
  let saved: (String) -> Void
  @State private var institution = ""
  @State private var digits = ""
  @State private var saving = false
  @State private var error: String?
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    PepperSheet(
      title: account.name, action: "Guardar", saving: saving,
      disabled: institution.isEmpty || digits.wholeMatch(of: /[0-9]{4}/) == nil, message: error,
      submit: { Task { await save() } }
    ) {
      InstitutionFields(banks: model.data?.banks ?? [], institution: $institution, digits: $digits)
      Text("Se aplica a todas las monedas de este producto. Con estos datos Popps sabe a cuál pertenece cada aviso de tu banco.")
        .font(.footnote).foregroundStyle(Color.welcomeCaption)
        .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 10)
    }
    .presentationDetents([.medium, .large])
    .onAppear {
      institution = account.institution_id ?? ""
      digits = account.last_four_digits ?? ""
    }
  }

  private func save() async {
    guard !saving else { return }
    saving = true
    error = nil
    defer { saving = false }
    do {
      try await model.repository.save(
        "accounts/" + account.id + "/identity",
        body: ["institution_id": institution, "last_four_digits": digits], method: "PATCH")
      saved("Banco guardado.")
      dismiss()
      await model.reload()
    } catch {
      self.error = "No pudimos guardar el banco. Revisa la conexión e inténtalo de nuevo."
    }
  }
}
