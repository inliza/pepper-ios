#if DEBUG && targetEnvironment(simulator)
import SwiftUI

struct ConnectionView: View {
    @State private var checking = false
    @State private var status = ""
    var body: some View {
        VStack(alignment: .leading) {
            Button("Probar API local", systemImage: "network") {
                Task { await check() }
            }.disabled(checking)
            Text(checking ? "Conectando…" : status).font(.footnote)
        }
    }

    private func check() async {
        struct Health: Decodable { let status: String }
        checking = true
        defer { checking = false }
        do {
            let url = URL(string: "http://127.0.0.1:3000/api/v1/health")!
            let (data, response) = try await URLSession.shared.data(for: URLRequest(url: url, timeoutInterval: 5))
            guard (response as? HTTPURLResponse)?.statusCode == 200,
                  try JSONDecoder().decode(Health.self, from: data).status == "ok" else {
                status = "Respuesta inesperada de la API."
                return
            }
            status = "API disponible · Se siguen mostrando datos de ejemplo."
        } catch {
            status = "No se pudo verificar Pepper en el puerto 3000."
        }
    }
}
#endif
