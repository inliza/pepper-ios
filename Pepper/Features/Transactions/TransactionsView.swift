import SwiftUI

@MainActor
struct TransactionsView: View {
    @State private var model: TransactionsModel

    init(repository: any TransactionsRepository) {
        _model = State(initialValue: TransactionsModel(repository: repository))
    }

    var body: some View {
        NavigationStack {
            List {
                Section("Datos de ejemplo") {
                    ForEach(model.expenses) { item in
                        HStack {
                            Text(String(item.title.prefix(1)))
                                .font(.headline).foregroundStyle(Color.pepper)
                                .frame(width: 38, height: 38)
                                .background(Color.pepperMint, in: Circle())
                                .accessibilityHidden(true)
                            Text(item.title)
                            Spacer()
                            Text("−" + item.expense.formatted).bold().monospacedDigit()
                        }.foregroundStyle(Color.ink)
                    }
                    if model.failed {
                        Text("No pudimos cargar tus gastos.").foregroundStyle(Color.pepperError)
                        Button("Reintentar carga") { Task { await model.load() } }
                    }
                }
            }
            .navigationTitle("Gastos")
            .task { await model.load() }
        }
    }
}
