import SwiftUI

@MainActor
struct TransactionsView: View {
  @State private var model: TransactionsModel

  let all: Bool
  init(repository: DashboardRepository, all: Bool = false) {
    self.all = all
    let repository: any TransactionsRepository =
      all ? AllMovements(repository: repository) : repository
    _model = State(initialValue: TransactionsModel(repository: repository))
  }

  var body: some View {
    NavigationStack {
      List {
        Section(all ? "Movimientos recientes" : "Gastos recientes") {
          if model.loaded && model.expenses.isEmpty && !model.failed {
            Text("Sin movimientos registrados")
          }
          ForEach(model.expenses) { item in
            HStack {
              Text(String(item.title.prefix(1)))
                .font(.headline).foregroundStyle(Color.pepper)
                .frame(width: 38, height: 38)
                .background(Color.pepperMint, in: Circle())
                .accessibilityHidden(true)
              Text(item.title)
              Spacer()
              Text((all ? "" : "−") + item.expense.formatted).monospacedDigit()
            }.foregroundStyle(Color.ink)
          }
          if model.failed {
            Text("No pudimos cargar tus movimientos.").foregroundStyle(Color.pepperError)
            Button("Reintentar carga") { Task { await model.load() } }
          }
        }
      }
      .pepperList().navigationTitle(all ? "Movimientos" : "Gastos")
      .task { await model.load() }
    }
  }
}
