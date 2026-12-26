import SwiftUI

struct ProductSheet: View {
  let model: DashboardModel
  @State private var draft: ProductDraft
  @State private var submission: ProductSubmission
  @Environment(\.dismiss) private var dismiss

  init(model: DashboardModel, kind: ProductKind, existing: Wallet? = nil) {
    self.model = model
    var d = ProductDraft(kind: kind)
    if let existing {
      d.name = existing.name
      d.currency = existing.currency
      d.institution = existing.institution_id ?? ""
      if let debt = existing.debt { d.amount = NSDecimalNumber(decimal: debt).stringValue }
    }
    _draft = State(initialValue: d)
    _submission = State(initialValue: ProductSubmission(existing: existing?.id))
  }

  private var partial: Bool { submission.accountID != nil }
  private var issue: String? {
    if draft.kind == .card && (draft.closing == nil) != (draft.payment == nil) {
      return "Elige corte y pago juntos o deja ambos sin indicar."
    }
    if let next = draft.next, let last = draft.last, ProductDraft.day(last) < ProductDraft.day(next)
    {
      return "La última cuota no puede ser anterior al próximo pago."
    }
    return submission.message
  }

  var body: some View {
    PepperSheet(
      title: partial ? "Completar cuotas" : draft.kind.title,
      action: partial
        ? (submission.message == nil ? "Guardar cuotas" : "Reintentar cuotas") : draft.kind.title,
      saving: submission.saving || submission.completed,
      disabled: (!partial && draft.account == nil)
        || (draft.kind == .loan && draft.schedule(for: "") == nil),
      message: issue, submit: { Task { await save() } }
    ) {
      Group {
        PepperAmount(
          label: draft.kind.debt ? "Deuda actual" : "Saldo inicial", currency: draft.currency,
          amount: $draft.amount)
        Picker("Moneda", selection: currency) {
          Text("DOP").tag("DOP")
          Text("USD").tag("USD")
          if draft.kind == .card { Text("DOP y USD").tag(Self.both) }
        }.pickerStyle(.menu).tint(.pepper).padding(.bottom, 12)
        PepperRow(label: "Nombre") { TextField("Nombre", text: $draft.name) }
        if draft.kind != .cash {
          InstitutionFields(
            banks: model.data?.banks ?? [], institution: $draft.institution, digits: $draft.digits,
            showDigits: draft.kind.usesDigits)
        }
      }.disabled(partial)
      if draft.kind == .card {
        number("Límite de crédito", $draft.limit)
        if draft.dollars {
          number("Deuda en dólares", $draft.dollarDebt, currency: "USD", placeholder: "0")
          number("Límite en dólares", $draft.dollarLimit, currency: "USD")
        }
        day("Día de corte", $draft.closing)
        day("Día de pago", $draft.payment)
      }
      if draft.kind == .loan {
        number("Monto original", $draft.principal)
        number("Tasa anual", $draft.rate, rate: true)
        number("Cuota mensual", $draft.installment)
        date("Próximo pago", $draft.next)
        date("Última cuota", $draft.last, optional: true)
      }
    }.environment(\.timeZone, ProductDraft.zone).environment(\.locale, Locale(identifier: "es_DO"))
  }

  private static let both = "DOP y USD"
  private var currency: Binding<String> {
    Binding(
      get: { draft.dollars ? Self.both : draft.currency },
      set: {
        draft.dollars = $0 == Self.both
        draft.currency = draft.dollars ? "DOP" : $0
      })
  }

  private func number(
    _ title: String, _ input: Binding<String>, rate: Bool = false, currency: String? = nil,
    placeholder: String = "Requerido"
  ) -> some View {
    PepperRow(label: title) {
      HStack(spacing: 2) {
        Spacer(minLength: 0)
        if !rate && !input.wrappedValue.isEmpty { Text((currency ?? draft.currency) == "DOP" ? "RD$" : "US$") }
        PepperNumericField(text: input, title: title, rate: rate, placeholder: placeholder)
        if rate { Text("%") }
      }
    }
  }
  private func day(_ title: String, _ input: Binding<Int?>) -> some View {
    PepperRow(label: title) {
      Picker(title, selection: input) {
        Text("Opcional").tag(Int?.none)
        ForEach(1...31, id: \.self) { Text(String($0)).tag(Optional($0)) }
      }.labelsHidden()
    }
  }
  @ViewBuilder private func date(_ title: String, _ input: Binding<Date?>, optional: Bool = false)
    -> some View
  {
    PepperRow(label: title) {
      if input.wrappedValue != nil {
        DatePicker(
          title,
          selection: Binding(
            get: { input.wrappedValue ?? Date() }, set: { input.wrappedValue = $0 }),
          in: dateRange, displayedComponents: .date
        )
        .labelsHidden()
        if optional {
          Button {
            input.wrappedValue = nil
          } label: {
            Image(systemName: "xmark.circle")
          }.accessibilityLabel("Quitar última cuota")
        }
      } else {
        Button(optional ? "Opcional" : "Elegir fecha") {
          choosing = title
          selection = optional ? (draft.next ?? Date()) : Date()
        }.foregroundStyle(Color.pepper)
      }
    }
    if choosing == title && input.wrappedValue == nil {
      DatePicker(title, selection: $selection, in: dateRange, displayedComponents: .date)
        .datePickerStyle(.graphical)
      Button("Usar esta fecha") {
        input.wrappedValue = selection
        choosing = nil
      }
      .padding().foregroundStyle(Color.pepper)
    }
  }
  @State private var choosing: String?
  @State private var selection = Date()
  private var dateRange: ClosedRange<Date> {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = ProductDraft.zone
    return calendar.date(from: DateComponents(year: 1900, month: 1, day: 1))!...calendar.date(
      from: DateComponents(year: 2099, month: 12, day: 31, hour: 23, minute: 59))!
  }

  private func save() async {
    guard !submission.saving && !submission.completed else { return }
    await submission.submit(draft, to: model.repository)
    if submission.accountID != nil { await model.reload() }
    if submission.completed { dismiss() }
  }
}
