import SwiftUI

struct ExpectedDeposit: Decodable, Identifiable, Sendable {
  let income_schedule_id, description, currency, expected_on: String
  let amount: Amount
  let transaction_id: String?
  var account_id: String?
  var id: String { income_schedule_id + "/" + expected_on }

  func receipt(account: Wallet, amount: String, requestID: String, at date: Date) -> [String: String] {
    [
      "kind": "income", "account_id": account.id, "currency": currency,
      "amount": amount, "description": description, "occurred_at": date.ISO8601Format(),
      "external_id": "pepper-income:" + requestID,
      "income_schedule_id": income_schedule_id, "expected_on": expected_on,
    ]
  }
}

extension DashboardRepository {
  func expectedDeposits(month: String) async throws -> [ExpectedDeposit] {
    struct Period: Decodable, Sendable { let expected_deposits: [ExpectedDeposit] }
    #if DEBUG && targetEnvironment(simulator)
      if ProcessInfo.processInfo.arguments.contains("-PepperDemoUITest") {
        let json = ProcessInfo.processInfo.environment["PEPPER_TEST_DEPOSITS"] ?? "[]"
        return try JSONDecoder().decode([ExpectedDeposit].self, from: Data(json.utf8))
      }
    #endif
    let plan: [Period] = try await read("planning?month=" + month)
    return plan.flatMap(\.expected_deposits)
  }
}

struct IncomeScreen: View {
  let store: IncomeStore
  let model: DashboardModel
  @Binding var filter: MovementFilter
  let ask: () -> Void
  @State private var entry: EntryType?
  @State private var programming = false
  @State private var recording: ExpectedDeposit?
  @State private var deposits: [ExpectedDeposit]?
  @State private var failed = false
  @State private var undo = TransactionUndo()

  var body: some View {
    let today = ProductDraft.day(.now)
    let month = String(today.prefix(7))
    ScrollView {
      VStack(alignment: .leading, spacing: 20) {
        MovementsHeader(filter: $filter, label: "Registrar ingreso", add: { entry = .income })
        SectionHeader(title: LocalDay.text(today, format: "MMMM yyyy"))
        if let deposits {
          let pending = deposits.filter { $0.transaction_id == nil }
            .sorted { ($0.expected_on, $0.description) < ($1.expected_on, $1.description) }
          if let next = pending.first {
            nextDeposit(next, today: today)
            if pending.count > 1 {
              CardSection(title: "Después") {
                ForEach(pending.dropFirst()) { item in
                  if item.id != pending[1].id { BudgetLine() }
                  Button { recording = item } label: { depositRow(item) }
                    .buttonStyle(.plain)
                }
              }
            }
          } else {
            depositEmpty(deposits.isEmpty ? "Sin cobros programados este mes" : "Recibiste todo lo de este mes")
          }
        } else if failed {
          Text("No se pudieron consultar los cobros programados.").foregroundStyle(Color.welcomeCaption)
          Button("Reintentar") { Task { await load(month) } }
        } else {
          ProgressView("Cargando ingresos…")
        }
        received(month)
        VStack(spacing: 8) {
          Button { programming = true } label: {
            OptionRow("Programar ingreso recurrente", symbol: "calendar.badge.plus")
          }.buttonStyle(.plain)
          NavigationLink(value: IncomeRoute.list) {
            OptionRow("Ingresos recurrentes", symbol: "calendar.badge.clock")
          }.buttonStyle(.plain)
          if store.items.isEmpty && !store.loading && store.error == nil {
            Button(action: ask) { OptionRow(pepper: "Programar con Pepper") }.buttonStyle(.plain)
          }
        }
        if let error = store.error { Text(error).foregroundStyle(Color.pepperError) }
      }.padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 22)
    }
    .background(Color.pepperHomeSurface).foregroundStyle(Color.ink)
    .safeAreaInset(edge: .top, spacing: 0) {
      TransactionUndoBanner(undo: undo) {
        Task {
          if await undo.undo(using: model.repository) {
            await load(month)
            await model.reload()
          }
        }
      }.padding(.horizontal, 20)
    }
    .hidePotts(entry != nil || recording != nil || programming)
    .sheet(isPresented: $programming) {
      RecurringIncomeEditor(repository: model.repository, currency: model.currency) {
        await store.reload()
        await load(month)
        await model.reload()
      }
    }
    .sheet(item: $entry) { EntryForm(model: model, type: $0) }
    .sheet(item: $recording) { deposit in
      DepositSheet(deposit: deposit, model: model,
        preferredAccount: deposit.account_id
      ) { message, transaction in
        deposits?.removeAll { $0.id == deposit.id }
        undo.present(message, for: transaction)
      }
    }
    .task(id: "\(month)/\(model.revision)") { await load(month) }
    .refreshable {
      await model.reload()
      await load(month)
    }
  }

  private func nextDeposit(_ deposit: ExpectedDeposit, today: String) -> some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack(alignment: .top) {
        VStack(alignment: .leading, spacing: 4) {
          Text(deposit.expected_on < today ? "Cobro pendiente" : "Próximo cobro")
            .foregroundStyle(Color.welcomeCaption)
          Text(deposit.description)
          Text(deposit.amount.text(deposit.currency)).font(.largeTitle.bold()).monospacedDigit()
            .minimumScaleFactor(0.65)
          Text(LocalDay.text(deposit.expected_on, format: "d 'de' MMMM")
            + (deposit.expected_on == today ? " · Hoy" : ""))
            .font(.subheadline).foregroundStyle(Color.welcomeCaption)
        }
        Spacer(minLength: 4)
        ConceptIcon(name: deposit.description, category: "ingreso", size: 82)
      }
      Button("Ya lo recibí") { recording = deposit }.buttonStyle(PepperPrimaryButton())
    }
    .padding(19).frame(maxWidth: .infinity, alignment: .leading)
    .background(Color.pepperSand, in: RoundedRectangle(cornerRadius: 30))
  }

  private func depositEmpty(_ label: String) -> some View {
    HStack {
      Text(label).font(.title2.bold())
      Spacer(minLength: 8)
      HomeIllustration(asset: ConceptArt.moneda.asset, size: 72)
    }
    .padding(20).frame(maxWidth: .infinity)
    .background(Color.pepperSand, in: RoundedRectangle(cornerRadius: 30))
  }

  private func depositRow(_ deposit: ExpectedDeposit) -> some View {
    HStack(spacing: 11) {
      ConceptIcon(name: deposit.description, category: "ingreso", size: 38)
      VStack(alignment: .leading, spacing: 2) {
        Text(deposit.description).rowName()
        Text(LocalDay.text(deposit.expected_on)).font(.footnote).foregroundStyle(Color.welcomeCaption)
      }
      Spacer(minLength: 5)
      Text(deposit.amount.text(deposit.currency)).monospacedDigit()
    }.frame(minHeight: 48).contentShape(Rectangle())
  }

  private func received(_ month: String) -> some View {
    let all = model.data?.monthActivity ?? model.data?.received
    let rows = all.map { Movement.personal($0, kind: "income").filter { $0.day.hasPrefix(month + "-") } }
    let totals = Dictionary(grouping: rows ?? [], by: \.currency).mapValues {
      $0.reduce(Decimal.zero) { $0 + ($1.personal_amount?.value ?? 0) }
    }
    return CardSection(
      title: "Recibido",
      detail: totals.isEmpty ? nil
        : totals.keys.sorted().map { Amount(value: totals[$0] ?? 0).text($0) }.joined(separator: " y ")
    ) {
      if let data = model.data, let rows {
        if rows.isEmpty { Text("Sin ingresos recibidos este mes").foregroundStyle(Color.welcomeCaption) }
        ForEach(rows) { item in
          if item.id != rows.first?.id { BudgetLine() }
          HomeMovementRow(item: item, data: data, personal: true)
        }
      } else if !model.loading {
        Text("No se pudieron cargar los ingresos recibidos.").foregroundStyle(Color.welcomeCaption)
      }
    }
  }

  private func load(_ month: String) async {
    do {
      let next = try await model.repository.expectedDeposits(month: month)
      guard !Task.isCancelled else { return }
      deposits = next
      failed = false
    } catch {
      if !Task.isCancelled { failed = true }
    }
  }
}

private struct DepositSheet: View {
  let deposit: ExpectedDeposit
  let model: DashboardModel
  let preferredAccount: String?
  let saved: (String, PostedTransaction?) -> Void
  @State private var requestID = UUID().uuidString
  @State private var selected = ""
  @State private var amount = ""
  @State private var saving = false
  @State private var error: String?
  @State private var inbox: InboxModel
  @State private var chosen: String?
  @State private var move: MoneyMove?
  @Environment(\.dynamicTypeSize) private var size
  @Environment(\.dismiss) private var dismiss

  init(
    deposit: ExpectedDeposit, model: DashboardModel, preferredAccount: String?,
    saved: @escaping (String, PostedTransaction?) -> Void
  ) {
    self.deposit = deposit
    self.model = model
    self.preferredAccount = preferredAccount
    self.saved = saved
    _inbox = State(initialValue: InboxModel(api: model.repository))
  }

  private var notices: NoticeChoice { NoticeChoice(deposit.link, in: inbox.items) }

  private var wallets: [Wallet] {
    (model.data?.accounts ?? []).filter { $0.currency == deposit.currency && ["bank", "cash"].contains($0.kind) }
  }

  private var wallet: Wallet? { wallets.first { $0.key == selected } }
  private var value: String? { ProductDraft.decimal(amount, positive: true) }

  var body: some View {
    let notices = notices
    let notice = notices.alert(chosen)
    Group {
      if let move {
        MoneyMovedSheet(move: move, model: model) { model.settle($0, after: dismiss) }
      } else {
        form(notices, notice)
      }
    }
    .presentationDetents(
      size.isAccessibilitySize ? [.large] : [.height(notices.options.isEmpty && move == nil ? 540 : 600), .large])
    .task { await inbox.load() }
    .onAppear {
      amount = NSDecimalNumber(decimal: deposit.amount.value).stringValue
      selected = wallets.first { $0.id == preferredAccount }?.key
        ?? (wallets.count == 1 ? wallets.first?.key ?? "" : "")
    }
  }

  private func form(_ notices: NoticeChoice, _ notice: BankAlert?) -> some View {
    let art = LinkArt.concept(deposit.description, category: "ingreso")
    return PepperSheet(title: deposit.description, action: "Confirmar ingreso", saving: saving || inbox.saving,
      disabled: notice == nil && (wallet == nil || value == nil), message: error ?? inbox.error,
      submit: { Task { if let notice { await accept(notice) } else { await submit() } } },
      note: BankAlert.ownMoney
    ) {
      LinkHero(art: art, from: art, to: notice == nil ? nil : .notice)
      if let notice, let paid = notice.draft.amount {
        LinkFigure(
          caption: notices.caption("Recibido", notice), amount: paid, currency: deposit.currency
        ).padding(.top, 8).padding(.bottom, 14)
      } else {
        PepperAmount(
          label: "Monto recibido", currency: deposit.currency, amount: $amount,
          caption: "Cobro programado para el " + LocalDay.text(deposit.expected_on, format: "d MMM")
        ).padding(.bottom, 12)
      }
      PepperNudge(options: notices.options, chosen: $chosen).padding(.bottom, 8)
      if let notice {
        notice.accountFact("Entró en").pepperCard().padding(.vertical, 6)
      } else if wallets.isEmpty {
        Text("Agrega una cuenta bancaria o de efectivo en " + deposit.currency + ".")
          .font(.footnote).foregroundStyle(Color.welcomeCaption)
      } else {
        AccountPicker(label: "Entró en", accounts: wallets, data: model.data, selection: $selected)
      }
      LinkRow(
        options: notices.options, title: "Usar un aviso de la Bandeja", other: "Elegir otro aviso",
        chosen: $chosen)
    }
  }

  /// Accepting the notice records the deposit, so the money is counted once.
  private func accept(_ notice: BankAlert) async {
    error = nil
    switch await inbox.resolve(.accept(notice, link: deposit.link), holding: true) {
    case .done:
      move = MoneyMove(notice, link: notice.links?.first { $0.ref == deposit.link }, data: model.data)
    case .changed:
      chosen = nil
      await inbox.load()
    case .failed: break
    }
  }

  private func submit() async {
    guard !saving, let wallet, let value else { return }
    saving = true
    error = nil
    defer { saving = false }
    do {
      let transaction = try await model.repository.recordTransaction(
        deposit.receipt(account: wallet, amount: value, requestID: requestID, at: .now))
      saved("Ingreso registrado en " + wallet.name + ".", transaction)
      dismiss()
      await model.reload()
    } catch APIClient.APIError.conflict {
      if let current = try? await model.repository.expectedDeposits(month: String(deposit.expected_on.prefix(7))),
        current.contains(where: { $0.id == deposit.id && $0.transaction_id != nil })
      {
        saved("Este ingreso ya estaba registrado.", nil)
        dismiss()
        await model.reload()
      } else {
        error = "No pudimos confirmar el ingreso. Revisa los movimientos antes de reintentar."
      }
    } catch {
      self.error = "No pudimos confirmar el ingreso. Revisa la conexión e inténtalo de nuevo."
    }
  }
}
