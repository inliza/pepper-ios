import SwiftUI
import GoogleSignIn

@main
struct PepperApp: App {
    private let dependencies = AppDependencies.live

    init() { PaymentReminders.shared.listen() }

    var body: some Scene {
        WindowGroup {
            RootView(dependencies: dependencies)
                .environment(dependencies.api)
                .onOpenURL { _ = GIDSignIn.sharedInstance.handle($0) }
        }
    }
}
