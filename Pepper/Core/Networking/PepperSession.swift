import Foundation

@MainActor
final class PepperSession {
    static let shared = PepperSession(api: AppDependencies.live.api)
    private let api: APIClient
    private let store = RefreshStore(service: "com.inliza.pepper.session")
    private var subject: String?
    private var access: String?
    private var expires = Date.distantPast
    private var generation = UUID()
    private var renewal: Task<String, Error>?

    init(api: APIClient) { self.api = api }

    func authenticate(idToken: String, subject: String, restoring: Bool) async throws {
        if let saved = try store.load(), !restoring || !saved.hasPrefix(subject + ":") {
            logout()
        }
        self.subject = subject
        if restoring, try store.load() != nil {
            do { _ = try await bearer(); return }
            catch APIClient.APIError.unauthorized { store.clear() }
        }
        let current = generation
        let pair = try await api.exchange("google", body: ["id_token": idToken])
        try install(pair, current)
    }

    private func install(_ pair: APIClient.Pair, _ current: UUID) throws {
        guard current == generation, let subject else { throw CancellationError() }
        try store.save(subject + ":" + pair.refresh_token)
        access = pair.access_token
        expires = Date().addingTimeInterval(pair.expires_in - 60)
    }

    func bearer() async throws -> String {
        if let access, expires > Date() { return access }
        if let renewal { return try await renewal.value }
        guard let subject, let saved = try store.load(), saved.hasPrefix(subject + ":") else { throw APIClient.APIError.unauthorized }
        let current = generation
        let token = String(saved.dropFirst(subject.count + 1))
        let task = Task {
            let pair = try await api.exchange("refresh", body: ["refresh_token": token])
            try install(pair, current)
            return pair.access_token
        }
        renewal = task
        defer { if generation == current { renewal = nil } }
        return try await task.value
    }

    func logout() {
        generation = UUID()
        renewal?.cancel()
        renewal = nil
        access = nil
        subject = nil
        let token = try? store.load()?.split(separator: ":").last.map(String.init)
        store.clear()
        if let token { Task { try? await api.revoke(token) } }
    }
}
