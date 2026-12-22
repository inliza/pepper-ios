import SwiftUI
import GoogleSignIn

@main
struct PepperApp: App {
    private let dependencies = AppDependencies.demo

    var body: some Scene {
        WindowGroup {
            RootView(dependencies: dependencies)
                .environment(dependencies.api)
                .onOpenURL { _ = GIDSignIn.sharedInstance.handle($0) }
        }
    }
}
