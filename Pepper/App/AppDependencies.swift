import Foundation

struct AppDependencies: Sendable {
    let api: APIClient
    var dashboard: DashboardRepository { DashboardRepository(api: api) }

    static let live = AppDependencies(
        api: APIClient(baseURL: apiURL(production: Bundle.main.object(forInfoDictionaryKey: "PepperAPIURL") as? String))
    )

    /// The simulator uses the API on this Mac, or the one given with `-PepperAPIURL <url>`.
    /// Every other build uses the production address in Info.plist.
    static func apiURL(production: String?) -> URL {
        #if DEBUG && targetEnvironment(simulator)
        let argument = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)["PepperAPIURL"]
        return (argument as? String).flatMap(URL.init) ?? URL(string: "http://127.0.0.1:3000/api/v1")!
        #else
        return productionURL(production)
        #endif
    }

    static func productionURL(_ value: String?) -> URL {
        guard let value, let url = URL(string: value), url.scheme == "https", url.host() != nil else {
            fatalError("PepperAPIURL debe ser una dirección HTTPS en Info.plist")
        }
        return url
    }
}

extension AppDependencies {
    @MainActor static func makeSession() -> SessionModel {
        #if DEBUG && targetEnvironment(simulator)
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-PepperDemoUITest") {
            let marker = SessionMarker(url: URL.temporaryDirectory.appending(path: "ui-test-session"))
            let offline = arguments.contains("-PepperOfflineUITest")
            if offline { try? marker.save() }
            let signedOut = arguments.contains("-PepperSignedOutUITest")
            return SessionModel(
                provider: DemoLogin(failures: offline ? 2 : 0, signedOut: signedOut), marker: marker)
        }
        #endif
        return SessionModel(provider: GoogleLogin())
    }
}

#if DEBUG && targetEnvironment(simulator)
private final class DemoLogin: LoginProvider {
    let configured = true
    private var failures: Int
    private let signedOut: Bool
    init(failures: Int, signedOut: Bool) {
        self.failures = failures
        self.signedOut = signedOut
    }
    func restore() async throws -> String? {
        if failures > 0 {
            failures -= 1
            throw URLError(.notConnectedToInternet)
        }
        return signedOut ? nil : "Lizardo"
    }
    func login() async throws -> String? { "Lizardo" }
    func logout() {}
}
#endif
