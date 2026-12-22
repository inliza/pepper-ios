import Foundation

struct AppDependencies: Sendable {
    let api: APIClient
    let transactions: any TransactionsRepository

    static let demo = AppDependencies(
        api: APIClient(baseURL: URL(string: "http://127.0.0.1:3000/api/v1")!),
        transactions: DemoTransactionsRepository()
    )
}

extension AppDependencies {
    @MainActor static func makeSession() -> SessionModel {
        #if DEBUG && targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("-PepperDemoUITest") {
            return SessionModel(provider: DemoLogin(), marker: SessionMarker(
                url: URL.temporaryDirectory.appending(path: "ui-test-session")
            ))
        }
        #endif
        return SessionModel(provider: GoogleLogin())
    }
}

#if DEBUG && targetEnvironment(simulator)
private struct DemoLogin: LoginProvider {
    let configured = true
    func restore() async throws -> String? { "Lizardo" }
    func login() async throws -> String? { "Lizardo" }
    func logout() {}
}
#endif
