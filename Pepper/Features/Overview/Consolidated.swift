import SwiftUI

/// Own money in every currency, estimated in pesos by the API with the user's rate.
struct Consolidated: Decodable, Sendable {
  struct Rate: Decodable, Sendable {
    let currency: String
    let rate: Amount
    let updated_at: String
    /// "US$1 = RD$60.25"
    var text: String { Amount(value: 1).text(currency) + " = " + rate.text("DOP") }
  }
  let available_balance: Amount?
  let rates: [Rate]
  let missing: [String]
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
}

#if DEBUG && targetEnvironment(simulator)
  @MainActor enum DemoRate {
    static var value = ProcessInfo.processInfo.environment["PEPPER_TEST_RATE"]
    static func consolidated(_ positions: [Position]) -> Consolidated {
      let foreign = positions.map(\.currency).filter { $0 != "DOP" }
      guard let raw = value, let rate = Decimal(string: raw) else {
        return Consolidated(available_balance: nil, rates: [], missing: foreign)
      }
      let known = Consolidated(
        available_balance: nil,
        rates: [.init(currency: "USD", rate: Amount(value: rate), updated_at: Date.now.ISO8601Format())],
        missing: [])
      let total = Dashboard(positions: positions, consolidated: known).estimate("USD", rate: rate)
      return Consolidated(available_balance: total, rates: known.rates, missing: [])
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

  private var valid: String? { ProductDraft.decimal(rate, positive: true, rate: true) }
  private var estimate: Amount? {
    guard let valid, let value = Decimal(string: valid, locale: Locale(identifier: "en_US_POSIX"))
    else { return nil }
    return model.data?.estimate(currency, rate: value)
  }

  var body: some View {
    PepperSheet(
      title: currency == "USD" ? "Tasa del dólar" : "Tasa de " + currency, action: "Guardar tasa",
      saving: saving, disabled: valid == nil, message: error, submit: { Task { await save() } }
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
          .font(.body.weight(.semibold)).frame(minHeight: 48)
      }
      Text("Solo sirve para estimar tu total en pesos. No cambia tus saldos y tu banco puede darte otra tasa.")
        .font(.footnote).foregroundStyle(Color.welcomeCaption)
        .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 10)
    }.presentationDetents([.medium, .large])
  }

  private func save() async {
    guard let valid, !saving else { return }
    saving = true
    error = nil
    defer { saving = false }
    do {
      try await model.repository.saveRate(valid, currency: currency)
      await model.reload()
      dismiss()
    } catch {
      self.error = "No se pudo guardar la tasa. Revisa la conexión e inténtalo de nuevo."
    }
  }
}
