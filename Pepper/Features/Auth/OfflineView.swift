import SwiftUI

/// The saved session is kept while Pepper cannot be reached.
struct OfflineView: View {
    let session: SessionModel
    @State private var leaving = false

    var body: some View {
        GeometryReader { bounds in
            ScrollView {
                VStack(spacing: 20) {
                    PepperLogo(width: 136)
                    Text("No pudimos conectar con Pepper")
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(Color.ink)
                    Text("Tu sesión sigue guardada. Revisa tu conexión e inténtalo de nuevo.")
                        .foregroundStyle(Color.welcomeCaption)
                    Button("Reintentar") { Task { await session.retry() } }
                        .buttonStyle(PepperPrimaryButton())
                        .accessibilityIdentifier("retrySession")
                    Button("Cerrar sesión") { leaving = true }
                        .frame(minHeight: 44)
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: 410)
                .padding(28)
                .frame(maxWidth: .infinity, minHeight: bounds.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(Color.welcomeBackground.ignoresSafeArea())
        .confirmationDialog("¿Quieres cerrar tu sesión?", isPresented: $leaving, titleVisibility: .visible) {
            Button("Sí, cerrar sesión", role: .destructive) { session.logout() }
            Button("Cancelar", role: .cancel) {}
        }
    }
}
