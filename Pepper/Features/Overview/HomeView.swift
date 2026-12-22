import SwiftUI

struct HomeView: View {
    let name: String
    let logout: () -> Void
    @State private var confirmLogout = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HStack {
                        PepperLogo(width: 102)
                        Spacer()
                        Text("Datos de ejemplo").fixedSize(horizontal: false, vertical: true).font(.caption).foregroundStyle(.secondary)
                        Button { confirmLogout = true } label: {
                            Image(systemName: "rectangle.portrait.and.arrow.right")
                                .frame(width: 44, height: 44)
                        }
                        .accessibilityLabel("Cerrar sesión")
                        .confirmationDialog("¿Cerrar la sesión de Pepper?", isPresented: $confirmLogout, titleVisibility: .visible) {
                            Button("Sí, cerrar sesión", role: .destructive, action: logout)
                            Button("Cancelar", role: .cancel) {}
                        }
                    }
                    Text(name.isEmpty ? "Hola" : "Hola, \(name)").font(.largeTitle.bold())
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Tu dinero disponible").font(.subheadline.weight(.medium))
                        Text("RD$40,000.00").font(.largeTitle.bold())
                        Text("RD$50,000 en banco − RD$10,000 de terceros").font(.footnote)
                        Divider().overlay(.white.opacity(0.3))
                        ViewThatFits {
                            HStack { metrics }
                            VStack(alignment: .leading) { metrics }
                        }
                    }
                    .padding(20).foregroundStyle(.white)
                    .background(Color.pepperGreen, in: RoundedRectangle(cornerRadius: 24))
                    Text("Próximos pagos").font(.title2.bold())
                    VStack(spacing: 16) {
                        payment("wifi", "Internet Claro", "5 ene · Servicios", "RD$1,800")
                        Divider()
                        payment("house", "Alquiler", "8 ene · Vivienda", "RD$14,500")
                    }
                    .padding().background(.background, in: RoundedRectangle(cornerRadius: 18))
                    #if DEBUG && targetEnvironment(simulator)
                    ConnectionView()
                    #endif
                }.padding()
            }.foregroundStyle(Color.ink)
            .background(Color(.systemGroupedBackground))
        }
    }

    @ViewBuilder private var metrics: some View {
        metric("Por pagar", "RD$49,300")
        metric("Variables", "RD$26,500")
        metric("Cierre est.", "RD$64,200")
    }

    private func metric(_ name: String, _ value: String) -> some View {
        VStack(alignment: .leading) {
            Text(name).font(.caption)
            Text(value).font(.subheadline.bold())
        }.fixedSize().frame(maxWidth: .infinity, alignment: .leading)
    }

    private func payment(_ icon: String, _ name: String, _ date: String, _ amount: String) -> some View {
        HStack {
            Image(systemName: icon).foregroundStyle(Color.pepper).frame(width: 38, height: 38)
                .background(Color.pepperMint, in: Circle())
            VStack(alignment: .leading) {
                Text(name).bold()
                Text(date).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text(amount).font(.subheadline.bold())
        }
    }
}

#Preview { HomeView(name: "Lizardo", logout: {}).environment(AppDependencies.demo.api) }
