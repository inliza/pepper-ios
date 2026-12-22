import SwiftUI

struct RootView: View {
    let dependencies: AppDependencies

    @State private var session = AppDependencies.makeSession()

    var body: some View {
        Group {
            if session.busy {
                VStack { PepperLogo(width: 136); ProgressView("Iniciando sesión…") }
            } else if let name = session.name {
                tabs(name)
            } else {
                LoginView(session: session)
            }
        }
        .fontDesign(.rounded)
        .tint(.pepper)
        .task { await session.start() }
    }

    private func tabs(_ name: String) -> some View {
        TabView {
            HomeView(name: name, logout: session.logout).tabItem { Label("Inicio", systemImage: "house") }
            section("Cuentas", "building.columns", "Balances en pesos y dólares")
            ContentUnavailableView {
                Label { Text("Potts") } icon: { PepperSymbol(size: 64) }
            } description: {
                Text("Asistente financiero de Pepper · Próximamente")
            }.tabItem { Label("Potts", systemImage: "sparkles") }
            TransactionsView(repository: dependencies.transactions)
                .tabItem { Label("Gastos", systemImage: "list.bullet.rectangle") }
            section("Compromisos", "calendar", "Servicios, cuotas y pagos fijos")
        }
        .tint(.pepper)
    }

    private func section(_ name: String, _ icon: String, _ detail: String) -> some View {
        ContentUnavailableView(name, systemImage: icon, description: Text(detail + " · Próximamente"))
                .tabItem { Label(name, systemImage: icon) }
    }
}
