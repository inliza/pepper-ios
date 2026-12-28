import SwiftUI
import GoogleSignIn

@MainActor protocol LoginProvider {
    var configured: Bool { get }
    /// Throws `APIError.unauthorized` only when the session has really ended.
    func restore() async throws -> String?
    func login() async throws -> String?
    func logout()
}

struct GoogleLogin: LoginProvider {
    var configured: Bool {
        guard let id = Bundle.main.object(forInfoDictionaryKey: "GIDClientID") as? String else { return false }
        return id.first?.isNumber == true && id.hasSuffix(".apps.googleusercontent.com")
    }

    func restore() async throws -> String? {
        let sdk = GIDSignIn.sharedInstance
        guard sdk.hasPreviousSignIn() else { return nil }
        do {
            let user = try await sdk.restorePreviousSignIn()
            return try await connect(user, restoring: true)
        } catch let error as NSError where Self.ended(error) {
            throw APIClient.APIError.unauthorized
        }
    }

    /// Google no longer accepts the saved credentials. Any other failure can be retried.
    nonisolated static func ended(_ error: NSError) -> Bool {
        switch error.domain {
        case kGIDSignInErrorDomain:
            [GIDSignInError.hasNoAuthInKeychain.rawValue, GIDSignInError.refreshTokenExpired.rawValue].contains(error.code)
        case "org.openid.appauth.oauth_token": error.code == -10  // invalid_grant
        default: false
        }
    }

    private func connect(_ user: GIDGoogleUser, restoring: Bool) async throws -> String {
        let refreshed = try await user.refreshTokensIfNeeded()
        guard let token = refreshed.idToken?.tokenString, let subject = refreshed.userID else { throw APIClient.APIError.unauthorized }
        try await PepperSession.shared.authenticate(idToken: token, subject: subject, restoring: restoring)
        return refreshed.profile?.givenName ?? ""
    }

    func login() async throws -> String? {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive }),
            let presenter = scene.keyWindow?.rootViewController else { throw URLError(.unknown) }
        do {
            let result = try await GIDSignIn.sharedInstance.signIn(withPresenting: presenter)
            return try await connect(result.user, restoring: false)
        } catch let error as NSError where error.domain == kGIDSignInErrorDomain && error.code == GIDSignInError.canceled.rawValue {
            return nil
        }
    }

    func logout() {
        PepperSession.shared.logout()
        GIDSignIn.sharedInstance.signOut()
    }
}

@MainActor @Observable
final class SessionModel {
    private let provider: any LoginProvider
    private let marker: SessionMarker
    private(set) var name: String?
    private(set) var busy = true
    /// There is a saved session, but it could not be checked yet.
    private(set) var offline = false
    var message: String?

    init(provider: any LoginProvider, marker: SessionMarker = SessionMarker()) {
        self.provider = provider
        self.marker = marker
    }

    func start() async {
        defer { busy = false }
        guard provider.configured else { return }
        guard marker.exists else {
            provider.logout()
            return
        }
        do {
            name = try await provider.restore()
            offline = false
        } catch APIClient.APIError.unauthorized {
            logout()
            message = "Tu sesión terminó. Inicia sesión de nuevo."
        } catch {
            offline = true
        }
    }

    func retry() async {
        guard offline, !busy else { return }
        busy = true
        await start()
    }

    func login() async {
        guard !busy else { return }
        guard provider.configured else {
            message = "Falta configurar el ID de cliente de Google para iOS en esta versión de Popps."
            return
        }
        busy = true
        defer { busy = false }
        do {
            guard let user = try await provider.login() else { return }
            try marker.save()
            name = user
        } catch APIClient.APIError.unauthorized {
            provider.logout()
            message = "No pudimos validar tu cuenta de Google. Inténtalo de nuevo."
        } catch is URLError {
            provider.logout()
            message = "No pudimos conectar con Popps. Revisa la conexión y el servidor."
        } catch {
            provider.logout()
            message = "No pudimos iniciar sesión con Google. Revisa tu conexión e inténtalo de nuevo."
        }
    }

    func logout() {
        name = nil
        offline = false
        provider.logout()
        marker.clear()
        PaymentReminders.shared.forget()
    }
}
