import SwiftUI

struct TransferDraft {
  var amount = ""
  var received = ""
  var description = ""
  var date = Date.now

  static func number(_ text: String) -> Decimal? {
    ProductDraft.decimal(text, positive: true).flatMap {
      Decimal(string: $0, locale: Locale(identifier: "en_US_POSIX"))
    }
  }
  static func accounts(_ all: [Wallet]) -> [Wallet] {
    all.filter { ["bank", "cash"].contains($0.kind) }
  }
  /// One account may hold several currencies, so it can also be the destination of an exchange.
  static func destinations(from source: Wallet?, in all: [Wallet]) -> [Wallet] {
    accounts(all).filter { $0.key != source?.key }
  }

  func remaining(in source: Wallet) -> Decimal? {
    guard let total = Self.number(amount), let own = source.personal_balance else { return nil }
    return own.value - total
  }

  /// A regular transfer only moves own money. Third-party funds keep their beneficiary through custody.
  func takesReservedFunds(from source: Wallet) -> Bool {
    guard let left = remaining(in: source), left < 0,
      let balance = source.balance, let own = source.personal_balance
    else { return false }
    return balance.value > own.value
  }

  /// Resulting rate, read as how many units buy one of the more valuable currency.
  func rate(from source: Wallet, to target: Wallet) -> String? {
    guard source.currency != target.currency, let sent = Self.number(amount),
      let got = Self.number(received)
    else { return nil }
    let (many, few, high, low) =
      sent >= got
      ? (source.currency, target.currency, sent, got) : (target.currency, source.currency, got, sent)
    var value = high / low
    var rounded = Decimal()
    NSDecimalRound(&rounded, &value, 2, .plain)
    return Amount(value: rounded).text(many) + " por " + Amount(value: 1).text(few)
  }

  func payload(from source: Wallet, to target: Wallet, requestID: String, now: Date = .now)
    -> [String: String]?
  {
    guard Self.accounts([source, target]).count == 2, source.key != target.key,
      let value = ProductDraft.decimal(amount, positive: true), !takesReservedFunds(from: source),
      let occurred = LocalDay.timestamp(date, now: now)
    else { return nil }
    let text = description.trimmingCharacters(in: .whitespacesAndNewlines)
    guard text.utf16.count <= 250 else { return nil }
    let exchange = source.currency != target.currency
    var body = [
      "kind": exchange ? "exchange" : "transfer", "account_id": source.id,
      "currency": source.currency, "amount": value,
      "destination_account_id": target.id, "destination_currency": target.currency,
      "description": text.isEmpty
        ? (exchange ? "Cambio a " : "Transferencia a ") + target.name : text,
      "occurred_at": occurred, "external_id": "pepper-transfer:" + requestID,
    ]
    if exchange {
      guard let got = ProductDraft.decimal(received, positive: true) else { return nil }
      body["destination_amount"] = got
    }
    return body
  }
}

struct TransferSheet: View {
  let model: DashboardModel
  let saved: (String) -> Void
  @State private var draft = TransferDraft()
  @State private var sourceKey: String
  @State private var targetKey = ""
  @State private var requestID = UUID().uuidString
  @State private var confirm = false
  @State private var saving = false
  @State private var error: String?
  @Environment(\.dismiss) private var dismiss

  init(model: DashboardModel, source: String = "", saved: @escaping (String) -> Void) {
    self.model = model
    self.saved = saved
    _sourceKey = State(initialValue: source)
  }

  private var all: [Wallet] { model.data?.accounts ?? [] }
  private var source: Wallet? { TransferDraft.accounts(all).first { $0.key == sourceKey } }
  private var targets: [Wallet] { TransferDraft.destinations(from: source, in: all) }
  private var target: Wallet? { targets.first { $0.key == targetKey } }
  private var payload: [String: String]? {
    guard let source, let target else { return nil }
    return draft.payload(from: source, to: target, requestID: requestID)
  }
  private var exchanging: Bool {
    guard let source, let target else { return false }
    return source.currency != target.currency
  }
  private var reservesSavings: Bool {
    guard let source, let target, target.is_savings == true, !exchanging else { return false }
    return model.data?.pending(source.currency).contains { $0.purpose == "savings" } ?? false
  }

  var body: some View {
    PepperSheet(
      title: "Transferir entre cuentas", action: exchanging ? "Registrar cambio" : "Registrar transferencia",
      saving: saving, disabled: payload == nil, message: error, submit: { confirm = true }
    ) {
      PepperAmount(
        label: exchanging ? "Monto que sale" : "Monto", currency: source?.currency ?? model.currency,
        amount: $draft.amount
      ).padding(.bottom, 14)
      picker("Desde", accounts: TransferDraft.accounts(all), selection: $sourceKey)
      picker("Hacia", accounts: targets, selection: $targetKey)
      if exchanging, let target {
        PepperAmount(
          label: "Monto que recibes", currency: target.currency, amount: $draft.received
        ).padding(.vertical, 10)
        if let source, let rate = draft.rate(from: source, to: target) {
          LabeledContent("Tasa resultante", value: rate).padding(.vertical, 8)
        }
      }
      PepperRow(label: "Concepto") { TextField("Opcional", text: $draft.description) }
      PepperRow(label: "Fecha") {
        DatePicker("Fecha", selection: $draft.date, in: ...Date.now, displayedComponents: .date)
          .labelsHidden()
      }
      if let source, let left = draft.remaining(in: source) {
        if draft.takesReservedFunds(from: source) {
          note("Supera tu dinero en esta cuenta. El resto es de terceros o está por identificar.", error: true)
        } else {
          LabeledContent("Te queda en " + source.name, value: Amount(value: left).text(source.currency))
            .foregroundStyle(left < 0 ? Color.pepperError : Color.ink).padding(.vertical, 10)
        }
      }
      if reservesSavings {
        note("Si es un ahorro programado, regístralo desde Compromisos.")
      }
      note("Pepper lo registra en tu historial. No mueve dinero en tu banco.")
    }
    .environment(\.timeZone, ProductDraft.zone).environment(\.locale, Locale(identifier: "es_DO"))
    .onAppear(perform: chooseOnlyTarget)
    .onChange(of: sourceKey) {
      if target == nil { targetKey = "" }
      chooseOnlyTarget()
    }
    .onChange(of: targetKey) { draft.received = "" }
    .confirmationDialog(
      exchanging ? "¿Registrar este cambio?" : "¿Registrar esta transferencia?",
      isPresented: $confirm, titleVisibility: .visible
    ) {
      Button(exchanging ? "Confirmar cambio" : "Confirmar transferencia") { Task { await submit() } }
      Button("Cancelar", role: .cancel) {}
    } message: {
      Text(summary)
    }
  }

  private var summary: String {
    guard let source, let target, let sent = TransferDraft.number(draft.amount) else { return "" }
    var parts = [Amount(value: sent).text(source.currency), name(source) + " → " + name(target)]
    if exchanging, let got = TransferDraft.number(draft.received) {
      parts.append("Recibes " + Amount(value: got).text(target.currency))
    }
    parts.append(LocalDay.text(ProductDraft.day(draft.date)))
    return parts.joined(separator: " · ")
  }

  private func chooseOnlyTarget() {
    if source != nil && targets.count == 1 { targetKey = targets[0].key }
  }

  private func name(_ wallet: Wallet) -> String { model.data?.label(wallet) ?? wallet.name }

  private func picker(_ label: String, accounts: [Wallet], selection: Binding<String>) -> some View {
    PepperRow(label: label) {
      Picker(label, selection: selection) {
        Text("Elige una cuenta").tag("")
        ForEach(accounts, id: \.key) { Text(name($0) + " · " + $0.currency).tag($0.key) }
      }.labelsHidden()
    }
  }

  private func note(_ text: String, error: Bool = false) -> some View {
    Text(text).font(.footnote).foregroundStyle(error ? Color.pepperError : Color.welcomeCaption)
      .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 8)
  }

  private func submit() async {
    guard !saving, let payload else { return }
    let exchange = exchanging
    saving = true
    error = nil
    defer { saving = false }
    do {
      _ = try await model.repository.recordTransaction(payload)
      saved(exchange ? "Cambio registrado." : "Transferencia registrada.")
    } catch APIClient.APIError.conflict {
      // An earlier attempt with this identifier was stored even though its response was lost.
      saved("Este movimiento ya estaba registrado. Revisa sus datos.")
    } catch APIClient.APIError.unauthorized {
      error = "Tu sesión venció. Cierra sesión y vuelve a entrar."
      return
    } catch {
      self.error = "No pudimos confirmar el movimiento. Puedes reintentar sin duplicarlo."
      return
    }
    dismiss()
    await model.reload()
  }
}
