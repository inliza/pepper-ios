import SwiftUI

struct ForecastView: View {
  let model: DashboardModel
  private var projections: [Projection] { model.data?.projections ?? [] }
  @State private var currency = "DOP"
  private var projection: Projection? {
    projections.first { $0.currency == currency } ?? projections.first
  }
  var body: some View {
    List {
      if projections.count > 1 {
        Picker("Moneda", selection: $currency) {
          ForEach(projections.map(\.currency), id: \.self) { Text($0) }
        }.pickerStyle(.segmented).listRowBackground(Color.clear).listRowInsets(EdgeInsets())
      }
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
    }.pepperList().clearsMenu().navigationTitle("Evolución")
      .refreshable { await model.reload() }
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
                Text(goal.name)
                Text(goal.saved.text(goal.currency) + " de " + goal.amount.text(goal.currency))
                Text(LocalDay.text(goal.deadline, format: "d MMM yyyy")).font(.caption)
              }
            }
          }
        }
      }
    }.pepperList().clearsMenu().navigationTitle("Metas").task { await load() }
      .refreshable { await load() }
  }

  private func load() async {
    do {
      scenarios = try await repository.read("scenarios")
      for scenario in scenarios ?? [] {
        let result: ScenarioGoals = try await repository.read("scenarios/" + scenario.id)
        goals[scenario.id] = result
      }
      failed = false
    } catch {
      if !Task.isCancelled { failed = true }
    }
  }
}
