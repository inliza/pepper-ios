import SwiftUI

struct LoginView: View {
    @Bindable var session: SessionModel

    var body: some View {
        GeometryReader { bounds in
            ScrollView {
                VStack(spacing: 0) {
                    Spacer(minLength: 24)
                    PepperLogo(width: min(286, bounds.size.width * 0.63))
                    Text("Ponle orden a tu dinero")
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(Color.ink)
                    Spacer(minLength: 48)
                    Button {
                        Task { await session.login() }
                    } label: {
                        HStack(spacing: 14) {
                            Image("GoogleMark")
                                .resizable().scaledToFit().frame(width: 26, height: 26)
                                .accessibilityHidden(true)
                            Text("Continuar con Google")
                                .font(.title3.weight(.semibold))
                        }
                        .foregroundStyle(Color.googleText)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .frame(maxWidth: .infinity, minHeight: 66)
                        .background(Color.googleSurface, in: Capsule())
                        .overlay(Capsule().strokeBorder(Color.googleBorder, lineWidth: 1))
                        .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("googleLogin")
                    .disabled(session.busy)
                    Text("Tu sesión quedará abierta en este iPhone")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(Color.welcomeCaption)
                        .padding(.top, 24)
                        .padding(.bottom, 22)
                }
                .multilineTextAlignment(.center)
                .frame(maxWidth: 410, minHeight: bounds.size.height)
                .padding(.horizontal, bounds.size.width * 0.073)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(Color.welcomeBackground.ignoresSafeArea())
        .alert("Inicio de sesión", isPresented: Binding(get: { session.message != nil }, set: { if !$0 { session.message = nil } })) {
            Button("Entendido") { session.message = nil }
        } message: { Text(session.message ?? "") }
    }
}

#Preview { LoginView(session: SessionModel(provider: GoogleLogin())) }
