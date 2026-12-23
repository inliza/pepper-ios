import SwiftUI

struct PaymentRow: View {
  let bill: Payment
  var body: some View {
    HStack {
      Image(systemName: "calendar").foregroundStyle(Color.pepper).padding(10).background(
        Color.pepperMint, in: Circle())
      VStack(alignment: .leading) {
        Text(bill.description).bold()
        Text(
          (bill.overdue ? "Vencido · " : "") + LocalDay.text(bill.due_date, format: "d MMM yyyy")
        )
        .foregroundStyle(bill.overdue ? Color.pepperError : .secondary).font(.caption)
      }
      Spacer()
      Text(
        (bill.remaining.value == 0 ? bill.paid ?? bill.amount ?? bill.remaining : bill.remaining)
          .text(bill.currency)
      ).bold()
    }
  }
}

struct PaymentsList: View {
  let model: DashboardModel
  @ViewBuilder func section(_ title: String, _ rows: [Payment]) -> some View {
    if !rows.isEmpty { Section(title) { ForEach(rows) { PaymentRow(bill: $0) } } }
  }
  var body: some View {
    List {
      if let data = model.data {
        let pending = data.payments.filter { $0.remaining.value > 0 }.sorted {
          $0.due_date < $1.due_date
        }
        let paid = data.paidThisMonth()
        section("Vencidos", pending.filter { $0.overdue })
        section("Próximos", pending.filter { !$0.overdue })
        section("Pagados este mes", paid)
        if data.monthActivity == nil { Text("No se pudieron consultar los pagos del mes.") }
        if pending.isEmpty && paid.isEmpty { Text("Sin compromisos pendientes") }
      }
      if let message = model.error { Text(message).foregroundStyle(Color.pepperError) }
    }.navigationTitle("Compromisos").refreshable { await model.reload() }
  }
}

struct ForecastView: View {
  let projection: Projection?
  var body: some View {
    List {
      if let p = projection {
        ForEach(p.periods, id: \.month) { month in
          Section(LocalDay.text(month.month + "-01", format: "MMMM yyyy")) {
            LabeledContent("Ingresos", value: month.income.text(p.currency))
            LabeledContent("Por pagar", value: month.committed.text(p.currency))
            LabeledContent("Variables", value: month.variable.text(p.currency))
            LabeledContent("Flujo", value: month.net.text(p.currency))
            LabeledContent("Al cierre", value: month.closing.text(p.currency)).bold()
            if let day = month.first_deficit {
              Text("Faltante previsto el " + LocalDay.text(day)).foregroundStyle(Color.pepperError)
            }
          }
        }
      } else {
        Text("Sin proyección disponible")
      }
    }.navigationTitle("Evolución")
  }
}

struct ActivityView: View {
  let data: Dashboard
  let repository: DashboardRepository
  @State private var items: [Movement]?
  @State private var failed = false
  var body: some View {
    List {
      if let items {
        if items.isEmpty { Text("Sin movimientos") }
        ForEach(items) { m in
          VStack(alignment: .leading) {
            LabeledContent(m.description, value: m.amount.text(m.currency))
            Text(data.route(m)).font(.footnote).foregroundStyle(.secondary)
            Text(
              ([
                "income": "Ingreso", "expense": "Gasto", "card_payment": "Pago de tarjeta",
                "loan_payment": "Pago de préstamo", "transfer": "Transferencia",
                "exchange": "Cambio",
              ][m.kind] ?? "Movimiento") + " · "
                + LocalDay.text(m.occurred_at, format: "d MMM yyyy")
            ).font(.caption)
          }
        }
      } else if failed {
        Text("No pudimos consultar los movimientos.")
      } else {
        ProgressView()
      }
    }.navigationTitle("Actividad reciente").task {
      do { items = try await repository.read("transactions") } catch { failed = true }
    }
  }
}

struct InboxList: View {
  let repository: DashboardRepository
  let initial: Alerts
  @State private var filter = "pending"
  @State private var alerts: Alerts?
  @State private var failed = false
  var body: some View {
    List {
      Picker("Estado", selection: $filter) {
        Text("Pendientes").tag("pending")
        Text("Aceptados").tag("accepted")
        Text("Descartados").tag("discarded")
      }.pickerStyle(.segmented)
      if failed {
        Text("No pudimos consultar la bandeja.")
      } else if let alerts {
        if alerts.items.isEmpty { Text("Sin avisos en esta sección") }
        ForEach(alerts.items, id: \.code) { item in
          LabeledContent(item.bank, value: item.code)
        }
        if alerts.has_more { Text("Se muestran los 20 avisos más recientes.").font(.footnote) }
      } else {
        ProgressView()
      }
    }.navigationTitle("Bandeja").task(id: filter) {
      alerts = nil
      failed = false
      do {
        let next: Alerts =
          filter == "pending"
          ? initial : try await repository.read("inbox/list", body: ["status": filter])
        if !Task.isCancelled { alerts = next }
      } catch { failed = !Task.isCancelled }
    }
  }
}

struct GoalsView: View {
  let repository: DashboardRepository
  @State private var scenarios: [ScenarioSummary]?
  @State private var goals: [String: ScenarioGoals] = [:]
  @State private var failed = false
  var body: some View {
    List {
      if failed {
        Text("No pudimos cargar todas las metas.")
      } else if scenarios == nil {
        ProgressView()
      }
      if let scenarios {
        if scenarios.isEmpty { Text("Aún no tienes escenarios con metas.") }
        ForEach(scenarios) { scenario in
          Section(scenario.name) {
            if let list = goals[scenario.id]?.goals {
              if list.isEmpty { Text("Sin metas") }
              ForEach(list.indices, id: \.self) { i in
                let goal = list[i]
                Text(goal.name).bold()
                Text(goal.saved.text(goal.currency) + " de " + goal.amount.text(goal.currency))
                Text(LocalDay.text(goal.deadline, format: "d MMM yyyy")).font(.caption)
              }
            }
          }
        }
      }
    }.navigationTitle("Metas").task {
      do {
        scenarios = try await repository.read("scenarios")
        for scenario in scenarios ?? [] {
          let result: ScenarioGoals = try await repository.read("scenarios/" + scenario.id)
          goals[scenario.id] = result
        }
      } catch { failed = true }
    }
  }
}
