import SwiftUI

struct PottsProposalCard: View {
  let turn: PottsChat.Exchange
  let chat: PottsChat
  let dashboard: DashboardModel
  let name: String
  let navigate: (PottsDestination) -> Void
  @State private var editing: PottsEdit?
  @State private var input = ""
  @State private var date = Date()
  @State private var validation: String?
  @State private var saving = false
  @State private var opening = false
  @Environment(\.dynamicTypeSize) private var typeSize
  private var layout: AnyLayout {
    typeSize.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
      : AnyLayout(HStackLayout(spacing: 12))
  }
  var body: some View {
    if let p = turn.proposal {
      switch p.state {
      case "completed":
        if let receipt = p.receipt(name: name, data: dashboard.data) {
          success(receipt)
        } else {
          Text("Listo, ya está guardado.")
        }
      case "cancelled", "canceled": Text("Cancelado. No cambió nada.")
      case "replaced": Text("Reemplazada por la corrección.")
      case "pending":
        TimelineView(.periodic(from: .now, by: 1)) { _ in
          if p.expired { Text("Esta propuesta venció.") } else { pending(p) }
        }
      case "expired": Text("Esta propuesta venció.")
      default: Text("No se pudo verificar la operación.")
      }
    }
  }
  @ViewBuilder func success(_ receipt: PottsReceipt) -> some View {
    HStack(alignment: .firstTextBaseline) {
      Image(systemName: "checkmark").font(.subheadline.bold()).foregroundStyle(Color.pepper)
        .accessibilityHidden(true)
      Text(receipt.message).bold()
    }
    if let income = receipt.income { IncomeSummary(income: income) }
    if let title = receipt.title, let amount = receipt.amount {
      layout {
        VStack(alignment: .leading) {
          Text(title).bold()
          Text(receipt.subtitle ?? "").font(.subheadline).foregroundStyle(.secondary)
        }
        Spacer(minLength: 0)
        Text(amount).bold().monospacedDigit()
      }.frame(minHeight: 44)
    }
    if receipt.incomeNote {
      Text("Tu saldo cambia cuando registres el depósito.").font(.footnote).foregroundStyle(
        .secondary)
    }
    if let button = receipt.button, let destination = receipt.destination {
      Button {
        guard !opening else { return }
        opening = true
        Task {
          if case .account = destination { await dashboard.reload() }
          opening = false
          navigate(destination)
        }
      } label: {
        HStack {
          Text(button).bold()
          Spacer()
          if opening { ProgressView() } else { Image(systemName: "arrow.right") }
        }
        .foregroundStyle(Color.pepper).padding(.horizontal, 16).frame(minHeight: 48).background(
          Color.pepperMint, in: Capsule())
      }.accessibilityLabel(button + (receipt.title.map { ", " + $0 } ?? "")).disabled(opening)
    }
  }
  @ViewBuilder func pending(_ p: PottsDecision) -> some View {
    let rows = p.rows(data: dashboard.data)
    let canEdit = turn.id == chat.turns.last?.id && chat.thread != nil
    let active = canEdit ? editing : nil
    if p.operation == "recurring_income", let args = p.args,
      let income = RecurringIncome(
        fields: args, accountName: p.references?["account_id"] ?? "Sin indicar")
    {
      Text("¿Agregamos este ingreso recurrente?").bold()
      IncomeSummary(income: income, proposal: true)
    } else if rows.isEmpty {
      Text(turn.answer).textSelection(.enabled)
    } else {
      Text(
        p.kindInfo?.question ?? Self.questions[p.operation ?? ""] ?? "¿Confirmamos estos cambios?"
      ).bold()
      ForEach(rows) { row in
        if let field = row.edit, active == field {
          editor(row, field, p)
        } else if canEdit, let field = row.edit {
          Button {
            input = row.raw
            validation = nil
            if field == .date { date = PottsDecision.date(row.raw + "T12:00:00-04:00") ?? Date() }
            editing = field
          } label: {
            line(row, editable: true)
          }.buttonStyle(.plain)
            .accessibilityLabel(
              row.label + ", "
                + row.value.replacingOccurrences(of: "RD$", with: "").replacingOccurrences(
                  of: "US$", with: "")
                + (field == .amount ? (p.currency == "USD" ? " dólares" : " pesos") : "")
                + ". Editar"
            )
            .disabled(chat.busy)
        } else {
          line(row, editable: false)
        }
        Divider()
      }
    }
    if let notice = turn.notice { Text(notice).font(.subheadline).foregroundStyle(.secondary) }
    if active == nil {
      layout {
        Button("Cancelar") { decide(p, false) }.foregroundStyle(.secondary).frame(
          minWidth: 80, minHeight: 44)
        Button(
          p.operation == "recurring_income" ? "Agregar ingreso" : p.kindInfo?.action ?? "Confirmar"
        ) { decide(p, true) }.buttonStyle(
          PepperPrimaryButton())
      }.disabled(chat.busy)
    }
  }
  static let questions = [
    "reconcile_balance": "¿Actualizamos este saldo?", "reconcile_card": "¿Actualizamos esta deuda?",
    "hold_funds": "¿Separamos este dinero?",
    "create_commitment": "¿Programamos este pago?",
    "recurring_expense": "¿Programamos este gasto?",
    "percent_expenses": "¿Los programamos según tus ingresos?",
  ]
  @ViewBuilder func line(_ row: PottsRow, editable: Bool) -> some View {
    let hero = row.id == "amount"
    VStack(alignment: hero ? .center : .leading, spacing: 3) {
      if hero {
        Text(row.label).font(.subheadline).foregroundStyle(.secondary)
        HStack {
          Text(row.value).font(.largeTitle.bold()).minimumScaleFactor(0.6)
          if editable { Image(systemName: "pencil").font(.subheadline).foregroundStyle(.secondary) }
        }
      } else {
        layout {
          Text(row.label).foregroundStyle(.secondary)
          Spacer(minLength: 0)
          Text(row.value)
          if editable {
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
          }
        }
      }
      if let edit = row.edit, turn.changed == edit {
        Text("Cambiado").font(.caption.bold()).foregroundStyle(.secondary)
      }
    }.frame(maxWidth: .infinity, minHeight: 44, alignment: hero ? .center : .leading).contentShape(
      Rectangle())
  }
  @ViewBuilder func editor(_ row: PottsRow, _ field: PottsEdit, _ p: PottsDecision) -> some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack {
        Text(row.label)
        if saving { ProgressView() }
      }
      Group {
        switch field {
        case .currency:
          Picker("Moneda", selection: $input) {
            Text("DOP").tag("DOP")
            Text("USD").tag("USD")
          }.pickerStyle(.segmented).accessibilityIdentifier("proposalCurrency")
        case .institution:
          Picker("Institución", selection: $input) {
            Text("Elegir").tag("")
            ForEach(dashboard.data?.banks ?? []) { bank in Text(bank.name).tag(bank.name) }
          }.pickerStyle(.menu)
        case .date:
          DatePicker("Fecha", selection: $date, in: ...Date(), displayedComponents: .date)
            .labelsHidden().environment(\.timeZone, ProductDraft.zone).environment(
              \.locale, Locale(identifier: "es_DO"))
        default:
          TextField(row.label, text: $input).keyboardType(
            field == .amount ? .decimalPad : field == .digits ? .numberPad : .default
          ).textFieldStyle(.roundedBorder)
        }
      }.frame(minHeight: 44)
      if let validation { Text(validation).font(.footnote).foregroundStyle(Color.pepperError) }
      layout {
        Button("Volver") {
          editing = nil
          validation = nil
        }.frame(minWidth: 65, minHeight: 44)
        Spacer()
        Button("Guardar") {
          guard field.phrase(input, currency: p.currency, date: date) != nil else {
            validation = field.error
            return
          }
          validation = nil
          saving = true
          Task {
            if await chat.correct(
              p.proposal_id, field: field, value: input, date: date, api: dashboard.repository)
            {
              editing = nil
            }
            saving = false
          }
        }.bold().frame(minWidth: 80, minHeight: 44)
      }.foregroundStyle(Color.pepper)
    }.disabled(chat.busy || saving)
  }
  func decide(_ p: PottsDecision, _ confirm: Bool) {
    Task {
      if await chat.decide(p.proposal_id, confirm: confirm, api: dashboard.repository) {
        if let result = chat.turns.first(where: { $0.proposal?.proposal_id == p.proposal_id })?
          .proposal, let receipt = result.receipt(name: name, data: dashboard.data)
        {
          UIAccessibility.post(notification: .announcement, argument: receipt.message)
        }
        await dashboard.reload()
      }
    }
  }
}
