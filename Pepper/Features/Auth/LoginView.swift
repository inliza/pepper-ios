import SwiftUI

struct LoginView: View {
    @Bindable var session: SessionModel

    var body: some View {
        GeometryReader { bounds in
            ScrollView {
                VStack(spacing: 0) {
                    Spacer(minLength: 24)
                    // Leaves room for the text and the button on short screens.
                    WelcomeTour(width: min(340, bounds.size.width * 0.854, bounds.size.height * 0.5))
                    Spacer(minLength: 28)
                    Button {
                        Task { await session.login() }
                    } label: {
                        HStack(spacing: 12) {
                            Image("GoogleMark")
                                .resizable().scaledToFit().frame(width: 20, height: 20)
                                .accessibilityHidden(true)
                            Text("Continuar con Google")
                                .font(.body.weight(.medium))
                        }
                        .foregroundStyle(Color.googleText)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(Color.googleSurface, in: Capsule())
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("googleLogin")
                    .disabled(session.busy)
                    Text("Tu sesión quedará abierta en este iPhone")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(Color.welcomeCaption)
                        .padding(.top, 16)
                        .padding(.bottom, 22)
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: 410, minHeight: bounds.size.height)
                .padding(.horizontal, bounds.size.width * 0.073)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(Color.pepperHomeSurface.ignoresSafeArea())
        .alert("Inicio de sesión", isPresented: Binding(get: { session.message != nil }, set: { if !$0 { session.message = nil } })) {
            Button("Entendido") { session.message = nil }
        } message: { Text(session.message ?? "") }
    }
}

#Preview { LoginView(session: SessionModel(provider: GoogleLogin())) }
