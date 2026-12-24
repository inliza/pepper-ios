import SwiftUI

struct IncomeProjection: Decodable, Identifiable, Sendable {
  let expected_on: String
  let amount: Amount
  let currency: String
  var id: String { expected_on }
}

extension DashboardRepository {
  func incomeProjection(_ rule: RecurringIncome) async throws -> [IncomeProjection] {
    #if DEBUG && targetEnvironment(simulator)
      if ProcessInfo.processInfo.arguments.contains("-PepperDemoUITest") {
        return rule.upcoming().map { IncomeProjection(expected_on: $0, amount: rule.amount, currency: rule.currency) }
      }
    #endif
    return try await read("planning/incomes/" + rule.id + "/projection")
  }

  func patchRecurring<T: Encodable & Sendable>(_ path: String, _ body: T, method: String = "PATCH") async throws {
    let token = try await PepperSession.shared.bearer()
    _ = try await api.financeData(path, bearer: token, payload: JSONEncoder().encode(body), method: method)
  }
}

enum IncomeWeekday: Int, CaseIterable, Identifiable {
  case monday = 1, tuesday, wednesday, thursday, friday, saturday, sunday
  var id: Int { rawValue }
  var label: String {
    switch self {
    case .monday: "Lunes"
    case .tuesday: "Martes"
    case .wednesday: "Miércoles"
    case .thursday: "Jueves"
    case .friday: "Viernes"
    case .saturday: "Sábado"
    case .sunday: "Domingo"
    }
  }
}

private struct IncomeTermsPatch: Encodable, Sendable {
  let description, amount, frequency: String?
  let changingEnd: Bool
  let pay_day, second_day, weekday: Int?
  let ends_on, effective_on, starts_on, external_id, currency: String?

  private enum CodingKeys: String, CodingKey {
    case description, amount, frequency, pay_day, second_day, weekday, ends_on, effective_on
    case starts_on, external_id, currency
  }

  func encode(to encoder: Encoder) throws {
    var body = encoder.container(keyedBy: CodingKeys.self)
    try body.encodeIfPresent(description, forKey: .description)
    try body.encodeIfPresent(amount, forKey: .amount)
    try body.encodeIfPresent(frequency, forKey: .frequency)
    try body.encodeIfPresent(pay_day, forKey: .pay_day)
    try body.encodeIfPresent(second_day, forKey: .second_day)
    try body.encodeIfPresent(weekday, forKey: .weekday)
    try body.encodeIfPresent(effective_on, forKey: .effective_on)
    try body.encodeIfPresent(starts_on, forKey: .starts_on)
    try body.encodeIfPresent(external_id, forKey: .external_id)
    try body.encodeIfPresent(currency, forKey: .currency)
    if starts_on == nil && changingEnd { try body.encode(ends_on, forKey: .ends_on) }
    if starts_on != nil { try body.encodeIfPresent(ends_on, forKey: .ends_on) }
  }
}

struct RecurringIncomeEditor: View {
  let rule: RecurringIncome?
  let repository: DashboardRepository
  let saved: () async -> Void
  @State private var description: String
  @State private var amount: String
  @State private var frequency: String
  @State private var first: Int
  @State private var second: Int
  @State private var weekday: IncomeWeekday
  @State private var currency: String
  @State private var effective: Date
  @State private var hasEnd: Bool
  @State private var end: Date
  @State private var externalID = UUID().uuidString
  @State private var saving = false
  @State private var error: String?
  @Environment(\.dismiss) private var dismiss

  init(rule: RecurringIncome? = nil, repository: DashboardRepository,
    currency: String = "DOP", saved: @escaping () async -> Void
  ) {
    self.rule = rule
    self.repository = repository
    self.saved = saved
    _description = State(initialValue: rule?.description ?? "")
    _amount = State(initialValue: rule.map { NSDecimalNumber(decimal: $0.amount.value).stringValue } ?? "")
    _frequency = State(initialValue: rule?.frequency ?? "monthly")
    _first = State(initialValue: rule?.pay_day ?? 1)
    _second = State(initialValue: rule?.second_day ?? 31)
    _weekday = State(initialValue: IncomeWeekday(rawValue: rule?.weekday ?? 1) ?? .monday)
    _currency = State(initialValue: rule?.currency ?? currency)
    let start = rule?.effective_on.flatMap { PottsDecision.date($0 + "T12:00:00-04:00") }
    _effective = State(initialValue: start.map { max($0, .now) } ?? .now)
    _hasEnd = State(initialValue: rule?.ends_on != nil)
    _end = State(initialValue: rule?.ends_on.flatMap { PottsDecision.date($0 + "T12:00:00-04:00") } ?? .now)
  }

  private var patch: IncomeTermsPatch? {
    let name = description.trimmingCharacters(in: .whitespacesAndNewlines)
    let ending = hasEnd ? ProductDraft.day(end) : nil
    let date = ProductDraft.day(effective)
    guard !name.isEmpty, name.count <= 150,
      let value = ProductDraft.decimal(amount, positive: true),
      date >= ProductDraft.day(.now), ending.map({ $0 >= (rule?.starts_on ?? date) }) ?? true
    else { return nil }
    let changeDays = rule?.frequency != frequency || (frequency == "weekly"
      ? rule?.weekday != weekday.rawValue
      : rule?.pay_day != first || (frequency == "semimonthly" && rule?.second_day != second))
    let changedDescription = rule?.description != name ? name : nil
    let originalAmount = rule.map { NSDecimalNumber(decimal: $0.amount.value).stringValue }
    let changedAmount = originalAmount != NSDecimalNumber(string: value).stringValue ? value : nil
    let changeEnd = rule?.ends_on != ending
    guard rule == nil || changedDescription != nil || changedAmount != nil || changeDays || changeEnd
    else { return nil }
    return IncomeTermsPatch(description: changedDescription, amount: changedAmount,
      frequency: changeDays ? frequency : nil, changingEnd: changeEnd,
      pay_day: changeDays && frequency != "weekly" ? first : nil,
      second_day: changeDays && frequency == "semimonthly" ? second : nil,
      weekday: changeDays && frequency == "weekly" ? weekday.rawValue : nil, ends_on: ending,
      effective_on: rule == nil ? nil : date, starts_on: rule == nil ? date : nil,
      external_id: rule == nil ? externalID : nil, currency: rule == nil ? currency : nil)
  }

  var body: some View {
    PepperSheet(title: rule == nil ? "Programar ingreso recurrente" : "Editar ingreso recurrente",
      action: rule == nil ? "Programar ingreso" : "Guardar cambios", saving: saving,
      disabled: patch == nil, message: error, submit: { Task { await save() } }
    ) {
      Text("Los cambios actualizan la proyección de los próximos cobros.")
        .font(.subheadline).foregroundStyle(Color.welcomeCaption).padding(.bottom, 12)
      PepperAmount(label: "Monto por cobro", currency: currency, amount: $amount)
        .padding(.bottom, 12)
      PepperRow(label: "Concepto") { TextField("Ingreso recurrente", text: $description) }
      if rule == nil {
        PepperRow(label: "Moneda") {
          Picker("Moneda", selection: $currency) {
            Text("DOP").tag("DOP")
            Text("USD").tag("USD")
          }.labelsHidden()
        }
      }
      PepperRow(label: "Frecuencia") {
        Picker("Frecuencia", selection: $frequency) {
          Text("Mensual").tag("monthly")
          Text("Quincenal").tag("semimonthly")
          Text("Semanal").tag("weekly")
        }.labelsHidden()
      }
      if frequency == "weekly" {
        PepperRow(label: "Día de la semana") {
          Picker("Día de la semana", selection: $weekday) {
            ForEach(IncomeWeekday.allCases) { Text($0.label).tag($0) }
          }.labelsHidden()
        }
      } else {
        dayPicker(frequency == "monthly" ? "Día de cobro" : "Primer día", value: $first,
          days: frequency == "monthly" ? 1...31 : 1...15)
        if frequency == "semimonthly" { dayPicker("Segundo día", value: $second, days: 16...31) }
      }
      DatePicker(rule == nil ? "Empieza el" : "Aplica desde", selection: $effective,
        in: ExpenseCalendar.calendar.startOfDay(for: .now)..., displayedComponents: .date)
        .environment(\.timeZone, ProductDraft.zone).frame(minHeight: 48)
      Toggle("Fecha final", isOn: $hasEnd).frame(minHeight: 52)
      if hasEnd {
        DatePicker("Hasta", selection: $end, displayedComponents: .date)
          .environment(\.timeZone, ProductDraft.zone)
      }
    }
    .onChange(of: frequency) { _, value in
      if value == "semimonthly" && first > 15 { first = 15 }
    }
  }

  private func dayPicker(_ title: String, value: Binding<Int>, days: ClosedRange<Int>) -> some View {
    PepperRow(label: title) {
      Picker(title, selection: value) {
        ForEach(days, id: \.self) { Text(String($0)).tag($0) }
      }.labelsHidden().accessibilityLabel(title)
    }
  }

  private func save() async {
    guard let patch, !saving else { return }
    saving = true
    error = nil
    defer { saving = false }
    do {
      if let rule {
        try await repository.patchRecurring("planning/incomes/" + rule.id + "/edit", patch)
      } else {
        try await repository.patchRecurring("planning/incomes", patch, method: "POST")
      }
      await saved()
      dismiss()
    } catch {
      self.error = "No se pudo guardar el ingreso. Revisa los datos o la conexión."
    }
  }
}
