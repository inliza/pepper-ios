#if DEBUG && targetEnvironment(simulator)
import SwiftUI

struct ConnectionView: View {
    @Environment(APIClient.self) private var client
    @State private var checking = false
    @State private var failed = false
    @State private var status = ""
    var body: some View {
        VStack(alignment: .leading) {
            Button("Probar API local", systemImage: "network") {
                Task { await check() }
            }.disabled(checking)
            Text(checking ? "Conectando…" : status).font(.footnote).foregroundStyle(failed ? Color.pepperError : Color.secondary)
        }
    }

    private func check() async {
        failed = false
        checking = true
        defer { checking = false }
        do {
            try await client.checkHealth()
            status = "API disponible · Se siguen mostrando datos de ejemplo."
        } catch {
            failed = true
            status = "No se pudo verificar Pepper en el puerto 3000."
        }
    }
}
#endif
