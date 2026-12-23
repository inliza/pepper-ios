import Foundation

struct AppDependencies: Sendable {
    let api: APIClient
    var dashboard: DashboardRepository { DashboardRepository(api: api) }

    static let live = AppDependencies(
        api: APIClient(baseURL: URL(string: "http://127.0.0.1:3000/api/v1")!)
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
