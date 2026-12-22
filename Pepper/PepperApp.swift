import SwiftUI

@main
struct PepperApp: App {
    var body: some Scene {
        WindowGroup {
            TabView {
                HomeView().tabItem { Label("Inicio", systemImage: "house") }
                section("Cuentas", "building.columns", "Balances en pesos y dólares")
                section("Luna", "sparkles", "Chat financiero con Pepper")
                section("Gastos", "list.bullet.rectangle", "Movimientos por categoría")
                section("Compromisos", "calendar", "Servicios, cuotas y pagos fijos")
            }
            .tint(.pepper)
        }
    }

    private func section(_ name: String, _ icon: String, _ detail: String) -> some View {
        ContentUnavailableView(name, systemImage: icon, description: Text(detail + " · Próximamente"))
            .tabItem { Label(name, systemImage: icon) }
    }
}

extension Color {
    static let pepper = Color(red: 0.05, green: 0.53, blue: 0.41)
}
