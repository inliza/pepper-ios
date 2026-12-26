import SwiftUI

/// Own money in every currency, estimated in pesos by the API with the user's rate or the central bank's.
struct Consolidated: Decodable, Sendable {
  struct Rate: Decodable, Sendable {
    let currency: String
    let rate: Amount
    let updated_at: String
    /// "bcrd" when it is the central bank's. Missing in the answers of an older server.
    var source: String?
    var official: Bool { source == "bcrd" }
    /// "24 dic", or "Banco Central, 24 dic".
    var origin: String {
      (official ? "Banco Central, " : "") + LocalDay.text(updated_at).lowercased()
    }
    /// "US$1 = RD$60.25"
    var text: String { Amount(value: 1).text(currency) + " = " + rate.text("DOP") }
  }
  let available_balance: Amount?
  let rates: [Rate]
  let missing: [String]
  /// The central bank's latest, also when the user has their own.
  var reference: [Reference]?
  struct Reference: Decodable, Sendable {
    let currency: String
    let rate: Amount
    let rate_date: String
  }
}

extension Dashboard {
  /// Currencies with a balance row, pesos first.
  var balanceCurrencies: [String] {
    let codes = positions.map(\.currency).sorted()
    return codes.filter { $0 == "DOP" } + codes.filter { $0 != "DOP" }
  }
  /// The currency whose rate the total needs or uses.
  var foreignCurrency: String? {
    consolidated?.missing.first ?? balanceCurrencies.first { $0 != "DOP" }
  }
  func rate(_ currency: String) -> Consolidated.Rate? {
    consolidated?.rates.first { $0.currency == currency }
  }
  func reference(_ currency: String) -> Consolidated.Reference? {
    consolidated?.reference?.first { $0.currency == currency }
  }
  /// What the total would be with another rate. Nil when a different currency lacks its own.
  func estimate(_ currency: String, rate: Decimal) -> Amount? {
    var total = Decimal.zero
    for position in positions where position.available_balance.value != 0 {
      let code = position.currency
      guard let factor = code == "DOP" ? 1 : code == currency ? rate : self.rate(code)?.rate.value
      else { return nil }
      total += position.available_balance.value * factor
    }
    var rounded = Decimal()
    NSDecimalRound(&rounded, &total, 2, .plain)
    return Amount(value: rounded)
  }
}

extension DashboardRepository {
  func saveRate(_ rate: String, currency: String) async throws {
    #if DEBUG && targetEnvironment(simulator)
      if ProcessInfo.processInfo.arguments.contains("-PepperDemoUITest") {
        await MainActor.run { DemoRate.value = rate }
        return
      }
    #endif
    try await save(
      "overview/exchange-rates", body: ["currency": currency, "rate": rate], method: "PUT")
  }
  /// Forgets the user's own rate.
  func useReferenceRate(_ currency: String) async throws {
    #if DEBUG && targetEnvironment(simulator)
      if ProcessInfo.processInfo.arguments.contains("-PepperDemoUITest") {
        await MainActor.run { DemoRate.value = nil }
        return
      }
    #endif
    let token = try await PepperSession.shared.bearer()
    _ = try await api.financeData(
      "overview/exchange-rates/" + currency, bearer: token, payload: nil, method: "DELETE")
  }
}

#if DEBUG && targetEnvironment(simulator)
  @MainActor enum DemoRate {
    static var value = ProcessInfo.processInfo.environment["PEPPER_TEST_RATE"]
    static let reference = ProcessInfo.processInfo.environment["PEPPER_TEST_REFERENCE"]
      .flatMap { Decimal(string: $0) }
      .map { Consolidated.Reference(currency: "USD", rate: Amount(value: $0), rate_date: "2026-12-24") }
    static func consolidated(_ positions: [Position]) -> Consolidated {
      let foreign = positions.map(\.currency).filter { $0 != "DOP" }
      guard let rate = value.flatMap({ Decimal(string: $0) }) ?? reference?.rate.value else {
        return Consolidated(available_balance: nil, rates: [], missing: foreign)
      }
      let known = Consolidated(
        available_balance: nil,
        rates: [.init(currency: "USD", rate: Amount(value: rate), updated_at: value == nil ? "2026-12-24T16:00:00.000Z" : Date.now.ISO8601Format(),
            source: value == nil ? "bcrd" : "user")],
        missing: [], reference: reference.map { [$0] })
      let total = Dashboard(positions: positions, consolidated: known).estimate("USD", rate: rate)
      return Consolidated(available_balance: total, rates: known.rates, missing: [], reference: known.reference)
    }
  }
#endif

struct RateSheet: View {
  let model: DashboardModel
  let currency: String
  @State private var rate: String
  @State private var saving = false
  @State private var error: String?
  @Environment(\.dismiss) private var dismiss

  init(model: DashboardModel, currency: String) {
    self.model = model
    self.currency = currency
    let current = model.data?.rate(currency)?.rate.value
    _rate = State(initialValue: current.map { NSDecimalNumber(decimal: $0).stringValue } ?? "")
  }

  private var current: Consolidated.Rate? { model.data?.rate(currency) }
  private var valid: String? { ProductDraft.decimal(rate, positive: true, rate: true) }
  /// Saving the bank's rate as it is would stop its daily update.
  private var unchanged: Bool {
    current?.official == true && valid.flatMap { Decimal(string: $0) } == current?.rate.value
  }
  private var estimate: Amount? {
    guard let valid, let value = Decimal(string: valid, locale: Locale(identifier: "en_US_POSIX"))
    else { return nil }
    return model.data?.estimate(currency, rate: value)
  }

  var body: some View {
    PepperSheet(
      title: currency == "USD" ? "Tasa del dólar" : "Tasa de " + currency, action: "Guardar tasa",
      saving: saving, disabled: valid == nil || unchanged, message: error,
      submit: { Task { await save() } }
    ) {
      VStack(spacing: 4) {
        Text("¿A cuántos pesos está " + Amount(value: 1).text(currency) + "?")
          .font(.subheadline).foregroundStyle(Color.welcomeCaption)
        HStack(spacing: 5) {
          Text("RD$").font(.title2.bold()).foregroundStyle(Color.welcomeCaption)
          PepperNumericField(text: $rate, title: "Pesos por unidad", rate: true, large: true)
        }
      }.frame(maxWidth: .infinity).padding(.vertical, 12)
      if let estimate {
        LabeledContent("Tu total estimado", value: "≈ " + estimate.text("DOP"))
          .frame(minHeight: 48)
      }
      if let reference = model.data?.reference(currency), current?.official != true {
        Button { Task { await save(reference: true) } } label: {
          OptionRow(
            "Usar la del Banco Central",
            detail: reference.rate.text("DOP") + " · " + LocalDay.text(reference.rate_date).lowercased()
              + ", se actualiza sola", symbol: "building.columns")
        }.buttonStyle(.plain).disabled(saving).padding(.top, 6)
          .accessibilityIdentifier("useReferenceRate")
      }
      Text(
        (current?.official == true
          ? "Popps usa la tasa de compra del Banco Central y la actualiza cada día. Si escribes otra, usa la tuya. "
          : "")
          + "Solo sirve para estimar tu total en pesos. No cambia tus saldos y tu banco puede darte otra tasa.")
        .font(.footnote).foregroundStyle(Color.welcomeCaption)
        .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 10)
    }.presentationDetents([.medium, .large])
  }

  private func save(reference: Bool = false) async {
    guard let valid = reference ? "" : valid, !saving else { return }
    saving = true
    error = nil
    defer { saving = false }
    do {
      if reference {
        try await model.repository.useReferenceRate(currency)
      } else {
        try await model.repository.saveRate(valid, currency: currency)
      }
      await model.reload()
      dismiss()
    } catch {
      self.error = "No se pudo guardar la tasa. Revisa la conexión e inténtalo de nuevo."
    }
  }
}
