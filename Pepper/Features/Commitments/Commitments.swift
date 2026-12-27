import SwiftUI

struct CommitmentMonth {
  let rows: [Payment]
  let later: [Payment]
  var pending: [Payment] { rows.filter { $0.remaining.value > 0 } }
  var paid: Decimal { rows.reduce(0) { $0 + ($1.paid?.value ?? 0) } }
  var remaining: Decimal { pending.reduce(0) { $0 + $1.remaining.value } }
  var progress: Double {
    let total = paid + remaining
    return total > 0 ? NSDecimalNumber(decimal: paid / total).doubleValue : 0
  }

  init(data: Dashboard, currency: String, now: Date = .now) {
    let month = String(ProductDraft.day(now).prefix(7)) + "-"
    let paidThisMonth = Set(data.paidThisMonth(now: now).map(\.id))
    let payments = data.payments.filter { $0.currency == currency }.sorted {
      ($0.remaining.value == 0 ? 1 : 0, $0.due_date, $0.id)
        < ($1.remaining.value == 0 ? 1 : 0, $1.due_date, $1.id)
    }
    rows = payments.filter {
      $0.due_date.hasPrefix(month) || ($0.overdue && $0.remaining.value > 0) || paidThisMonth.contains($0.id)
    }
    let shown = Set(rows.map(\.id))
    later = payments.filter { $0.remaining.value > 0 && !shown.contains($0.id) }
  }
}

struct PaymentsList: View {
  let model: DashboardModel
  @State private var selected: Payment?
  @State private var showingRecurring = false
  @State private var adding = false
  @State private var undo = TransactionUndo()
  @State private var currency = "DOP"

  var body: some View {
    let today = ProductDraft.day(.now)
    ScrollView {
      VStack(alignment: .leading, spacing: 20) {
        if let data = model.data {
          let codes = Set(data.currencies + data.payments.map(\.currency)).sorted()
          let code = codes.contains(currency) ? currency : codes.first ?? currency
          let month = CommitmentMonth(data: data, currency: code)
          HStack {
            Text(LocalDay.text(today, format: "MMMM yyyy"))
              .font(.subheadline).foregroundStyle(Color.welcomeCaption)
            Spacer()
            if codes.count > 1 {
              Picker("Moneda", selection: Binding(get: { code }, set: { currency = $0 })) {
                ForEach(codes, id: \.self) { Text($0).tag($0) }
              }.pickerStyle(.menu)
            }
          }
          overview(month, code: code)
          paymentList("Pagos del mes", rows: month.rows)
          Button {
            showingRecurring = true
          } label: {
            OptionRow("Gastos recurrentes", symbol: "calendar.badge.clock")
          }.buttonStyle(.plain)
          if !month.later.isEmpty { paymentList("Más adelante", rows: month.later) }
          if data.monthActivity == nil {
            Text("No se pudo comprobar el historial de pagos del mes.")
              .font(.footnote).foregroundStyle(Color.welcomeCaption)
          }
        } else if model.loading {
          ProgressView()
        }
        if let error = model.error { Text(error).foregroundStyle(Color.pepperError) }
      }.padding(20)
    }
    .background(Color.pepperHomeSurface).foregroundStyle(Color.ink)
    .safeAreaInset(edge: .top, spacing: 0) {
      TransactionUndoBanner(undo: undo) {
        Task {
          if await undo.undo(using: model.repository) { await model.reload() }
        }
      }.padding(.horizontal, 20)
    }
    .clearsMenu().navigationTitle("Pagos").navigationBarTitleDisplayMode(.inline).refreshable { await model.reload() }
    .toolbar {
      ToolbarItem(placement: .topBarTrailing) {
        Button { adding = true } label: { Image(systemName: "plus") }
          .accessibilityLabel("Agregar pago").disabled(model.data == nil)
      }
    }
    .hidePotts(selected != nil || showingRecurring || adding)
    .sheet(isPresented: $adding) {
      CommitmentEditor(model: model, currency: currency) {
        undo.present($0, for: nil)
        await model.reload()
      }
    }
    .sheet(isPresented: $showingRecurring) { RecurringExpenses(model: model) }
    .sheet(item: $selected) { PaymentSheet(bill: $0, model: model, undo: undo) }
  }

  private func overview(_ month: CommitmentMonth, code: String) -> some View {
    ViewThatFits(in: .horizontal) {
      HStack(spacing: 12) { paymentTotal(month, code: code); Spacer(minLength: 0); ring(month.progress) }
      VStack(alignment: .leading, spacing: 12) { paymentTotal(month, code: code); ring(month.progress) }
    }
    .padding(19).frame(maxWidth: .infinity, alignment: .leading)
    .background(Color.pepperChartSurface, in: RoundedRectangle(cornerRadius: 30))
  }

  private func paymentTotal(_ month: CommitmentMonth, code: String) -> some View {
    let count = month.pending.count
    return VStack(alignment: .leading, spacing: 5) {
      Text("Por pagar").foregroundStyle(Color.welcomeCaption)
      Text(Amount(value: month.remaining).text(code)).font(.largeTitle.bold()).monospacedDigit()
        .accessibilityIdentifier("commitmentTotal")
      Text(count == 0 ? "Todo al día" : count == 1 ? "1 pago pendiente" : "\(count) pagos pendientes")
        .font(.subheadline).foregroundStyle(Color.welcomeCaption)
    }
  }

  private func ring(_ progress: Double) -> some View {
    ZStack {
      Circle().strokeBorder(Color.pepperMintStrong, lineWidth: 10)
      Circle().trim(from: 0, to: progress).stroke(Color.pepperGold, style: StrokeStyle(lineWidth: 10, lineCap: .round))
        .padding(5).rotationEffect(.degrees(-90))
      Text(progress.formatted(.percent.precision(.fractionLength(0))))
        .font(.headline).monospacedDigit()
    }.frame(width: 86, height: 86)
      .accessibilityElement(children: .ignore)
      .accessibilityLabel("Progreso de pagos")
      .accessibilityValue(progress.formatted(.percent.precision(.fractionLength(0))))
  }

  private func paymentList(_ title: String, rows: [Payment]) -> some View {
    CardSection(title: title) {
      if rows.isEmpty {
        Text("Sin pagos este mes").foregroundStyle(Color.welcomeCaption)
      }
      ForEach(rows) { bill in
        if bill.id != rows.first?.id { BudgetLine() }
        paymentRow(bill)
      }
    }
  }

  private func paymentRow(_ bill: Payment) -> some View {
    let paid = bill.remaining.value == 0
    return PaymentRow(
      id: bill.id, name: bill.description,
      amount: (paid ? bill.amount ?? bill.remaining : bill.remaining).text(bill.currency),
      due: bill.due_date, paid: paid, overdue: bill.overdue, saving: bill.purpose == "savings",
      note: paid ? nil : bill.paid.flatMap { $0.value > 0 ? "Pagaste " + $0.text(bill.currency) : nil }
    ) { selected = bill }
  }
}

extension Payment {
  /// What to draw when the name says nothing.
  var kindOfConcept: String? {
    if purpose == "savings" { return "ahorro" }
    if source == "loan" { return "préstamo" }
    return source?.hasPrefix("card") == true ? "tarjeta" : nil
  }
}

struct CommitmentPosting {
  let bill: Payment
  let accounts: [Wallet]

  private var matching: [Wallet] { accounts.filter { $0.currency == bill.currency } }
  var savings: Bool { bill.purpose == "savings" }
  var debt: Wallet? { matching.first { $0.id == bill.account_id } }
  var requiresPrincipal: Bool { !savings && debt?.kind == "loan" }
  var savingsAccounts: [Wallet] { matching.filter { $0.is_savings == true && ["bank", "cash"].contains($0.kind) } }
  var sources: [Wallet] {
    if bill.account_id != nil && debt == nil && !savings { return [] }
    return matching.filter { wallet in
      let liquid = ["bank", "cash"].contains(wallet.kind)
      if savings { return liquid && wallet.is_savings != true }
      if debt != nil { return liquid }
      return liquid || wallet.kind == "credit_card"
    }
  }

  /// The amount to pay, or nil when it is not valid or exceeds what is still due.
  func paying(_ amount: String) -> Decimal? {
    guard let text = ProductDraft.decimal(amount, positive: true),
      let value = Decimal(string: text, locale: Locale(identifier: "en_US_POSIX")),
      value <= bill.remaining.value
    else { return nil }
    return value
  }

  func payment(source: Wallet, savingsAccount: Wallet?, amount: String, principal: String, requestID: String, at date: Date) -> [String: String]? {
    guard sources.contains(where: { $0.key == source.key }), let paid = paying(amount) else { return nil }
    let amount = NSDecimalNumber(decimal: paid).stringValue
    var body: [String: String] = [
      "kind": "expense", "account_id": source.id, "currency": bill.currency,
      "amount": amount, "description": bill.description, "commitment_id": bill.id,
      "occurred_at": date.ISO8601Format(), "external_id": "pepper-commitment:" + requestID,
    ]
    if savings {
      guard let savingsAccount, savingsAccounts.contains(where: { $0.key == savingsAccount.key }) else { return nil }
      body["kind"] = "transfer"
      body["destination_account_id"] = savingsAccount.id
    } else if let debt {
      switch debt.kind {
      case "loan":
        guard let value = ProductDraft.decimal(principal, positive: true),
          let share = Decimal(string: value, locale: Locale(identifier: "en_US_POSIX")),
          share <= paid
        else { return nil }
        body["kind"] = "loan_payment"
        body["destination_amount"] = value
      case "credit_card":
        body["kind"] = "card_payment"
      default:
        return nil
      }
      body["destination_account_id"] = debt.id
    }
    return body
  }
}

/// The payment sheet, with its result in the banner of the screen that opens it.
struct PaymentSheet: View {
  let bill: Payment
  let model: DashboardModel
  let undo: TransactionUndo
  /// What to pay now, when it is not everything.
  var suggested: Decimal?

  var body: some View {
    CommitmentPaymentSheet(
      bill: bill, model: model, suggested: suggested, saved: { transaction, left in
        undo.present(
          left > 0
            ? "Pago registrado. Quedan " + Amount(value: left).text(bill.currency) + "."
            : "Pago registrado.", for: transaction)
      },
      cancelled: { undo.present($0, for: nil) })
  }
}

private struct CommitmentPaymentSheet: View {
  let bill: Payment
  let model: DashboardModel
  let suggested: Decimal?
  let saved: (PostedTransaction?, Decimal) -> Void
  let cancelled: (String) -> Void
  @State private var cancelling = false
  @State private var requestID = UUID().uuidString
  @State private var sourceKey = ""
  @State private var destinationKey = ""
  @State private var amount = ""
  @State private var principal = ""
  @State private var position = 0.0
  @State private var confirm = false
  @State private var saving = false
  @State private var error: String?
  @State private var inbox: InboxModel
  @State private var chosen: String?
  @State private var move: MoneyMove?
  @Environment(\.dismiss) private var dismiss

  init(
    bill: Payment, model: DashboardModel, suggested: Decimal?, saved: @escaping (PostedTransaction?, Decimal) -> Void,
    cancelled: @escaping (String) -> Void
  ) {
    self.bill = bill
    self.model = model
    self.suggested = suggested
    self.saved = saved
    self.cancelled = cancelled
    _inbox = State(initialValue: InboxModel(api: model.repository))
  }

  private var notices: NoticeChoice { NoticeChoice(bill.link, in: inbox.items) }
  private var notice: BankAlert? { notices.alert(chosen) }

  private var posting: CommitmentPosting {
    CommitmentPosting(bill: bill, accounts: model.data?.accounts ?? [])
  }
  private var source: Wallet? { posting.sources.first { $0.key == sourceKey } }
  private var target: Wallet? { posting.savingsAccounts.first { $0.key == destinationKey } }
  private var payload: [String: String]? {
    source.flatMap { posting.payment(source: $0, savingsAccount: target, amount: amount, principal: principal, requestID: requestID, at: .now) }
  }

  var body: some View {
    if let move {
      MoneyMovedSheet(move: move, model: model) { model.settle($0, after: dismiss) }
    } else {
      form
    }
  }

  private var form: some View {
    let notices = notices
    let art = LinkArt.concept(bill.description, category: bill.kindOfConcept)
    return PepperSheet(
      title: bill.description, saving: saving || inbox.saving, message: error ?? inbox.error,
      menu: options
    ) {
      LinkHero(art: art, from: art, to: notice == nil ? nil : .notice)
      if let notice, let amount = notice.draft.amount {
        LinkFigure(
          caption: notices.caption("Pagado", notice), amount: amount, currency: bill.currency
        ).padding(.top, 8)
      } else {
        PepperAmount(label: "Monto a pagar", currency: bill.currency, amount: $amount, suggested: true)
        Text("Vence el " + LocalDay.text(bill.due_date, format: "d 'de' MMMM"))
          .font(.subheadline).foregroundStyle(Color.welcomeCaption)
        balance
      }
      PepperNudge(options: notices.options, chosen: $chosen).padding(.top, 12)
      Group {
        if let notice {
          notice.accountFact("Pagado con").pepperCard().padding(.vertical, 6)
        } else {
          accountPicker(label: "Sale de", accounts: posting.sources, selection: $sourceKey)
        }
      }.padding(.top, 8)
      LinkRow(
        options: notices.options, title: "Usar un aviso de la Bandeja", other: "Elegir otro aviso",
        chosen: $chosen)
      if posting.savings {
        accountPicker(label: "Cuenta de ahorro", accounts: posting.savingsAccounts, selection: $destinationKey)
      }
      if posting.requiresPrincipal {
        PepperAmount(label: "Capital pagado", currency: bill.currency, amount: $principal)
          .padding(.vertical, 10)
      }
      if notice == nil, let source, let balance = source.personal_balance, ["bank", "cash"].contains(source.kind) {
        LabeledContent("Saldo propio después", value: Amount(value: balance.value - (paid ?? 0)).text(bill.currency))
          .padding(.vertical, 10)
      }
      if notice == nil, posting.sources.isEmpty {
        Text("No hay una cuenta compatible para registrar este pago.")
          .font(.footnote).foregroundStyle(Color.welcomeCaption).padding(.vertical, 8)
      }
      if posting.savings && posting.savingsAccounts.isEmpty {
        Text("Agrega una cuenta de ahorro en " + bill.currency + " para registrar el traspaso.")
          .font(.footnote).foregroundStyle(Color.welcomeCaption).padding(.vertical, 8)
      }
      if saving { ProgressView("Guardando…").padding(.vertical, 12) }
      VStack(spacing: 5) {
        Text("Desliza para registrar el pago").font(.subheadline)
        Slider(value: $position, in: 0...1, onEditingChanged: { editing in
          if !editing {
            if position >= 0.92 && ready { confirm = true }
            position = 0
          }
        }).tint(Color.pepper)
          .accessibilityLabel("Desliza hasta el final para registrar el pago")
        Button("Revisar y registrar") { confirm = true }.font(.subheadline.weight(.semibold))
          .frame(minHeight: 44)
      }
      .padding(12).background(Color.pepperChartSurface, in: RoundedRectangle(cornerRadius: 24))
      .padding(.top, 12).disabled(!ready)
      Text("Popps registra el pago en tu historial.")
        .font(.footnote).foregroundStyle(Color.welcomeCaption).padding(.top, 9)
    }
    .task { await inbox.load() }
    .onAppear {
      if amount.isEmpty {
        amount = suggested.map { NSDecimalNumber(decimal: min($0, bill.remaining.value)).stringValue } ?? full
      }
      if posting.sources.count == 1 { sourceKey = posting.sources.first?.key ?? "" }
      if posting.savingsAccounts.count == 1 { destinationKey = posting.savingsAccounts.first?.key ?? "" }
    }
    .alert(recurring ? "¿Omitir este pago?" : "¿Quitar este pago?", isPresented: $cancelling) {
      Button(cancelLabel, role: .destructive) { Task { await cancel() } }
      Button("Volver", role: .cancel) {}
    } message: {
      Text(cancelMessage)
    }
    .confirmationDialog("¿Registrar este pago?", isPresented: $confirm, titleVisibility: .visible) {
      Button("Registrar pago") { Task { if let notice { await accept(notice) } else { await submit() } } }
      Button("Cancelar", role: .cancel) {}
    } message: {
      Text(confirmation)
    }
  }

  private var full: String { NSDecimalNumber(decimal: bill.remaining.value).stringValue }
  private var paid: Decimal? { posting.paying(amount) }
  private var left: Decimal { bill.remaining.value - (paid ?? 0) }
  private var ready: Bool { notice != nil || payload != nil }
  private var confirmation: String {
    if let notice, let link = notice.link(to: bill.link) {
      return [notice.draft.amount?.text(bill.currency), notice.accountText]
        .compactMap { $0 }.joined(separator: " · ") + (notice.gap(from: link).map { "\n" + $0.prefix(1).uppercased() + $0.dropFirst() + "." } ?? "")
    }
    return manualConfirmation
  }
  private var manualConfirmation: String {
    Amount(value: paid ?? 0).text(bill.currency) + (source.map { " · " + $0.name } ?? "")
      + (left > 0 ? "\nQuedarán " + Amount(value: left).text(bill.currency) + " pendientes." : "")
  }

  @ViewBuilder private var balance: some View {
    if let paid {
      if paid < bill.remaining.value {
        HStack(spacing: 4) {
          Text("Quedarán " + Amount(value: left).text(bill.currency) + " pendientes")
            .foregroundStyle(Color.welcomeCaption)
          Button("Pagar todo") { amount = full }.fontWeight(.semibold).frame(minHeight: 44)
        }.font(.subheadline)
      }
    } else if !amount.isEmpty {
      Text("Escribe un monto de hasta " + bill.remaining.text(bill.currency))
        .font(.subheadline).foregroundStyle(Color.pepperError).padding(.top, 6)
    }
  }

  private var recurring: Bool { bill.source == "recurring" }
  private var cancelLabel: String { recurring ? "Omitir pago" : "Quitar pago" }
  private var cancelMessage: String {
    let kept = (bill.paid?.value ?? 0) > 0 ? " Lo que ya pagaste se conserva en tu historial." : ""
    return (recurring
      ? "Solo se quita el del " + LocalDay.text(bill.due_date) + ". Los próximos siguen programados."
      : "Dejará de contar en lo que tienes por pagar.") + kept
  }
  private var options: AnyView? {
    guard bill.cancellable else { return nil }
    return AnyView(
      PepperActionsMenu(row: true) {
        Button(role: .destructive) { cancelling = true } label: {
          Label(cancelLabel, systemImage: "xmark.circle")
        }.tint(Color.pepperError)
      })
  }

  private func cancel() async {
    guard !saving else { return }
    saving = true
    error = nil
    defer { saving = false }
    do {
      try await model.repository.cancelCommitment(bill.id)
    } catch {
      self.error = "No pudimos cancelarlo. Revisa la conexión e inténtalo de nuevo."
      return
    }
    cancelled(recurring ? "Pago omitido." : "Pago quitado.")
    dismiss()
    await model.reload()
  }

  private func accountPicker(label: String, accounts: [Wallet], selection: Binding<String>) -> some View {
    AccountPicker(label: label, accounts: accounts, data: model.data, selection: selection)
  }

  /// Accepting the notice records the payment, so the money is counted once.
  private func accept(_ notice: BankAlert) async {
    guard let link = notice.link(to: bill.link) else { return }
    error = nil
    switch await inbox.resolve(.accept(notice, link: link.ref), holding: true) {
    case .done:
      move = MoneyMove(notice, link: link, data: model.data)
    case .changed:
      chosen = nil
      await inbox.load()
    case .failed: break
    }
  }

  private func submit() async {
    guard !saving, let payload else { return }
    let left = left
    saving = true
    error = nil
    defer { saving = false }
    do {
      let current = try await model.repository.commitments()
      guard current.contains(where: { $0.id == bill.id && $0.remaining.value == bill.remaining.value }) else {
        error = "El saldo de este pago cambió. Cierra esta vista y vuelve a revisar el pago."
        await model.reload()
        return
      }
      let transaction = try await model.repository.recordTransaction(payload, settleRemaining: left == 0)
      saved(transaction, left)
      dismiss()
      await model.reload()
    } catch {
      self.error = "No pudimos confirmar el pago. Revisa tus movimientos antes de volver a registrarlo."
    }
  }
}
